extends MarginContainer

const UI := preload("res://native/transfagarasan/expedition_theme.gd")

var navigation: VBoxContainer
var pages: PanelContainer
var page_title: Label
var _stack: VBoxContainer
var _active: Button
var _group := ButtonGroup.new()

func _init(title: String, subtitle: String, home: bool) -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    for edge in ["left", "right", "top", "bottom"]:
        add_theme_constant_override("margin_" + edge, 48 if home else 30)
    var scroller := ScrollContainer.new()
    scroller.follow_focus = true
    scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroller.mouse_filter = Control.MOUSE_FILTER_PASS
    add_child(scroller)
    var row := BoxContainer.new()
    row.mouse_filter = Control.MOUSE_FILTER_IGNORE
    row.size_flags_vertical = Control.SIZE_EXPAND_FILL
    row.add_theme_constant_override("separation", 20)
    scroller.add_child(row)
    var rail := VBoxContainer.new()
    rail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    rail.custom_minimum_size.x = 280 if home else 222
    rail.add_theme_constant_override("separation", 13)
    row.add_child(rail)
    var heading := VBoxContainer.new()
    heading.add_theme_constant_override("separation", 4)
    rail.add_child(heading)
    heading.add_child(UI.label(title, 58 if home else 39))
    var context := UI.label(subtitle, 16, UI.ACCENT)
    context.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    heading.add_child(context)
    rail.add_child(HSeparator.new())
    navigation = VBoxContainer.new()
    navigation.set_meta(&"menu_navigation", true)
    navigation.add_theme_constant_override("separation", 7)
    rail.add_child(navigation)
    if home:
        return
    pages = PanelContainer.new()
    pages.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    pages.custom_minimum_size.x = 400
    pages.add_theme_stylebox_override("panel", UI.card(24))
    row.add_child(pages)
    var contents := VBoxContainer.new()
    contents.add_theme_constant_override("separation", 16)
    pages.add_child(contents)
    page_title = UI.label("", 28)
    contents.add_child(page_title)
    _stack = VBoxContainer.new()
    contents.add_child(_stack)
    resized.connect(func() -> void: row.vertical = size.x < 735)

func category(title: String) -> VBoxContainer:
    var page := VBoxContainer.new()
    page.add_theme_constant_override("separation", 9)
    page.hide()
    _stack.add_child(page)
    var button := UI.action(navigation, title, _show_page.bind(page, title))
    button.toggle_mode = true
    button.button_group = _group
    if _active == null:
        _active = button
        button.set_pressed_no_signal(true)
        _show_page(page, title)
    return page

func _show_page(page: Control, title: String) -> void:
    for child: Control in _stack.get_children():
        child.visible = child == page
    page_title.text = title
