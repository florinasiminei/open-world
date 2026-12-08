extends CenterContainer

const UI := preload("res://native/transfagarasan/expedition_theme.gd")
signal back_requested

const CONTROLS := [
    ["Condus", [["W / S", "Accelerează / frânează sau dă înapoi"],
        ["A / D", "Direcție"], ["Space", "Frână de mână"],
        ["F", "Urcă sau coboară după oprire"], ["R", "Revino pe carosabil sau la mașină"],
        ["F1–F4 / B", "Schimbă vehiculul / deschide garajul"]]],
    ["Pe jos și în apă", [["W / A / S / D", "Deplasare"], ["Shift", "Alergare"], ["Space", "Sari sau înoată în sus"],
        ["Ctrl", "Scufundare"]]],
    ["Cameră și lume", [["Mouse", "Orbitează"], ["Q / E / X", "Privește stânga, dreapta sau în spate"],
        ["V / Shift + V", "Schimbă unghiul camerei"], ["C / Shift + C / rotiță", "Ajustează distanța camerei"],
        ["T / Shift + T", "Avansează 15 minute / următoarea fază solară"], ["Y", "Anotimpul următor"],
        ["P", "Vedere de inspecție în studiul Bâlea"], ["Săgeți / Shift", "Deplasare și viteză în modul de vizitare"]]],
    ["Navigare", [["M", "Hartă și revenire"], ["Ctrl + F", "Caută în hartă"], ["Esc", "Pauză sau închide panoul curent"],
        ["Tab / Shift + Tab", "Mută focusul"], ["Enter", "Activează controlul selectat"]]],
]

var _content: VBoxContainer
var _title: Label
var _scroll: ScrollContainer
var _back: Button

func _init() -> void:
    var panel := PanelContainer.new()
    add_child(panel)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 13)
    panel.add_child(column)
    _title = UI.label("", 28)
    column.add_child(_title)
    _scroll = ScrollContainer.new()
    _scroll.follow_focus = true
    _scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    column.add_child(_scroll)
    _content = VBoxContainer.new()
    _content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _content.add_theme_constant_override("separation", 12)
    _scroll.add_child(_content)
    _back = UI.action(column, "Înapoi", func() -> void: back_requested.emit())
    resized.connect(_fit)
    hide()

func open(controls: bool, bindings: Dictionary) -> void:
    for node in _content.get_children():
        _content.remove_child(node)
        node.queue_free()
    if controls:
        _title.text = "Comenzi"
        for section in CONTROLS:
            _content.add_child(UI.label(section[0], 17, UI.ACCENT))
            for entry in section[1]:
                var row := HBoxContainer.new()
                row.add_theme_constant_override("separation", 14)
                _content.add_child(row)
                var keys := UI.label(_format_keys(entry[0], bindings), 14, UI.GOLD)
                keys.custom_minimum_size.x = 150
                keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
                row.add_child(keys)
                var action := UI.label(entry[1], 15)
                action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
                action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                row.add_child(action)
    else:
        _title.text = "Despre OpenGlobe"
        var summary := UI.label("Simulator de explorare geografică. Sectorul Transfăgărășan reproduce traseul DN7C din date cartografice și de altitudine.", 17)
        summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        _content.add_child(summary)
        for credit in [
            ["OpenStreetMap contributors · ODbL", "https://www.openstreetmap.org/copyright"],
            ["Natural Earth · date vectoriale", "https://www.naturalearthdata.com/"],
            ["Copernicus DEM · date de altitudine", "https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM"],
            ["Poly Haven · materiale CC0", "https://polyhaven.com/license"],
            ["Vehicle4em · modele CAD MIT", "https://github.com/cadema-PoliTO/vehicle4em"],
            ["Haro, Guenter și Essa · microrelief de piele", "https://diglib.eg.org/bitstreams/5658c439-0cd3-490f-8b0d-33d74d00d1e1/download"],
            ["Shen și colab. · scanări de păr CT2Hair", "https://github.com/facebookresearch/CT2Hair"],
            ["Godot Engine · MIT", "https://godotengine.org/license/"],
        ]:
            var link := LinkButton.new()
            link.text = credit[0]
            link.uri = credit[1]
            _content.add_child(link)
    show()
    _fit()
    _scroll.scroll_vertical = 0
    _scroll.get_v_scroll_bar().focus_mode = Control.FOCUS_ALL
    (_scroll.get_v_scroll_bar() if controls else _back).grab_focus()

func _fit() -> void:
    _scroll.custom_minimum_size = Vector2(clampf(size.x - 68, 270, 550), clampf(size.y - 185, 140, 400))

func _format_keys(source: String, bindings: Dictionary) -> String:
    var parts := source.split(" ")
    for i in parts.size():
        if bindings.has(parts[i]):
            parts[i] = OS.get_keycode_string(int(bindings[parts[i]]))
    return " ".join(parts)
