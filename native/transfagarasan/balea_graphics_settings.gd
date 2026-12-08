extends ScrollContainer

const Graphics := preload("res://graphics_profile.gd")
const UI := preload("res://native/transfagarasan/expedition_theme.gd")
const KEY_LABELS := {"W": "Accelerație / înainte", "S": "Frână / înapoi", "A": "Stânga", "D": "Dreapta",
    "F": "Urcă sau coboară", "R": "Recuperare", "V": "Schimbă camera", "C": "Distanța camerei",
    "B": "Selector vehicule", "M": "Deschide harta"}
signal applied(profile: Graphics)
signal back_requested

var _draft: Graphics
var _controls: Dictionary = {}
var _status: Label
var _apply: Button
var _source: Graphics
var _tabs: TabContainer
var _key_buttons: Dictionary[String, Button] = {}
var _waiting_for_key := ""
var _apply_message := ""

func _init(style: StyleBoxFlat) -> void:
    follow_focus = true
    horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    var center := CenterContainer.new()
    center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    center.size_flags_vertical = Control.SIZE_EXPAND_FILL
    add_child(center)
    var panel := PanelContainer.new()
    panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    panel.add_theme_stylebox_override("panel", style)
    center.add_child(panel)
    var content := VBoxContainer.new()
    content.add_theme_constant_override("separation", 14)
    panel.add_child(content)
    var title := Label.new()
    title.text = "Setări"
    title.add_theme_font_size_override("font_size", 26)
    content.add_child(title)
    _tabs = TabContainer.new()
    content.add_child(_tabs)
    resized.connect(_fit)

    var lighting := _page(_tabs, "Grafică")
    _choices(lighting, "Profil grafic", &"mode", ["Echilibrat", "Performanță", "Nativ"],
        [Graphics.Mode.BALANCED, Graphics.Mode.PERFORMANCE, Graphics.Mode.NATIVE])
    _choices(lighting, "Scală internă", &"scale_override", ["După profil", "60%", "70%", "80%", "90%", "100%"],
        [0.0, 0.60, 0.70, 0.80, 0.90, 1.0])
    _choices(lighting, "Antialiasing", &"anti_alias", ["Automat", "SMAA", "TAA", "Oprit"],
        [Graphics.AntiAlias.AUTOMATIC, Graphics.AntiAlias.SMAA, Graphics.AntiAlias.TAA, Graphics.AntiAlias.OFF],
        "Netezește muchiile din imagine. Opțiunile depind de rendererul activ.")
    _toggle(lighting, "Umbre solare", &"sun_shadows")
    _choices(lighting, "Distanța umbrelor", &"shadow_override_m", ["După profil", "150 m", "230 m", "310 m", "400 m"],
        [0.0, 150.0, 230.0, 310.0, 400.0])
    _choices(lighting, "Reflexii pe ecran (SSR)", &"reflection_mode", ["Adaptive", "Permanente", "Oprite"],
        [Graphics.Reflection.ADAPTIVE, Graphics.Reflection.ALWAYS, Graphics.Reflection.OFF],
        "Modul adaptiv pornește SSR pe suprafețe ude sau lângă lac, când oglindirea lacului este oprită.")
    _toggle(lighting, "Reflexia cerului și a versanților în lac", &"lake_twilight")
    _toggle(lighting, "Ocluzie ambientală (SSAO)", &"weather_ambient_occlusion",
        "Întunecă discret colțurile și contactele dintre obiecte în Vulkan Forward+.")
    _toggle(lighting, "Iluminare globală (SDFGI)", &"indirect_light",
        "Calculează lumina reflectată de geometrie în Vulkan Forward+.")
    _toggle(lighting, "Lumină indirectă pe ecran (SSIL)", &"screen_bounce",
        "Transferă lumina între suprafețele vizibile în Vulkan Forward+.")
    _toggle(lighting, "Halou luminos (bloom)", &"weather_bloom",
        "Împrăștie lumina în jurul suprafețelor strălucitoare în Vulkan Forward+.")

    var display := _page(_tabs, "Afișare")
    _choices(display, "Mod de afișare", &"window_mode", ["Curent", "Fereastră", "Ecran complet"],
        [-1, Window.MODE_WINDOWED, Window.MODE_FULLSCREEN])
    _choices(display, "Rezoluție în fereastră", &"window_resolution", ["Curentă", "1280 × 720", "1920 × 1080",
        "2560 × 1440", "3840 × 2160"], [Vector2i.ZERO, Vector2i(1280, 720), Vector2i(1920, 1080),
        Vector2i(2560, 1440), Vector2i(3840, 2160)])
    _choices(display, "Limită FPS", &"fps_limit", ["Nelimitat", "30", "60", "90", "120", "144", "165"],
        [0, 30, 60, 90, 120, 144, 165], "Limitează numărul de cadre pe secundă.")
    _toggle(display, "Sincronizare verticală", &"vsync_default", "Sincronizează cadrele cu rata de reîmprospătare a ecranului.")

    var audio := _page(_tabs, "Audio")
    _slider(audio, "Volum general", &"master_volume", 0.0, 1.0, 0.01, "Reglează nivelul ieșirii audio a jocului.")

    var commands := _page(_tabs, "Comenzi")
    _controls[&"bindings"] = [null, []]
    for action: String in KEY_LABELS:
        var binding := Button.new()
        _field(commands, KEY_LABELS[action], binding, "Alege o literă liberă. Esc anulează atribuirea.")
        binding.pressed.connect(_capture_binding.bind(action))
        _key_buttons[action] = binding

    var camera := _page(_tabs, "Cameră")
    _slider(camera, "Sensibilitate mouse", &"camera_sensitivity", 0.35, 2.0, 0.05, "Schimbă viteza de orbitare la volan și pe jos.")
    _toggle(camera, "Inversează mișcarea verticală", &"invert_camera_y")

    var simulation := _page(_tabs, "Simulare")
    _toggle(simulation, "Salvare automată periodică", &"autosave", "Creează salvări în timpul condusului, când vehiculul este stabil.")
    _toggle(simulation, "Pauză când schimbi fereastra", &"pause_on_focus_loss")

    var world := _page(_tabs, "Mediu")
    _choices(world, "Detaliile pădurii", &"forest_quality", ["După profil", "Reduse", "Medii", "Înalte"], [0, 1, 2, 3])
    _toggle(world, "Detalii suplimentare ale norilor", &"detailed_clouds")
    _toggle(world, "Ceață atmosferică", &"world_fog")
    _toggle(world, "Particule de ploaie și ninsoare", &"weather_particles")

    var interface := _page(_tabs, "Interfață")
    _toggle(interface, "Minimapă în timpul explorării", &"show_minimap")
    _toggle(interface, "Afișează numărul de cadre pe secundă", &"show_fps")
    _toggle(interface, "Reduce animațiile interfeței", &"reduce_motion")

    _status = UI.label("", 14, UI.GOLD)
    _status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    content.add_child(_status)
    var footer := HBoxContainer.new()
    content.add_child(footer)
    _button(footer, "Înapoi / Anulează", func() -> void: back_requested.emit())
    _button(footer, "Valori implicite", _reset)
    _apply = _button(footer, "Aplică", _save)
    UI.primary(_apply)

