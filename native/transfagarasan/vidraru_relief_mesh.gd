extends RefCounted
## Reprofiles the western rock face in the existing corridor mesh.
## Easting and southing are local UTM metres. Heights are metres above datum.

const DOMAIN := Rect2(220.0, 26295.0, 366.0, 489.0)
const FOOT := [
    Vector2(26295.0, 579.0), Vector2(26352.0, 558.0), Vector2(26404.0, 523.0),
    Vector2(26438.0, 506.0), Vector2(26469.0, 468.0), Vector2(26501.0, 438.0),
    Vector2(26534.0, 430.0), Vector2(26560.0, 410.0), Vector2(26589.0, 424.0),
    Vector2(26642.0, 454.0), Vector2(26705.0, 400.0), Vector2(26784.0, 320.0),
]
# Position on the shore, breadth, outward projection and average bearing.
const BUTTRESSES := [
    Vector4(26386.0, 26.0, 19.0, 0.25),
    Vector4(26440.0, 32.0, 27.0, 0.32),
    Vector4(26498.0, 23.0, 21.0, 0.17),
    Vector4(26617.0, 19.0, 20.0, 0.29),
    Vector4(26672.0, 32.0, 28.0, -0.12),
]
# The source portal cut has an open seam above the tunnel lining.
const PORTAL_SEAM := [
    Vector3(428.1, 842.7, 26580.3), Vector3(425.8, 847.0, 26580.0),
    Vector3(421.4, 850.0, 26580.0), Vector3(417.0, 855.0, 26580.2),
    Vector3(414.2, 861.5, 26580.4), Vector3(412.2, 867.0, 26580.3),
    Vector3(411.0, 873.0, 26579.8), Vector3(410.0, 878.0, 26579.0),
]

var _datum := 0.0
var _fractures := FastNoiseLite.new()
var _woodland: Array[Transform3D] = []

func apply(terrain: Node3D, datum: float) -> Array[Transform3D]:
    _datum = datum
    _fractures.seed = 31873
    _fractures.frequency = 0.21
    _fractures.fractal_octaves = 2
    for part: MeshInstance3D in terrain.get_children():
        var bounds := part.transform * part.get_aabb()
        if DOMAIN.intersects(Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)):
            _refine(part)
    return _woodland

func _refine(part: MeshInstance3D) -> void:
    var source := part.mesh
    if source.get_surface_count() != 1 or source.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
        return
    var arrays := source.surface_get_arrays(0)
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
    var triangles: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    if normals.size() != vertices.size() or triangles.is_empty():
        return
    var count := vertices.size()
    var midpoints: Dictionary[Vector2i, int] = {}
    var refined := PackedInt32Array()
    refined.resize(triangles.size() * 4)
    for i in range(0, triangles.size(), 3):
        var a := triangles[i]
        var b := triangles[i + 1]
        var c := triangles[i + 2]
        var ab := _midpoint(a, b, midpoints, vertices, normals)
        var bc := _midpoint(b, c, midpoints, vertices, normals)
        var ca := _midpoint(c, a, midpoints, vertices, normals)
        var offset := i * 4
        refined[offset] = a
        refined[offset + 1] = ab
        refined[offset + 2] = ca
        refined[offset + 3] = ab
        refined[offset + 4] = b
        refined[offset + 5] = bc
        refined[offset + 6] = ca
        refined[offset + 7] = bc
        refined[offset + 8] = c
        refined[offset + 9] = ab
        refined[offset + 10] = bc
        refined[offset + 11] = ca
    var moved := 0
    var to_local := part.transform.affine_inverse()
    for i in range(vertices.size()):
        var world := part.transform * vertices[i]
        var offset := _displacement(world)
        var displaced := world + offset
        var normal := part.transform.basis * normals[i]
        if offset.length_squared() < 0.00000001:
            _place_tree(world, normal)
            continue
        moved += 1
        vertices[i] = to_local * displaced
        # Inverse transpose of the local deformation keeps the normals continuous
        # along each subdivided edge and at the edge of the adjoining terrain cell.
        var dx := Vector3.RIGHT + (_displacement(world + Vector3.RIGHT * 0.6) - offset) / 0.6
        var dy := Vector3.UP + (_displacement(world + Vector3.UP * 0.6) - offset) / 0.6
        var dz := Vector3.BACK + (_displacement(world + Vector3.BACK * 0.6) - offset) / 0.6
        var adjusted := (dy.cross(dz) * normal.x + dz.cross(dx) * normal.y + dx.cross(dy) * normal.z).normalized()
        normals[i] = (to_local.basis * adjusted).normalized()
        _place_tree(displaced, adjusted)
    if moved == 0:
        return
    var bounds := part.transform * source.get_aabb()
    if bounds.has_point(PORTAL_SEAM[0] - Vector3.UP * _datum):
        _close_portal_seam(vertices, normals, refined, to_local)
    var output := []
    output.resize(Mesh.ARRAY_MAX)
    output[Mesh.ARRAY_VERTEX] = vertices
    output[Mesh.ARRAY_NORMAL] = normals
    output[Mesh.ARRAY_INDEX] = refined
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output)
    mesh.surface_set_material(0, source.surface_get_material(0))
    part.mesh = mesh
    part.set_meta(&"vidraru_original_vertices", count)
    part.set_meta(&"vidraru_reshaped_vertices", moved)

