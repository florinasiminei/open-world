extends Node3D

const Geo := preload("res://native/world/earth_geodesy.gd")
const TerrainScans := preload("res://native/transfagarasan/terrain_scan_library.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const MAST := Vector2(45.3655062, 24.6316574) # OSM node 5996543033.
const STAIR := Vector2(45.3658639, 24.6320739) # OSM tower footprint 1426690879.
const MONUMENT := Vector2(45.3658682, 24.6335555) # OSM node 2883324727.
const MAST_BASE_M := 853.0
const ROCK_FOOT := [
    Vector2(-35, -27), Vector2(-23, -38), Vector2(6, -33), Vector2(30, -37),
    Vector2(60, -26), Vector2(73, 4), Vector2(64, 34), Vector2(21, 53),
    Vector2(-8, 48), Vector2(-28, 30), Vector2(-36, 12), Vector2(-39, -5),
]
# Relative east/south displacement, elevation and contour scale from the mast.
const ROCK_CONTOURS := [
    Vector4(5, 4, 771, 1.00), Vector4(5, 3, 784, 0.98), Vector4(3, 0, 800, 0.90),
    Vector4(2, -2, 811, 0.86), Vector4(2, -6, 823, 0.75), Vector4(1, -7, 835, 0.59),
    Vector4(1, -5, 842, 0.49), Vector4(1, -3, 849, 0.30), Vector4(0, -1, 852, 0.17),
]
const ROCK_BANDS := 3
const ROCK_AROUND := 6

var _box_mesh := BoxMesh.new()
var _origin_height := 0.0
var _rock_material: ShaderMaterial

func build(sector: RefCounted, concrete: ShaderMaterial) -> void:
    name = "Vidraru – stânca și infrastructura estică"
    position = _place(MAST, sector)
    _origin_height = sector.elevation_origin_m
    var steps := _place(STAIR, sector) - position
    var monument := _place(MONUMENT, sector) - position
    var red := _material(Color("#96433d"), 0.30)
    var white := _material(Color("#c4c6c3"), 0.38)
    var zinc := _material(Color("#788185"), 0.62)
    var pylon_foot := _bedrock()
    _mast(red, white, zinc, pylon_foot)
    _observation_stairs(steps + Vector3(-1.1, 0.0, 0.4), concrete, zinc)
    _prometheus(monument, concrete, zinc)

func surface_material() -> ShaderMaterial:
    return _rock_material

func apply_landscape(material: ShaderMaterial) -> void:
    material.set_shader_parameter("vidraru_rock_transition", true)
    material.set_shader_parameter("vidraru_rock_origin", Vector2(position.x, position.z))

func update_surface(snow_line: float, snowpack: Vector2, rain: float = -1.0) -> void:
    if _rock_material == null:
        return
    if rain >= 0.0:
        _rock_material.set_shader_parameter("rock_wetness", rain)
    else:
        _rock_material.set_shader_parameter("snow_line_local_m", snow_line)
        _rock_material.set_shader_parameter("storm_snow", snowpack)

func _place(gps: Vector2, sector: RefCounted) -> Vector3:
    var easting := Geo.lat_lon_utm(gps.x, gps.y, sector.utm_zone, sector.south)
    return Vector3(easting[0] - sector.east_origin_m, 0.0, sector.north_origin_m - easting[1])

func _bedrock() -> Vector3:
    var rock := _surface()
    var rings: Array[PackedVector3Array] = []
    var bands := (ROCK_CONTOURS.size() - 1) * ROCK_BANDS
    for level in range(bands + 1):
        var index := mini(level / ROCK_BANDS, ROCK_CONTOURS.size() - 2)
        var lower: Vector4 = ROCK_CONTOURS[index]
        var upper: Vector4 = ROCK_CONTOURS[index + 1]
        var contour := lower.lerp(upper, float(level - index * ROCK_BANDS) / ROCK_BANDS)
        var ring := PackedVector3Array()
        for i in range(ROCK_FOOT.size()):
            var radial: Vector2 = ROCK_FOOT[i]
            for part in range(ROCK_AROUND):
                var vertex_id := i * ROCK_AROUND + part
                var end: Vector2 = ROCK_FOOT[(i + 1) % ROCK_FOOT.size()]
                var point := radial.lerp(end, float(part) / ROCK_AROUND) * contour.w
                var angle := float(vertex_id) * TAU / (ROCK_FOOT.size() * ROCK_AROUND)
                var bed := point.x * 0.19 - point.y * 0.10 + contour.z * 0.09
                var relief := 2.1 * sin(bed) + 0.87 * sin(bed * 2.53 + angle * 3.0)
                var crest := 2.7 * sin(bed * 1.41) + 1.4 * cos(point.x * 0.21 + point.y * 0.28)
                point += point.normalized() * crest * lerpf(1.0, 0.36, float(level) / bands)
                var height := contour.z + relief * lerpf(1.0, 0.47, float(level) / bands)
                ring.append(Vector3(point.x + contour.x, height - _origin_height, point.y + contour.y))
        rings.append(ring)
    for j in range(1, rings.size()):
        for i in range(rings[j].size()):
            var k := (i + 1) % rings[j].size()
            _quad(rock, rings[j - 1][i], rings[j - 1][k], rings[j][i], rings[j][k])
    var summit := Vector3(2, MAST_BASE_M - _origin_height, -1)
    var lip := rings[-1]
    for i in range(lip.size()):
        rock.add_vertex(summit)
        rock.add_vertex(lip[i])
        rock.add_vertex(lip[(i + 1) % lip.size()])
    rock.generate_normals()
    _rock_material = ShaderMaterial.new()
    _rock_material.shader = preload("res://native/transfagarasan/vidraru_bedrock.gdshader")
    _rock_material.set_shader_parameter("bedrock", preload("res://assets/world/terrain-scans/rock_face-diff.jpg"))
    var lichen := TerrainScans.scree_color()
    if lichen != null:
        _rock_material.set_shader_parameter("lichen_rock", lichen)
        _rock_material.set_shader_parameter("lichen_scan", true)
    _finish("Stâncă stratificată Pleașa", rock, _rock_material, Car.TERRAIN_LAYER)
    _ridge_shrubs(rings)
    return rings[bands - 4][32] - Vector3.UP * 0.34

func _ridge_shrubs(rings: Array[PackedVector3Array]) -> void:
    var scene := preload("res://assets/world/vegetation/pine-sapling-roadside.glb")
    var placements := [Vector2i(12, 4), Vector2i(17, 7), Vector2i(15, 52), Vector2i(19, 47),
        Vector2i(21, 21), Vector2i(20, 42)]
    for i in range(placements.size()):
        var spot: Vector2i = placements[i]
        var scrub := scene.instantiate() as Node3D
        scrub.name = "Pin tânăr pe stâncă %d" % (i + 1)
        scrub.position = rings[spot.x][spot.y] - Vector3.UP * 0.42
        scrub.rotation.y = float(i) * 2.4
        scrub.scale = Vector3.ONE * (0.90 + float(i % 3) * 0.24)
        for mesh: MeshInstance3D in scrub.find_children("*", "MeshInstance3D"):
            mesh.visibility_range_end = 780.0
        add_child(scrub)

func _mast(red: Material, white: Material, zinc: Material, pylon: Vector3) -> void:
    var painted := [_surface(), _surface()]
    var hardware := _surface()
    var origin := Vector3(0.0, MAST_BASE_M - _origin_height, 0.0)
    _cuboid(hardware, origin - Vector3.UP * 0.20, Vector3(4.1, 0.76, 4.1))
    _lattice(painted, origin, 46.0, 3.35, 0.76, 10)
    for j in range(3):
        var y := 45.7 - float(j) * 2.2
        var direction := Vector3.FORWARD.rotated(Vector3.UP, float(j) * TAU / 3.0)
        var panel := origin + Vector3.UP * y + direction * 0.70
        _strut(hardware, panel - direction * 0.62, panel, 0.12)
        _cuboid(hardware, panel, Vector3(0.30, 2.20, 0.18), Basis.looking_at(direction))
    _strut(hardware, origin + Vector3.UP * 46.0, origin + Vector3.UP * 47.8, 0.13)
    _finish("Releu Pleașa – roșu", painted[0], red)
    _finish("Releu Pleașa – alb", painted[1], white)
    _lattice([hardware], pylon, 18.5, 2.5, 0.38, 6)
    for y in [13.3, 16.4]:
        _strut(hardware, pylon + Vector3(-2.2, y, 0.0), pylon + Vector3(2.2, y, 0.0), 0.13)
    _finish("Antene și stâlp de serviciu", hardware, zinc)

func _lattice(surfaces: Array, from: Vector3, height: float, base: float, top: float, bays: int) -> void:
    var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
    for i in range(bays):
        var surface: SurfaceTool = surfaces[i % surfaces.size()]
        var bottom := float(i) / float(bays)
        var upper := float(i + 1) / float(bays)
        var d0 := lerpf(base, top, bottom) * 0.5
        var d1 := lerpf(base, top, upper) * 0.5
        for j in range(4):
            var a: Vector2 = corners[j]
            var b: Vector2 = corners[(j + 1) % 4]
            var start := from + Vector3(a.x * d0, height * bottom, a.y * d0)
            var next := from + Vector3(a.x * d1, height * upper, a.y * d1)
            var cross_start := from + Vector3(b.x * d0, height * bottom, b.y * d0)
            var cross_next := from + Vector3(b.x * d1, height * upper, b.y * d1)
            _strut(surface, start, next, 0.16)
            _strut(surface, start, cross_start, 0.12)
            _strut(surface, start, cross_next, 0.10)
            _strut(surface, cross_start, next, 0.10)

func _observation_stairs(anchor: Vector3, concrete: Material, zinc: Material) -> void:
    var steps := _surface()
    var rails := _surface()
    var at := anchor + Vector3.UP * (834.25 - _origin_height)
    _cuboid(steps, at + Vector3(0.0, 10.2, 0), Vector3(2.55, 20.4, 2.9))
    _cuboid(steps, at + Vector3(0.0, 0.0, -1.9), Vector3(5.2, 0.36, 5.2))
    for flight in range(8):
        var direction := 1.0 if flight % 2 == 0 else -1.0
        var x := direction * 2.05
        var y := 2.42 * float(flight)
        var from := at + Vector3(x, y, -2.4 * direction)
        var to := at + Vector3(x, y + 2.42, 2.4 * direction)
        _cuboid(steps, from - Vector3.UP * 0.18, Vector3(3.1, 0.36, 1.3))
        for step in range(1, 13):
            var tread := from.lerp(to, float(step) / 12.0)
            _cuboid(steps, tread - Vector3.UP * 0.17, Vector3(1.45, 0.34, 0.45))
        var outer_fascia := Vector3(direction * 0.69, -0.15, 0.0)
        var fascia_basis := Basis.looking_at(to - from, Vector3.UP)
        _cuboid(steps, (from + to) * 0.5 + outer_fascia, Vector3(0.20, 0.53, from.distance_to(to)), fascia_basis)
        var edge := Vector3(direction * 0.76, 1.0, 0.0)
        _strut(rails, from + edge, to + edge, 0.066)
        for i in range(5):
            var picket := from.lerp(to, float(i) / 4.0) + Vector3(direction * 0.76, 0.0, 0.0)
            _strut(rails, picket, picket + Vector3.UP, 0.052)
    _cuboid(steps, at + Vector3(0.0, 19.30, 0.0), Vector3(6.6, 0.46, 6.35))
    _cuboid(steps, at + Vector3(4.45, 19.35, 1.5), Vector3(7.5, 0.45, 2.1))
    _cuboid(steps, at + Vector3(0.0, 20.1, -2.85), Vector3(6.6, 1.2, 0.27))
    _cuboid(steps, at + Vector3(0.0, 20.1, 2.85), Vector3(6.6, 1.2, 0.27))
    _finish("Turnul scărilor și pasarela din beton", steps, concrete, Car.TERRAIN_LAYER)
    _finish("Balustradele scărilor", rails, zinc, Car.BARRIER_LAYER)

func _prometheus(anchor: Vector3, concrete: Material, zinc: Material) -> void:
    var platform := _surface()
    var statue := _surface()
    var at := anchor + Vector3.UP * (882.0 - _origin_height)
    _cuboid(platform, at - Vector3.UP * 1.4, Vector3(12.0, 3.0, 9.0))
    _cuboid(platform, at + Vector3.UP * 2.35, Vector3(3.2, 5.2, 3.0))
    _finish("Platforma Monumentului Energia", platform, concrete, Car.TERRAIN_LAYER)
    var feet := at + Vector3.UP * 4.95
    var hips := feet + Vector3.UP * 4.3
    var shoulders := feet + Vector3.UP * 6.95
    _strut(statue, feet + Vector3(-0.66, 0.0, -0.29), hips - Vector3.RIGHT * 0.40, 0.89)
    _strut(statue, feet + Vector3(0.73, 0.30, 0.45), hips + Vector3.RIGHT * 0.40, 0.86)
    _cuboid(statue, hips + Vector3.UP * 1.31, Vector3(1.95, 2.74, 0.89))
    _cuboid(statue, shoulders + Vector3.UP * 0.79, Vector3(0.87, 1.29, 0.80))
    for side in [-1.0, 1.0]:
        var elbow := shoulders + Vector3(side * 2.22, 0.83, 0.0)
        var hand := shoulders + Vector3(side * 3.42, 2.25, -0.16)
        _strut(statue, shoulders + Vector3.RIGHT * side * 0.75, elbow, 0.65)
        _strut(statue, elbow, hand, 0.52)
        _strut(statue, hand, hand + Vector3(side * 1.30, 0.69, -0.04), 0.22)
    _finish("Silueta Monumentului Energia", statue, zinc)

func _surface() -> SurfaceTool:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    return surface

func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
    for vertex: Vector3 in [a, b, c, b, d, c]:
        surface.add_vertex(vertex)

func _cuboid(surface: SurfaceTool, center: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
    surface.append_from(_box_mesh, 0, Transform3D(basis.scaled_local(size), center))

func _strut(surface: SurfaceTool, first: Vector3, last: Vector3, thickness: float) -> void:
    var direction := first.direction_to(last)
    var up := Vector3.RIGHT if absf(direction.y) > 0.96 else Vector3.UP
    _cuboid(surface, first.lerp(last, 0.5), Vector3(thickness, thickness, first.distance_to(last)),
        Basis.looking_at(direction, up))

func _material(color: Color, metallic: float) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.metallic = metallic
    material.roughness = 0.72
    return material

func _finish(label: String, surface: SurfaceTool, material: Material, layer := 0) -> void:
    var mesh := surface.commit()
    if mesh == null:
        return
    var visual := MeshInstance3D.new()
    visual.name = label
    visual.mesh = mesh
    visual.material_override = material
    visual.visibility_range_end = 3700.0
    add_child(visual)
    if layer == 0:
        return
    var body := StaticBody3D.new()
    body.collision_layer = layer
    body.collision_mask = 0
    visual.add_child(body)
    var collider := CollisionShape3D.new()
    var shape := mesh.create_trimesh_shape()
    shape.backface_collision = true
    collider.shape = shape
    body.add_child(collider)
