extends Node3D

const TRAFFIC_LIMIT := 8
const PEDESTRIAN_LIMIT := 12
const TRAFFIC_DISTANCE_SQUARED := 270.0 * 270.0
const PEDESTRIAN_DISTANCE_SQUARED := 155.0 * 155.0
const TICK := 1.0 / 60.0

class Traveler extends RefCounted:
    var route: RefCounted
    var distance := 0.0
    var direction := 1.0
    var lateral := 0.5
    var cruise := 0.0
    var speed := 0.0
    var stride := 0.0
    var yield_offset := 0.0
    var from_viewer := INF
    var color := Color.WHITE

var planet: RefCounted
var traffic: Array[Traveler] = []
var pedestrians: Array[Traveler] = []
var nearby_traffic: Array[Traveler] = []
var nearby_pedestrians: Array[Traveler] = []
var car_batch: MultiMesh
var torso_batch: MultiMesh
var leg_batch: MultiMesh
var arm_batch: MultiMesh
var elapsed := TICK
var traffic_limit := TRAFFIC_LIMIT
var pedestrian_limit := PEDESTRIAN_LIMIT

func setup(surface: RefCounted) -> void:
    planet = surface
    var material := StandardMaterial3D.new()
    material.vertex_color_use_as_albedo = true
    material.roughness = 0.63
    car_batch = _batch(_cars(), material, TRAFFIC_LIMIT)
    torso_batch = _batch(_torsos(), material, PEDESTRIAN_LIMIT)
    leg_batch = _batch(_legs(), material, PEDESTRIAN_LIMIT * 2)
    arm_batch = _batch(_arms(), material, PEDESTRIAN_LIMIT * 2)
    var rng := RandomNumberGenerator.new()
    rng.seed = 60911
    for route: RefCounted in planet.roads:
        _populate(route, rng)

func set_density(traffic_scale: float, pedestrian_scale: float) -> void:
    traffic_limit = roundi(clampf(traffic_scale, 0.0, 1.0) * TRAFFIC_LIMIT)
    pedestrian_limit = roundi(clampf(pedestrian_scale, 0.0, 1.0) * PEDESTRIAN_LIMIT)
    elapsed = TICK

func traffic_count() -> int:
    return car_batch.visible_instance_count if car_batch != null else 0

func pedestrian_count() -> int:
    return torso_batch.visible_instance_count if torso_batch != null else 0

func _populate(route: RefCounted, rng: RandomNumberGenerator) -> void:
    var car_colors := [Color("#8c3c33"), Color("#435d72"), Color("#8c9ca2"), Color("#c2b9a2"), Color("#50644b")]
    var coat_colors := [Color("#7f7765"), Color("#597189"), Color("#a1755d"), Color("#7d8467"), Color("#a48e75")]
    var cars_per_lane := clampi(roundi(route.length / 165.0), 4, 20)
    var walkers_per_side := clampi(roundi(route.length / 106.0), 6, 28)
    for lane: float in [1.0, -1.0]:
        for i in range(cars_per_lane):
            var actor := Traveler.new()
            actor.route = route
            actor.direction = lane
            actor.distance = fposmod((26.0 if lane > 0 else 86.0) + route.length * i / cars_per_lane, route.length)
            actor.lateral = 0.5 + lane * 0.24
            # Keep each stream evenly spaced and vary pace by direction and surface.
            actor.cruise = (10.3 if route.dirt else 14.5) + lane * 0.85
            actor.speed = actor.cruise
            actor.color = car_colors[rng.randi_range(0, car_colors.size() - 1)]
            traffic.append(actor)
        for i in range(walkers_per_side):
            var actor := Traveler.new()
            actor.route = route
            actor.direction = lane
            actor.distance = fposmod((8.0 if lane > 0 else 28.0) + route.length * i / walkers_per_side, route.length)
            actor.lateral = 0.5 + lane * (0.5 + (1.7 + rng.randf_range(0.0, 0.7)) / route.width)
            actor.speed = rng.randf_range(0.9, 1.43)
            actor.stride = rng.randf_range(0.0, TAU)
            actor.color = coat_colors[rng.randi_range(0, coat_colors.size() - 1)]
            pedestrians.append(actor)