func _close_portal_seam(vertices: PackedVector3Array, normals: PackedVector3Array,
        triangles: PackedInt32Array, to_local: Transform3D) -> void:
    var first := vertices.size()
    var width := Vector3(0.56, 0.0, 0.82) * 3.0
    var normal := (to_local.basis * Vector3(0.61, 0.62, -0.49)).normalized()
    for row in PORTAL_SEAM:
        var center: Vector3 = row + Vector3(-1.5, -_datum, 1.0)
        vertices.append(to_local * (center + width))
        vertices.append(to_local * (center - width))
        normals.append(normal)
        normals.append(normal)
    for i in range(PORTAL_SEAM.size() - 1):
        var edge := first + i * 2
        triangles.append_array(PackedInt32Array([edge, edge + 2, edge + 1, edge + 1, edge + 2, edge + 3]))

func _midpoint(a: int, b: int, midpoints: Dictionary[Vector2i, int],
        vertices: PackedVector3Array, normals: PackedVector3Array) -> int:
    var edge := Vector2i(mini(a, b), maxi(a, b))
    if midpoints.has(edge):
        return midpoints[edge]
    var index := vertices.size()
    vertices.append((vertices[a] + vertices[b]) * 0.5)
    normals.append((normals[a] + normals[b]).normalized())
    midpoints[edge] = index
    return index

func _place_tree(p: Vector3, normal: Vector3) -> void:
    var height := p.y + _datum
    if height < 866.0 or height > 964.0 or normal.y < 0.51:
        return
    var inland := p.z + (365.0 - p.x) * 0.58
    var wooded_bank := p.z > 26627.0 and inland > 26669.0 and inland < 26820.0 \
        and p.x > 232.0 and p.x < 426.0
    var gully := absf(p.z + 0.25 * (p.x - 431.0) - (26517.0 + 0.24 * (height - 831.0))) < 14.0 \
        and height > 897.0 and p.x > 316.0 and p.x < 414.0
    if not wooded_bank and not gully:
        return
    for tree in _woodland:
        if Vector2(p.x - tree.origin.x, p.z - tree.origin.z).length_squared() < 89.0:
            return
    var variation := fposmod(p.x * 0.079 + p.z * 0.047, 1.0)
    var size := lerpf(6.5, 13.2, variation) * (0.72 if gully else 1.0)
    var basis := Basis(Vector3.UP, TAU * variation).scaled(Vector3.ONE * size)
    _woodland.append(Transform3D(basis, p - Vector3.UP * 0.25))

func _displacement(p: Vector3) -> Vector3:
    var elevation := p.y + _datum
    if elevation <= 803.0 or elevation >= 1024.0 or not DOMAIN.has_point(Vector2(p.x, p.z)):
        return Vector3.ZERO
    # The buttress downstream of the dam rises above the surrounding bank.
    # Its base falls steeply toward the gorge, outside the portal and road cut.
    var lower_spur := smoothstep(26592.0, 26623.0, p.z) * (1.0 - smoothstep(26674.0, 26721.0, p.z))
    var spur_crest := 438.0 + (26660.0 - p.z) * 0.24
    lower_spur *= smoothstep(spur_crest - 75.0, spur_crest - 14.0, p.x) \
        * (1.0 - smoothstep(spur_crest + 4.0, spur_crest + 34.0, p.x))
    var lift := lower_spur * smoothstep(803.0, 829.0, elevation) \
        * (1.0 - smoothstep(868.0, 942.0, elevation)) * 29.0
    if elevation <= 835.0:
        return Vector3.UP * lift
    var height := elevation - 832.0
    var along := p.z
    var edge := smoothstep(DOMAIN.position.y, DOMAIN.position.y + 69.0, along) \
        * (1.0 - smoothstep(DOMAIN.end.y - 75.0, DOMAIN.end.y, along))
    # The road and the cut in the source terrain meet at the western portal.
    # Keep their shared boundary fixed and blend into the rock above it.
    var portal := maxf(smoothstep(29.0, 64.0, absf(along - 26565.0)),
        smoothstep(888.0, 930.0, elevation))
    var bank := smoothstep(836.0, 863.0, elevation) * (1.0 - smoothstep(956.0, 1024.0, elevation))
    var toe := 0.0
    for i in range(FOOT.size() - 1):
        if along > FOOT[i + 1].x:
            continue
        var f := inverse_lerp(FOOT[i].x, FOOT[i + 1].x, along)
        toe = lerpf(FOOT[i].y, FOOT[i + 1].y, f)
        break
    var face := toe - height * 0.79
    var profile := 1.0 - smoothstep(12.0, 106.0, absf(p.x - face))
    var margin := smoothstep(DOMAIN.position.x, DOMAIN.position.x + 44.0, p.x) \
        * (1.0 - smoothstep(DOMAIN.end.x - 30.0, DOMAIN.end.x, p.x))
    var ridge := 0.0
    for fin: Vector4 in BUTTRESSES:
        var axis := fin.x + fin.w * height + 4.1 * sin(height * 0.096 + fin.x)
        var across := absf(along - axis) / fin.y
        ridge = maxf(ridge, fin.z * pow(1.0 - smoothstep(0.0, 1.0, across), 0.72))
    var upper_face := smoothstep(25.0, 55.0, height) * (1.0 - smoothstep(102.0, 157.0, height))
    var gully_axis := 26509.0 + 0.23 * height + sin(height * 0.056) * 4.2
    var rivulet := exp(-pow((along - gully_axis) / 15.0, 2.0)) * (11.0 + upper_face * 8.0)
    # Exposed ribs pinch into narrower fins above the stepped lower face.
    var rib_axis := 26446.0 + 0.28 * height
    var ribs := upper_face * (1.0 - smoothstep(5.5, 23.0, absf(along - rib_axis))) * 8.0
    var joints := _fractures.get_noise_2d(along - height * 0.33, height * 0.31) * 2.8
    var beds := sin(along * 0.219 - height * 0.106 + 0.64 * joints) * 0.92
    var push := portal * bank * edge * profile * margin * (8.0 + ridge + ribs - rivulet + joints + beds)
    return Vector3(push, lift, 0.0)
