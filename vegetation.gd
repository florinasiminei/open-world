extends RefCounted

var planet: RefCounted
var pine: ArrayMesh
var scrub: ArrayMesh
var leaves := StandardMaterial3D.new()
var stone := SphereMesh.new()
var stone_material := StandardMaterial3D.new()

func _init(surface: RefCounted, create_meshes: bool = true) -> void:
    planet = surface
    if not create_meshes:
        return
    leaves.vertex_color_use_as_albedo = true
    leaves.roughness = 0.94
    leaves.cull_mode = BaseMaterial3D.CULL_DISABLED
    pine = _pine()
    scrub = _scrub()
    stone.radial_segments = 8
    stone.rings = 4
    stone.radius = 1.0
    stone.height = 1.3
    stone_material.albedo_color = Color("#727066")
    stone_material.roughness = 0.93

func sample(tile: Vector4i, frame: Basis, offset: Vector2, span: float, anchor: Vector3) -> Array:
    var rng := RandomNumberGenerator.new()
    rng.seed = hash(tile)
    var trees: Array[Transform3D] = []
    var rocks: Array[Transform3D] = []
    var grass: Array[Transform3D] = []
    for y in range(13):
        for x in range(13):
            var uv := offset + Vector2(x + rng.randf(), y + rng.randf()) * (span / 13.0)
            var d := (frame * Vector3(uv.x, uv.y, 1.0)).normalized()
            var h: float = planet.height(d)
            if h < 3.8 or h > 740.0:
                continue
            var p: Vector2 = planet.plane(d)
            var close_to_road := false
            if d.y > 0.99:
                for route in planet.roads:
                    if route.probe(p).x < route.width * 0.5 + 2.4:
                        close_to_road = true
                        break
            if close_to_road:
                continue
            var density: float = planet.relief.get_noise_3dv(d * 280.0)
            var roll := rng.randf()
            var axis := Vector3.FORWARD if absf(d.y) > 0.92 else Vector3.UP
            var right := axis.cross(d).normalized()
            var basis := Basis(right, d, right.cross(d)).rotated(d, rng.randf_range(0.0, TAU))
            var place: Vector3 = d * (planet.RADIUS + h - 0.24) - anchor
            if roll < 0.30 + density * 0.48 and h > 11.0 and h < 490.0:
                var s := rng.randf_range(0.52, 1.48)
                trees.append(Transform3D(basis.scaled_local(Vector3(s, s * rng.randf_range(0.9, 1.25), s)), place))
            elif roll > 0.92:
                var s := rng.randf_range(0.45, 2.3)
                rocks.append(Transform3D(basis.scaled_local(Vector3(1.3, 0.82, 0.97) * s), place))
            else:
                for i in range(5):
                    var q := place + basis.x * rng.randf_range(-6.0, 6.0) + basis.z * rng.randf_range(-6.0, 6.0)
                    var grass_dir := (q + anchor).normalized()
                    var grass_height: float = planet.height(grass_dir)
                    var road: Vector3 = planet.road_at(grass_dir)
                    if grass_height < 3.8 or road.z >= 0.0:
                        continue
                    var size := rng.randf_range(0.75, 2.1)
                    grass.append(Transform3D(basis.scaled_local(Vector3(size, size, size)), grass_dir * (planet.RADIUS + grass_height - 0.15) - anchor))
    return [trees, rocks, grass]

func place(parent: Node3D, data: Array) -> void:
    _batch(parent, pine, leaves, data[0], 0.0, true)
    _batch(parent, stone, stone_material, data[1], 220.0, false)
    _batch(parent, scrub, leaves, data[2], 110.0, false)

func _batch(parent: Node3D, mesh: Mesh, material: Material, positions: Array[Transform3D], end: float, shadows: bool) -> void:
    if positions.is_empty():
        return
    var batch := MultiMesh.new()
    batch.transform_format = MultiMesh.TRANSFORM_3D
    batch.mesh = mesh
    batch.instance_count = positions.size()
    for i in range(positions.size()):
        batch.set_instance_transform(i, positions[i])
    var node := MultiMeshInstance3D.new()
    node.multimesh = batch
    node.material_override = material
    node.visibility_range_end = end
    if not shadows:
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(node)

func _pine() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var sides := 7
    var bark := Color("#4b3b32")
    for i in range(sides):
        var a := Vector3(cos(i * TAU / sides), 0, sin(i * TAU / sides))
        var b := Vector3(cos((i + 1) * TAU / sides), 0, sin((i + 1) * TAU / sides))
        _tri(tool, a * 0.27, b * 0.27, a * 0.15 + Vector3.UP * 5.5, bark)
        _tri(tool, a * 0.15 + Vector3.UP * 5.5, b * 0.27, b * 0.15 + Vector3.UP * 5.5, bark)
    var rng := RandomNumberGenerator.new()
    rng.seed = 9231
    for level in range(7):
        var y := 2.05 + level * 1.02
        var radius := 2.46 - level * 0.31
        var ring := PackedVector3Array()
        var collar := PackedVector3Array()
        for i in range(14):
            var angle := i * TAU / 14.0 + level * 0.57
            var d := Vector3(cos(angle), 0.0, sin(angle))
            var extent := radius * (0.44 if i % 2 else rng.randf_range(0.82, 1.15))
            ring.append(d * extent + Vector3.UP * (y + rng.randf_range(-0.31, 0.26)))
            collar.append(d * radius * 0.40 + Vector3.UP * (y + 0.74))
        var top := Vector3(0.08, y + 2.45, -0.07)
        for i in range(14):
            var j := (i + 1) % 14
            var c := Color("#20382b").lerp(Color("#536e46"), rng.randf_range(0.15, 0.93))
            _tri(tool, ring[i], ring[j], collar[i], c)
            _tri(tool, collar[i], ring[j], collar[j], c.darkened(0.083))
            _tri(tool, collar[i], collar[j], top, c.lightened(0.08))
    return tool.commit()

func _scrub() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in range(6):
        var a := i * TAU / 6.0
        var side := Vector3(cos(a), 0.0, sin(a))
        var out := Vector3(-side.z, 0, side.x)
        var p := out * (0.06 + i * 0.018)
        _tri(tool, p - side * 0.042, p + side * 0.05, out * 0.31 + Vector3.UP * (0.28 + i * 0.047), Color("#69794a").lerp(Color("#b0a269"), i / 6.0))
    return tool.commit()

func _tri(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
    var n := (c - a).cross(b - a).normalized()
    for p: Vector3 in [a, b, c]:
        tool.set_color(color)
        tool.set_normal(n)
        tool.add_vertex(p)
