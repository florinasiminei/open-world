extends RefCounted

const STANDARD_GRAVITY_MPS2 := 9.80665
const Powertrain := preload("res://vehicle_powertrain.gd")

var planet: RefCounted
var profile: Resource
var radial := Vector3.UP
var heading := Vector3.FORWARD
var velocity := Vector3.ZERO
var speed := 0.0
var steer := 0.0
var tire_angle := 0.0
var surface := -1
var on_water := false
var wheel_roll := 0.0
var grade_height := 0.0
var brake_applied := false
var contact_wetness := 0.0
var grip_scale := 1.0
var abs_active := false
var gear := 1
var engine_rpm := 810.0
var powertrain: Powertrain
var suspension_travel := Vector4.ZERO
var body_heave_m := 0.0
var last_impact_loss_mps := 0.0

var contact_heights := Vector4.ZERO
var body_support_height := 0.0
var body_vertical_mps := 0.0
var body_pitch := 0.0
var body_roll := 0.0
var previous_acceleration := 0.0
var has_local_water := false
var has_local_gravity := false
var wheel_water := Vector4.ZERO

func _init(surface_model: RefCounted, parameters: Resource) -> void:
    planet = surface_model
    profile = parameters
    powertrain = Powertrain.new(profile)
    has_local_water = planet.has_method("tire_water")
    has_local_gravity = planet.has_method("gravity_strength")

func reset(d: Vector3, direction: Vector3) -> void:
    radial = d
    heading = direction.slide(d).normalized()
    velocity = Vector3.ZERO
    speed = 0.0
    steer = 0.0
    tire_angle = 0.0
    wheel_roll = 0.0
    on_water = false
    brake_applied = false
    grade_height = _ground(d)
    powertrain.reset()
    gear = powertrain.gear
    engine_rpm = powertrain.engine_rpm
    abs_active = false
    previous_acceleration = 0.0
    body_vertical_mps = 0.0
    last_impact_loss_mps = 0.0
    var road: Vector3 = planet.road_at(d)
    surface = int(road.z)
    var paved: bool = surface >= 0 and not planet.roads[surface].dirt
    _update_contacts(0.0, true)
    grip_scale = traction_multiplier(contact_wetness, 0.0, paved)

