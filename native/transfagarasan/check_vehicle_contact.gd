extends SceneTree

const Cad := preload("res://native/vehicles/vehicle4em/cad_drive_vehicle.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const Tire := preload("res://native/transfagarasan/balea_tire.gd")
const RoadLoad := preload("res://native/transfagarasan/balea_road_load.gd")
const Grip := preload("res://native/transfagarasan/balea_surface_grip.gd")
const Brakes := preload("res://native/transfagarasan/balea_brakes.gd")
const Axle := preload("res://native/transfagarasan/balea_drive_axle.gd")
const Suspension := preload("res://native/transfagarasan/balea_chassis_setup.gd")
const Stability := preload("res://native/transfagarasan/balea_stability.gd")
const ChaseCamera := preload("res://native/transfagarasan/balea_chase_camera.gd")
const InputRamp := preload("res://native/transfagarasan/balea_input_ramp.gd")
const Powertrain := preload("res://vehicle_powertrain.gd")
const Profile := preload("res://vehicle_profile.gd")
const DT := 1.0 / 120.0
const ENTRY_SPEED := 15.0

var failures := 0

func _initialize() -> void:
    call_deferred("_verify")

func _check(condition: bool, label: String) -> void:
    print(("PASS " if condition else "FAIL ") + label)
    if not condition:
        failures += 1

func _frames(count: int) -> void:
    for i in range(count):
        await physics_frame

func _check_powered_steered_contact() -> void:
    var demand := Vector2(3700.0, -3150.0)
    var tire := Tire.new()
    var baseline := tire._combined_force(demand, 3900.0)
    var adjusted := tire._combined_force(demand, 3900.0, 0.62)
    var heading := Vector3.FORWARD.rotated(Vector3.UP, -0.25)
    var lateral_thrust := (heading * adjusted.x).dot(Vector3.RIGHT)
    _check(adjusted.length() <= 3900.001 and absf(adjusted.y) > absf(baseline.y) * 1.10
        and adjusted.x > 2000.0 and lateral_thrust > 500.0,
        "Powered FWD contact · lateral tire force %.0f → %.0f N, steered drive contribution %.0f N, within 3900 N ellipse"
        % [absf(baseline.y), absf(adjusted.y), lateral_thrust])

func _verify() -> void:
    _check_single_tire()
    _check_powered_steered_contact()
    _check_surface_forces()
    _check_abs_pressure()
    _check_driveline_torque()
    _check_shift_selection()
    _check_stability_recovery()
    _check_damper_curve()
    var floor_body := StaticBody3D.new()
    floor_body.collision_layer = Car.ROAD_LAYER
    var collider := CollisionShape3D.new()
    var floor_box := BoxShape3D.new()
    floor_box.size = Vector3(100.0, 0.4, 260.0)
    collider.shape = floor_box
    collider.position.y = -0.2
    floor_body.add_child(collider)
    root.add_child(floor_body)
    for index in range(Cad.CARS.size()):
        var car := Cad.make_car(index, Transform3D.IDENTITY)
        if car == null:
            _check(false, "Vehicle %d loads" % index)
            continue
        root.add_child(car)
        car.profile.overrun_drag_nm_at_2500 = 0.0
        await _prepare(car)
        var resting_pitch := asin(-car.global_basis.z.y)
        var resting_roll := asin(car.global_basis.x.y)
        var resting_front := _front_load_fraction(car.wheel_loads)
        var supported_n := car.wheel_loads.dot(Vector4.ONE)
        _check(car.mass == float(Cad.CARS[index].mass) and absf(supported_n / (car.mass * 9.81) - 1.0) < 0.065
            and absf(resting_front - float(Cad.CARS[index].front_weight)) < 0.027,
            "%s · %.0f kg in Jolt, %.0f N across the tires · front %.1f%%"
            % [car.name, car.mass, supported_n, resting_front * 100.0])
        car.pedal = 0.75
        await _frames(105)
        var accelerating := car.linear_velocity.dot(-car.global_basis.z)
        var drive_slip := _driven_slip(car)
        var drive_load := _front_load_fraction(car.wheel_loads)
        var acceleration_pitch := rad_to_deg(asin(-car.global_basis.z.y) - resting_pitch)
        var supports := car.grounded_wheels == 4
        await _prepare(car)
        car.brake = 1.0
        await _frames(84)
        var decelerating := car.linear_velocity.dot(-car.global_basis.z)
        var brake_slip := _minimum(car.wheel_slip_ratios)
        var brake_load := _front_load_fraction(car.wheel_loads)
        var braking_pitch := rad_to_deg(asin(-car.global_basis.z.y) - resting_pitch)
        supports = supports and car.grounded_wheels == 4
        await _prepare(car)
        car.steering_input = 0.55
        await _frames(90)
        var yaw := car.angular_velocity.y
        var slip_angle := absf(car.wheel_slip_angles_rad.x)
        var outside_left := (car.wheel_loads.x + car.wheel_loads.z) / car.wheel_loads.dot(Vector4.ONE)
        var corner_roll := rad_to_deg(asin(car.global_basis.x.y) - resting_roll)
        supports = supports and car.grounded_wheels == 4
        await _prepare(car)
        car.steering_input = 0.55
        car.brake = 0.65
        await _frames(55)
        var combined_speed := car.linear_velocity.dot(-car.global_basis.z)
        var combined_supported := car.grounded_wheels == 4 and car.angular_velocity.y < -0.07
        var combined_slip := _minimum(car.wheel_slip_ratios) < -0.015 and absf(car.wheel_slip_angles_rad.x) > 0.012
        _check(supports and accelerating > ENTRY_SPEED + 0.25 and drive_slip > 0.001
            and decelerating < ENTRY_SPEED - 2.0 and brake_slip < -0.015
            and yaw < -0.07 and slip_angle > 0.012 and combined_supported and combined_slip
            and combined_speed < ENTRY_SPEED - 1.0,
            "%s · speed under power %.2f m/s (κ %+0.3f), braking %.2f m/s (κ %+0.3f), right yaw %+.2f rad/s (front |α| %.1f°), combined %.2f m/s"
            % [car.name, accelerating, drive_slip, decelerating, brake_slip, yaw, rad_to_deg(slip_angle), combined_speed])
        _check(drive_load < resting_front - 0.01 and brake_load > resting_front + 0.045 and outside_left > 0.54,
            "%s · front mass fraction %.1f%% steady, %.1f%% accelerating, %.1f%% braking, left load %.1f%% right turn"
            % [car.name, resting_front * 100.0, drive_load * 100.0, brake_load * 100.0, outside_left * 100.0])
        _check(acceleration_pitch > 0.2 and braking_pitch < -1.0 and braking_pitch > -6.0
            and corner_roll > 0.5 and corner_roll < 8.0,
            "%s · body pitch on power %+.2f°, braking %+.2f°, roll right turn %.2f° outward"
            % [car.name, acceleration_pitch, braking_pitch, corner_roll])
        await _check_resistance(car, floor_body)
        await _check_single_wheel_bump(car)
        await _check_body_settling(car)
        await _check_powered_turn(car)
        await _check_powered_slalom(car)
        await _check_low_speed_slalom(car)
        await _check_high_speed_rotation(car)
        await _check_asphalt_roll(car)
        await _check_two_road_edges(car)
        if index == 1:
            await _check_chase_camera(car)
        await _check_split_braking(car)
        await _check_inertia(car)
        car.queue_free()
        await _frames(2)
    quit(0 if failures == 0 else 1)

func _prepare(car: Car, speed: float = ENTRY_SPEED) -> void:
    car.reset_pending = true
    car.brake = 1.0
    car.pedal = 0.0
    car.steering_input = 0.0
    await _frames(125)
    car.brake = 0.0
    car.linear_velocity = Vector3.FORWARD * speed
    car.powertrain.gear = 2
    for wheel in car.wheels:
        wheel.tire.angular_speed = speed / car.profile.wheel_radius_m

func _check_driveline_torque() -> void:
    var capacity := Vector2(70.0, 840.0)
    var open := Axle.split(700.0, capacity, 1.0)
    var biased := Axle.split(700.0, capacity, 1.5)
    var reverse := Axle.split(-700.0, capacity, 1.5)
    _check(open.is_equal_approx(Vector2(350.0, 350.0)) and is_equal_approx(biased.x + biased.y, 700.0)
        and biased.y > biased.x and biased.y <= biased.x * 1.5001 and reverse.is_equal_approx(-biased),
        "Differential conserves shaft torque in both directions and respects the mechanical bias")
    var brakes := Brakes.new()
    var parking := brakes.torque(0.0, 1200.0, 300.0, 0.0, 10.0, -0.5, 3500.0, 0.32, true)
    var combined := brakes.torque(0.5, 1200.0, 300.0, 0.0, 0.0, 0.0, 3500.0, 0.32, true)
    _check(is_equal_approx(parking, 300.0) and is_equal_approx(combined, 900.0),
        "Parking torque remains independent of ABS and adds to service torque")

func _check_shift_selection() -> void:
    var profile := Profile.new()
    var unit := Powertrain.new(profile)
    var threshold := profile.full_load_upshift_rpm * profile.wheel_radius_m / (profile.overall_ratios[0]
        * Powertrain.RAD_PER_SEC_TO_RPM)
    unit.step(threshold * 0.8, false, 1.0, DT, threshold * 1.18, threshold * 0.8)
    var holds := unit.gear == 1
    unit.step(threshold * 1.02, false, 1.0, DT, threshold * 1.02, threshold * 1.02)
    _check(holds and unit.gear == 2, "Transmission ignores a wheelspin spike and upshifts at road speed")

func _check_resistance(car: Car, floor_body: StaticBody3D) -> void:
    var losses := Vector2.ZERO
    var rolling := Vector2.ZERO
    for i in range(2):
        var surface := Grip.Surface.ASPHALT if i == 0 else Grip.Surface.GRAVEL
        floor_body.set_meta(Grip.COLLIDER_TAG, surface)
        await _prepare(car)
        car.brake_pressure = 0.0
        for wheel in car.wheels:
            wheel.brakes.reset()
        await _frames(35)
        losses[i] = ENTRY_SPEED - car.linear_velocity.length()
        rolling[i] = car.wheel_rolling_n.dot(Vector4.ONE)
    floor_body.remove_meta(Grip.COLLIDER_TAG)
    await _prepare(car, 30.0)
    await _frames(2)
    var drag_n := car.aerodynamic_drag_n.length()
    var ideal: float = 0.5 * RoadLoad.STANDARD_DENSITY_KG_M3 * car.profile.drag_area_m2 * 900.0
    _check(rolling.x > 40.0 and rolling.y > rolling.x * 1.45 and losses.y > losses.x
        and absf(drag_n / ideal - 1.0) < 0.05,
        "%s · coast %.3f/%.3f m/s loss, rolling %.0f/%.0f N (asphalt/gravel), drag at 30 m/s %.0f N"
        % [car.name, losses.x, losses.y, rolling.x, rolling.y, drag_n])

func _check_single_wheel_bump(car: Car) -> void:
    await _prepare(car, 0.0)
    car.brake = 1.0
    var initial := car.damper_travel
    var position := car.wheels[0].ground_point
    var bump := StaticBody3D.new()
    bump.collision_layer = Car.TERRAIN_LAYER
    var collider := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(0.62, 0.075, 0.62)
    collider.shape = box
    bump.add_child(collider)
    bump.position = position + Vector3.UP * 0.0275
    root.add_child(bump)
    await _frames(3)
    var change := car.damper_travel - initial
    _check(change.x > 0.035 and absf(change.y) < change.x * 0.45 and absf(change.z) < change.x * 0.45
        and car.wheels[0].contact.surface_id == Grip.Surface.SOIL,
        "%s · 65 mm obstacle under FL, travel +%.1f mm FL, %+.1f mm FR, %+.1f mm RL"
        % [car.name, change.x * 1000.0, change.y * 1000.0, change.z * 1000.0])
    bump.queue_free()
    await _frames(2)

func _check_body_settling(car: Car) -> void:
    await _prepare(car, 0.0)
    car.brake = 1.0
    var rest_height := car.global_position.y
    var rest_roll := car.global_basis.x.y
    car.apply_central_impulse(Vector3.DOWN * car.mass * 0.75)
    car.apply_torque_impulse(Vector3.BACK * car.inertia.z * 0.60)
    var compression := 0.0
    var overshoot := 0.0
    var roll := 0.0
    var tail := 0.0
    for frame in range(150):
        await physics_frame
        var height := car.global_position.y - rest_height
        compression = maxf(compression, -height)
        overshoot = maxf(overshoot, height)
        roll = maxf(roll, absf(car.global_basis.x.y - rest_roll))
        if frame >= 120:
            tail = maxf(tail, absf(height))
    _check(compression > 0.025 and compression < 0.095 and overshoot > 0.0005
        and overshoot < compression * 0.35 and roll > 0.004 and roll < 0.07 and tail < 0.006,
        "%s · body compression %.1f mm, rebound %.1f mm, peak roll %.2f°, residual after 1 s %.1f mm"
        % [car.name, compression * 1000.0, overshoot * 1000.0, rad_to_deg(asin(roll)), tail * 1000.0])

func _check_powered_turn(car: Car) -> void:
    await _prepare(car, 17.0)
    car.pedal = 1.0
    car.steering_input = 1.0
    var low_speed := 17.0
    var peak_esp_brake := 0.0
    var min_drive := 1.0
    var min_traction := 1.0
    for frame in range(120):
        await physics_frame
        low_speed = minf(low_speed, car.linear_velocity.slide(Vector3.UP).length())
        peak_esp_brake = maxf(peak_esp_brake, car.stability.brake_torque.dot(Vector4.ONE))
        min_drive = minf(min_drive, car.stability.drive_fraction)
        min_traction = minf(min_traction, car.traction_fraction)
    var speed := car.linear_velocity.slide(Vector3.UP).length()
    _check(low_speed > 16.4 and speed > 17.10 and car.angular_velocity.y < -0.22,
        "%s · full power right turn: minimum/end %.2f/%.2f m/s; ESP peak brake %.0f Nm, min ESP %.0f%%, min TCS %.0f%%"
        % [car.name, low_speed, speed, peak_esp_brake, min_drive * 100.0, min_traction * 100.0])

func _check_asphalt_roll(car: Car) -> void:
    await _prepare(car, 22.0)
    var peak_roll := 0.0
    var peak_slip := 0.0
    var contacts := 4
    for input in [1.0, -1.0, 0.0]:
        car.steering_input = input
        for frame in range(120):
            await physics_frame
            peak_roll = maxf(peak_roll, absf(car.global_basis.x.y))
            contacts = mini(contacts, car.grounded_wheels)
            for wheel in range(4):
                peak_slip = maxf(peak_slip, absf(car.wheel_slip_angles_rad[wheel]))
    var roll_degrees := rad_to_deg(asin(clampf(peak_roll, 0.0, 1.0)))
    _check(contacts >= 3 and roll_degrees > 0.6 and roll_degrees < 14.0 and rad_to_deg(peak_slip) > 2.0,
        "%s · reversal on dry asphalt: roll %.1f°, tire slip %.1f°, %d contacts minimum"
        % [car.name, roll_degrees, rad_to_deg(peak_slip), contacts])

func _check_powered_slalom(car: Car) -> void:
    const ENTRY := 22.0
    await _prepare(car, ENTRY)
    car.pedal = 1.0
    var low_speed := ENTRY
    var peak_esp_brake := 0.0
    var min_esp := 1.0
    var min_tcs := 1.0
    for direction: float in [1.0, -1.0, 1.0, -1.0, 1.0, -1.0]:
        car.steering_input = direction * 0.90
        for frame in range(52):
            await physics_frame
            low_speed = minf(low_speed, car.linear_velocity.slide(Vector3.UP).length())
            peak_esp_brake = maxf(peak_esp_brake, car.stability.brake_torque.dot(Vector4.ONE))
            min_esp = minf(min_esp, car.stability.drive_fraction)
            min_tcs = minf(min_tcs, car.traction_fraction)
    var speed := car.linear_velocity.slide(Vector3.UP).length()
    _check(low_speed >= ENTRY - 0.5 and speed > ENTRY and peak_esp_brake < 450.0 and min_esp > 0.72,
        "%s · powered slalom: %.2f -> %.2f m/s (min %.2f), ESP %.0f Nm / %.0f%% torque, TCS %.0f%%"
        % [car.name, ENTRY, speed, low_speed, peak_esp_brake, min_esp * 100.0, min_tcs * 100.0])

func _check_stability_recovery() -> void:
    var stability := Stability.new()
    for frame in range(40):
        stability.step(20.0, 6.2, -1.05, -0.025, 2.60, Vector4.ONE, false, DT, 8.0)
    _check(stability.brake_torque.x > 400.0 and stability.drive_fraction < 0.80,
        "ESP still corrects a high-sideslip skid under opposite steering · %.0f Nm / %.0f%% torque"
        % [stability.brake_torque.x, stability.drive_fraction * 100.0])

func _check_low_speed_slalom(car: Car) -> void:
    const ENTRY := 3.0
    await _prepare(car, ENTRY)
    car.powertrain.gear = 1
    var throttle := InputRamp.new()
    var steering := InputRamp.new()
    var mean_traction := 0.0
    var peak_steering := 0.0
    for frame in range(360):
        var direction := 1.0 if frame % 60 < 30 else -1.0
        car.pedal = throttle.update(1.0, 0.50, 0.21, DT)
        car.steering_input = steering.update(direction, 0.32, 0.23, DT)
        await physics_frame
        mean_traction += car.traction_fraction / 360.0
        peak_steering = maxf(peak_steering, absf(car.steering_rack.angle))
    var exit_speed := car.linear_velocity.slide(Vector3.UP).length()
    _check(exit_speed > ENTRY + 3.0 and mean_traction > 0.60 and peak_steering > 0.20,
        "%s · low speed slalom %.2f -> %.2f m/s; mean TCS %.0f%%; peak steering %.1f°"
        % [car.name, ENTRY, exit_speed, mean_traction * 100.0, rad_to_deg(peak_steering)])

func _check_high_speed_rotation(car: Car) -> void:
    var dry_yaw := 0.0
    var frost_yaw := 0.0
    var contact_count := 4
    for frost: float in [0.0, 1.0]:
        car.road_frost = frost
        await _prepare(car, 30.0)
        car.steering_input = 0.58
        for frame in range(90):
            await physics_frame
            contact_count = mini(contact_count, car.grounded_wheels)
        var yaw_rate := -car.angular_velocity.y
        if frost > 0.0:
            frost_yaw = yaw_rate
        else:
            dry_yaw = yaw_rate
    car.road_frost = 0.0
    _check(contact_count >= 3 and dry_yaw > 0.09 and frost_yaw > 0.035 and frost_yaw < dry_yaw,
        "%s · initial 108 km/h: yaw %.3f rad/s dry, %.3f rad/s frost, %d contacts minimum"
        % [car.name, dry_yaw, frost_yaw, contact_count])

func _check_damper_curve() -> void:
    var suspension := Suspension.new()
    suspension.tune_ride(2200.0, 0.52, Vector2(1.36, 1.46), 0.80)
    var rest := suspension.spring_force(0.13, 0.0, 0.0, true)
    var bump := suspension.spring_force(0.13, 0.0, 0.30, true) - rest
    var sharp_bump := suspension.spring_force(0.13, 0.0, 1.20, true) - rest
    var rebound := rest - suspension.spring_force(0.13, 0.0, -0.30, true)
    var near_stop := suspension.free_length_m - suspension.minimum_length_m - 0.01
    var stop_force := suspension.spring_force(near_stop, 0.0, 0.0, true) - suspension.spring_front_n_m * near_stop
    _check(bump > 0.0 and rebound > bump and sharp_bump > bump and sharp_bump < 3.0 * bump
        and stop_force > 0.0,
        "Damper curve · at 0.30 m/s bump %.0f N, rebound %.0f N; at 1.20 m/s bump %.0f N; progressive stop +%.0f N"
        % [bump, rebound, sharp_bump, stop_force])

func _check_two_road_edges(car: Car) -> void:
    var edges := StaticBody3D.new()
    edges.collision_layer = Car.ROAD_LAYER
    for i in range(2):
        var face := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = Vector3(1.0, 0.095 + 0.025 * i, 1.0)
        face.shape = box
        var side := -1.0 if i == 0 else 1.0
        face.position = Vector3(0.5 * float(car.profile.front_track_m) * side, box.size.y * 0.5, -4.5 - 4.0 * i)
        edges.add_child(face)
    root.add_child(edges)
    await _prepare(car, 9.0)
    var previous := Vector2(car.wheels[0].length, car.wheels[1].length)
    var max_step := 0.0
    var lost := Vector2i.ZERO
    var invalid_air_load := false
    var peak_load := Vector2.ZERO
    for frame in range(180):
        await physics_frame
        for side in range(2):
            var wheel := car.wheels[side]
            max_step = maxf(max_step, wheel.length - previous[side])
            previous[side] = wheel.length
            peak_load[side] = maxf(peak_load[side], wheel.load)
            if not wheel.grounded:
                lost[side] += 1
                invalid_air_load = invalid_air_load or wheel.load > 0.0 or not wheel.tire.forces.is_zero_approx()
    var settled := car.grounded_wheels == 4 and car.global_position.z < -10.0
    _check(settled and not invalid_air_load and lost.x > 0 and lost.y > 0
        and max_step <= car.chassis_setup.max_extension_mps * DT + 0.0001,
        "%s · two alternating road edges: airborne FL/FR %d/%d ticks, front peaks %.0f/%.0f N, max extension %.1f mm/tick"
        % [car.name, lost.x, lost.y, peak_load.x, peak_load.y, max_step * 1000.0])
    edges.queue_free()
    await _frames(2)

func _check_chase_camera(car: Car) -> void:
    await _prepare(car, 0.0)
    var camera := Camera3D.new()
    root.add_child(camera)
    var chase := ChaseCamera.new()
    var pose := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0, 0.0))
    chase.update(camera, car, pose, DT, true, 0, false)
    var resting_view := camera.global_basis
    var resting_position := camera.global_position
    chase.orbit(Vector2.RIGHT)
    chase.update(camera, car, pose, DT, false, 0, false)
    var first_rotation := resting_view.get_rotation_quaternion().angle_to(camera.global_basis.get_rotation_quaternion())
    _check(first_rotation < deg_to_rad(0.10) and camera.global_position.distance_to(resting_position) < 0.01,
        "Chase camera · first mouse pixel %.3f° and %.1f mm"
        % [rad_to_deg(first_rotation), camera.global_position.distance_to(resting_position) * 1000.0])
    chase.reset_orbit()
    chase.update(camera, car, pose, DT, true, 0, false)
    var neutral := camera.position.y
    chase.orbit(Vector2(0, -300))
    chase.update(camera, car, pose, DT, true, 0, false)
    var low_lens := camera.position.y
    var low_distance := camera.position.z
    _check(low_lens >= 0.32 and low_lens <= 0.48 and low_distance >= 3.2 and absf(camera.fov - 59.0) < 0.01,
        "Ground-level camera · %.2f m above road, %.2f m behind origin, %.1f° FOV"
        % [low_lens, low_distance, camera.fov])
    chase.reset_orbit()
    chase.update(camera, car, pose, DT, true, 0, false)
    var max_motion := 0.0
    for frame in range(120):
        pose.origin.y = 1.0 + 0.10 * sin(TAU * 6.0 * DT * frame)
        chase.update(camera, car, pose, DT, false, 0, false)
        max_motion = maxf(max_motion, absf(camera.position.y - neutral))
    var wall := StaticBody3D.new()
    wall.collision_layer = Car.BARRIER_LAYER
    var collider := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(4.0, 6.0, 0.30)
    collider.shape = box
    wall.add_child(collider)
    wall.position = Vector3(0.0, 3.0, 2.5)
    root.add_child(wall)
    await _frames(2)
    pose.origin.y = 1.0
    chase.update(camera, car, pose, DT, false, 0, false)
    var blocked := camera.position.z
    wall.queue_free()
    await _frames(2)
    chase.update(camera, car, pose, DT, false, 0, false)
    var first_recovery := camera.position.z
    for frame in range(120):
        chase.update(camera, car, pose, DT, false, 0, false)
    _check(max_motion < 0.035 and blocked > 0.5 and blocked < 2.25
        and first_recovery > blocked and first_recovery - blocked < 0.25 and camera.position.z > 5.0,
        "Chase camera · 100 mm vertical input, %.1f mm movement; obstacle at 2.5 m, camera %.2f m then %.2f m after clearing"
        % [max_motion * 1000.0, blocked, camera.position.z])
    car.linear_velocity = Vector3.FORWARD * 17.0
    chase.update(camera, car, pose, DT, true, 0, false)
    var before_yaw := _horizontal_camera_yaw(camera)
    car.steering_rack.angle = 0.24
    car.linear_velocity = Vector3.FORWARD.rotated(Vector3.UP, -0.18) * 17.0
    for frame in range(10):
        chase.update(camera, car, pose, DT, false, 0, false)
    var input_lead := _horizontal_camera_yaw(camera) - before_yaw
    pose.basis = Basis(Vector3.UP, -0.32)
    chase.update(camera, car, pose, DT, false, 0, false)
    var first_yaw := _horizontal_camera_yaw(camera) - before_yaw
    for frame in range(24):
        chase.update(camera, car, pose, DT, false, 0, false)
    var followed_yaw := _horizontal_camera_yaw(camera) - before_yaw
    var boom_yaw := -atan2(camera.position.x, camera.position.z)
    _check(absf(input_lead) < 0.0001 and first_yaw > 0.0 and first_yaw < 0.015
        and followed_yaw > 0.06 and followed_yaw < boom_yaw and boom_yaw > 0.08 and boom_yaw < 0.15,
        "Chase camera · yaw before chassis %.2f°, first frame %.2f°, after 0.2 s %.2f° lens / %.2f° boom for a chassis step of %.2f°"
        % [rad_to_deg(input_lead), rad_to_deg(first_yaw), rad_to_deg(followed_yaw), rad_to_deg(boom_yaw), rad_to_deg(0.32)])
    pose = Transform3D(Basis.IDENTITY, Vector3.UP * 30.0)
    car.linear_velocity = Vector3.ZERO
    chase.reset_orbit()
    chase.update(camera, car, pose, DT, true, ChaseCamera.View.CHASE, false)
    var center := pose.origin + Vector3.UP * 0.78
    var radius := camera.position.distance_to(center)
    var radius_error := 0.0
    var motion_step := 0.0
    for frame in range(160):
        chase.orbit(Vector2(12.0, sin(float(frame) * 0.09) * 2.0))
        var before := camera.position
        chase.update(camera, car, pose, DT, false, ChaseCamera.View.CHASE, false)
        radius_error = maxf(radius_error, absf(camera.position.distance_to(center) - radius))
        motion_step = maxf(motion_step, camera.position.distance_to(before))
    _check(radius_error < 0.001 and motion_step < 0.27,
        "Free orbit · complete turn radius error %.4f m, maximum one-tick travel %.3f m" % [radius_error, motion_step])
    for frame in range(48):
        chase.update(camera, car, pose, DT, false, ChaseCamera.View.CHASE, false)
    var orbit := camera.position
    pose.basis = Basis(Vector3.UP, 0.70)
    for frame in range(48):
        chase.update(camera, car, pose, DT, false, ChaseCamera.View.CHASE, false)
    _check(camera.position.distance_to(orbit) < 0.002, "Free orbit · chassis rotation keeps the manual world angle")
    car.linear_velocity = -pose.basis.z * 17.0
    for frame in range(445):
        chase.update(camera, car, pose, DT, false, ChaseCamera.View.CHASE, false)
    var returning := (camera.position - center).slide(Vector3.UP).normalized()
    _check(returning.angle_to(pose.basis.z) < 0.025, "Free orbit · recenters smoothly once moving")
    car.linear_velocity = Vector3.ZERO
    chase.reset_orbit()
    chase.update(camera, car, pose, DT, true, ChaseCamera.View.HOOD, false)
    var hood_eye := camera.position
    var hood_forward := -camera.basis.z
    chase.orbit(Vector2(180, 30))
    for frame in range(48):
        chase.update(camera, car, pose, DT, false, ChaseCamera.View.HOOD, false)
    _check(camera.position.distance_to(hood_eye) < 0.001 and (-camera.basis.z).angle_to(hood_forward) > 0.25,
        "Hood camera · mouse moves the view with the eye fixed")
    camera.queue_free()

