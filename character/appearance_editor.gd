extends ScrollContainer

signal applied(profile: Appearance)
signal back_requested

const Appearance := preload("res://character/appearance_profile.gd")
const UI := preload("res://native/transfagarasan/expedition_theme.gd")
const Avatar := preload("res://walk_avatar.gd")
const PortraitLighting := preload("res://character/portrait_lighting.gd")
const FaceChannels := preload("res://character/face_channels.gd")
const AVATAR_SCENE := preload("res://walk_avatar.tscn")
const BODY_CONTROLS := [
    [&"stature", "Înălțime"], [&"body_fat", "Țesut adipos"], [&"shoulder_width", "Umeri"], [&"torso_width", "Trunchi"],
    [&"ribcage_depth", "Adâncimea toracelui"],
    [&"waist_width", "Talie"], [&"hip_width", "Șolduri"], [&"muscle_definition", "Musculatură"],
    [&"glute_volume", "Volum fesier"], [&"thigh_volume", "Volumul coapselor"], [&"leg_definition", "Musculatura picioarelor"],
    [&"fat_abdominal", "Țesut adipos abdominal"], [&"fat_gluteofemoral", "Țesut adipos șolduri și coapse"],
    [&"fat_upper_body", "Țesut adipos trunchi"],
]
const FACE_GROUPS := [
    ["Formă", [[&"head_width", "Lățimea capului"], [&"face_length", "Lungimea feței"],
        [&"jaw_width", "Mandibulă"], [&"cheekbone_height", "Înălțimea pomeților"],
        [&"chin_width", "Lățimea bărbiei"], [&"chin_projection", "Proiecția bărbiei"],
        [&"cheek_volume", "Volumul obrajilor"], [&"forehead_height", "Înălțimea frunții"],
        [&"forehead_projection", "Proiecția frunții"], [&"temple_width", "Lățimea tâmplelor"]]],
    ["Ochi și sprâncene", [[&"eye_spacing", "Distanța dintre ochi"], [&"eye_size", "Mărimea ochilor"],
        [&"eye_tilt", "Înclinarea ochilor"], [&"eye_opening", "Deschiderea pleoapelor"],
        [&"eyebrow_height", "Înălțimea sprâncenelor"]]],
    ["Nas", [[&"nose_width", "Lățime"], [&"nose_projection", "Proiecție"],
        [&"nose_bridge_depth", "Puntea nasului"], [&"nose_tip_height", "Înălțimea vârfului"]]],
    ["Gură și urechi", [[&"mouth_width", "Lățimea gurii"], [&"mouth_height", "Poziția gurii"],
        [&"lip_volume", "Volumul buzelor"], [&"ear_size", "Mărimea urechilor"]]],
]
const COLOR_CONTROLS := [
    [&"skin_tint", "Ten"], [&"jacket_tint", "Ținută"],
]
const BODY_TYPES := [[0, "Masculin"], [1, "Feminin"]]
const HAIR_STYLES := [[&"", "Implicit"], [&"crop", "Scurt texturat"],
    [&"sweep", "Cărare laterală"], [&"waves", "Ondulat"], [&"classic", "Clasic"]]

var _draft: Appearance
var _avatar: Avatar
var _viewport: SubViewport
var _canvas: SubViewportContainer
var _camera: Camera3D
var _tabs: TabContainer
var _shape_sliders: Dictionary = {}
var _shape_values: Dictionary = {}
var _color_buttons: Dictionary = {}
var _choices: Dictionary = {}
var _hair_tab := -1
var _body_tab := -1
var _anatomy_tab := -1
var _show_anatomy: CheckButton
var _anatomical_fields: GridContainer
var _focus_body_hair := false
var _focus_torso := false
var _face_channel: StringName = &""
var _face_channel_picker: OptionButton
var _face_strength: HSlider
var _focus_legs := false
var _underwear_preview: CheckButton
var _torso_motion: CheckButton
var _torso_seconds := 0.0
var _squat_motion: CheckButton
var _squat_seconds := 0.0
var _bust_controls: Array[Control] = []
var _status: Label
var _apply: Button
var _body: BoxContainer
var _actions: BoxContainer
var _yaw := 0.0
var _pitch := 0.0
var _zoom := 1.0