func step(throttle: float, steering: float, handbrake: bool, dt: float) -> void:
    var gravity: float = planet.gravity_strength(grade_height) if has_local_gravity else STANDARD_GRAVITY_MPS2
    var road: Vector3 = planet.road_at(radial)
    surface = int(road.z)
    var paved: bool = surface >= 0 and not planet.roads[surface].dirt
    var max_speed: float = profile.asphalt_max_mps if paved else (profile.gravel_max_mps if surface >= 0 else profile.offroad_max_mps)
    var forward_speed := velocity.dot(heading)
    var braking := (throttle < -0.01 and forward_speed > 0.55) or (throttle > 0.01 and forward_speed < -0.55)
    var backwards := throttle < -0.01 and not braking
    var u := absf(forward_speed)
    var front_grip := (traction_multiplier(wheel_water.x, u, paved) + traction_multiplier(wheel_water.y, u, paved)) * 0.5
    var rear_grip := (traction_multiplier(wheel_water.z, u, paved) + traction_multiplier(wheel_water.w, u, paved)) * 0.5
    grip_scale = (front_grip + rear_grip) * 0.5
    steer = move_toward(steer, steering, dt * (5.4 if steering != 0.0 else 7.5))
    var dry_grip: float = profile.asphalt_lateral_grip_mps2 if paved else profile.loose_lateral_grip_mps2
    var grip := dry_grip * grip_scale
    # Limit the bicycle model's curvature by available lateral acceleration.
    var max_steer := minf(deg_to_rad(profile.steering_limit_degrees), atan2(grip * profile.wheelbase_m, maxf(1.0, forward_speed * forward_speed)))
    tire_angle = steer * max_steer
    var turn: float = tan(tire_angle) * forward_speed / profile.wheelbase_m * (1.15 if handbrake else 1.0)
    heading = heading.rotated(radial, -turn * dt).normalized()
    var side := heading.cross(radial).normalized()
    var longitudinal := velocity.dot(heading)
    var slip := velocity.dot(side)
    slip = move_toward(slip, 0.0, (profile.handbrake_lateral_grip_mps2 * grip_scale if handbrake else grip) * dt)
    # Reserve part of the tire budget for cornering, leaving the rest for drive or braking.
    var corner_load := minf(0.91, absf(turn * longitudinal) / maxf(0.1, grip))
    var unused_grip := sqrt(1.0 - corner_load * corner_load)
    var longitudinal_grip := grip * unused_grip
    var power_pedal := absf(throttle) if not braking and not handbrake else 0.0
    var axle_torque := powertrain.step(longitudinal, backwards, power_pedal, dt)
    engine_rpm = powertrain.engine_rpm
    gear = powertrain.gear
    var axle_acceleration: float = axle_torque / (profile.mass_kg * profile.wheel_radius_m)
    var before := longitudinal
    abs_active = false
    if braking or handbrake:
        var demand: float = profile.brake_acceleration_mps2 * absf(throttle) if braking else profile.handbrake_acceleration_mps2 * grip_scale
        abs_active = braking and demand > longitudinal_grip
        longitudinal = move_toward(longitudinal, 0.0, minf(demand, longitudinal_grip) * dt)
    else:
        var roll: float = gravity * profile.rolling_resistance * (1.0 if paved else 2.4)
        var aero: float = 0.6125 * profile.drag_area_m2 * longitudinal * longitudinal / profile.mass_kg
        var coast_deceleration: float = absf(powertrain.engine_brake_torque_nm) / (profile.mass_kg * profile.wheel_radius_m)
        longitudinal = move_toward(longitudinal, 0.0, (roll + aero + minf(coast_deceleration, longitudinal_grip)) * dt)
        if power_pedal > 0.01:
            var front_load: float = clampf(profile.front_static_weight_fraction - previous_acceleration * profile.center_of_mass_height_m / (gravity * profile.wheelbase_m), 0.34, 0.75)
            var drive_limit := minf(axle_acceleration, dry_grip * front_grip * unused_grip * front_load)
            var speed_limit: float = -profile.reverse_max_mps if backwards else max_speed
            if absf(longitudinal) < absf(speed_limit):
                longitudinal = move_toward(longitudinal, speed_limit, drive_limit * dt)
        if absf(longitudinal) > 0.45 or power_pedal > 0.01:
            longitudinal -= gravity * body_pitch * dt
        if power_pedal > 0.01 and absf(forward_speed) < 0.60:
            longitudinal = minf(0.0, longitudinal) if backwards else maxf(0.0, longitudinal)
    previous_acceleration = (longitudinal - before) / dt
    velocity = heading * longitudinal + side * slip
    var old := radial
    var target: Vector3 = radial if velocity.length_squared() < 0.000001 else (radial + velocity * dt / (planet.RADIUS + grade_height)).normalized()
    var target_height := _ground(target)
    on_water = target_height < 0.0
    var rise := target_height - grade_height
    if on_water or (surface < 0 and rise > 0.22 + velocity.length() * dt * 0.72):
        velocity = velocity.slide(radial) * maxf(0.0, 1.0 - 8.0 * dt)
        if velocity.length_squared() < 0.025:
            velocity = Vector3.ZERO
    else:
        radial = target
        grade_height = target_height
    var hinge := old.cross(radial)
    if hinge.length_squared() > 0.00000000000001:
        var axis := hinge.normalized()
        var angle := old.angle_to(radial)
        heading = heading.rotated(axis, angle).slide(radial).normalized()
        velocity = velocity.rotated(axis, angle).slide(radial)
    else:
        heading = heading.slide(radial).normalized()
        velocity = velocity.slide(radial)
    speed = velocity.length()
    _update_contacts(dt)
    wheel_roll = fposmod(wheel_roll - velocity.dot(heading) * dt / profile.wheel_radius_m, TAU)
    brake_applied = braking or handbrake

func traction_multiplier(wetness: float, speed_mps: float, paved: bool) -> float:
    var wet := clampf(wetness, 0.0, 1.0)
    var wet_ratio: float = profile.wet_asphalt_grip_ratio if paved else profile.wet_loose_grip_ratio
    var water_film := smoothstep(0.72, 1.0, wet)
    var lift := water_film * smoothstep(profile.standing_water_onset_mps, profile.standing_water_onset_mps + 26.0, speed_mps)
    return lerpf(1.0, wet_ratio, wet) * (1.0 - lift * profile.standing_water_max_loss * (1.0 if paved else 0.45))

