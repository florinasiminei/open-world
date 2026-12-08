extends RigidBody3D

const Powertrain := preload("res://vehicle_powertrain.gd")
const PROFILE := preload("res://vehicle_profile.tres")
const ChassisSetup := preload("res://native/transfagarasan/balea_chassis_setup.gd")
const ContactPatch := preload("res://native/transfagarasan/balea_contact_patch.gd")
const Tire := preload("res://native/transfagarasan/balea_tire.gd")
const DriveAxle := preload("res://native/transfagarasan/balea_drive_axle.gd")
const Steering := preload("res://native/transfagarasan/balea_steering.gd")
const Brakes := preload("res://native/transfagarasan/balea_brakes.gd")
const Stability := preload("res://native/transfagarasan/balea_stability.gd")
const MassProperties := preload("res://native/transfagarasan/balea_mass_properties.gd")
const SurfaceGrip := preload("res://native/transfagarasan/balea_surface_grip.gd")
const TireCondition := preload("res://native/transfagarasan/balea_tire_condition.gd")
const Q3Parts := preload("res://vehicles/q3_parts.gd")
const VehicleMounts := preload("res://vehicles/vehicle_mounts.gd")
const EngineSpec := preload("res://vehicles/engine_spec.gd")
const SuspensionSpec := preload("res://vehicles/suspension_spec.gd")
const WheelSpec := preload("res://vehicles/wheel_spec.gd")
const CorridorWater := preload("res://native/transfagarasan/corridor_water.gd")
const RoadLoad := preload("res://native/transfagarasan/balea_road_load.gd")
const ROAD_LAYER := ContactPatch.ROAD_LAYER
const TERRAIN_LAYER := ContactPatch.TERRAIN_LAYER
const BARRIER_LAYER := 4
const VEHICLE_LAYER := 8
const SUSPENSION_REFERENCE_MASS_KG := 1655.0

class Wheel:
    var anchor := Vector3.ZERO
    var shaft_speed := 0.0
    var knuckle: Node3D
    var hub: Node3D
    var assembly: Node3D
    var tire := Tire.new()
    var brakes := Brakes.new()
    var condition := TireCondition.new()
    var contact: ContactPatch.Contact
    var contact_sample := ContactPatch.Contact.new()
    var forward := Vector3.FORWARD
    var patch_velocity := Vector3.ZERO
    var contact_forward := Vector3.FORWARD
    var contact_side := Vector3.RIGHT
    var contact_velocity := Vector2.ZERO
    var peak_force := 0.0
    var water_depth := 0.0
    var snow_cover := 0.0
    var mud_fraction := 0.0
    var spin := 0.0
    var load := 0.0
    var length := 0.455
    var angle := 0.0
    var ground_point := Vector3.ZERO
    var grounded := false
    var wet_contact := false

var profile: Resource
@export var chassis_setup: ChassisSetup = ChassisSetup.new()
var standard_suspension: ChassisSetup
var engine_spec: EngineSpec
var suspension_spec: SuspensionSpec
var carbon_hood := false
@export var surface_grip: SurfaceGrip = SurfaceGrip.new()
@export var stability_enabled := true
@export var abs_enabled := true
@export var traction_enabled := true
@export var ambient_temperature_c := 15.0
var contact_patch := ContactPatch.new()
var front_drive_fraction := 1.0
var steering_rack := Steering.new()
var wheel_slip_ratios := Vector4.ZERO
var wheel_slip_angles_rad := Vector4.ZERO
var air_velocity_mps := Vector3.ZERO
var air_density_kg_m3 := RoadLoad.STANDARD_DENSITY_KG_M3
var aerodynamic_drag_n := Vector3.ZERO
var wheel_rolling_n := Vector4.ZERO
var wheel_brake_nm := Vector4.ZERO
var brake_front_load_fraction := 0.60
var brake_pressure := 0.0
var parking_brake_travel := 0.0
var lateral_capacity_mps2 := 9.0
var steering_compliance := 0.005
var stability := Stability.new()
var powertrain: Powertrain
var wheels: Array[Wheel] = []
var wheel_set: WheelSpec
var visual_parts: VehicleMounts
var visual_body: Node3D
var left_door_open := false
var front_doors: Dictionary = {}
var brake_lights: Q3Parts.LampEmission
var steering_input := 0.0
var pedal := 0.0
var brake := 0.0
var handbrake := false
var wetness := 0.0
var weather_exposure := 1.0
var road_frost := 0.0
var water_level := 0.0
var water_polygon := PackedVector2Array()
var abs_active := false
var grounded_wheels := 0
var damper_travel := Vector4.ZERO
var wheel_loads := Vector4.ZERO
var axle_torque_nm := Vector2.ZERO
var _unloaded_mass: MassProperties
var _front_axle_z := 0.0
var _rear_axle_z := 0.0
var traction_fraction := 1.0
var tire_temperature_c := Vector4.ONE*15.0
var tire_wear := Vector4.ZERO
var reset_pending := true
var spawn := Transform3D.IDENTITY

