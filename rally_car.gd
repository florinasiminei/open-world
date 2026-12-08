extends Node3D

const Q3Parts := preload("res://vehicles/q3_parts.gd")

var driver: RefCounted
var suspension: Node3D
var brake_lights: Q3Parts.LampEmission
var headlights: Q3Parts.LampEmission
var wheels: Array[Node3D] = []
var hubs: Array[Node3D] = []
var previous := Transform3D.IDENTITY
var current := Transform3D.IDENTITY
var previous_travel := Vector4.ZERO
var current_travel := Vector4.ZERO
var previous_roll := 0.0
var current_roll := 0.0

func setup(world_surface: RefCounted, parameters: Resource) -> bool:
    var body := Q3Parts.load_model(Q3Parts.BODY_MODEL)
    if body == null:
        return false
    var wheel_model := Q3Parts.load_model(Q3Parts.wheel_set(&"road_17").model_path)
    if wheel_model == null:
        body.free()
        return false
    driver = preload("res://vehicle_dynamics.gd").new(world_surface, parameters)
    _build(body, wheel_model)
    return true

func reset(direction: Vector3, heading: Vector3) -> void:
    driver.reset(direction, heading)
    _sample(true)

func physics_step(throttle: float, steering: float, handbrake: bool, dt: float) -> void:
    driver.step(throttle, steering, handbrake, dt)
    _sample()

func set_headlights(enabled: bool) -> void:
    headlights.set_active(enabled)

func _sample(snap: bool = false) -> void:
    previous = current
    previous_travel = current_travel
    previous_roll = current_roll
    current_travel = driver.suspension_travel
    current_roll = driver.wheel_roll
    var position_on_planet: Vector3 = driver.radial * (driver.planet.RADIUS + driver.grade_height + driver.body_heave_m)
    var direction: Basis = driver.surface_basis()
    current = Transform3D(direction, position_on_planet)
    if snap:
        previous = current
        previous_travel = current_travel
        previous_roll = current_roll
        transform = current

func render(dt: float, fraction: float) -> void:
    var weight := clampf(fraction, 0.0, 1.0)
    transform = previous.interpolate_with(current, weight)
    var travel := previous_travel.lerp(current_travel, weight)
    var spin := lerp_angle(previous_roll, current_roll, weight)
    brake_lights.set_active(driver.brake_applied)
    suspension.rotation.z = lerpf(suspension.rotation.z, driver.steer * minf(driver.speed * 0.0016, 0.064), clampf(dt * 8.0, 0.0, 1.0))
    for i in range(wheels.size()):
        wheels[i].position.y = driver.profile.wheel_radius_m + travel[i]
        wheels[i].rotation.y = -driver.tire_angle if i < 2 else 0.0
        hubs[i].rotation.x = spin

func _build(body: Node3D, wheel_model: Node3D) -> void:
    suspension = Node3D.new()
    add_child(suspension)
    suspension.add_child(body)
    brake_lights = Q3Parts.brake_lights(body)
    headlights = Q3Parts.headlights(body)
    var radius: float = driver.profile.wheel_radius_m
    var half_base: float = driver.profile.wheelbase_m * 0.5
    for z: float in [-half_base, half_base]:
        var half_track: float = (driver.profile.front_track_m if z < 0.0 else driver.profile.rear_track_m) * 0.5
        for x: float in [-1.0, 1.0]:
            var knuckle := Node3D.new()
            add_child(knuckle)
            knuckle.position = Vector3(x * half_track, radius, z)
            wheels.append(knuckle)
            var hub := Node3D.new()
            knuckle.add_child(hub)
            hubs.append(hub)
            var part := wheel_model.duplicate() as Node3D
            part.rotation.y = 0.0 if x > 0 else PI
            hub.add_child(part)
    wheel_model.free()