func _horizontal_camera_yaw(camera: Camera3D) -> float:
    return (-camera.global_basis.z).slide(Vector3.UP).normalized().signed_angle_to(Vector3.FORWARD, Vector3.UP)

func _check_inertia(car: Car) -> void:
    car.spawn = Transform3D(Basis.IDENTITY, Vector3.UP * 6.0)
    car.reset_pending = true
    await _frames(2)
    var diagonal := car.inertia
    car.apply_torque_impulse(diagonal * Vector3(0.12, 0.16, 0.20))
    await _frames(2)
    var measured := car.angular_velocity
    _check(diagonal.x > 0.0 and diagonal.y > 0.0 and diagonal.z > 0.0
        and measured.distance_to(Vector3(0.12, 0.16, 0.20)) < 0.015,
        "%s · inertia kg m² %s, angular response %s rad/s" % [car.name, diagonal, measured])

func _check_split_braking(car: Car) -> void:
    var gravel := StaticBody3D.new()
    gravel.collision_layer = Car.TERRAIN_LAYER
    gravel.set_meta(Grip.COLLIDER_TAG, Grip.Surface.GRAVEL)
    var collider := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(15.0, 0.12, 180.0)
    collider.shape = box
    gravel.add_child(collider)
    gravel.position = Vector3(7.5, -0.05, -40.0)
    root.add_child(gravel)
    car.stability_enabled = false
    var assisted := await _split_stop(car, true)
    var manual := await _split_stop(car, false)
    _check(assisted.split and manual.split and assisted.asphalt_nm > assisted.gravel_nm
        and manual.lock_ticks >= 10 and assisted.lock_ticks < manual.lock_ticks * 0.35,
        "%s · split asphalt/gravel, front mean %.0f/%.0f Nm, lock ticks ABS on/off %d/%d, peak yaw %.2f/%.2f rad/s"
        % [car.name, assisted.asphalt_nm, assisted.gravel_nm, assisted.lock_ticks, manual.lock_ticks,
            assisted.peak_yaw, manual.peak_yaw])
    car.abs_enabled = true
    car.stability_enabled = true
    gravel.queue_free()
    await _frames(2)

