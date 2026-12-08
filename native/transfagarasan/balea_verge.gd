extends Node3D

const Car := preload("res://native/transfagarasan/balea_car.gd")
const SeasonalGround := preload("res://native/transfagarasan/balea_seasonal_ground.gd")
const SeasonalFoliage := preload("res://native/transfagarasan/balea_roadside_foliage.gdshader")
const GRASS_COLORS := [Color("#637345"),Color("#7e8050"),Color("#545f37"),Color("#999457")]
const STONE_COLORS := [Color("#666764"),Color("#85837c"),Color("#aaa99d")]
const TREE_COLORS := [Color("#627952"), Color("#435c3e"), Color("#77875a"), Color("#586f44")]
static var _cached_grass: ArrayMesh
static var _cached_tree: ArrayMesh
static var _cached_rocks: Array[Mesh] = []
const PLANTS := "res://assets/world/vegetation/"
static var _fern_models: Array[Mesh] = []
static var _seasonal_foliage: ShaderMaterial
static var _foliage_season := Vector4.ZERO
static var _foliage_snow_line := 1000000.0
static var _storm_snow := Vector2(0.0, 1000000.0)

static func tint_season(season: Vector4, snow_line: float, storm_snow: Vector2) -> void:
    _foliage_season = season
    _foliage_snow_line = snow_line
    _storm_snow = storm_snow
    if _seasonal_foliage != null:
        _seasonal_foliage.set_shader_parameter("season_mix", season)
        _seasonal_foliage.set_shader_parameter("snow_line_local", snow_line)
        _seasonal_foliage.set_shader_parameter("storm_snow", storm_snow)

