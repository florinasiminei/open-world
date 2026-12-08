#include "game_window.h"

#ifdef _WIN32
#include <algorithm>
#include <array>
#include <cwchar>
#include <stdexcept>
#include <string>
#include <thread>

namespace openglobe::game {
namespace {

constexpr UINT progress_message = WM_APP + 1;
constexpr UINT ready_message = WM_APP + 2;
constexpr UINT finished_message = WM_APP + 3;
constexpr int hud_height = 42;
constexpr int primary_id = 100, secondary_id = 101, exit_id = 102;

enum class Screen { menu, loading, driving, pause, error, closing };

constexpr std::array stages{
    L"Se citește traseul DN7C", L"Se pregătește terenul de lângă drum",
    L"Se pregătește relieful și structurile", L"Se pregătesc asfaltul și marcajele",
    L"Se inițializează Vulkan", L"Se încarcă materialele pe GPU",
    L"Se transferă geometria pe GPU", L"Se pregătesc pipeline-urile",
    L"Se prezintă primul cadru"
};
static_assert(stages.size() == unsigned(LoadStage::first_frame) + 1);

void fill(HDC dc, RECT rect, COLORREF color) {
    const auto brush = CreateSolidBrush(color);
    FillRect(dc, &rect, brush);
    DeleteObject(brush);
}

void label(HDC dc, int x, int y, const wchar_t* value, int size, int weight, COLORREF color) {
    const auto font = CreateFontW(-size, 0, 0, 0, weight, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
        OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Segoe UI");
    const auto old = SelectObject(dc, font);
    SetBkMode(dc, TRANSPARENT);
    SetTextColor(dc, color);
    TextOutW(dc, x, y, value, int(std::wcslen(value)));
    SelectObject(dc, old);
    DeleteObject(font);
}

std::wstring wide(const char* message) {
    const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, message, -1, nullptr, 0);
    if (size <= 0) return L"Verifică fișierele DN7C și driverul Vulkan.";
    std::wstring result(size_t(size), L'\0');
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, message, -1, result.data(), size);
    result.pop_back();
    return result;
}

std::filesystem::path checkpoint_path() {
    const DWORD length = GetEnvironmentVariableW(L"LOCALAPPDATA", nullptr, 0);
    if (!length) return {};
    std::wstring location(length, L'\0');
    const DWORD written = GetEnvironmentVariableW(L"LOCALAPPDATA", location.data(), length);
    if (!written || written >= length) return {};
    location.resize(written);
    return std::filesystem::path(location) / L"OpenGlobe" / L"dn7c-native.save";
}

struct App {
    std::filesystem::path root;
    Run run;
    Session session;
    std::thread worker;
    std::wstring failure;
    Screen screen = Screen::menu;
    HWND cover{}, primary{}, secondary{}, quit{};
    bool has_checkpoint = false;

    App(const std::filesystem::path& dir, Run entry) : root(dir), run(entry) {
        session.checkpoint = checkpoint_path();
        std::error_code error;
        has_checkpoint = std::filesystem::is_regular_file(session.checkpoint, error);
    }

    ~App() {
        session.stop = true;
        if (worker.joinable()) worker.join();
    }

    void layout() const {
        RECT rect{};
        GetClientRect(session.window, &rect);
        const int w = rect.right, h = rect.bottom;
        if (!w || h <= hud_height) return;
        MoveWindow(session.viewport, 0, 0, w, h - hud_height, TRUE);
        MoveWindow(cover, 0, 0, w, h, TRUE);
        const int left = w / 12;
        MoveWindow(primary, left, h * 62 / 100, 236, 44, TRUE);
        MoveWindow(secondary, left, h * 62 / 100 + 52, 236, 44, TRUE);
        MoveWindow(quit, left, h * 62 / 100 + 104, 236, 44, TRUE);
    }

