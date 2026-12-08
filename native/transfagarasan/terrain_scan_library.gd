extends RefCounted

const ROOT := "res://assets/world/terrain-scans/"
const SCANS := {"cliff": "rock_face", "floor": "forest_ground_04", "verge": "leaf_scattered_gravel"}
const CHANNELS := {"color": "diff", "normal": "nor_gl", "arm": "arm"}
const CLIFF_HEIGHT := ROOT + "rock_face-disp.png"
static var _cliff_height: Texture2D
static var _scree_maps: Dictionary
static var _meadow_maps: Dictionary[StringName, Texture2D] = {}

static func configure_meadow(material: ShaderMaterial) -> void:
    for channel in [&"color", &"normal"]:
        if not _meadow_maps.has(channel):
            var path := ROOT + "aerial_grass_rock-" + String(CHANNELS[channel]) + ".jpg"
            var texture: Texture2D
            if ResourceLoader.exists(path, "Texture2D"):
                texture = load(path) as Texture2D
            elif FileAccess.file_exists(path):
                var image := Image.load_from_file(ProjectSettings.globalize_path(path))
                if image != null and not image.is_empty():
                    image.generate_mipmaps(channel == &"normal")
                    texture = ImageTexture.create_from_image(image)
            if texture == null:
                return
            _meadow_maps[channel] = texture
        material.set_shader_parameter("meadow_" + String(channel), _meadow_maps[channel])
    material.set_shader_parameter("meadow_scan_enabled", true)

static func scree_color() -> Texture2D:
    _load_scree_maps()
    return _scree_maps.get("scree_color") as Texture2D

static func _load_scree_maps() -> void:
    if _scree_maps.is_empty():
        var maps := {}
        for channel: String in CHANNELS:
            var file: String = ROOT + "aerial_rocks_02-" + CHANNELS[channel] + ".jpg"
            var texture: Texture2D
            if ResourceLoader.exists(file, "Texture2D"):
                texture = load(file) as Texture2D
            elif FileAccess.file_exists(file):
                var image := Image.load_from_file(ProjectSettings.globalize_path(file))
                if image != null and not image.is_empty():
                    image.generate_mipmaps(channel == "normal")
                    texture = ImageTexture.create_from_image(image)
            if texture == null:
                return
            maps["scree_" + channel] = texture
        _scree_maps = maps

static func configure_scree(material: ShaderMaterial) -> void:
    _load_scree_maps()
    if _scree_maps.is_empty():
        return
    for channel: String in _scree_maps:
        material.set_shader_parameter(channel, _scree_maps[channel])
    material.set_shader_parameter("scree_enabled", true)

static func configure(material: ShaderMaterial, shoulder: bool = false) -> bool:
    var maps := {}
    for role: String in SCANS:
        if role == "verge" and not shoulder:
            continue
        for channel: String in CHANNELS:
            var file: String = ROOT + SCANS[role] + "-" + CHANNELS[channel] + ".jpg"
            if not ResourceLoader.exists(file):
                return false
            maps[role + "_" + channel] = load(file) as Texture2D
            if maps[role + "_" + channel] == null:
                return false
    for name: String in maps:
        material.set_shader_parameter(name, maps[name])
    if _cliff_height == null:
        if ResourceLoader.exists(CLIFF_HEIGHT, "Texture2D"):
            _cliff_height = load(CLIFF_HEIGHT) as Texture2D
        elif FileAccess.file_exists(CLIFF_HEIGHT):
            var image := Image.load_from_file(ProjectSettings.globalize_path(CLIFF_HEIGHT))
            if image != null and not image.is_empty():
                image.convert(Image.FORMAT_R8)
                image.generate_mipmaps()
                _cliff_height = ImageTexture.create_from_image(image)
    if _cliff_height != null:
        material.set_shader_parameter("cliff_height", _cliff_height)
        material.set_shader_parameter("cliff_height_enabled", true)
    material.set_shader_parameter("scanned_detail", true)
    return true