func place(point_at: Callable, first: float, last: float, count: int = 2500, section: int = 0,
        elevation_origin: float = 0.0, in_tunnel: Callable = Callable(), mapped_forest: Callable = Callable(),
        in_lake: Callable = Callable(), land_cover_at: Callable = Callable(), place_trees: Callable = Callable(),
        ground_draw_distance := 0.0, alpine_at: Callable = Callable(),
        paved_terrace: Callable = Callable()) -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 318759 + section * 15997
    var grass: Array[Transform3D] = []
    var rocks: Array[Transform3D] = []
    var boulders: Array[Transform3D] = []
    var trees: Array[Transform3D] = []
    var beech: Array[Transform3D] = []
    var shrubs: Array[Transform3D] = []
    var low_pines: Array[Transform3D] = []
    var ferns: Array[Transform3D] = []
    var blooms: Array[Transform3D] = []
    var leaves: Array[Transform3D] = []
    var space := get_world_3d().direct_space_state
    var ray := PhysicsRayQueryParameters3D.new()
    ray.collision_mask = Car.ROAD_LAYER | Car.TERRAIN_LAYER
    var local_vegetation := in_tunnel.is_valid()
    for i in range(count):
        var station := rng.randf_range(first+2.0,last-2.0)
        if local_vegetation and in_tunnel.call(station):
            continue
        var side := -1.0 if rng.randf() < 0.5 else 1.0
        var center: Vector3 = point_at.call(station)
        var ahead: Vector3 = point_at.call(station+2.0)
        var tangent := (ahead-center).slide(Vector3.UP).normalized()
        var width := 4.85 + pow(rng.randf(),1.85)*18.0
        var woody := local_vegetation and i % 4 == 2
        if woody:
            width = rng.randf_range(11.0, 68.0)
        var p := center + tangent.cross(Vector3.UP)*side*width
        ray.from = p+Vector3.UP*17.0
        ray.to = p-Vector3.UP*25.0
        var hit := space.intersect_ray(ray)
        if hit.is_empty():
            continue
        var collider := hit.collider as CollisionObject3D
        if collider == null or (collider.collision_layer & Car.ROAD_LAYER) != 0:
            continue
        var normal: Vector3 = hit.normal
        if normal.y < 0.48:
            continue
        var where: Vector3 = hit.position
        if paved_terrace.is_valid() and bool(paved_terrace.call(where, station)):
            continue
        if in_lake.is_valid() and bool(in_lake.call(where)):
            continue
        var basis := Basis(Vector3.UP,rng.randf_range(0.0,TAU))
        var measured_zone := mapped_forest.is_valid() and bool(mapped_forest.call(where))
        var habitat := Color.TRANSPARENT
        if land_cover_at.is_valid():
            habitat = land_cover_at.call(where)
        var mountain := Color(0, 0, 0, 0)
        if alpine_at.is_valid():
            mountain = alpine_at.call(where)
        # New masks store the WorldCover code in A. Legacy RGB maps return 255.
        var cover_class := roundi(255.0 * (mountain.a if mountain.a > 0.0 else habitat.a))
        if cover_class in [50, 70, 80]:
            continue
        var tree_fraction := mountain.b if mountain.a > 0.0 else habitat.r
        if mountain.a > 0.0 and mountain.r > 0.5 and normal.y < 0.93 and i % 3 == 0:
            var size := rng.randf_range(0.35, 1.15)
            if woody and i % 5 == 2:
                size = rng.randf_range(1.0, 2.4)
            var shape := Vector3(size * 1.32, size * rng.randf_range(0.60, 0.95), size)
            var pose := Transform3D(basis.scaled_local(shape), where + Vector3.UP * shape.y * 0.23)
            if size > 0.80:
                boulders.append(pose)
            else:
                rocks.append(pose)
            continue
        if habitat.b > 0.55 and (woody or width > 10.0):
            continue
        if local_vegetation and normal.y > 0.61:
            var altitude := where.y + elevation_origin
            var clusters := sin(station * 0.048 + side * 0.9) * 0.5 + 0.5
            if not woody and cover_class != 60 and altitude < 2110.0 and clusters > 0.50 and i % 5 <= 1:
                blooms.append(Transform3D(basis.scaled_local(Vector3.ONE * (0.70 + clusters * 0.65)), where))
            var under_foliage := (tree_fraction > 0.35 or (cover_class == 0 and measured_zone)) and altitude < 1640.0
            if under_foliage and i % 3 != 1:
                var plane := Basis.looking_at((basis.z).slide(normal).normalized(), normal)
                var spread := lerpf(0.83, 1.72, clusters)
                leaves.append(Transform3D(plane.scaled_local(Vector3(spread, 1.0, spread)), where + normal * 0.014))
        if woody:
            var altitude := where.y + elevation_origin
            var alpine_limit := 1.0 - smoothstep(1510.0, 1780.0, altitude)
            var mapped_density := 0.91 * tree_fraction if cover_class != 0 else 0.68
            var tree_cover := alpine_limit * smoothstep(0.47, 0.73, normal.y) * mapped_density
            var forest_allowed := mountain.a <= 0.0 or mountain.b > 0.5
            if not measured_zone and forest_allowed and rng.randf() < tree_cover:
                var height := rng.randf_range(17.0, 34.0)
                var conifer_mix := lerpf(0.12, 0.87, smoothstep(820.0, 1540.0, altitude))
                var conifer := not place_trees.is_valid() or rng.randf() < conifer_mix
                var spread := height * rng.randf_range(0.85, 1.12)
                var pose := Transform3D(basis.scaled_local(Vector3(spread, height, spread)), where)
                if conifer:
                    trees.append(pose)
                else:
                    beech.append(pose)
            elif (cover_class == 20 or mountain.g > 0.5) and altitude > 1540.0 and altitude < 2160.0 and rng.randf() < 0.38:
                # Flatten and group several crowns to approximate the low krummholz silhouette.
                for stem in range(rng.randi_range(2, 4)):
                    var height := rng.randf_range(0.44, 1.44)
                    var spread := height * rng.randf_range(1.55, 2.10)
                    var offset := Vector3(rng.randf_range(-1.1, 1.1), -0.10, rng.randf_range(-1.1, 1.1))
                    low_pines.append(Transform3D(basis.scaled_local(Vector3(spread, height, spread)), where + offset))
            elif (cover_class in [0, 20] or mountain.g > 0.5 or tree_fraction > 0.5) and altitude < 2300.0 and rng.randf() < 0.45:
                var height := rng.randf_range(0.30, 0.92)
                shrubs.append(Transform3D(basis.scaled_local(Vector3(height * 2.4, height, height * 2.4)), where))
        elif i % 4 == 0:
            var size := rng.randf_range(0.045,0.22)
            basis = basis.scaled_local(Vector3(size*1.25,size*0.68,size))
            rocks.append(Transform3D(basis,where+Vector3.UP*size*0.20))
        else:
            var size := rng.randf_range(0.73,1.52)
            basis = basis.scaled_local(Vector3(size,size,size))
            if cover_class == 60 and i % 5 != 0:
                continue
            if local_vegetation and tree_fraction > 0.35 and where.y + elevation_origin < 1570.0 and i % 7 == 1:
                ferns.append(Transform3D(basis.scaled_local(Vector3.ONE * rng.randf_range(0.34, 0.67)), where))
            else:
                grass.append(Transform3D(basis,where-Vector3.UP*0.025))
    if _cached_rocks.is_empty():
        for variant in range(3):
            _cached_rocks.append(_rock_mesh(variant))
    for variant in range(_cached_rocks.size()):
        var batch: Array[Transform3D] = []
        for i in range(variant, rocks.size(), _cached_rocks.size()):
            batch.append(rocks[i])
        _instances("Talus and roadside stones", _cached_rocks[variant], batch, STONE_COLORS, rng, false)
        var larger: Array[Transform3D] = []
        for i in range(variant, boulders.size(), _cached_rocks.size()):
            larger.append(boulders[i])
        _instances("Alpine boulders", _cached_rocks[variant], larger, STONE_COLORS, rng, false, true)
    if _cached_grass == null:
        _cached_grass = _grass_mesh()
    _instances("Alpine grass",_cached_grass,grass,GRASS_COLORS,rng,true,false,local_vegetation)
    if local_vegetation:
        if _fern_models.is_empty():
            _fern_models = _load_plant_meshes(PLANTS + "fern_02/fern_02_1k.gltf")
        _plant_instances("Ferns", _fern_models, ferns, false)
        _instances("Low shrubs",_cached_grass,shrubs,GRASS_COLORS,rng,true,false,true)
    if not blooms.is_empty() or not leaves.is_empty():
        var seasonal := SeasonalGround.new()
        add_child(seasonal)
        seasonal.place(blooms, leaves)
    if ground_draw_distance > 0.0:
        for batch: MultiMeshInstance3D in find_children("*", "MultiMeshInstance3D", true, false):
            batch.visibility_range_end = ground_draw_distance
            batch.visibility_range_end_margin = 45.0
    if local_vegetation:
        if place_trees.is_valid():
            place_trees.call(self, trees, beech, low_pines)
        else:
            if _cached_tree == null:
                _cached_tree = _tree_mesh()
            _instances("Conifers",_cached_tree,trees,TREE_COLORS,rng,true,true)

