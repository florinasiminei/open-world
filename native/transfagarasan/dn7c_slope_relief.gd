extends RefCounted
## Adds broken rock profiles to steep terrain in the mountain corridor.

# Centre station, radius, maximum displacement and minimum altitude in metres.
# The two reservoir areas begin above the shore and its graded approaches.
const SLOPES: Array[Vector4] = [
    Vector4(57200, 1040, 4.5, 565), Vector4(60560, 810, 4.5, 770),
    Vector4(65200, 1040, 3.2, 851), Vector4(78300, 980, 3.2, 851),
    Vector4(100900, 1180, 3.8, 1110), Vector4(111950, 1040, 4.8, 1630),
    Vector4(113850, 980, 4.8, 1710), Vector4(117450, 1600, 5.2, 1675),
    Vector4(126300, 1370, 4.1, 1260), Vector4(131350, 1250, 3.4, 990),
]
const ROAD_CELL := 96.0
const ROAD_BUFFER := 48.0
const VIDRARU_RELIEF := preload("res://native/transfagarasan/vidraru_relief_mesh.gd").DOMAIN
const DETAIL_START := 14.0
const DETAIL_END := 44.0
const BALEA_LAKE := Rect2(-390.0, -415.0, 580.0, 580.0)

var _datum := 0.0
var _road_cells: Dictionary[Vector2i, PackedVector2Array] = {}
var _zones: Array[Vector4] = []
var _profiles: Array[Vector2] = []
var _noise := FastNoiseLite.new()

func apply(terrain: Node3D, datum: float, point_at: Callable, route: PackedVector3Array,
        length_m: float, sector_file: String) -> int:
    _datum = datum
    _noise.seed = 72931
    _noise.frequency = 0.082
    _noise.fractal_octaves = 2
    for zone in SLOPES:
        _add_zone(point_at.call(zone.x), zone.y, zone.z, zone.w)
    for station in range(0, ceili(length_m), 2200):
        _add_zone(point_at.call(float(station)), 1620.0, 1.15, 450.0)
    _index_road(route)
    var metadata: Variant = JSON.parse_string(FileAccess.get_file_as_string(sector_file))
    if metadata is Dictionary:
        for branch: Dictionary in metadata.get("branch_structures", []):
            var points := PackedVector3Array()
            for row: Array in branch.samples:
                points.append(Vector3(row[1], row[2], row[3]))
            _index_road(points)
    var changed := 0
    for part: MeshInstance3D in terrain.get_children():
        var bounds := part.transform * part.get_aabb()
        var footprint := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)
        var local_zones := PackedInt32Array()
        for i in range(_zones.size()):
            var zone := _zones[i]
            var radius := Vector2.ONE * zone.z
            if footprint.intersects(Rect2(Vector2(zone.x, zone.y) - radius, radius * 2.0)):
                local_zones.append(i)
        if not local_zones.is_empty() and _reshape(part, local_zones):
            changed += 1
    return changed

func _add_zone(anchor: Vector3, radius: float, displacement: float, minimum: float) -> void:
    _zones.append(Vector4(anchor.x, anchor.z, radius, 0.0))
    _profiles.append(Vector2(displacement, minimum))

func _index_road(route: PackedVector3Array) -> void:
    for i in range(route.size() - 1):
        var a := Vector2(route[i].x, route[i].z)
        var b := Vector2(route[i + 1].x, route[i + 1].z)
        # Index both ends in each cell touched by the protected segment.
        var lo := Vector2i(((a.min(b) - Vector2.ONE * ROAD_BUFFER) / ROAD_CELL).floor())
        var hi := Vector2i(((a.max(b) + Vector2.ONE * ROAD_BUFFER) / ROAD_CELL).floor())
        for x in range(lo.x, hi.x + 1):
            for z in range(lo.y, hi.y + 1):
                var cell := Vector2i(x, z)
                var edges: PackedVector2Array = _road_cells.get_or_add(cell, PackedVector2Array())
                edges.append(a)
                edges.append(b)
                _road_cells[cell] = edges

