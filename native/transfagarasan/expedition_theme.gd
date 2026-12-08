extends RefCounted

const INK := Color("#12191d")
const PANEL := Color("#1a2429")
const LINE := Color("#35454d")
const TEXT := Color("#edf3f1")
const MUTED := Color("#a8bbb9")
const ACCENT := Color("#a8e1cb")
const GOLD := Color("#e8ca91")
static var _theme: Theme

static func box(fill: Color, radius: int = 8, padding: float = 12.0, stroke: Color = Color.TRANSPARENT) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = fill
    style.border_color = stroke
    style.set_border_width_all(0 if stroke.a <= 0.0 else 1)
    style.set_corner_radius_all(radius)
    style.set_content_margin_all(padding)
    return style

static func card(padding := 22.0) -> StyleBoxFlat:
    var style := box(Color(INK, 0.96), 10, padding, LINE)
    style.shadow_color = Color(0.0, 0.0, 0.0, 0.26)
    style.shadow_size = 12
    style.shadow_offset = Vector2(0, 5)
    return style

static func primary(button: Button) -> void:
    button.add_theme_stylebox_override("normal", box(ACCENT, 6, 10.0))
    button.add_theme_stylebox_override("hover", box(Color("#c5efdf"), 6, 10.0))
    button.add_theme_stylebox_override("pressed", box(Color("#83bfaa"), 6, 10.0))
    for key in ["font_color", "font_hover_color", "font_hover_pressed_color", "font_pressed_color", "font_focus_color"]:
        button.add_theme_color_override(key, INK)

static func label(value: String, point_size := 16, color := TEXT) -> Label:
    var result := Label.new()
    result.text = value
    result.add_theme_font_size_override("font_size", point_size)
    result.add_theme_color_override("font_color", color)
    return result

static func action(parent: Control, value: String, handler: Callable, strong := false) -> Button:
    var button := Button.new()
    button.text = value
    button.alignment = HORIZONTAL_ALIGNMENT_LEFT
    button.custom_minimum_size.y = 42
    button.pressed.connect(handler)
    if strong:
        primary(button)
    elif parent.has_meta(&"menu_navigation"):
        button.add_theme_stylebox_override("normal", box(Color(INK, 0.46), 5, 10.0))
        var active := box(Color("#2a4039"), 5, 10.0)
        active.border_color = ACCENT
        active.border_width_left = 3
        button.add_theme_stylebox_override("pressed", active)
    parent.add_child(button)
    return button

static func veil(opacity: float) -> TextureRect:
    var shade := Gradient.new()
    shade.offsets = PackedFloat32Array([0.0, 0.28, 0.70, 1.0])
    shade.colors = PackedColorArray([Color(INK, opacity), Color(INK, opacity * 0.84),
        Color(INK, opacity * 0.19), Color(INK, opacity * 0.05)])
    var texture := GradientTexture2D.new()
    texture.gradient = shade
    texture.fill_to = Vector2.RIGHT
    texture.width = 256
    texture.height = 1
    var rect := TextureRect.new()
    rect.texture = texture
    rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
    return rect

static func shared() -> Theme:
    if _theme != null:
        return _theme
    _theme = Theme.new()
    var font := SystemFont.new()
    font.font_names = PackedStringArray(["Segoe UI Variable", "Segoe UI", "Noto Sans", "DejaVu Sans"])
    _theme.default_font = font
    _theme.default_font_size = 16
    _theme.set_color("font_color", "Label", TEXT)
    _theme.set_color("font_color", "LinkButton", ACCENT)
    _theme.set_stylebox("separator", "HSeparator", box(LINE, 0, 0))
    _theme.set_stylebox("panel", "PanelContainer", card())
    _theme.set_stylebox("panel", "PopupMenu", card(6.0))
    _theme.set_stylebox("hover", "PopupMenu", box(Color("#304842"), 4, 8))
    _theme.set_color("font_color", "PopupMenu", TEXT)
    _theme.set_constant("v_separation", "PopupMenu", 10)
    for control in ["Button", "OptionButton", "CheckButton", "ColorPickerButton"]:
        _theme.set_stylebox("normal", control, box(PANEL, 6, 10, LINE))
        _theme.set_stylebox("hover", control, box(Color("#293934"), 6, 10, Color("#56786b")))
        _theme.set_stylebox("pressed", control, box(Color("#304842"), 6, 10, Color("#56786b")))
        _theme.set_stylebox("disabled", control, box(Color("#20272a"), 6, 10))
        _theme.set_stylebox("focus", control, box(Color.TRANSPARENT, 6, 10, ACCENT))
        _theme.set_color("font_color", control, TEXT)
        _theme.set_color("font_hover_color", control, ACCENT)
        _theme.set_color("font_pressed_color", control, ACCENT)
        _theme.set_color("font_disabled_color", control, Color("#788584"))
        _theme.set_color("font_focus_color", control, TEXT)
    _theme.set_stylebox("normal", "LineEdit", box(PANEL, 6, 10, LINE))
    _theme.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, 6, 10, ACCENT))
    _theme.set_color("font_color", "LineEdit", TEXT)
    _theme.set_color("font_placeholder_color", "LineEdit", MUTED)
    _theme.set_color("caret_color", "LineEdit", ACCENT)
    _theme.set_color("selection_color", "LineEdit", Color("#37584f"))
    _theme.set_color("font_color", "ItemList", TEXT)
    _theme.set_color("font_selected_color", "ItemList", ACCENT)
    _theme.set_stylebox("panel", "ItemList", box(Color("#141d21"), 6, 6, LINE))
    _theme.set_stylebox("selected", "ItemList", box(Color("#2d473e"), 4, 4))
    _theme.set_stylebox("selected_focus", "ItemList", box(Color("#334d44"), 4, 4, ACCENT))
    _theme.set_stylebox("focus", "ItemList", box(Color.TRANSPARENT, 6, 6, ACCENT))
    _theme.set_constant("v_separation", "ItemList", 8)
    for control in ["TabBar", "TabContainer"]:
        _theme.set_stylebox("tab_selected", control, box(Color("#304842"), 6, 8, Color("#56786b")))
        _theme.set_stylebox("tab_unselected", control, box(INK, 6, 8))
        _theme.set_stylebox("tab_hovered", control, box(PANEL, 6, 8, LINE))
        _theme.set_stylebox("tab_focus", control, box(Color.TRANSPARENT, 6, 8, ACCENT))
        _theme.set_color("font_selected_color", control, ACCENT)
        _theme.set_color("font_unselected_color", control, MUTED)
    _theme.set_stylebox("panel", "TabContainer", box(INK, 7, 10, LINE))
    _theme.set_stylebox("scroll", "VScrollBar", box(INK, 3, 5))
    _theme.set_stylebox("grabber", "VScrollBar", box(Color("#526561"), 3, 5))
    _theme.set_stylebox("grabber_highlight", "VScrollBar", box(ACCENT, 3, 5))
    _theme.set_stylebox("grabber_pressed", "VScrollBar", box(ACCENT, 3, 5))
    _theme.set_stylebox("panel", "TooltipPanel", box(INK, 5, 8, LINE))
    _theme.set_color("font_color", "TooltipLabel", TEXT)
    return _theme

static func enter(control: Control, reduced_motion: bool) -> void:
    if reduced_motion:
        control.modulate.a = 1.0
        return
    var previous: Tween = control.get_meta(&"entrance", null) if control.has_meta(&"entrance") else null
    if previous != null:
        previous.kill()
    control.modulate.a = 0.25
    var tween := control.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
    tween.tween_property(control, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
    control.set_meta(&"entrance", tween)