func _load_plant_meshes(path: String) -> Array[Mesh]:
    var result: Array[Mesh] = []
    if not ResourceLoader.exists(path):
        return result
    var packed := load(path) as PackedScene
    if packed == null:
        return result
    var scene := packed.instantiate()
    if scene is MeshInstance3D and scene.mesh != null:
        result.append(scene.mesh)
    for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
        if node.mesh != null:
            result.append(node.mesh)
    scene.free()
    return result

func _plant_instances(label: String, models: Array[Mesh], poses: Array[Transform3D], shadows: bool) -> void:
    for variant in range(models.size()):
        var count := ceili(float(poses.size() - variant) / float(models.size()))
        if count <= 0:
            continue
        var mesh: Mesh = models[variant]
        var bounds := mesh.get_aabb()
        var scale_factor := 1.0 / maxf(0.01, bounds.size.y)
        var middle := bounds.get_center()
        var ground := Vector3(middle.x, bounds.position.y, middle.z)
        var normalized := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale_factor), -ground * scale_factor)
        var batch := MultiMesh.new()
        batch.transform_format = MultiMesh.TRANSFORM_3D
        batch.mesh = mesh
        batch.instance_count = count
        for i in range(count):
            batch.set_instance_transform(i, poses[variant + i * models.size()] * normalized)
        var node := MultiMeshInstance3D.new()
        node.name = label + " %d" % variant
        node.multimesh = batch
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(node)

func _tree_mesh() -> ArrayMesh:
    var build := SurfaceTool.new()
    build.begin(Mesh.PRIMITIVE_TRIANGLES)
    const SIDES := 11
    _cone(build, 0.0, 0.62, 0.017, 0.0, SIDES, Color("#715440"))
    for tier in range(8):
        var h := 0.18 + tier * 0.088
        var radius := 0.21 * (1.0 - tier * 0.10)
        _cone(build, h, minf(1.0, h + 0.24), radius, tier * 0.31, SIDES, Color("#b9cfab"))
    return build.commit()