func setup(wheel_art: Node3D, transform_on_road: Transform3D, imported_body: Node3D = null,
        initial_wheel_set: WheelSpec = null) -> void:
    name = "Audi Q3 F3"
    profile = PROFILE.duplicate()
    engine_spec = Q3Parts.ENGINE_STANDARD
    engine_spec.install(profile)
    standard_suspension = chassis_setup.duplicate() as ChassisSetup
    suspension_spec = Q3Parts.SUSPENSION_ROAD
    _setup_chassis(AABB(Vector3(-0.85, -0.21, -2.06), Vector3(1.70, 0.49, 4.12)))
    if imported_body != null:
        visual_body = imported_body
        visual_parts = VehicleMounts.new(Q3Parts.body_mounts(imported_body))
        brake_lights = Q3Parts.brake_lights(imported_body)
        imported_body.position.y = -profile.center_of_mass_height_m
        add_child(imported_body)
        print("Q3 Blender body loaded, %d mounts and %d brake light materials." %
            [visual_parts.mounts.size(), brake_lights.materials.size()])
    _setup_wheel_nodes()
    _mount_wheel_set(initial_wheel_set if initial_wheel_set != null else Q3Parts.wheel_set(&"s_line_19"), wheel_art)
    _set_spawn(transform_on_road)

func setup_cad(spec: Resource, draw_body: Node3D, wheel_art: Array[Node3D], wheel_centers: Array[Vector3],
        rolling: WheelSpec, hull: AABB, front_drive: float, transform_on_road: Transform3D,
        ride_hz: Vector2, rebound_ratio: float, body_height_m: float) -> void:
    name = spec.model_name
    profile = spec
    front_drive_fraction = front_drive
    var rate_scale: float = profile.mass_kg / SUSPENSION_REFERENCE_MASS_KG
    chassis_setup.tune_ride(profile.mass_kg, profile.front_static_weight_fraction, ride_hz, rebound_ratio)
    chassis_setup.bump_stop_n_m *= rate_scale
    chassis_setup.bar_front_n_m *= rate_scale * profile.front_roll_stiffness_scale
    chassis_setup.bar_rear_n_m *= rate_scale
    chassis_setup.roll_damper_n_s_m *= rate_scale
    chassis_setup.front_brake_nm *= rate_scale
    chassis_setup.rear_brake_nm *= rate_scale
    chassis_setup.parking_brake_nm *= rate_scale
    visual_body = draw_body
    visual_body.position.y = -profile.center_of_mass_height_m
    add_child(visual_body)
    _setup_chassis(hull, wheel_centers, body_height_m)
    _setup_wheel_nodes(wheel_centers)
    wheel_set = rolling
    for i in range(wheels.size()):
        wheels[i].assembly = wheel_art[i]
        wheels[i].hub.add_child(wheel_art[i])
    _set_spawn(transform_on_road)

func _setup_chassis(hull_bounds: AABB, centers: Array[Vector3] = [], body_height_m: float = 0.0) -> void:
    powertrain = Powertrain.new(profile)
    mass = profile.mass_kg
    center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
    _front_axle_z = -profile.wheelbase_m * 0.5
    _rear_axle_z = profile.wheelbase_m * 0.5
    if not centers.is_empty():
        _front_axle_z = (centers[0].z + centers[1].z) * 0.5
        _rear_axle_z = (centers[2].z + centers[3].z) * 0.5
    var center_z := lerpf(_rear_axle_z, _front_axle_z, profile.front_static_weight_fraction)
    center_of_mass = Vector3(0.0, 0.0, center_z)
    # Approximate the main mass volume from the CAD footprint and axle spacing.
    # This keeps chassis inertia independent of collider margins and bumper overhangs.
    var width: float = minf(hull_bounds.size.x, profile.front_track_m * 1.12)
    var length: float = profile.wheelbase_m * 1.12
    var height: float = profile.center_of_mass_height_m * 1.50
    if body_height_m > 0.0:
        height = lerpf(height, clampf(body_height_m, height, height * 1.65), 0.65)
    var axis_sq := Vector3(width * width, height * height, length * length)
    inertia = Vector3(axis_sq.y + axis_sq.z, axis_sq.x + axis_sq.z, axis_sq.x + axis_sq.y) * (mass / 12.0)
    _unloaded_mass = MassProperties.new(mass, center_of_mass, inertia)
    _configure_body_motion()
    linear_damp_mode = DAMP_MODE_REPLACE
    angular_damp_mode = DAMP_MODE_REPLACE
    linear_damp = 0.0
    angular_damp = 0.23
    can_sleep = false
    continuous_cd = true
    collision_layer = VEHICLE_LAYER
    collision_mask = ROAD_LAYER | TERRAIN_LAYER | BARRIER_LAYER
    var chassis := CollisionShape3D.new()
    var hull := BoxShape3D.new()
    hull.size = hull_bounds.size
    chassis.shape = hull
    chassis.position = hull_bounds.get_center()
    add_child(chassis)