func update(player_dir: Vector3, delta: float, player_speed: float = 0.0) -> void:
    if planet == null:
        return
    elapsed += maxf(0.0, delta)
    if elapsed < TICK:
        return
    var dt := minf(elapsed, 0.10)
    elapsed = 0.0
    if player_dir.y < 0.976 or (traffic_limit == 0 and pedestrian_limit == 0):
        _set_visible(0, 0)
        return
    var player: Vector2 = planet.plane(player_dir)
    nearby_traffic.clear()
    nearby_pedestrians.clear()
    if traffic_limit > 0:
        for actor in traffic:
            var point: Vector2 = actor.route.coordinate(actor.distance, actor.lateral)
            actor.from_viewer = point.distance_squared_to(player)
            var target := actor.cruise
            if actor.from_viewer < 34.0 * 34.0:
                var ahead: Vector2 = actor.route.coordinate(actor.distance + actor.direction * 3.0, actor.lateral)
                var heading := (ahead - point).normalized()
                var relative := player - point
                var clearance := relative.dot(heading)
                if clearance > -0.5 and absf(heading.cross(relative)) < 2.2:
                    target = minf(target, maxf(0.0, (clearance - 5.2) * 0.66))
            actor.speed = move_toward(actor.speed, target, (5.0 if target < actor.speed else 2.1) * dt)
            actor.distance = fposmod(actor.distance + actor.speed * dt * actor.direction, actor.route.length)
            if actor.from_viewer < TRAFFIC_DISTANCE_SQUARED:
                nearby_traffic.append(actor)
    if pedestrian_limit > 0:
        for actor in pedestrians:
            var point: Vector2 = actor.route.coordinate(actor.distance, actor.lateral)
            actor.from_viewer = point.distance_squared_to(player)
            var move_aside := player_speed > 1.0 and actor.from_viewer < 6.0 * 6.0
            actor.yield_offset = move_toward(actor.yield_offset, 0.9 if move_aside else 0.0, dt * 1.7)
            actor.distance = fposmod(actor.distance + actor.speed * dt * actor.direction, actor.route.length)
            actor.stride = fposmod(actor.stride + actor.speed * dt * 5.6, TAU)
            if actor.from_viewer < PEDESTRIAN_DISTANCE_SQUARED:
                nearby_pedestrians.append(actor)
    if nearby_traffic.size() > traffic_limit:
        nearby_traffic.sort_custom(_nearest_first)
    if nearby_pedestrians.size() > pedestrian_limit:
        nearby_pedestrians.sort_custom(_nearest_first)
    var cars := 0
    for actor in nearby_traffic:
        var pose := _pose(actor, true)
        if pose.origin == Vector3.ZERO:
            continue
        car_batch.set_instance_transform(cars, pose)
        car_batch.set_instance_color(cars, actor.color)
        cars += 1
        if cars == traffic_limit:
            break
    var walkers := 0
    for actor in nearby_pedestrians:
        var pose := _pose(actor, false)
        if pose.origin == Vector3.ZERO:
            continue
        torso_batch.set_instance_transform(walkers, pose)
        torso_batch.set_instance_color(walkers, actor.color)
        var swing := sin(actor.stride) * 0.38
        for side in range(2):
            var sign_x := -1.0 if side == 0 else 1.0
            var leg := Transform3D(Basis(Vector3.RIGHT, swing * sign_x), Vector3(sign_x * 0.105, 0.91, 0.0))
            var arm := Transform3D(Basis(Vector3.RIGHT, -swing * sign_x * 0.78), Vector3(sign_x * 0.218, 1.365, 0.0))
            leg_batch.set_instance_transform(walkers * 2 + side, pose * leg)
            arm_batch.set_instance_transform(walkers * 2 + side, pose * arm)
            arm_batch.set_instance_color(walkers * 2 + side, actor.color)
        walkers += 1
        if walkers == pedestrian_limit:
            break
    _set_visible(cars, walkers)

func _nearest_first(a: Traveler, b: Traveler) -> bool:
    return a.from_viewer < b.from_viewer

func _pose(actor: Traveler, is_car: bool) -> Transform3D:
    var across: float = actor.lateral + actor.direction * actor.yield_offset / actor.route.width
    var point: Vector2 = actor.route.coordinate(actor.distance, across)
    var ahead: Vector2 = actor.route.coordinate(actor.distance + actor.direction * (2.0 if is_car else 0.8), across)
    var d: Vector3 = planet.direction(point)
    var next: Vector3 = planet.direction(ahead)
    var ground: float
    var next_ground: float
    if is_car:
        var road: Vector3 = planet.road_at(d)
        var road_ahead: Vector3 = planet.road_at(next)
        if road.z < 0.0 or road_ahead.z < 0.0:
            return Transform3D(Basis.IDENTITY, Vector3.ZERO)
        ground = road.y
        next_ground = road_ahead.y
    else:
        ground = planet.height(d)
        next_ground = ground
        if ground < 1.0:
            return Transform3D(Basis.IDENTITY, Vector3.ZERO)
    var origin: Vector3 = d * (planet.RADIUS + ground + (0.035 if is_car else 0.055))
    var forward: Vector3 = next * (planet.RADIUS + next_ground) - d * (planet.RADIUS + ground)
    var right := forward.cross(d).normalized()
    if right.is_zero_approx():
        return Transform3D(Basis.IDENTITY, Vector3.ZERO)
    forward = forward.normalized()
    return Transform3D(Basis(right, right.cross(forward), -forward), origin)