func _cone(build: SurfaceTool, low: float, high: float, radius: float, phase: float,
        sides: int, color: Color) -> void:
    var tip := Vector3(0, high, 0)
    for i in range(sides):
        var a := float(i) * TAU / sides + phase
        var b := float(i + 1) * TAU / sides + phase
        var ar := radius * (0.85 + 0.15 * sin(float(i) * 2.09 + phase))
        var br := radius * (0.85 + 0.15 * sin(float((i + 1) % sides) * 2.09 + phase))
        var p := Vector3(cos(a) * ar, low, sin(a) * ar)
        var q := Vector3(cos(b) * br, low, sin(b) * br)
        var normal := (tip - p).cross(q - p).normalized()
        for vertex: Vector3 in [p, tip, q]:
            build.set_normal(normal)
            build.set_color(color * (0.72 if vertex.y == low else 1.0))
            build.add_vertex(vertex)

func _grass_mesh() -> ArrayMesh:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for blade in range(9):
        var a := 2.39996 * blade
        var out := Vector3(cos(a),0.0,sin(a))
        var side := out.cross(Vector3.UP)
        var foot := out * (0.008 + 0.011 * (blade % 4))
        var lean := out * (0.027 + 0.009 * (blade % 3)) + Vector3(0.021, 0.0, -0.006)
        var mid := foot + Vector3.UP * (0.078 + 0.022 * (blade % 3)) + lean
        var tip := mid + Vector3.UP * (0.032 + 0.017 * (blade % 4)) + lean * 1.6
        var bottom_left := foot-side*0.014
        var bottom_right := foot+side*0.014
        var mid_left := mid-side*0.010
        var mid_right := mid+side*0.010
        for p in [bottom_left,mid_left,bottom_right,bottom_right,mid_left,mid_right,mid_left,tip,mid_right]:
            # Bent leaves catch grazing sun on their shoulders and tips.
            var along := clampf((p.y - foot.y) / (tip.y - foot.y), 0.0, 1.0)
            surface.set_normal((Vector3.UP + out * lerpf(0.65, 0.22, along)).normalized())
            var tint: float = lerpf(0.56,1.0,clampf(p.y/0.18,0.0,1.0))
            surface.set_color(Color(tint,tint,tint))
            surface.add_vertex(p)
    return surface.commit()

func _rock_mesh(variant: int) -> ArrayMesh:
    var globe := SphereMesh.new()
    globe.radial_segments = 10
    globe.rings = 5
    var arrays := globe.get_mesh_arrays()
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    surface.set_smooth_group(-1)
    for index in indices:
        var p := vertices[index]
        var stratum := p.dot(Vector3(3.0, 5.2, -2.2)) + float(variant) * 2.1
        var jagged := sin(stratum * 4.0) * sin(p.dot(Vector3(-8.1, 3.9, 6.7)))
        p *= 1.0 + jagged * 0.22
        p.y = clampf(p.y + p.x * 0.22 - p.z * 0.12, -0.51, 0.36 + float(variant) * 0.046)
        var tint := 0.86 + 0.12 * sin(stratum * 5.0)
        surface.set_color(Color(tint, tint, tint))
        surface.add_vertex(p)
    surface.generate_normals()
    return surface.commit()

func _instances(label: String, mesh: Mesh, poses: Array[Transform3D], colors: Array, rng: RandomNumberGenerator,
        double_sided: bool, shadows: bool = false, seasonal: bool = false) -> void:
    if poses.is_empty():
        return
    var material: Material
    if seasonal:
        if _seasonal_foliage == null:
            _seasonal_foliage = ShaderMaterial.new()
            _seasonal_foliage.shader = SeasonalFoliage
            tint_season(_foliage_season, _foliage_snow_line, _storm_snow)
        material = _seasonal_foliage
    else:
        var standard := StandardMaterial3D.new()
        standard.vertex_color_use_as_albedo = true
        standard.roughness = 0.90
        standard.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
        if double_sided:
            standard.cull_mode = BaseMaterial3D.CULL_DISABLED
        material = standard
    var instances := MultiMesh.new()
    instances.transform_format = MultiMesh.TRANSFORM_3D
    instances.use_colors = true
    instances.mesh = mesh
    instances.instance_count = poses.size()
    for i in range(poses.size()):
        instances.set_instance_transform(i,poses[i])
        instances.set_instance_color(i,colors[rng.randi_range(0,colors.size()-1)])
    var node := MultiMeshInstance3D.new()
    node.name = label
    node.multimesh = instances
    node.material_override = material
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    if seasonal and mesh == _cached_grass:
        node.set_instance_shader_parameter("fine_ground_plant", true)
    add_child(node)
