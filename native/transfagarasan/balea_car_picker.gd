extends CenterContainer

const UI := preload("res://native/transfagarasan/expedition_theme.gd")
signal vehicle_selected(index: int)
signal back_requested

var _vehicle_names := PackedStringArray()
var _buttons: Array[Button] = []
var _status := Label.new()

func _init(catalog: Array, panel_style: StyleBoxFlat) -> void:
    var panel := PanelContainer.new()
    panel.custom_minimum_size.x = 446.0
    panel.add_theme_stylebox_override("panel", panel_style)
    add_child(panel)

    var contents := VBoxContainer.new()
    contents.add_theme_constant_override("separation", 12)
    panel.add_child(contents)
    var title := Label.new()
    title.text = "Garaj"
    title.add_theme_font_size_override("font_size", 30)
    contents.add_child(title)

    for index in range(catalog.size()):
        _vehicle_names.append(catalog[index].name)
        var row := HBoxContainer.new()
        row.add_theme_constant_override("separation", 10)
        contents.add_child(row)
        var key := UI.label("F%d" % (index + 1), 14, UI.GOLD)
        key.custom_minimum_size.x = 26
        row.add_child(key)
        var button := Button.new()
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.custom_minimum_size.y = 42.0
        button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        var spec: Dictionary = catalog[index]
        button.tooltip_text = "%d kW  ·  %d Nm  ·  %d kg" % [
            roundi(float(spec.power) / 1000.0), int(spec.torque), int(spec.mass)]
        button.pressed.connect(func() -> void: vehicle_selected.emit(index))
        row.add_child(button)
        _buttons.append(button)

    _status.add_theme_color_override("font_color", Color("#ffc49e"))
    _status.hide()
    contents.add_child(_status)
    var back := Button.new()
    back.text = "Înapoi"
    back.tooltip_text = "Esc"
    back.custom_minimum_size.y = 36.0
    back.pressed.connect(func() -> void: back_requested.emit())
    contents.add_child(back)

func open(current_index: int) -> void:
    for index in range(_buttons.size()):
        var current := "   ·   Activă" if index == current_index else ""
        _buttons[index].text = _vehicle_names[index] + current
    _status.hide()
    show()
    _buttons[current_index].grab_focus()

func show_load_error() -> void:
    _status.text = "Mașina nu a putut fi încărcată."
    _status.show()