func _init(style: StyleBoxFlat) -> void:
    follow_focus = true
    horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    var center := CenterContainer.new()
    center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    center.size_flags_vertical = Control.SIZE_EXPAND_FILL
    add_child(center)
    var panel := PanelContainer.new()
    panel.add_theme_stylebox_override("panel", style)
    center.add_child(panel)
    var contents := VBoxContainer.new()
    contents.add_theme_constant_override("separation", 12)
    panel.add_child(contents)
    var title := Label.new()
    title.text = "Personaj"
    title.add_theme_font_size_override("font_size", 26)
    contents.add_child(title)
    _body = BoxContainer.new()
    _body.add_theme_constant_override("separation", 20)
    contents.add_child(_body)
    _build_preview(_body)
    _tabs = TabContainer.new()
    _tabs.custom_minimum_size = Vector2(366.0, 452.0)
    _body.add_child(_tabs)
    var face := _page("Față")
    var expression_controls := _grid(face)
    _add_label(expression_controls, "Test expresie ARKit")
    _face_channel_picker = OptionButton.new()
    _face_channel_picker.fit_to_longest_item = false
    _face_channel_picker.add_item("Neutru")
    for channel in FaceChannels.CHANNELS:
        _face_channel_picker.add_item(FaceChannels.label(channel))
    _face_channel_picker.item_selected.connect(_change_face_channel)
    expression_controls.add_child(_face_channel_picker)
    _add_label(expression_controls, "Intensitate")
    _face_strength = HSlider.new()
    _face_strength.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _face_strength.max_value = 1.0
    _face_strength.step = 0.01
    _face_strength.value = 1.0
    _face_strength.editable = false
    expression_controls.add_child(_face_strength)
    for group in FACE_GROUPS:
        var heading := Label.new()
        heading.text = group[0]
        heading.add_theme_color_override("font_color", Color("#7ef0e1"))
        face.add_child(heading)
        var fields := _grid(face)
        for field in group[1]:
            _add_shape(fields, field[0], field[1])
        if group[1][0][0] == &"eye_spacing":
            _add_color(fields, &"iris_tint", "Culoarea irisului")
    var physique := _grid(_page("Corp"))
    _body_tab = _tabs.get_tab_count() - 1
    _add_choice(physique, &"body_model", "Model adult", BODY_TYPES)
    _add_label(physique, "Preset de pornire")
    var presets := HBoxContainer.new()
    physique.add_child(presets)
    _add_button(presets, "Mara", _load_preset.bind(preload("res://character/mara.tres")))
    _add_button(presets, "Andrei", _load_preset.bind(preload("res://character/andrei.tres")))
    _add_button(presets, "Referință", _load_preset.bind(preload("res://character/torso_reference.tres")))
    for field in BODY_CONTROLS:
        _add_shape(physique, field[0], field[1])
    var before_bust := physique.get_child_count()
    _add_shape(physique, &"bust_volume", "Volumul bustului")
    for i in range(before_bust, physique.get_child_count()):
        _bust_controls.append(physique.get_child(i) as Control)
    _add_label(physique, "Probă în lenjerie")
    _underwear_preview = CheckButton.new()
    _underwear_preview.text = "Arată"
    physique.add_child(_underwear_preview)
    _underwear_preview.toggled.connect(func(enabled: bool) -> void:
        _avatar.set_underwear_preview(enabled))
    _add_label(physique, "Probă de postură")
    _torso_motion = CheckButton.new()
    _torso_motion.text = "Rulează"
    _torso_motion.toggled.connect(_toggle_torso_motion)
    physique.add_child(_torso_motion)
    _add_label(physique, "Genuflexiune")
    _squat_motion = CheckButton.new()
    _squat_motion.text = "Rulează"
    _squat_motion.toggled.connect(_toggle_squat_motion)
    physique.add_child(_squat_motion)
    var hair := _grid(_page("Păr"))
    _hair_tab = _tabs.get_tab_count() - 1
    var hair_styles := HAIR_STYLES.duplicate()
    if FileAccess.file_exists(Avatar.capture_path(0)) and FileAccess.file_exists(Avatar.capture_path(1)):
        hair_styles[0] = [&"", "Scanare CT adaptată"]
    _add_choice(hair, &"hairstyle_id", "Coafură", hair_styles)
    _add_color(hair, &"hair_tint", "Nuanța părului")
    _add_shape(hair, &"hair_volume", "Volum la rădăcină", 0.0)
    _add_shape(hair, &"body_hair_density", "Densitate păr corporal", 0.0)
    _add_choice(physique, &"clothes_id", "Ținută", [[&"", "Prima ținută"], [&"tee", "A doua ținută"]])
    var colors := _grid(_page("Culori"))
    for field in COLOR_CONTROLS:
        _add_color(colors, field[0], field[1])
    var anatomy := _page("Anatomie")
    _anatomy_tab = _tabs.get_tab_count() - 1
    _show_anatomy = CheckButton.new()
    _show_anatomy.text = "Arată anatomia adultă"
    _show_anatomy.toggled.connect(func(enabled: bool) -> void:
        _anatomical_fields.visible = enabled
        _refresh_preview())
    anatomy.add_child(_show_anatomy)
    _anatomical_fields = _grid(anatomy)
    _anatomical_fields.hide()
    _add_shape(_anatomical_fields, &"anatomy_length", "Lungime")
    _add_shape(_anatomical_fields, &"anatomy_width", "Lățime")
    _tabs.tab_changed.connect(_change_tab)
    _status = Label.new()
    contents.add_child(_status)
    _actions = BoxContainer.new()
    _actions.add_theme_constant_override("separation", 8)
    contents.add_child(_actions)
    _add_button(_actions, "Înapoi", func() -> void: back_requested.emit())
    _add_button(_actions, "Valori inițiale", _reset_fields)
    _apply = _add_button(_actions, "Salvează aspectul", _save)
    UI.primary(_apply)
    resized.connect(_fit)