func _setup_wheel_nodes(centers: Array[Vector3] = []) -> void:
    for i in range(4):
        var wheel := Wheel.new()
        var front := i < 2
        var right := i % 2 == 1
        var track: float = profile.front_track_m if front else profile.rear_track_m
        wheel.anchor = Vector3(track * (0.5 if right else -0.5), chassis_setup.cup_above_body_origin_m,
            profile.wheelbase_m * (-0.5 if front else 0.5))
        wheel.length = chassis_setup.free_length_m
        if not centers.is_empty():
            var static_load: float = profile.mass_kg * 9.81 * 0.5 * (profile.front_static_weight_fraction
                if front else 1.0 - profile.front_static_weight_fraction)
            var rate := chassis_setup.spring_front_n_m if front else chassis_setup.spring_rear_n_m
            wheel.length = clampf(chassis_setup.free_length_m - static_load / rate,
                chassis_setup.minimum_length_m, chassis_setup.free_length_m)
            wheel.anchor = centers[i] + Vector3.UP * (wheel.length - profile.center_of_mass_height_m)
        wheel.knuckle = Node3D.new()
        wheel.hub = Node3D.new()
        wheel.knuckle.name = "%s_knuckle" % Q3Parts.WHEEL_MOUNTS[i]
        wheel.hub.name = Q3Parts.WHEEL_MOUNTS[i]
        wheel.condition.temperature_c = ambient_temperature_c
        add_child(wheel.knuckle)
        wheel.knuckle.add_child(wheel.hub)
        wheels.append(wheel)

func _set_spawn(transform_on_road: Transform3D) -> void:
    spawn = transform_on_road
    transform = spawn
    _update_visuals()

func can_change_parts() -> bool:
    return linear_velocity.length_squared() < 0.0625 and absf(pedal) < 0.01

func change_engine(spec: EngineSpec) -> bool:
    if spec == null or not can_change_parts():
        return false
    engine_spec = spec
    engine_spec.install(profile)
    powertrain.reset()
    traction_fraction = 1.0
    return true

func change_suspension(spec: SuspensionSpec) -> bool:
    if spec == null or not can_change_parts():
        return false
    var setup := standard_suspension.duplicate() as ChassisSetup
    spec.install(setup)
    chassis_setup = setup
    _configure_body_motion()
    suspension_spec = spec
    for wheel in wheels:
        wheel.contact = null
        wheel.grounded = false
    return true

func _configure_body_motion() -> void:
    chassis_setup.configure_body_motion(mass, static_front_fraction(), profile.wheelbase_m,
        Vector2(profile.front_track_m, profile.rear_track_m), inertia)

func static_front_fraction() -> float:
    return clampf(inverse_lerp(_rear_axle_z, _front_axle_z, center_of_mass.z), 0.0, 1.0)

func set_payload(load_kg: float, center_local: Vector3, size: Vector3) -> void:
    var loaded := MassProperties.new(_unloaded_mass.mass, _unloaded_mass.center, _unloaded_mass.inertia)
    loaded.add_load(load_kg, center_local, size)
    mass = loaded.mass
    center_of_mass = loaded.center
    inertia = loaded.inertia
    _configure_body_motion()

func change_hood(carbon: bool, replacement: Node3D) -> bool:
    if not change_visual_part(&"hood", replacement):
        return false
    carbon_hood = carbon
    return true

func change_visual_part(slot: StringName, replacement: Node3D) -> bool:
    if not can_change_parts() or visual_parts == null:
        return false
    if not visual_parts.replace_visual(slot, replacement):
        return false
    if slot in [&"liftgate", &"tail_lamp_l", &"tail_lamp_r"]:
        brake_lights = Q3Parts.brake_lights(visual_body)
    return true

func change_wheel_set(spec: WheelSpec, wheel_art: Node3D) -> bool:
    if not can_change_parts():
        return false
    _mount_wheel_set(spec, wheel_art)
    return true

func _mount_wheel_set(spec: WheelSpec, wheel_art: Node3D) -> void:
    var replacements: Array[Node3D] = []
    if wheel_art != null:
        for i in range(wheels.size()):
            var part := wheel_art if i == 0 else wheel_art.duplicate() as Node3D
            part.rotation.y = 0.0 if i % 2 == 1 else PI
            replacements.append(part)
    wheel_set = spec
    profile.wheel_radius_m = spec.radius_m
    profile.wheel_width_m = spec.width_m
    for i in range(wheels.size()):
        var wheel := wheels[i]
        if wheel.assembly != null:
            wheel.hub.remove_child(wheel.assembly)
            wheel.assembly.queue_free()
        wheel.assembly = null if replacements.is_empty() else replacements[i]
        if wheel.assembly != null:
            wheel.hub.add_child(wheel.assembly)
        wheel.tire.reset()
        wheel.condition = TireCondition.new()
        wheel.condition.temperature_c = ambient_temperature_c
        wheel.contact = null
        wheel.grounded = false
        wheel.wet_contact = false
        wheel.spin = 0.0
    traction_fraction = 1.0
    _update_visuals()