    void show(Screen next, bool set_focus = true) {
        screen = next;
        session.paused = next != Screen::driving;
        session.input = 0;
        if (next == Screen::driving) {
            ShowWindow(cover, SW_HIDE);
            if (set_focus) SetFocus(session.window);
            InvalidateRect(session.window, nullptr, FALSE);
            return;
        }
        SetWindowPos(cover, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
        const bool action = next == Screen::menu || next == Screen::pause || next == Screen::error;
        const wchar_t* title = next == Screen::menu ? (has_checkpoint ? L"Continuă traseul" : L"Începe traseul")
            : next == Screen::pause ? L"Continuă condusul" : L"Încearcă din nou";
        SetWindowTextW(primary, title);
        ShowWindow(primary, action ? SW_SHOW : SW_HIDE);
        ShowWindow(secondary, next == Screen::menu && has_checkpoint ? SW_SHOW : SW_HIDE);
        ShowWindow(quit, action ? SW_SHOW : SW_HIDE);
        if (set_focus) SetFocus(action ? primary : session.window);
        InvalidateRect(cover, nullptr, FALSE);
    }

    void start(bool resume) {
        if (worker.joinable()) return;
        session.stop = false;
        session.continue_drive = resume;
        session.stage = 0;
        failure.clear();
        show(Screen::loading);
        try {
            worker = std::thread([this] {
                std::wstring error;
                try {
                    if (!session.checkpoint.empty()) {
                        std::error_code ec;
                        const auto directory = session.checkpoint.parent_path();
                        std::filesystem::create_directories(directory, ec);
                        if (!ec) session.log.open(directory / L"runtime.log", std::ios::trunc);
                    }
                    run(root, session);
                } catch (const Stopped&) {
                } catch (const std::exception& e) {
                    session.trace(e.what());
                    error = wide(e.what());
                } catch (...) {
                    error = L"Eroare neașteptată de încărcare.";
                }
                session.trace(error.empty() ? "Session closed" : "Session failed");
                session.log = {};
                failure = std::move(error);
                PostMessageW(session.window, finished_message, 0, 0);
            });
        } catch (const std::exception& e) {
            failure = wide(e.what());
            show(Screen::error);
        }
    }

    void close() {
        if (worker.joinable()) {
            session.stop = true;
            show(Screen::closing);
        } else {
            DestroyWindow(session.window);
        }
    }

    void paint_cover(HDC dc, const RECT& rect) const {
        const int w = rect.right, h = rect.bottom;
        fill(dc, rect, RGB(13, 23, 35));
        const std::array<std::array<POINT, 9>, 3> ridges{{
            {{{w*44/100,h*75/100},{w*61/100,h*54/100},{w*68/100,h*37/100},{w*76/100,h*47/100},
              {w*84/100,h*31/100},{w*94/100,h*50/100},{w,h*42/100},{w,h},{w*44/100,h}}},
            {{{w*48/100,h*81/100},{w*61/100,h*65/100},{w*70/100,h*69/100},{w*77/100,h*58/100},
              {w*85/100,h*62/100},{w*95/100,h*52/100},{w,h*58/100},{w,h},{w*48/100,h}}},
            {{{w*51/100,h*92/100},{w*59/100,h*82/100},{w*70/100,h*76/100},{w*77/100,h*82/100},
              {w*87/100,h*70/100},{w*95/100,h*71/100},{w,h*67/100},{w,h},{w*51/100,h}}}
        }};
        constexpr std::array ridge_colors{RGB(27,46,62), RGB(22,39,52), RGB(18,31,43)};
        const auto previous_pen = SelectObject(dc, GetStockObject(NULL_PEN));
        for (size_t i = 0; i < ridges.size(); ++i) {
            const auto brush = CreateSolidBrush(ridge_colors[i]);
            const auto old = SelectObject(dc, brush);
            Polygon(dc, ridges[i].data(), int(ridges[i].size()));
            SelectObject(dc, old);
            DeleteObject(brush);
        }
        SelectObject(dc, previous_pen);
        const int x = w / 12;
        constexpr auto accent = RGB(126, 223, 199);
        fill(dc, {x, h/6, x + 36, h/6 + 3}, accent);
        label(dc, x, h/6 + 19, L"OpenGlobe", 19, FW_SEMIBOLD, accent);
        const wchar_t* heading = screen == Screen::pause ? L"Pauză" :
            screen == Screen::error ? L"Încărcarea a eșuat" : L"Transfăgărășan";
        label(dc, x, h*25/100, heading, std::min(w/13, 68), FW_BOLD, RGB(244, 249, 253));
        if (screen == Screen::loading || screen == Screen::closing) {
            const unsigned step = std::min(session.stage.load(), unsigned(stages.size() - 1));
            const auto message = screen == Screen::closing ? L"Se închide sesiunea…" : stages[step];
            label(dc, x, h * 43 / 100, message, 22, FW_NORMAL, RGB(207, 220, 230));
            const int bar_y = h * 52 / 100, bar_width = std::min(w / 2, 520);
            fill(dc, {x, bar_y, x + bar_width, bar_y + 5}, RGB(47, 66, 79));
            fill(dc, {x, bar_y, x + int(step) * bar_width / int(stages.size()), bar_y + 5}, accent);
            wchar_t counter[40];
            std::swprintf(counter, std::size(counter), L"%u / %u", step + 1, unsigned(stages.size()));
            if (screen == Screen::loading) label(dc, x, bar_y + 14, counter, 16, FW_NORMAL, RGB(178, 197, 211));
        } else if (screen == Screen::error) {
            RECT detail{x, h*44/100, w*83/100, h*59/100};
            SetTextColor(dc, RGB(207, 220, 230));
            DrawTextW(dc, failure.c_str(), -1, &detail, DT_WORDBREAK | DT_NOPREFIX);
        } else {
            label(dc, x, h*44/100, L"DN7C  ·  Țara Făgărașului și Munții Făgăraș", 20, FW_NORMAL, RGB(180, 203, 218));
            if (screen == Screen::pause)
                label(dc, x, h*51/100, L"W accelerație    S frână / marșarier    A / D direcție", 17, FW_NORMAL, RGB(180, 203, 218));
        }
    }
};

void paint_button(const DRAWITEMSTRUCT& button) {
    const bool primary = button.CtlID == primary_id;
    const bool pressed = (button.itemState & ODS_SELECTED) != 0;
    const auto background = primary ? (pressed ? RGB(99, 197, 176) : RGB(126, 223, 199))
        : (pressed ? RGB(49, 72, 86) : RGB(27, 46, 62));
    fill(button.hDC, button.rcItem, background);
    wchar_t title[72];
    GetWindowTextW(button.hwndItem, title, int(std::size(title)));
    label(button.hDC, button.rcItem.left + 15, button.rcItem.top + 10, title, 17, FW_SEMIBOLD,
        primary ? RGB(12, 31, 33) : RGB(225, 238, 241));
    if (button.itemState & ODS_FOCUS) {
        RECT focus = button.rcItem;
        InflateRect(&focus, -3, -3);
        DrawFocusRect(button.hDC, &focus);
    }
}

LRESULT CALLBACK cover_proc(HWND window, UINT message, WPARAM w, LPARAM l) {
    if (message == WM_NCCREATE) {
        const auto create = reinterpret_cast<const CREATESTRUCTW*>(l);
        SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    const auto app = reinterpret_cast<App*>(GetWindowLongPtrW(window, GWLP_USERDATA));
    if (app && message == WM_PAINT) {
        PAINTSTRUCT paint{};
        RECT rect{};
        GetClientRect(window, &rect);
        const auto dc = BeginPaint(window, &paint);
        const auto mem = CreateCompatibleDC(dc);
        const auto bitmap = CreateCompatibleBitmap(dc, rect.right, rect.bottom);
        if (mem && bitmap) {
            const auto old = SelectObject(mem, bitmap);
            app->paint_cover(mem, rect);
            BitBlt(dc, 0, 0, rect.right, rect.bottom, mem, 0, 0, SRCCOPY);
            SelectObject(mem, old);
        } else {
            app->paint_cover(dc, rect);
        }
        if (bitmap) DeleteObject(bitmap);
        if (mem) DeleteDC(mem);
        EndPaint(window, &paint);
        return 0;
    }
    if (message == WM_COMMAND) return SendMessageW(GetParent(window), message, w, l);
    if (message == WM_DRAWITEM) {
        paint_button(*reinterpret_cast<const DRAWITEMSTRUCT*>(l));
        return TRUE;
    }
    return DefWindowProcW(window, message, w, l);
}

LRESULT CALLBACK window_proc(HWND window, UINT message, WPARAM w, LPARAM l) {
    if (message == WM_NCCREATE) {
        const auto create = reinterpret_cast<const CREATESTRUCTW*>(l);
        SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    const auto app = reinterpret_cast<App*>(GetWindowLongPtrW(window, GWLP_USERDATA));
    if (!app) return DefWindowProcW(window, message, w, l);
    switch (message) {
        case WM_SIZE:
            if (w == SIZE_MINIMIZED && app->screen == Screen::driving) app->show(Screen::pause, false);
            if (app->cover) app->layout();
            return 0;
        case WM_ACTIVATEAPP:
            if (!w && app->screen == Screen::driving) app->show(Screen::pause, false);
            return 0;
        case WM_TIMER:
            if (app->screen == Screen::driving) {
                RECT rect{};
                GetClientRect(window, &rect);
                rect.top = rect.bottom - hud_height;
                InvalidateRect(window, &rect, FALSE);
            }
            return 0;
        case WM_COMMAND:
            if (LOWORD(w) == primary_id) {
                if (app->screen == Screen::menu || app->screen == Screen::error) app->start(app->has_checkpoint);
                else if (app->screen == Screen::pause) app->show(Screen::driving);
            }
            if (LOWORD(w) == secondary_id && app->screen == Screen::menu) app->start(false);
            if (LOWORD(w) == exit_id) app->close();
            return 0;
        case progress_message:
            if (app->screen == Screen::loading) InvalidateRect(app->cover, nullptr, FALSE);
            return 0;
        case ready_message:
            if (app->screen == Screen::loading) {
                const bool active = GetForegroundWindow() == window && !IsIconic(window);
                app->show(active ? Screen::driving : Screen::pause, active);
            }
            return 0;
        case finished_message:
            if (app->worker.joinable()) app->worker.join();
            if (app->screen == Screen::closing) DestroyWindow(window);
            else {
                if (app->failure.empty()) app->failure = L"Sesiunea s-a încheiat înainte de a fi gata.";
                app->show(Screen::error);
            }
            return 0;
        case WM_CLOSE:
            app->close();
            return 0;
        case WM_DESTROY:
            PostQuitMessage(0);
            return 0;
        case WM_PAINT: {
            PAINTSTRUCT paint{};
            RECT rect{};
            GetClientRect(window, &rect);
            const auto dc = BeginPaint(window, &paint);
            rect.top = rect.bottom - hud_height;
            fill(dc, rect, RGB(13, 23, 35));
            wchar_t status[80];
            std::swprintf(status, std::size(status), L"%d km/h     DN7C  ·  km %.2f",
                app->session.speed_kmh.load(), app->session.station_m.load() / 1000.0);
            label(dc, 20, rect.top + 10, status, 17, FW_SEMIBOLD, RGB(215,230,240));
            label(dc, rect.right - 112, rect.top + 10, L"Esc  Pauză", 17, FW_NORMAL, RGB(180,203,218));
            EndPaint(window, &paint);
            return 0;
        }
    }
    return DefWindowProcW(window, message, w, l);
}

} // namespace

void Session::loading(LoadStage next) {
    check_stop();
    stage = unsigned(next);
    trace("Loading stage " + std::to_string(unsigned(next) + 1));
    PostMessageW(window, progress_message, 0, 0);
}

void Session::ready() {
    check_stop();
    trace("First Vulkan frame presented");
    PostMessageW(window, ready_message, 0, 0);
}

void Session::trace(std::string_view message) {
    if (log.is_open()) log << message << std::endl;
}

int open(const std::filesystem::path& root, Run run) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    const auto instance = GetModuleHandleW(nullptr);
    const auto cursor = LoadCursorW(nullptr, MAKEINTRESOURCEW(32512));
    WNDCLASSW cls{};
    cls.hInstance = instance;
    cls.hCursor = cursor;
    cls.lpfnWndProc = window_proc;
    cls.lpszClassName = L"OpenGlobeGameWindow";
    if (!RegisterClassW(&cls)) throw std::runtime_error("Cannot register OpenGlobe window");
    cls.lpfnWndProc = cover_proc;
    cls.lpszClassName = L"OpenGlobeGameCover";
    if (!RegisterClassW(&cls)) throw std::runtime_error("Cannot register OpenGlobe menu");

    App app(root, run);
    RECT desktop{};
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &desktop, 0);
    const int view_width = std::clamp(std::min(int(desktop.right - desktop.left) - 48,
        (int(desktop.bottom - desktop.top) - 110) * 8 / 5), 512, 1440);
    const int view_height = view_width * 5 / 8;
    constexpr DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX | WS_CLIPCHILDREN;
    RECT dim{0, 0, view_width, view_height + hud_height};
    AdjustWindowRect(&dim, style, FALSE);
    const int width = dim.right - dim.left, height = dim.bottom - dim.top;
    app.session.window = CreateWindowExW(0, L"OpenGlobeGameWindow", L"OpenGlobe — Transfăgărășan", style,
        desktop.left + (desktop.right - desktop.left - width) / 2, desktop.top + (desktop.bottom - desktop.top - height) / 2,
        width, height, nullptr, nullptr, instance, &app);
    if (!app.session.window) throw std::runtime_error("Cannot create OpenGlobe window");
    app.session.viewport = CreateWindowExW(0, L"STATIC", nullptr, WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS,
        0, 0, view_width, view_height, app.session.window, nullptr, instance, nullptr);
    app.cover = CreateWindowExW(WS_EX_CONTROLPARENT, L"OpenGlobeGameCover", nullptr, WS_CHILD | WS_CLIPSIBLINGS | WS_CLIPCHILDREN,
        0, 0, view_width, view_height, app.session.window, nullptr, instance, &app);
    const auto button = [&](int id, const wchar_t* value) {
        const auto control = CreateWindowExW(0, L"BUTTON", value, WS_CHILD | WS_TABSTOP | BS_OWNERDRAW,
            0, 0, 236, 44, app.cover, reinterpret_cast<HMENU>(INT_PTR(id)), instance, nullptr);
        SendMessageW(control, WM_SETFONT, WPARAM(GetStockObject(DEFAULT_GUI_FONT)), TRUE);
        return control;
    };
    app.primary = button(primary_id, L"Începe traseul");
    app.secondary = button(secondary_id, L"Traseu nou");
    app.quit = button(exit_id, L"Ieși din joc");
    if (!app.session.viewport || !app.cover || !app.primary || !app.secondary || !app.quit) {
        DestroyWindow(app.session.window);
        throw std::runtime_error("Cannot create OpenGlobe controls");
    }
    app.layout();
    ShowWindow(app.session.window, SW_SHOW);
    app.show(Screen::menu);
    SetTimer(app.session.window, 1, 100, nullptr);
    MSG message{};
    int status;
    while ((status = GetMessageW(&message, nullptr, 0, 0)) > 0) {
        if (app.screen == Screen::driving && (message.message == WM_KEYDOWN || message.message == WM_KEYUP)) {
            unsigned bit = 0;
            switch (message.wParam) {
                case 'W': bit = 1; break;
                case 'S': bit = 2; break;
                case 'A': bit = 4; break;
                case 'D': bit = 8; break;
            }
            if (bit) {
                if (message.message == WM_KEYDOWN) app.session.input.fetch_or(bit);
                else app.session.input.fetch_and(~bit);
                continue;
            }
        }
        if (message.message == WM_KEYDOWN && !(message.lParam & (1L << 30))) {
            if (message.wParam == VK_ESCAPE) {
                if (app.screen == Screen::driving) app.show(Screen::pause);
                else if (app.screen == Screen::pause) app.show(Screen::driving);
                else app.close();
                continue;
            }
            if (message.wParam == VK_RETURN && (app.screen == Screen::menu || app.screen == Screen::pause ||
                app.screen == Screen::error)) {
                const int id = GetFocus() == app.session.window ? primary_id : GetDlgCtrlID(GetFocus());
                if (id >= primary_id && id <= exit_id) {
                    SendMessageW(app.session.window, WM_COMMAND, WPARAM(id), 0);
                    continue;
                }
            }
        }
        if (app.screen != Screen::driving && IsDialogMessageW(app.session.window, &message)) continue;
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return status < 0 ? 1 : int(message.wParam);
}

} // namespace openglobe::game
#endif