func open(profile: Graphics) -> void:
    _source = profile
    _draft = profile.duplicate(true) as Graphics
    for field: StringName in Graphics.FIELDS:
        _draft.set(field, profile.get(field))
    _draft.bindings = profile.bindings.duplicate()
    _waiting_for_key = ""
    _apply_message = ""
    _refresh()
    _show_status()
    show()
    _fit()
    _tabs.get_tab_bar().grab_focus()

func _fit() -> void:
    _tabs.custom_minimum_size = Vector2(clampf(size.x - 70.0, 315.0, 748.0),
        clampf(size.y - 190.0, 150.0, 420.0))

func _capture_binding(action: String) -> void:
    _waiting_for_key = action
    _status.text = "Apasă o tastă nouă pentru „%s”. Esc anulează." % KEY_LABELS[action]

func capture_key(event: InputEventKey) -> bool:
    if _waiting_for_key.is_empty():
        return false
    var candidate := event.physical_keycode
    if candidate == KEY_ESCAPE:
        _waiting_for_key = ""
        _show_status()
    elif _draft.can_bind(_waiting_for_key, candidate):
        _draft.bindings[_waiting_for_key] = candidate
        _waiting_for_key = ""
        _refresh()
        _show_status()
    else:
        _status.text = "Alege o literă liberă. Tasta este rezervată sau deja folosită."
    return true