func toggle_driver_door() -> bool:
    var mount := visual_parts.get_mount(&"door_fl") if visual_parts != null else null
    if mount == null or not can_change_parts():
        return false
    left_door_open = not left_door_open
    mount.rotation.y = deg_to_rad(-32.0) if left_door_open else 0.0
    return true

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    # Jolt can synchronize a newly added body before its first physics tick.
    if state.step <= 0.0:
        return
    var restarted := reset_pending
    if reset_pending:
        reset_pending = false
        state.transform = spawn
        state.linear_velocity = Vector3.ZERO
        state.angular_velocity = Vector3.ZERO
        powertrain.reset()
        traction_fraction = 1.0
        steering_rack.reset()
        lateral_capacity_mps2 = 9.0
        steering_compliance = 0.005
        brake_front_load_fraction = static_front_fraction()
        brake_pressure = 0.0
        parking_brake_travel = 0.0
        stability.reset()
        for wheel in wheels:
            wheel.tire.reset()
            wheel.brakes.reset()
            wheel.spin = 0.0
            wheel.grounded = false
            wheel.wet_contact = false
            wheel.contact = null
            wheel.length = chassis_setup.free_length_m
            wheel.shaft_speed = 0.0
    var pose := state.transform
    var up := pose.basis.y
    var forward := -pose.basis.z
    var speed := state.linear_velocity.dot(forward)
    var dt := state.step
    var requested := pedal
    var reversing := (requested < -0.01 and speed < 0.65) or (powertrain.gear < 0 and requested <= 0.0 and speed < -0.30)
    var opposite := (requested > 0.01 and speed < -0.65) or (requested < -0.01 and speed > 0.65)
    var braking := maxf(brake, absf(requested) if opposite else 0.0)
    var throttle := absf(requested) if not opposite and braking < 0.05 else 0.0
    var lever_time := chassis_setup.parking_brake_apply_s if handbrake else chassis_setup.parking_brake_release_s
    parking_brake_travel = move_toward(parking_brake_travel, float(handbrake), dt / lever_time)
    var lever_force := parking_brake_travel * lerpf(0.38, 1.0, parking_brake_travel)
    var holding_fraction := 1.0 - smoothstep(0.18, 1.15, state.linear_velocity.slide(up).length())
    var parking_capacity := lerpf(chassis_setup.moving_parking_brake_fraction, 1.0, holding_fraction)
    var parking_torque := chassis_setup.parking_brake_nm * lever_force * parking_capacity
    var ceiling: float = profile.reverse_max_mps if reversing else profile.asphalt_max_mps
    var speed_along_gear := -speed if reversing else speed
    var propulsion_scale := 1.0 - smoothstep(ceiling - 0.80, ceiling, speed_along_gear)
    steering_rack.step(steering_input, speed, deg_to_rad(profile.steering_limit_degrees), dt,
        profile.wheelbase_m, lateral_capacity_mps2, profile.steering_response, steering_compliance)
    abs_active = false
    grounded_wheels = 0
    for i in range(wheels.size()):
        _sample_wheel(state,wheels[i],i,up)
    _couple_suspension(0, true)
    _couple_suspension(2, false)

    var gravity := state.total_gravity.length()
    if grounded_wheels == 4:
        _couple_body_motion(gravity)
    var weight_n := mass * gravity
    var peak_sum := 0.0
    var load_sum := 0.0
    for wheel in wheels:
        _prepare_tire(wheel, weight_n * 0.25)
        peak_sum += wheel.peak_force
        load_sum += wheel.load
    if load_sum > weight_n * 0.30:
        var estimate := clampf(peak_sum / load_sum * gravity * profile.lateral_peak_scale, 2.2, 11.5)
        lateral_capacity_mps2 = lerpf(lateral_capacity_mps2, estimate, 1.0 - exp(-8.0 * dt))
        var front_load := (wheels[0].load + wheels[1].load) / load_sum
        brake_front_load_fraction = lerpf(brake_front_load_fraction, front_load, 1.0 - exp(-16.0 * dt))
        if grounded_wheels == 4:
            var front_rate := (Tire.cornering_stiffness(wheels[0].load, profile.front_cornering_response)
                + Tire.cornering_stiffness(wheels[1].load, profile.front_cornering_response))
            var rear_rate := Tire.cornering_stiffness(wheels[2].load, 1.0) + Tire.cornering_stiffness(wheels[3].load, 1.0)
            var front_fraction := static_front_fraction()
            var front_slip := mass * front_fraction / maxf(front_rate, 1.0)
            var rear_slip := mass * (1.0 - front_fraction) / maxf(rear_rate, 1.0)
            var compliance := clampf(maxf(0.0, front_slip - rear_slip) + front_slip * 0.57, 0.003, 0.010)
            steering_compliance = lerpf(steering_compliance, compliance, 1.0 - exp(-7.0 * dt))

    var support := Vector4(float(wheels[0].grounded),float(wheels[1].grounded),
        float(wheels[2].grounded),float(wheels[3].grounded))
    if stability_enabled and up.y>0.55:
        stability.step(speed,state.linear_velocity.dot(pose.basis.x),state.angular_velocity.dot(up),
            steering_rack.geometric_angle,profile.wheelbase_m,support,parking_brake_travel > 0.04,dt,lateral_capacity_mps2)
    else:
        stability.reset()
    var front_spin := wheels[0].tire.angular_speed + wheels[1].tire.angular_speed
    var rear_spin := wheels[2].tire.angular_speed + wheels[3].tire.angular_speed
    var wheel_speed: float = profile.wheel_radius_m * 0.5 * lerpf(rear_spin, front_spin, front_drive_fraction)
    var coupled_speed := lerpf(speed,clampf(wheel_speed,speed-2.0,speed+2.0),0.70)
    # Wheelspin changes engine load. Gear selection follows the vehicle speed
    # so a briefly unloaded wheel cannot request an early upshift.
    var requested_torque := powertrain.step(speed, reversing, throttle, dt, coupled_speed, speed)
    var low_speed_drive := 1.0 - smoothstep(5.0, 11.0, absf(speed))
    requested_torque *= stability.drive_fraction * propulsion_scale * _update_traction(throttle,
        -1.0 if reversing else 1.0, speed, lever_force, low_speed_drive, dt)
    if reversing:
        requested_torque = -requested_torque
    requested_torque += powertrain.engine_brake_torque_nm
    var powered_front := front_drive_fraction * throttle if not reversing and requested_torque > 0.0 else 0.0
    var steering_reserve := smoothstep(0.032, 0.19, absf(steering_rack.angle)) * powered_front
    var front_reserve := maxf(low_speed_drive, steering_reserve * 0.58)
    axle_torque_nm = _axle_torque(0, requested_torque * front_drive_fraction, front_reserve)
    var rear_torque := Vector2.ZERO
    if front_drive_fraction < 1.0:
        rear_torque = _axle_torque(2, requested_torque * (1.0 - front_drive_fraction), low_speed_drive)
    var total_limit := chassis_setup.front_brake_nm + chassis_setup.rear_brake_nm
    var static_bias := chassis_setup.front_brake_nm / maxf(1.0, total_limit)
    var dynamic_bias := clampf(brake_front_load_fraction + 0.04, 0.51, 0.85)
    var pedal_demand := braking * (1.0 + 0.34 * (1.0 - braking))
    var pressure_rate := 30.0 if pedal_demand > brake_pressure else 40.0
    brake_pressure = pedal_demand if absf(speed) < 0.5 else move_toward(brake_pressure, pedal_demand, pressure_rate * dt)
    var load_bias := smoothstep(1.4, 5.0, absf(speed)) * brake_pressure
    var front_bias := lerpf(static_bias, dynamic_bias, 0.80 * load_bias)
    # Service pressure is symmetric across an axle. ABS and ESP can adjust each corner.
    var front_limit := total_limit * front_bias
    var rear_limit := total_limit * (1.0 - front_bias)
    for i in range(wheels.size()):
        var brake_limit := front_limit if i < 2 else rear_limit
        _apply_wheel(state, wheels[i], i, axle_torque_nm[i] if i < 2 else rear_torque[i - 2],
            brake_pressure, brake_limit, parking_torque if i >= 2 else 0.0, low_speed_drive)
    aerodynamic_drag_n = RoadLoad.drag(state.linear_velocity - air_velocity_mps, profile.drag_area_m2, air_density_kg_m3)
    state.apply_central_force(aerodynamic_drag_n)
    _update_visuals()
    if restarted and is_physics_interpolated_and_enabled():
        reset_physics_interpolation.call_deferred()
    if brake_lights != null:
        brake_lights.set_active(braking > 0.02 or stability.brake_torque.dot(Vector4.ONE)>1.0)