func _split_stop(car: Car, abs_on: bool) -> Dictionary:
    car.abs_enabled = abs_on
    await _prepare(car, 20.0)
    var split := car.wheels[0].contact.surface_id == Grip.Surface.ASPHALT and car.wheels[1].contact.surface_id == Grip.Surface.GRAVEL
    car.brake = 1.0
    var locked := 0
    var peak_yaw := 0.0
    var front_torque := Vector2.ZERO
    for i in range(220):
        await physics_frame
        if i >= 8 and i < 32:
            front_torque += Vector2(car.wheel_brake_nm.x, car.wheel_brake_nm.y)
        if car.linear_velocity.length() > 4.0:
            if _minimum(car.wheel_slip_ratios) < -0.80:
                locked += 1
            peak_yaw = maxf(peak_yaw, absf(car.angular_velocity.y))
    front_torque /= 24.0
    return {"split": split, "lock_ticks": locked, "peak_yaw": peak_yaw,
        "asphalt_nm": front_torque.x, "gravel_nm": front_torque.y}

func _check_abs_pressure() -> void:
    var forward := Brakes.new()
    var reverse := Brakes.new()
    var released := 0.0
    var reversed := 0.0
    for i in range(5):
        released = forward.torque(1.0, 1500.0, 0.0, 0.0, 15.0, -0.42, 3500.0, 0.31, true)
        reversed = reverse.torque(1.0, 1500.0, 0.0, 0.0, -15.0, 0.42, 3500.0, 0.31, true)
    var recovered := 0.0
    for i in range(8):
        recovered = forward.torque(1.0, 1500.0, 0.0, 0.0, 15.0, -0.06, 3500.0, 0.31, true)
    var stopped := forward.torque(1.0, 1500.0, 0.0, 0.0, 0.4, -0.42, 3500.0, 0.31, true)
    _check(is_equal_approx(released, reversed) and released < recovered * 0.70
        and is_equal_approx(recovered, 1085.0) and is_equal_approx(stopped, 1500.0)
        and not forward.abs_active,
        "ABS pressure · released %.0f Nm forward/reverse, recovered %.0f Nm, low-speed %.0f Nm"
        % [released, recovered, stopped])

