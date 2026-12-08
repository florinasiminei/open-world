#pragma once

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <atomic>
#include <filesystem>
#include <fstream>
#include <string_view>

namespace openglobe::game {

struct Stopped {};

enum class LoadStage : unsigned {
    route, nearby_terrain, distant_terrain, asphalt, vulkan, materials, geometry, pipelines, first_frame
};

class Session {
public:
    HWND viewport{};
    HWND window{};
    std::filesystem::path checkpoint;
    bool continue_drive = false;
    std::atomic<bool> stop{false};
    std::atomic<bool> paused{true};
    std::atomic<unsigned> input{0};
    std::atomic<int> speed_kmh{0};
    std::atomic<int> station_m{0};
    std::atomic<unsigned> stage{0};
    std::ofstream log;

    void check_stop() const { if (stop) throw Stopped{}; }
    void loading(LoadStage next);
    void ready();
    void trace(std::string_view message);
};

using Run = void (*)(const std::filesystem::path&, Session&);
int open(const std::filesystem::path& root, Run run);

}
#endif
