extends RefCounted

const Vidraru := preload("res://native/transfagarasan/vidraru_relief_mesh.gd")
const Slopes := preload("res://native/transfagarasan/dn7c_slope_relief.gd")
# Increment when the generated meshes or woodland placement change.
const REVISION := "3"

static func prepared_path(source: String, axis: String, metadata: String) -> String:
    var signature := REVISION
    for path in [source, axis, metadata]:
        var digest := FileAccess.get_sha256(path)
        if digest.is_empty():
            return ""
        signature += digest
    return source.get_base_dir().path_join("corridor_prepared_%s.scn" % signature.sha256_text().left(16))

static func apply(layout: Node3D, datum: float, point_at: Callable,
        route: PackedVector3Array, length_m: float, metadata: String, full: bool) -> Array[Transform3D]:
    if full and layout.has_meta(&"vidraru_woodland"):
        var baked: Array[Transform3D] = []
        baked.assign(layout.get_meta(&"vidraru_woodland"))
        return baked
    var terrain := layout.get_node("terrain") as Node3D
    var woodland := Vidraru.new().apply(terrain, datum)
    if full:
        terrain.set_meta(&"dn7c_slope_tiles", Slopes.new().apply(terrain, datum, point_at, route, length_m, metadata))
    return woodland