func _check_surface_forces() -> void:
    var low := RoadLoad.drag(Vector3.FORWARD * 15.0, 0.8, 1.225).length()
    var high := RoadLoad.drag(Vector3.FORWARD * 30.0, 0.8, 1.225).length()
    var altitude := RoadLoad.air_density(2000.0, 2.0)
    var grip := Grip.new()
    var dry := grip.coefficient(Grip.Surface.ASPHALT, 0.0, 0.0, 24.0, 3000.0, 3000.0)
    var wet := grip.coefficient(Grip.Surface.ASPHALT, 0.85, 0.0, 24.0, 3000.0, 3000.0)
    var pool := grip.coefficient(Grip.Surface.ASPHALT, 0.85, 0.025, 24.0, 3000.0, 3000.0)
    var snow := grip.coefficient(Grip.Surface.SNOW, 0.1, 0.0, 24.0, 3000.0, 3000.0)
    var twice_loaded := grip.coefficient(Grip.Surface.ASPHALT, 0.0, 0.0, 24.0, 6000.0, 3000.0)
    _check(is_equal_approx(high, 4.0 * low) and altitude < 1.08 and altitude > 0.95
        and dry > wet and wet > pool and pool > snow and twice_loaded < dry,
        "Aerodynamic drag doubles speed → %.2f×; rho at 2 km %.3f; grip dry/wet/pool/snow %.2f/%.2f/%.2f/%.2f"
        % [high / low, altitude, dry, wet, pool, snow])