func _height_change(p: Vector3, normal: Vector3, zones: PackedInt32Array) -> float:
    var ground := Vector2(p.x, p.z)
    var altitude := p.y + _datum
    var face := smoothstep(0.13, 0.32, normal.y) * (1.0 - smoothstep(0.70, 0.90, normal.y))
    if face <= 0.0 or VIDRARU_RELIEF.grow(18.0).has_point(ground) \
            or (p.z > 15900.0 and p.z < 26690.0 and absf(altitude - 830.0) < 14.0) \
            or (BALEA_LAKE.has_point(ground) and absf(altitude - 2035.0) < 21.0):
        return 0.0
    var amplitude := 0.0
    for i in zones:
        var zone := _zones[i]
        var d := ground.distance_to(Vector2(zone.x, zone.y)) / zone.z
        var minimum := _profiles[i].y
        amplitude = maxf(amplitude, (1.0 - smoothstep(0.52, 1.0, d)) * _profiles[i].x
            * smoothstep(minimum, minimum + 22.0, altitude))
    if amplitude <= 0.0:
        return 0.0
    var cell := Vector2i((ground / ROAD_CELL).floor())
    var edges: PackedVector2Array = _road_cells.get(cell, PackedVector2Array())
    var distance := ROAD_BUFFER
    for i in range(0, edges.size(), 2):
        var closest := Geometry2D.get_closest_point_to_segment(ground, edges[i], edges[i + 1])
        distance = minf(distance, closest.distance_to(ground))
        if distance <= DETAIL_START:
            return 0.0
    var fracture := _noise.get_noise_3d(p.x + p.y * 0.31, p.y * 0.48, p.z - p.y * 0.42)
    var beds := sin(p.x * 0.082 + p.z * 0.103 - p.y * 0.29 + fracture * 2.1)
    return face * amplitude * smoothstep(DETAIL_START, DETAIL_END, distance) * (fracture * 0.74 + beds * 0.26)

func _reshape(part: MeshInstance3D, zones: PackedInt32Array) -> bool:
    var source := part.mesh
    if source.get_surface_count() != 1 or source.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
        return false
    var arrays := source.surface_get_arrays(0)
    var from_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var from_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
    var from_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    if from_indices.is_empty() or from_normals.size() != from_vertices.size() or arrays[Mesh.ARRAY_TEX_UV] != null:
        return false
    var vertices := from_vertices.duplicate()
    var normals := from_normals.duplicate()
    var indices := from_indices.duplicate()
    var to_world := part.transform
    var up := to_world.basis.inverse() * Vector3.UP
    var changed := 0
    for i in vertices.size():
        var p := to_world * from_vertices[i]
        var normal := to_world.basis * normals[i]
        var height := _height_change(p, normal, zones)
        if absf(height) > 0.0001:
            vertices[i] += up * height
            changed += 1
            var dx := (_height_change(p + Vector3.RIGHT, normal, zones) - height) * normal.y
            var dz := (_height_change(p + Vector3.BACK, normal, zones) - height) * normal.y
            normals[i] = (to_world.basis.inverse() * (normal - Vector3(dx, 0.0, dz))).normalized()
    # Split long triangles internally. Existing tile edges keep their topology.
    var has_local_profile := zones[0] < SLOPES.size()
    for i in range(0, from_indices.size(), 3) if has_local_profile else range(0):
        var a := from_indices[i]
        var b := from_indices[i + 1]
        var c := from_indices[i + 2]
        if maxf(from_vertices[a].distance_squared_to(from_vertices[b]),
                maxf(from_vertices[b].distance_squared_to(from_vertices[c]), from_vertices[c].distance_squared_to(from_vertices[a]))) < 121.0:
            continue
        var center := (from_vertices[a] + from_vertices[b] + from_vertices[c]) / 3.0
        var normal := (normals[a] + normals[b] + normals[c]).normalized()
        var height := _height_change(to_world * center, to_world.basis * normal, zones)
        if absf(height) < 0.08:
            continue
        var middle := vertices.size()
        vertices.append(center + up * height)
        normals.append(normal)
        indices[i + 2] = middle
        indices.append_array(PackedInt32Array([b, c, middle, c, a, middle]))
        changed += 1
    if changed == 0:
        return false
    var output := []
    output.resize(Mesh.ARRAY_MAX)
    output[Mesh.ARRAY_VERTEX] = vertices
    output[Mesh.ARRAY_NORMAL] = normals
    output[Mesh.ARRAY_INDEX] = indices
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output)
    mesh.surface_set_material(0, source.surface_get_material(0))
    part.mesh = mesh
    part.set_meta(&"dn7c_slope_vertices", changed)
    return true