func open(profile: Appearance) -> void:
    _draft = profile.duplicate() as Appearance
    _face_channel_picker.select(0)
    _change_face_channel(0)
    _underwear_preview.set_pressed_no_signal(false)
    _avatar.set_underwear_preview(false)
    _torso_motion.button_pressed = false
    _squat_motion.button_pressed = false
    _tabs.current_tab = 0
    _show_anatomy.set_pressed_no_signal(false)
    _anatomical_fields.hide()
    _yaw = 0.0
    _pitch = 0.02
    _zoom = 1.0
    _focus_body_hair = false
    _focus_torso = false
    _focus_legs = false
    _refresh_fields()
    _status.text = ""
    show()
    _fit()
    _tabs.get_tab_bar().grab_focus()

func _fit() -> void:
    _body.vertical = size.x < 750.0
    _actions.vertical = size.x < 510.0
    _tabs.custom_minimum_size = Vector2(clampf(size.x - 75.0, 265.0, 390.0),
        253.0 if _body.vertical else clampf(size.y - 158.0, 244.0, 459.0))
    _canvas.custom_minimum_size = Vector2(260.0 if _body.vertical else 310.0,
        208.0 if _body.vertical else _tabs.custom_minimum_size.y - 72.0)

func _build_preview(parent: Control) -> void:
    var column := VBoxContainer.new()
    parent.add_child(column)
    _canvas = SubViewportContainer.new()
    _canvas.custom_minimum_size = Vector2(310.0, 385.0)
    _canvas.stretch = true
    _canvas.gui_input.connect(_preview_input)
    column.add_child(_canvas)
    _viewport = SubViewport.new()
    _viewport.own_world_3d = true
    _viewport.msaa_3d = Viewport.MSAA_4X
    _viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
    _canvas.add_child(_viewport)
    var world := WorldEnvironment.new()
    world.environment = PortraitLighting.create_environment()
    _viewport.add_child(world)
    var key := DirectionalLight3D.new()
    key.rotation_degrees = Vector3(-28.0, 133.0, 0.0)
    key.light_energy = 0.70
    key.light_angular_distance = 1.2
    key.shadow_enabled = true
    _viewport.add_child(key)
    var rim := DirectionalLight3D.new()
    rim.rotation_degrees = Vector3(-18.0, -32.0, 0.0)
    rim.light_color = Color("#d6e5ff")
    rim.light_energy = 0.36
    _viewport.add_child(rim)
    _avatar = AVATAR_SCENE.instantiate()
    _avatar.voice_input = true
    _viewport.add_child(_avatar)
    _camera = Camera3D.new()
    _camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    _viewport.add_child(_camera)
    _camera.current = true
    var viewpoints := HBoxContainer.new()
    column.add_child(viewpoints)
    _add_button(viewpoints, "Din față", _view.bind(0.0))
    _add_button(viewpoints, "¾", _view.bind(0.64)).tooltip_text = "Vedere din trei sferturi"
    _add_button(viewpoints, "Profil", _view.bind(PI * 0.5))
    _add_label(column, "Trage pentru rotire · Rotiță pentru zoom")
    _add_label(column, "Ține F7 pentru animație vocală la microfon")

