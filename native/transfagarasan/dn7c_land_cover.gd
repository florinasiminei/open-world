extends RefCounted

var _texture: Texture2D
var _image: Image
var _bounds := Rect2()
var _alpine_texture: Texture2D
var _alpine_image: Image
var _alpine_bounds := Rect2()

func _descriptor(prefix: String, origin: Vector2, crs: String, channels: Array) -> Dictionary:
    if prefix.is_empty() or not FileAccess.file_exists(prefix + ".json") or not ResourceLoader.exists(prefix + ".png"):
        return {}
    var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(prefix + ".json"))
    if not data is Dictionary or data.get("projected_crs", "EPSG:32635") != crs or data.get("channels") != channels:
        return {}
    var reference: Variant = data.get("origin_east_north", data.get("origin_utm35n"))
    var bounds: Variant = data.get("bounds_m")
    if not reference is Array or reference.size() != 2 or not bounds is Array or bounds.size() != 4:
        return {}
    if bounds[2] <= 0.0 or bounds[3] <= 0.0 or origin.distance_to(Vector2(reference[0], reference[1])) > 0.05:
        return {}
    return data

func load_for(origin: Vector2, layers: Dictionary, crs: String) -> bool:
    var base := str(layers.get("base", ""))
    var alpine := str(layers.get("habitat", ""))
    var data := _descriptor(base, origin, crs, ["tree_cover", "cropland", "built_up"])
    if data.is_empty():
        return false
    var bounds: Array = data.bounds_m
    _bounds = Rect2(bounds[0], bounds[1], bounds[2], bounds[3])
    _texture = load(base + ".png") as Texture2D
    _image = _texture.get_image() if _texture != null else null
    var mountain := _descriptor(alpine, origin, crs, ["bare_sparse", "shrubland", "tree_cover"])
    if not mountain.is_empty():
        var area: Array = mountain.bounds_m
        _alpine_bounds = Rect2(area[0], area[1], area[2], area[3])
        _alpine_texture = load(alpine + ".png") as Texture2D
        _alpine_image = _alpine_texture.get_image() if _alpine_texture != null else null
    return _image != null and not _image.is_empty()

func apply(material: ShaderMaterial) -> void:
    material.set_shader_parameter("land_cover_map", _texture)
    material.set_shader_parameter("land_cover_bounds", Vector4(_bounds.position.x, _bounds.position.y,
        _bounds.size.x, _bounds.size.y))
    material.set_shader_parameter("land_cover_enabled", true)
    if _alpine_texture != null:
        material.set_shader_parameter("alpine_cover_map", _alpine_texture)
        material.set_shader_parameter("alpine_cover_bounds", Vector4(_alpine_bounds.position.x,
            _alpine_bounds.position.y, _alpine_bounds.size.x, _alpine_bounds.size.y))
        material.set_shader_parameter("alpine_cover_enabled", true)

func at(position: Vector3) -> Color:
    var point := Vector2(position.x, position.z)
    if not _bounds.has_point(point):
        return Color.TRANSPARENT
    var uv := (point - _bounds.position) / _bounds.size
    return _image.get_pixel(int(uv.x * _image.get_width()), int(uv.y * _image.get_height()))

func alpine_at(position: Vector3) -> Color:
    var point := Vector2(position.x, position.z)
    if _alpine_image == null or not _alpine_bounds.has_point(point):
        return Color(0, 0, 0, 0)
    var uv := (point - _alpine_bounds.position) / _alpine_bounds.size
    return _alpine_image.get_pixel(int(uv.x * _alpine_image.get_width()), int(uv.y * _alpine_image.get_height()))