func _page(tabs: TabContainer, title: String) -> GridContainer:
    var scroll := ScrollContainer.new()
    scroll.name = title
    scroll.follow_focus = true
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    tabs.add_child(scroll)
    var grid := GridContainer.new()
    grid.columns = 2
    grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    grid.add_theme_constant_override("h_separation", 16)
    grid.add_theme_constant_override("v_separation", 8)
    scroll.add_child(grid)
    return grid

func _field(parent: Control, title: String, control: Control, hint: String) -> void:
    var label := UI.label(title)
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    label.tooltip_text = hint
    parent.add_child(label)
    control.tooltip_text = hint
    control.custom_minimum_size = Vector2(156, 37)
    control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    parent.add_child(control)

func _choices(parent: Control, title: String, field: StringName, labels: Array, values: Array, hint := "") -> void:
    var control := OptionButton.new()
    for label: String in labels:
        control.add_item(label)
    _field(parent, title, control, hint)
    _controls[field] = [control, values]
    control.item_selected.connect(func(index: int) -> void: _change(field, values[index]))

func _toggle(parent: Control, title: String, field: StringName, hint := "") -> void:
    var control := CheckButton.new()
    _field(parent, title, control, hint)
    _controls[field] = [control, []]
    control.toggled.connect(func(enabled: bool) -> void: _change(field, enabled))

func _slider(parent: Control, title: String, field: StringName, low: float, high: float, step: float, hint: String) -> void:
    var row := HBoxContainer.new()
    var control := HSlider.new()
    control.min_value = low
    control.max_value = high
    control.step = step
    control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(control)
    var value := UI.label("", 15, UI.ACCENT)
    value.custom_minimum_size.x = 48
    row.add_child(value)
    _field(parent, title, row, hint)
    control.tooltip_text = hint
    _controls[field] = [control, value]
    control.value_changed.connect(func(amount: float) -> void:
        value.text = "%d%%" % roundi(amount * 100.0)
        _change(field, amount))

func _change(field: StringName, value: Variant) -> void:
    _draft.set(field, value)
    _apply_message = ""
    _show_status()

func _show_status() -> void:
    var dirty := false
    for field: StringName in Graphics.FIELDS:
        if _draft.get(field) != _source.get(field):
            dirty = true
            break
    _apply.disabled = not dirty
    if not _apply_message.is_empty():
        _status.text = _apply_message
    else:
        _status.text = "Modificări neaplicate" if dirty else "Setări salvate"

func _button(parent: Control, title: String, callback: Callable) -> Button:
    var button := Button.new()
    button.text = title
    button.custom_minimum_size.y = 36
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    button.pressed.connect(callback)
    parent.add_child(button)
    return button

func _refresh() -> void:
    for field: StringName in _controls:
        if field == &"bindings":
            for action: String in _key_buttons:
                _key_buttons[action].text = OS.get_keycode_string(_draft.key(action))
            continue
        var entry: Array = _controls[field]
        var value: Variant = _draft.get(field)
        var control: Control = entry[0]
        if control is OptionButton:
            var index: int = entry[1].find(value)
            if index < 0:
                index = entry[1].size()
                entry[1].append(value)
                var label := str(value)
                if field == &"scale_override":
                    label = "%d%%" % roundi(float(value) * 100)
                elif value is Vector2i:
                    label = "%d × %d" % [value.x, value.y]
                control.add_item(label)
            control.select(index)
        elif control is HSlider:
            control.set_value_no_signal(value)
            entry[1].text = "%d%%" % roundi(float(value) * 100.0)
        else:
            control.set_pressed_no_signal(value)

func _reset() -> void:
    _waiting_for_key = ""
    _apply_message = ""
    _draft = Graphics.new()
    _refresh()
    _show_status()

func _save() -> void:
    if _draft.save_settings() != OK:
        _apply_message = "Setările nu au putut fi salvate."
        _show_status()
        return
    applied.emit(_draft)