func _process(dt: float) -> void:
    if is_visible_in_tree() and _draft != null and _avatar.visible:
        if _torso_motion.button_pressed:
            _torso_seconds = fposmod(_torso_seconds + dt, 8.0)
            var raised := smoothstep(.5, 2.4, _torso_seconds) * (1.0 - smoothstep(3.15, 4.65, _torso_seconds))
            var lean := raised * smoothstep(1.3, 3.0, _torso_seconds)
            var turn := PI * smoothstep(3.6, 5.85, _torso_seconds) + PI * smoothstep(6.6, 8.0, _torso_seconds)
            _avatar.set_torso_study(raised, lean, turn)
        if _squat_motion.button_pressed:
            _squat_seconds = fposmod(_squat_seconds + dt, 5.2)
            var descent := smoothstep(.32, 2.15, _squat_seconds)
            var rise := smoothstep(2.62, 4.65, _squat_seconds)
            _avatar.set_squat_study(descent * (1.0 - rise))
        _avatar.preview_idle(dt, _camera)
        if _face_channel != &"" and _tabs.current_tab == 0:
            _avatar.set_expression(_face_channel, _face_strength.value)
            if _face_channel == &"tongueOut":
                _avatar.set_expression(&"jawOpen", _face_strength.value * 0.38)
            _avatar._update_expression_surface()
        _viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _page(title: String) -> VBoxContainer:
    var scroll := ScrollContainer.new()
    scroll.name = title
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.follow_focus = true
    _tabs.add_child(scroll)
    var page := VBoxContainer.new()
    page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    page.add_theme_constant_override("separation", 9)
    scroll.add_child(page)
    return page

func _grid(parent: Control) -> GridContainer:
    var fields := GridContainer.new()
    fields.columns = 2
    fields.add_theme_constant_override("h_separation", 10)
    fields.add_theme_constant_override("v_separation", 5)
    parent.add_child(fields)
    return fields