func _update_traction(throttle: float, direction: float, speed: float, parking_lever: float,
        low_speed: float, dt: float) -> float:
    if not traction_enabled or throttle < 0.04 or grounded_wheels < 2:
        traction_fraction = move_toward(traction_fraction, 1.0, 7.0 * dt)
        return 1.0
    var worst_intervention := 0.0
    var weighted_intervention := 0.0
    var driven_grip := 0.0
    for i in range(wheels.size()):
        if (i < 2 and front_drive_fraction <= 0.0) or (i >= 2 and (front_drive_fraction >= 1.0 or parking_lever > 0.18)):
            continue
        var wheel := wheels[i]
        var speed_ref := wheel.contact_velocity.x if wheel.grounded else speed
        var rolling_speed: float = wheel.tire.angular_speed * profile.wheel_radius_m
        var slip := (rolling_speed - speed_ref) / maxf(2.8, maxf(absf(rolling_speed), absf(speed_ref)))
        var target_slip := 0.16
        if wheel.grounded:
            match wheel.contact.surface_id:
                SurfaceGrip.Surface.GRAVEL, SurfaceGrip.Surface.SOIL, SurfaceGrip.Surface.MUD:
                    target_slip = 0.22
            if i < 2:
                # Intervene on front wheelspin earlier only when the front contact is
                # already cornering at speed. The tire's friction budget stays unchanged.
                var cornering := smoothstep(0.025, 0.105, absf(wheel.tire.lateral_slip_angle))
                target_slip *= 1.0 - 0.25 * cornering * smoothstep(22.0, 36.0, absf(speed))
                target_slip += 0.060 * _front_steered_launch(wheel, low_speed)
        var excess := slip * direction - target_slip
        var intervention := smoothstep(0.015, 0.30, excess)
        worst_intervention = maxf(worst_intervention, intervention)
        if wheel.grounded and low_speed > 0.0:
            var axle_share := front_drive_fraction if i < 2 else 1.0 - front_drive_fraction
            var weight := wheel.peak_force * axle_share
            driven_grip += weight
            weighted_intervention += weight * intervention
    # At parking speeds, the other driven tire can still pull through a reversal.
    # A wheel that has little grip contributes proportionally less to the engine cut.
    var supported_intervention := weighted_intervention / driven_grip if driven_grip > 1.0 else worst_intervention
    var target := 1.0 - 0.80 * lerpf(worst_intervention, supported_intervention, low_speed)
    var recovery := lerpf(4.2, 7.0, low_speed)
    traction_fraction = move_toward(traction_fraction, target, dt * (13.0 if target < traction_fraction else recovery))
    return traction_fraction