func _wetness(d: Vector3) -> float:
    if has_local_water:
        return clampf(planet.tire_water(d), 0.0, 1.0)
    var value: Variant = planet.get("surface_wetness")
    return clampf(value, 0.0, 1.0) if value is float else 0.0

func _ground(d: Vector3) -> float:
    var road: Vector3 = planet.road_at(d)
    if road.z >= 0.0:
        return road.y
    return planet.height(d)

func _update_contacts(dt: float, snap: bool = false) -> void:
    var side := heading.cross(radial).normalized()
    var scale: float = 0.5 / (planet.RADIUS + grade_height)
    var front: Vector3 = heading * (profile.wheelbase_m * scale)
    var front_side: Vector3 = side * (profile.front_track_m * scale)
    var rear_side: Vector3 = side * (profile.rear_track_m * scale)
    var front_left := (radial + front - front_side).normalized()
    var front_right := (radial + front + front_side).normalized()
    var rear_left := (radial - front - rear_side).normalized()
    var rear_right := (radial - front + rear_side).normalized()
    var heights := Vector4(_ground(front_left), _ground(front_right), _ground(rear_left), _ground(rear_right))
    var regional_water: Variant = planet.get("surface_wetness")
    if regional_water is float and regional_water <= 0.0:
        wheel_water = Vector4.ZERO
    else:
        wheel_water = Vector4(_wetness(front_left), _wetness(front_right), _wetness(rear_left), _wetness(rear_right))
    contact_wetness = wheel_water.dot(Vector4.ONE) * 0.25
    var target := heights.dot(Vector4.ONE) * 0.25
    var pitch := clampf((heights.x + heights.y - heights.z - heights.w) * 0.5 / profile.wheelbase_m, -0.63, 0.63)
    var roll := clampf((heights.y - heights.x) * 0.5 / profile.front_track_m + (heights.w - heights.z) * 0.5 / profile.rear_track_m, -0.46, 0.46)
    last_impact_loss_mps = 0.0
    if snap:
        body_support_height = target
        body_pitch = pitch
        body_roll = roll
    else:
        var edge := heights - contact_heights
        var top_edge := maxf(maxf(edge.x, edge.y), maxf(edge.z, edge.w))
        var low_edge := minf(minf(edge.x, edge.y), minf(edge.z, edge.w))
        var edge_sum := edge.dot(Vector4.ONE)
        var edge_rise := top_edge - edge_sum * 0.25
        if speed > 2.0 and edge_rise > profile.rim_impact_threshold_m:
            last_impact_loss_mps = minf(profile.rim_impact_max_loss_mps, (edge_rise - profile.rim_impact_threshold_m) * 0.085 / dt)
            velocity *= maxf(0.0, speed - last_impact_loss_mps) / speed
            speed = velocity.length()
        # Carry sustained grade changes into the support plane while leaving an isolated tire hit to the spring.
        body_support_height += (edge_sum - top_edge - low_edge) * 0.5
        # Exact critically damped integration keeps the sprung body stable at the fixed step.
        var frequency: float = maxf(0.1, profile.suspension_frequency_hz) * TAU
        var offset := body_support_height - target
        var decay := exp(-frequency * dt)
        var curve := body_vertical_mps + frequency * offset
        body_support_height = target + (offset + curve * dt) * decay
        body_vertical_mps = (body_vertical_mps - frequency * curve * dt) * decay
        body_pitch = lerpf(body_pitch, pitch, 1.0 - decay)
        body_roll = lerpf(body_roll, roll, 1.0 - decay)
    contact_heights = heights
    body_heave_m = body_support_height - grade_height
    var axle_offset: float = body_pitch * profile.wheelbase_m * 0.5
    var front_offset: float = body_roll * profile.front_track_m * 0.5
    var rear_offset: float = body_roll * profile.rear_track_m * 0.5
    var plane := Vector4(body_support_height + axle_offset - front_offset, body_support_height + axle_offset + front_offset,
        body_support_height - axle_offset - rear_offset, body_support_height - axle_offset + rear_offset)
    suspension_travel = (heights - plane).clamp(Vector4.ONE * -profile.suspension_droop_m, Vector4.ONE * profile.suspension_compression_m)

func surface_basis() -> Basis:
    var side := heading.cross(radial).normalized()
    var new_forward := (heading + radial * body_pitch).normalized()
    var new_right := (side + radial * body_roll).normalized()
    var normal := new_right.cross(new_forward).normalized()
    return Basis(new_forward.cross(normal), normal, -new_forward).orthonormalized()