func _add_shape(fields: GridContainer, field: StringName, title: String, minimum := -1.0) -> void:
    var label := Label.new()
    label.text = title
    label.custom_minimum_size.x = 176.0
    label.add_theme_font_size_override("font_size", 15)
    fields.add_child(label)
    var control := HBoxContainer.new()
    control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    fields.add_child(control)
    var slider := HSlider.new()
    slider.custom_minimum_size = Vector2(95.0, 25.0)
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    slider.min_value = minimum
    slider.max_value = 1.0
    slider.step = 0.01
    slider.value_changed.connect(_change.bind(field))
    control.add_child(slider)
    var value := Label.new()
    value.custom_minimum_size.x = 34.0
    value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    control.add_child(value)
    _shape_sliders[field] = slider
    _shape_values[field] = value

func _add_choice(parent: Control, field: StringName, title: String, entries: Array) -> void:
    _add_label(parent, title)
    var option := OptionButton.new()
    option.fit_to_longest_item = false
    option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for entry in entries:
        option.add_item(entry[1])
    option.item_selected.connect(func(index: int) -> void: _change(entries[index][0], field))
    parent.add_child(option)
    _choices[field] = [option, entries]

func _add_color(parent: Control, field: StringName, title: String) -> void:
    _add_label(parent, title)
    var color := ColorPickerButton.new()
    color.custom_minimum_size.y = 31.0
    color.edit_alpha = false
    color.color_changed.connect(_change.bind(field))
    parent.add_child(color)
    _color_buttons[field] = color

func _view(yaw: float) -> void:
    _yaw = yaw
    _pitch = 0.02
    _frame_preview()

func _change_tab(_tab: int) -> void:
    if _tab != 0 and _face_channel != &"":
        _face_channel_picker.select(0)
        _change_face_channel(0)
    _zoom = 1.0
    _focus_body_hair = false
    _focus_torso = false
    _focus_legs = false
    if _torso_motion != null:
        _torso_motion.button_pressed = false
    if _squat_motion != null:
        _squat_motion.button_pressed = false
    _refresh_preview()

func _change_face_channel(index: int) -> void:
    if _face_channel != &"":
        _avatar.set_expression(_face_channel, 0.0)
    _face_channel = FaceChannels.CHANNELS[index - 1] if index > 0 else &""
    _face_strength.editable = index > 0

func _toggle_torso_motion(enabled: bool) -> void:
    if enabled and _squat_motion.button_pressed:
        _squat_motion.button_pressed = false
    _torso_seconds = 0.0
    _focus_torso = enabled
    _zoom = 1.0
    if not enabled:
        _avatar.set_torso_study(0.0, 0.0, 0.0)
    _frame_preview()

func _toggle_squat_motion(enabled: bool) -> void:
    if enabled and _torso_motion.button_pressed:
        _torso_motion.button_pressed = false
    _squat_seconds = 0.0
    _focus_legs = enabled
    _zoom = 1.0
    if not enabled:
        _avatar.set_squat_study(0.0)
    _frame_preview()

func _preview_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
        _yaw = wrapf(_yaw - event.relative.x * 0.010, -PI, PI)
        _pitch = clampf(_pitch + event.relative.y * 0.008, -0.32, 0.38)
    elif (event is InputEventMouseButton and event.pressed
            and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]):
        _zoom = clampf(_zoom * (0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.11), 0.62, 1.65)
    else:
        return
    _canvas.accept_event()
    _frame_preview()