func _minimum(values: Vector4) -> float:
    return minf(minf(values.x, values.y), minf(values.z, values.w))

func _front_load_fraction(values: Vector4) -> float:
    return (values.x + values.y) / maxf(1.0, values.dot(Vector4.ONE))

func _driven_slip(car: Car) -> float:
    var slip := car.wheel_slip_ratios
    return lerpf((slip.z + slip.w) * 0.5, (slip.x + slip.y) * 0.5, car.front_drive_fraction)

func _check_single_tire() -> void:
    var free := _sample(20.0, 20.0, 0.0, 0.0)
    var moderate := _steady_tire(20.0, 17.6)
    var locked := _sample(20.0, 0.0, 0.0, 4000.0)
    _check(free.forces.length() < 0.01 and absf(locked.longitudinal_slip + 1.0) < 0.01
        and moderate.forces.x < locked.forces.x,
        "Single tire · rolling %.0f N, moderate braking %.0f N, locked %.0f N" % [
            free.forces.x, moderate.forces.x, locked.forces.x])
    var slow := _steady_tire(10.0, 10.25)
    var fast := _steady_tire(25.0, 25.625)
    var reserve := _sample(20.0, 20.0, 2.0, 0.0)
    var combined := _sample(20.0, 15.0, 2.0, 2500.0)
    var slow_slope := slow.forces.x / slow.longitudinal_slip
    var fast_slope := fast.forces.x / fast.longitudinal_slip
    _check(slow.forces.x > 0.0 and absf(slow_slope / fast_slope - 1.0) < 0.10,
        "Settled force per slip ratio · %.0f N at 10 m/s and %.0f N at 25 m/s" % [slow_slope, fast_slope])
    _check(reserve.forces.y < 0.0 and absf(combined.forces.y) < absf(reserve.forces.y)
        and combined.forces.length() <= 3300.01 and combined.slip_power_w > 0.0,
        "Cornering %.0f N lateral · with braking %.0f N lateral, %.0f N total" % [
            reserve.forces.y, combined.forces.y, combined.forces.length()])

func _sample(forward: float, peripheral: float, lateral: float, brake: float) -> Tire:
    var tire := Tire.new()
    tire.angular_speed = peripheral / 0.31
    tire.lateral_slip_angle = atan2(lateral, forward)
    tire.step(Vector2(forward, lateral), 0.0, brake, 3300.0, 3000.0, 0.31, 1.35, DT)
    return tire

func _steady_tire(forward: float, peripheral: float) -> Tire:
    const RADIUS := 0.31
    var tire := Tire.new()
    for frame in range(32):
        tire.angular_speed = peripheral / RADIUS
        tire.step(Vector2(forward, 0.0), tire.forces.x * RADIUS, 0.0, 3300.0, 3000.0, RADIUS, 1.35, DT)
    return tire