func _sample_wheel(state: PhysicsDirectBodyState3D, wheel: Wheel, i: int, up: Vector3) -> void:
    var front := i<2
    wheel.angle = steering_rack.at_wheel(profile.wheelbase_m,wheel.anchor.x) if front else 0.0
    var pose := state.transform
    var had_contact := wheel.grounded
    var previous_length := wheel.contact.length if had_contact else 0.0
    var origin := pose*wheel.anchor
    wheel.forward = (-pose.basis.z).rotated(up,-wheel.angle)
    var reachable_length := minf(chassis_setup.free_length_m, wheel.length + chassis_setup.max_extension_mps * state.step)
    wheel.grounded = contact_patch.sample(state.get_space_state(),wheel.contact_sample,origin,up,
        wheel.forward,profile.wheel_radius_m,profile.wheel_width_m,
        chassis_setup.profile_half_chord_m,reachable_length)
    wheel.contact = wheel.contact_sample if wheel.grounded else null
    wheel.load = 0.0
    wheel.wet_contact = false
    if not wheel.grounded:
        wheel.length = reachable_length
        wheel.shaft_speed = 0.0
        return
    grounded_wheels += 1
    wheel.ground_point = wheel.contact.position
    wheel.length = clampf(wheel.contact.length,chassis_setup.minimum_length_m,chassis_setup.free_length_m)
    var arm := wheel.ground_point-pose.origin-state.center_of_mass
    wheel.patch_velocity = state.linear_velocity+state.angular_velocity.cross(arm)
    var normal := wheel.contact.normal
    var compression_speed := -wheel.patch_velocity.dot(normal) / maxf(normal.dot(up), 0.35)
    if had_contact:
        # A change in the winning footprint ray can jump the sampled length near a seam.
        var measured_speed := (previous_length - wheel.contact.length) / state.step
        compression_speed += clampf(measured_speed - compression_speed, -1.0, 1.0) * 0.35
        wheel.shaft_speed = lerpf(wheel.shaft_speed, compression_speed, 1.0 - exp(-55.0 * state.step))
    else:
        wheel.shaft_speed = compression_speed
    var compression := chassis_setup.free_length_m-wheel.length
    var bump := maxf(chassis_setup.minimum_length_m-wheel.contact.length,0.0)
    wheel.load = chassis_setup.spring_force(compression,bump,wheel.shaft_speed,front)

func _front_steered_launch(wheel: Wheel, low_speed: float) -> float:
    if not wheel.grounded or wheel.peak_force <= 0.0:
        return 0.0
    var grip := smoothstep(0.53, 0.87, wheel.peak_force / maxf(wheel.load, 1.0))
    var steered := smoothstep(0.024, 0.15, absf(wheel.angle))
    return low_speed * front_drive_fraction * grip * steered

func _couple_suspension(first: int, front: bool) -> void:
    var left := wheels[first]
    var right := wheels[first+1]
    if left.grounded and right.grounded:
        var load := chassis_setup.axle_loads(Vector2(left.load,right.load),
            Vector2(left.length,right.length),Vector2(left.shaft_speed,right.shaft_speed),front)
        left.load = load.x
        right.load = load.y

