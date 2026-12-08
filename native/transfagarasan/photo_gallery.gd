extends RefCounted

const HALF_WIDTH := 4.65
const HEIGHT := 5.05

# Replace one identified shell in the imported mesh. Keep its surrounding
# terrain, road deck and all opposing switchbacks in the original scene.
static func replace(model: MeshInstance3D, span: Dictionary, point_at: Callable) -> MeshInstance3D:
    var first := float(span.start_m)
    var last := float(span.end_m)
    var a: Vector3 = point_at.call(first)
    var b: Vector3 = point_at.call(last)
    var origin := Vector2(a.x, a.z)
    var axis := Vector2(b.x - a.x, b.z - a.z)
    var length := axis.length()
    if length <= 0.1:
        return null
    axis /= length
    var original := model.mesh
    var updated := ArrayMesh.new()
    var removed := 0
    for surface in range(original.get_surface_count()):
        var arrays := original.surface_get_arrays(surface)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
        if indices.is_empty():
            indices.resize(vertices.size())
            for i in range(indices.size()):
                indices[i] = i
        var remaining := PackedInt32Array()
        for i in range(0, indices.size(), 3):
            var center := (vertices[indices[i]] + vertices[indices[i + 1]] + vertices[indices[i + 2]]) / 3.0
            var p := Vector2(center.x, center.z) - origin
            var along := p.dot(axis)
            var grade := lerpf(a.y, b.y, clampf(along / length, 0.0, 1.0))
            if along > -2.2 and along < length + 2.2 and absf(p.cross(axis)) < 8.0 and absf(center.y - grade) < 8.0:
                removed += 1
                continue
            remaining.append(indices[i])
            remaining.append(indices[i + 1])
            remaining.append(indices[i + 2])
        if not remaining.is_empty():
            arrays[Mesh.ARRAY_INDEX] = remaining
            updated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    if removed == 0:
        return null
    model.mesh = updated
    var loft := SurfaceTool.new()
    loft.begin(Mesh.PRIMITIVE_TRIANGLES)
    var count := ceili((last - first) / 5.3)
    var previous := PackedVector3Array()
    for i in range(count + 1):
        var at := lerpf(first, last, float(i) / count)
        var center: Vector3 = point_at.call(at)
        var forward: Vector3 = (point_at.call(at + 0.8) - point_at.call(at - 0.8)).slide(Vector3.UP).normalized()
        var valley := forward.cross(Vector3.UP) * float(span.valley_side)
        var wall := center - valley * HALF_WIDTH
        var rim := center + valley * HALF_WIDTH
        var roof := Vector3.UP * HEIGHT
        var profile := PackedVector3Array([wall - Vector3.UP * 0.22, wall + roof, rim + roof,
            rim + roof + Vector3.UP * 0.44, wall + roof + Vector3.UP * 0.44])
        if not previous.is_empty():
            for j in range(profile.size() - 1):
                _quad(loft, previous[j], profile[j], previous[j + 1], profile[j + 1], false)
        var foot := rim - Vector3.UP * 0.22
        for edge in [forward, valley, -forward, -valley]:
            var flank: Vector3 = edge.cross(Vector3.UP)
            var left: Vector3 = foot + edge * 0.27 - flank * 0.27
            var right: Vector3 = foot + edge * 0.27 + flank * 0.27
            _quad(loft, left, right, left + roof + Vector3.UP * 0.45, right + roof + Vector3.UP * 0.45, true)
        previous = profile
    loft.generate_normals()
    var replacement := MeshInstance3D.new()
    replacement.name = "Galerie DN7C cu latura deschisă"
    replacement.mesh = loft.commit()
    model.get_parent().add_child(replacement)
    return replacement

static func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, striped: bool) -> void:
    for i in [0, 1, 2, 1, 3, 2]:
        var v: Vector3 = [a, b, c, d][i]
        var uv := Vector2.ZERO
        if striped:
            uv = Vector2(0.54 * float(i % 2), 2.0 + v.y - a.y)
        surface.set_uv(uv)
        surface.add_vertex(v)