func _set_visible(cars: int, walkers: int) -> void:
    car_batch.visible_instance_count = cars
    torso_batch.visible_instance_count = walkers
    leg_batch.visible_instance_count = walkers * 2
    arm_batch.visible_instance_count = walkers * 2

func _batch(mesh: Mesh, material: Material, slots: int) -> MultiMesh:
    var instances := MultiMesh.new()
    instances.transform_format = MultiMesh.TRANSFORM_3D
    instances.use_colors = true
    instances.mesh = mesh
    instances.instance_count = slots
    instances.visible_instance_count = 0
    var node := MultiMeshInstance3D.new()
    node.multimesh = instances
    node.material_override = material
    add_child(node)
    return instances

func _cars() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    _box(tool, Vector3(1.74, 0.57, 4.12), Vector3(0, 0.56, 0), Color("#e8e4de"))
    _box(tool, Vector3(1.48, 0.44, 1.99), Vector3(0, 1.026, 0.18), Color("#375467"))
    _box(tool, Vector3(1.38, 0.075, 1.83), Vector3(0, 1.273, 0.18), Color("#e8e4de"))
    var tire := CylinderMesh.new()
    tire.top_radius = 0.292
    tire.bottom_radius = 0.292
    tire.height = 0.209
    tire.radial_segments = 10
    tire.rings = 1
    var tire_axis := Basis(Vector3.FORWARD, PI / 2.0)
    for x: float in [-0.83, 0.83]:
        for z: float in [-1.25, 1.27]:
            _primitive(tool, tire, Transform3D(tire_axis, Vector3(x, 0.293, z)), Color("#242731"))
        var side := signf(x)
        _box(tool, Vector3(0.30, 0.12, 0.064), Vector3(side * 0.63, 0.65, -2.04), Color("#f7ffff"))
        _box(tool, Vector3(0.31, 0.11, 0.064), Vector3(side * 0.63, 0.66, 2.04), Color("#ff493a"))
        _box(tool, Vector3(0.19, 0.10, 0.13), Vector3(side * 0.82, 1.01, -0.67), Color("#bbbbba"))
    tool.index()
    return tool.commit()

func _torsos() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    _box(tool, Vector3(0.34, 0.48, 0.23), Vector3(0, 1.17, 0), Color("#e9e9ea"))
    _box(tool, Vector3(0.28, 0.17, 0.22), Vector3(0, 0.921, 0), Color("#525961"))
    var head := SphereMesh.new()
    head.radius = 0.117
    head.height = 0.251
    head.radial_segments = 10
    head.rings = 5
    _primitive(tool, head, Transform3D(Basis.IDENTITY, Vector3(0, 1.56, -0.01)), Color("#e0c09b"))
    return tool.commit()

func _legs() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    _box(tool, Vector3(0.155, 0.80, 0.17), Vector3(0, -0.40, 0), Color("#3d4652"))
    _box(tool, Vector3(0.15, 0.12, 0.275), Vector3(0, -0.80, -0.053), Color("#31404a"))
    return tool.commit()

func _arms() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    _box(tool, Vector3(0.104, 0.47, 0.12), Vector3(0, -0.202, 0), Color("#e9e9ea"))
    _box(tool, Vector3(0.088, 0.11, 0.088), Vector3(0, -0.466, 0), Color("#e0c09b"))
    return tool.commit()

func _box(tool: SurfaceTool, size: Vector3, origin: Vector3, color: Color) -> void:
    var mesh := BoxMesh.new()
    mesh.size = size
    _primitive(tool, mesh, Transform3D(Basis.IDENTITY, origin), color)

func _primitive(tool: SurfaceTool, mesh: PrimitiveMesh, placement: Transform3D, color: Color) -> void:
    var arrays := mesh.get_mesh_arrays()
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
    var elements: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    for i in elements:
        tool.set_color(color)
        tool.set_normal(placement.basis * normals[i])
        tool.add_vertex(placement * vertices[i])