func _frame_preview() -> void:
    if _draft == null:
        return
    var height := _draft.height_m()
    var torso_view := _tabs.current_tab == _body_tab and _focus_torso
    var lower_body_view := _tabs.current_tab == _body_tab and _focus_legs
    var upper_body_view := (_tabs.current_tab == _hair_tab and _focus_body_hair) or torso_view
    var face_view := _tabs.current_tab == 0 or (_tabs.current_tab == _hair_tab and not upper_body_view)
    var anatomy_view := _tabs.current_tab == _anatomy_tab and _show_anatomy.button_pressed
    var center := Vector3.UP * height * (0.927 if face_view else 0.51)
    if upper_body_view:
        center = Vector3.UP * height * (0.78 if torso_view else 0.68)
    if lower_body_view:
        center = Vector3.UP * height * (0.46 if _squat_motion.button_pressed else 0.33)
    var offset := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), -cos(_yaw) * cos(_pitch)) * 3.0
    var framing := 0.69 if torso_view and _torso_motion.button_pressed else (0.58 if upper_body_view else (0.27 if face_view else 1.20))
    if lower_body_view:
        framing = 1.08 if _squat_motion.button_pressed else 0.78
    _camera.size = height * (0.40 if anatomy_view else framing) * _zoom
    _camera.transform = Transform3D(Basis.looking_at(-offset), center + offset)
    _viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _add_label(parent: Control, title: String) -> void:
    var label := Label.new()
    label.text = title
    parent.add_child(label)

func _add_button(parent: Control, title: String, action: Callable) -> Button:
    var button := Button.new()
    button.text = title
    button.custom_minimum_size.y = 36.0
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    button.pressed.connect(action)
    parent.add_child(button)
    return button

func _change(value: Variant, field: StringName) -> void:
    _draft.set(field, value)
    if _tabs.current_tab == _body_tab:
        var aim_at_torso := field in [&"ribcage_depth", &"bust_volume"]
        var aim_at_legs := field in [&"hip_width", &"glute_volume", &"thigh_volume", &"leg_definition"]
        if aim_at_torso != _focus_torso:
            _focus_torso = aim_at_torso
            _zoom = 1.0
        if aim_at_legs != _focus_legs and not _squat_motion.button_pressed:
            _focus_legs = aim_at_legs
            _zoom = 1.0
    if _tabs.current_tab == _hair_tab:
        var aim_at_arms := field == &"body_hair_density" or field == &"clothes_id"
        if aim_at_arms != _focus_body_hair:
            _focus_body_hair = aim_at_arms
            _zoom = 1.0
    if _shape_values.has(field):
        _show_value(field, value)
    _refresh_preview()

func _show_value(field: StringName, value: float) -> void:
    var percent := roundi(value * 100.0)
    if field == &"body_hair_density":
        _shape_values[field].text = "%d%%" % percent
    else:
        _shape_values[field].text = "+%d" % percent if percent > 0 else str(percent)

func _reset_fields() -> void:
    var defaults := load(Appearance.DEFAULT_PATH) as Appearance
    if defaults == null:
        defaults = Appearance.new()
    for field in _shape_sliders:
        _draft.set(field, defaults.get(field))
    for field in _color_buttons:
        _draft.set(field, defaults.get(field))
    for field in _choices:
        _draft.set(field, defaults.get(field))
    _draft.skin_profile = defaults.skin_profile
    _refresh_fields()

func _load_preset(preset: Appearance) -> void:
    _draft = preset.duplicate() as Appearance
    _refresh_fields()

func _refresh_fields() -> void:
    for field in _shape_sliders:
        var amount: float = _draft.get(field)
        _shape_sliders[field].set_value_no_signal(amount)
        _show_value(field, amount)
    for field in _color_buttons:
        _color_buttons[field].color = _draft.get(field)
    for field in _choices:
        var binding: Array = _choices[field]
        var selected := 0
        for i in binding[1].size():
            if binding[1][i][0] == _draft.get(field):
                selected = i
                break
        binding[0].select(selected)
    _refresh_preview()

func _refresh_preview() -> void:
    if _draft == null:
        return
    _avatar.apply_appearance(_draft)
    for control in _bust_controls:
        control.visible = _draft.body_model == 1
    var anatomy_view := _tabs.current_tab == _anatomy_tab and _show_anatomy.button_pressed
    _avatar.set_anatomy_preview(anatomy_view)
    _frame_preview()

func _save() -> void:
    var error := ResourceSaver.save(_draft, Appearance.SAVE_PATH)
    if error != OK:
        _status.text = "Aspectul nu a putut fi salvat."
        return
    applied.emit(_draft)