func _couple_body_motion(gravity: float) -> void:
    var lengths := Vector4(wheels[0].length, wheels[1].length, wheels[2].length, wheels[3].length)
    var shaft_speeds := Vector4(wheels[0].shaft_speed, wheels[1].shaft_speed, wheels[2].shaft_speed, wheels[3].shaft_speed)
    var loads := Vector4(wheels[0].load, wheels[1].load, wheels[2].load, wheels[3].load)
    var compression := Vector4.ONE * chassis_setup.free_length_m - lengths
    loads = chassis_setup.body_motion_loads(loads, compression, shaft_speeds, gravity)
    for i in range(4):
        wheels[i].load = loads[i]

var corridor_water: CorridorWater
var snow_line_local_m := 1000000.0
var storm_snow := Vector2(0.0, 1000000.0)

func _prepare_tire(wheel: Wheel, reference_load_n: float) -> void:
    wheel.peak_force = 0.0
    wheel.water_depth = 0.0
    wheel.snow_cover = 0.0
    wheel.mud_fraction = 0.0
    if not wheel.grounded:
        return
    var hit := wheel.ground_point
    var normal := wheel.contact.normal
    wheel.contact_forward = wheel.forward.slide(normal).normalized()
    wheel.contact_side = wheel.contact_forward.cross(normal)
    wheel.contact_velocity = Vector2(wheel.patch_velocity.dot(wheel.contact_forward),
        wheel.patch_velocity.dot(wheel.contact_side))
    var local_wetness := wetness * lerpf(0.20, 1.0, weather_exposure)
    var water_depth := 0.0
    if local_wetness > 0.1 and hit.y < water_level and not water_polygon.is_empty():
        wheel.wet_contact = Geometry2D.is_point_in_polygon(Vector2(hit.x, hit.z), water_polygon)
        if wheel.wet_contact:
            water_depth = water_level - hit.y
    if corridor_water != null and wheel.contact.surface_id == SurfaceGrip.Surface.ASPHALT:
        water_depth = maxf(water_depth, corridor_water.depth_at(hit, wetness) * weather_exposure)
    wheel.water_depth = water_depth
    wheel.wet_contact = water_depth > 0.001
    var soft_surface := wheel.contact.surface_id == SurfaceGrip.Surface.SOIL
    wheel.mud_fraction = smoothstep(0.55, 0.94, local_wetness) if soft_surface else 0.0
    var mu := surface_grip.coefficient(wheel.contact.surface_id, local_wetness, water_depth, wheel.contact_velocity.x,
        wheel.load, reference_load_n, profile.standing_water_onset_mps, profile.standing_water_max_loss)
    if wheel.mud_fraction > 0.0:
        var muddy_grip := surface_grip.coefficient(SurfaceGrip.Surface.MUD, local_wetness, 0.0,
            wheel.contact_velocity.x, wheel.load, reference_load_n)
        mu = lerpf(mu, muddy_grip, wheel.mud_fraction)
    if wheel.contact.surface_id == SurfaceGrip.Surface.ASPHALT:
        mu = lerpf(mu, minf(mu, 0.25), road_frost * weather_exposure * 0.75)
    var settled := storm_snow.x * smoothstep(-70.0, 24.0, hit.y - storm_snow.y)
    var snow := maxf(smoothstep(-85.0, 100.0, hit.y - snow_line_local_m), settled) * weather_exposure
    if snow > 0.0:
        var packed := surface_grip.coefficient(SurfaceGrip.Surface.SNOW, local_wetness, 0.0,
            wheel.contact_velocity.x, wheel.load, reference_load_n)
        var cover := 0.74 if wheel.contact.surface_id == SurfaceGrip.Surface.ASPHALT else 0.96
        wheel.snow_cover = cover * snow
        mu = lerpf(mu, packed, wheel.snow_cover)
    wheel.peak_force = mu * wheel.load * wheel.condition.grip_scale(ambient_temperature_c, local_wetness, water_depth)

func _axle_torque(first: int, requested: float, corner_weight: float) -> Vector2:
    var radius: float = profile.wheel_radius_m
    var capacity := Vector2(_longitudinal_reserve(wheels[first], corner_weight),
        _longitudinal_reserve(wheels[first + 1], corner_weight)) * radius
    return DriveAxle.split(requested, capacity, profile.axle_torque_bias_ratio)

func _longitudinal_reserve(wheel: Wheel, corner_weight: float) -> float:
    if corner_weight <= 0.0 or wheel.peak_force <= 0.0:
        return wheel.peak_force
    var lateral_limit := maxf(1.0, wheel.peak_force * profile.lateral_peak_scale)
    var lateral_load := minf(1.0, absf(wheel.tire.forces.y) / lateral_limit)
    var combined_limit := wheel.peak_force * sqrt(1.0 - lateral_load * lateral_load)
    return lerpf(wheel.peak_force, combined_limit, corner_weight)

func _apply_wheel(state: PhysicsDirectBodyState3D, wheel: Wheel, i: int, drive_torque: float,
        braking: float, brake_limit: float, parking_torque: float, low_speed_drive: float) -> void:
    var front := i<2
    var corrective_torque := stability.brake_torque[i]
    var radius: float = profile.wheel_radius_m
    var dt := state.step
    var inertia := wheel_set.inertia_kg_m2
    wheel_rolling_n[i] = 0.0
    if wheel.grounded:
        var velocity := wheel.contact_velocity
        var brake_torque := wheel.brakes.torque(braking,brake_limit,parking_torque,corrective_torque,
            velocity.x,wheel.tire.longitudinal_slip,wheel.peak_force,radius,true,
            maxf(0.0, -drive_torque * signf(velocity.x)), wheel.tire.forces.y, dt, abs_enabled)
        if traction_enabled and braking < 0.02 and parking_torque < 1.0 and absf(pedal) >= 0.04 and low_speed_drive > 0.0:
            var rolling_speed := wheel.tire.angular_speed * radius
            var direction := signf(pedal)
            var slip_speed := (rolling_speed - velocity.x) * direction
            var launch := _front_steered_launch(wheel, low_speed_drive) if front and direction > 0.0 else 0.0
            var allowed_slip := (0.20 + 0.075 * launch) * maxf(2.8, absf(velocity.x))
            var correction := maxf(0.0, slip_speed - allowed_slip) * inertia / (radius * 0.095)
            # Use only part of the torque driving this wheel. No extra service
            # brake demand is introduced at the contact patch.
            brake_torque += minf(correction, maxf(0.0, drive_torque * direction) * lerpf(0.72, 0.42, launch)) * low_speed_drive
        wheel_brake_nm[i] = brake_torque
        var cornering: float = profile.front_cornering_response if front else 1.0
        var drive_priority := 0.0
        if front and drive_torque > 0.0 and pedal > 0.0 and braking < 0.02:
            var rolling_slip := absf(wheel.tire.longitudinal_slip)
            var stable_grip := (1.0 - smoothstep(0.16, 0.42, rolling_slip)) * smoothstep(0.25, 0.72,
                wheel.peak_force / maxf(wheel.load, 1.0))
            drive_priority = front_drive_fraction * stable_grip * smoothstep(0.02, 0.23, absf(wheel.angle)) \
                * smoothstep(22.0, 245.0, drive_torque) * lerpf(0.48, 0.75, low_speed_drive)
        wheel.tire.step(velocity, drive_torque, brake_torque, wheel.peak_force, wheel.load, radius, inertia, dt,
            cornering, profile.lateral_peak_scale, drive_priority)
        wheel.condition.advance(dt,ambient_temperature_c,velocity.length(),wheel.load,
            wheel.tire.slip_power_w,1.0 if wheel.wet_contact else wetness)
        var rolling_multiplier := lerpf(surface_grip.rolling_multiplier(wheel.contact.surface_id),
            surface_grip.rolling_multiplier(SurfaceGrip.Surface.MUD), wheel.mud_fraction)
        rolling_multiplier = lerpf(rolling_multiplier, surface_grip.rolling_multiplier(SurfaceGrip.Surface.SNOW), wheel.snow_cover)
        var rolling_coefficient: float = profile.rolling_resistance * rolling_multiplier
        var rolling_force := RoadLoad.rolling(velocity.x, wheel.load, rolling_coefficient)
        wheel_rolling_n[i] = rolling_force
        var force := wheel.contact.normal * wheel.load + wheel.contact_forward * (wheel.tire.forces.x - rolling_force) \
            + wheel.contact_side * wheel.tire.forces.y
        state.apply_force(force, wheel.ground_point - state.transform.origin)
        abs_active = abs_active or wheel.brakes.abs_active
    else:
        var brake_torque := wheel.brakes.torque(braking,brake_limit,parking_torque,0.0,
            0.0,0.0,0.0,radius,false)
        wheel_brake_nm[i] = brake_torque
        wheel.tire.step(Vector2.ZERO,drive_torque,brake_torque,0.0,0.0,radius,inertia,dt)
        wheel.condition.advance(dt,ambient_temperature_c,state.linear_velocity.length(),0.0,0.0,0.0)
    wheel.spin = wrapf(wheel.spin-wheel.tire.angular_speed*dt,-PI,PI)
    damper_travel[i] = chassis_setup.free_length_m-wheel.length
    wheel_loads[i] = wheel.load
    tire_temperature_c[i] = wheel.condition.temperature_c
    tire_wear[i] = wheel.condition.wear
    wheel_slip_ratios[i] = wheel.tire.longitudinal_slip
    wheel_slip_angles_rad[i] = wheel.tire.lateral_slip_angle

func _update_visuals() -> void:
    for wheel in wheels:
        wheel.knuckle.position = wheel.anchor - Vector3.UP*wheel.length
        wheel.knuckle.rotation.y = -wheel.angle
        wheel.hub.rotation.x = wheel.spin
