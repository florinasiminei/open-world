extends SceneTree

const Cad := preload("res://native/vehicles/vehicle4em/cad_drive_vehicle.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const Grip := preload("res://native/transfagarasan/balea_surface_grip.gd")
const Ramp := preload("res://native/transfagarasan/balea_input_ramp.gd")
const G := 9.81
const DT := 1.0 / 120.0
const SURFACES := [[Grip.Surface.ASPHALT, 0.0, "dry"], [Grip.Surface.ASPHALT, 0.85, "wet"],
    [Grip.Surface.GRAVEL, 0.0, "gravel"], [Grip.Surface.SNOW, 0.0, "snow"]]
const MANEUVERS := [["launch", 0.0, 144], ["slalom", 3.0, 192], ["brake", 15.0, 168], ["turn", 9.0, 144]]
const GRADES := [-0.08, 0.0, 0.08]
const LOAD_FRACTIONS := [0.0, 0.16]

var _road := StaticBody3D.new()
var _references: FileAccess
var _measured: FileAccess
var _reference_count := 0
var _run_count := 0
var _flags := 0
var _quick := false
var _references_only := false

func _initialize() -> void:
    _run.call_deferred()

func _run() -> void:
    var args := OS.get_cmdline_user_args()
    _quick = "--quick" in args
    _references_only = "--reference-only" in args
    var output := "user://vehicle-matrix"
    for arg in args:
        if arg.begins_with("--output="):
            output = arg.trim_prefix("--output=")
    if DirAccess.make_dir_recursive_absolute(output) != OK:
        quit(2)
        return
    _references = FileAccess.open(output.path_join("reference.csv"), FileAccess.WRITE)
    if not _references_only:
        _measured = FileAccess.open(output.path_join("jolt.csv"), FileAccess.WRITE)
    if _references == null or (not _references_only and _measured == null):
        quit(2)
        return
    _write(_references, ["vehicle", "surface", "grade", "payload_kg", "mass_kg", "front_fraction",
        "cg_height_m", "speed_kmh", "gear", "ratio", "rpm", "at_shift_kmh", "force_at_peak_nm_n",
        "brake_floor_m", "lateral_limit_mps2", "rollover_threshold_g", "peak_drive_accel_mps2"])
    if not _references_only:
        _write(_measured, ["vehicle", "surface", "grade", "payload_kg", "maneuver", "mass_kg", "cg_height_m",
            "yaw_inertia_kg_m2", "expected_front_fraction", "static_front_fraction", "start_mps", "end_mps",
            "distance_m", "peak_accel_mps2", "peak_yaw_rad_s", "peak_roll_deg", "shifts", "min_tcs", "result"])
        _road.collision_layer = Car.ROAD_LAYER
        var collision := CollisionShape3D.new()
        var shape := BoxShape3D.new()
        shape.size = Vector3(150.0, 0.50, 180.0)
        collision.position.y = -0.25
        collision.shape = shape
        _road.add_child(collision)
        root.add_child(_road)
    for index in range(Cad.CARS.size()):
        var car := Cad.make_car(index, Transform3D.IDENTITY)
        if car == null:
            quit(2)
            return
        _reference_sweep(car)
        if _references_only:
            car.free()
            continue
        root.add_child(car)
        var setups := SURFACES.slice(0, 2) if _quick else SURFACES
        for surface: Array in setups:
            _road.set_meta(Grip.COLLIDER_TAG, surface[0])
            car.wetness = surface[1]
            for grade: float in ([0.0] if _quick else GRADES):
                var plane := Basis(Vector3.RIGHT, atan(grade))
                _road.basis = plane
                car.spawn = Transform3D(plane, plane.y * (car.profile.center_of_mass_height_m + 0.045))
                for load: float in LOAD_FRACTIONS:
                    var payload: float = car.profile.mass_kg * load
                    car.set_payload(payload, _cargo_location(car), Vector3(0.82, 0.42, 0.78))
                    for scenario: Array in MANEUVERS:
                        await _measure(car, plane, grade, surface, payload, scenario)
        await process_frame
        car.queue_free()
        await physics_frame
        print("Vehicle matrix ", Cad.CARS[index].name, " · cumulative Jolt scenarios ", _run_count)
    _references.close()
    if _measured != null:
        _measured.close()
    print("Vehicle matrix · references=", _reference_count, " Jolt=", _run_count, " flags=", _flags,
        " · ", ProjectSettings.globalize_path(output))
    quit.call_deferred(1 if _flags > 0 else 0)

func _cargo_location(car: Car) -> Vector3:
    return Vector3(0.0, 0.28, car.profile.wheelbase_m * 0.49)

func _reference_sweep(car: Car) -> void:
    var p := car.profile
    var gravity_front: float = p.front_static_weight_fraction
    var track: float = minf(p.front_track_m, p.rear_track_m)
    for surface: Array in SURFACES:
        var mu := car.surface_grip.coefficient(surface[0], surface[1], 0.0, 1.0, 3000.0, 3000.0)
        for grade: float in GRADES:
            var inclination := atan(grade)
            var normal_g := G * cos(inclination)
            var climb_g := G * sin(inclination)
            var brake_cap := mu * normal_g + climb_g
            for load: float in LOAD_FRACTIONS:
                var fraction := load / (1.0 + load)
                var mass: float = p.mass_kg * (1.0 + load)
                var height: float = p.center_of_mass_height_m + fraction * _cargo_location(car).y
                var front: float = gravity_front * (1.0 - fraction) + (0.50 - 0.49) * fraction
                var drive_load: float = lerpf(1.0 - front, front, car.front_drive_fraction)
                var supported_accel := mu * normal_g * (1.0 if car.front_drive_fraction > 0.0
                    and car.front_drive_fraction < 1.0 else drive_load)
                for speed_kmh: float in [0.0, 15.0, 30.0, 50.0, 70.0, 90.0, 120.0]:
                    var speed := speed_kmh / 3.6
                    var drag_per_kg: float = 0.5 * 1.225 * p.drag_area_m2 * speed * speed / mass
                    var brake_floor := speed * speed / (2.0 * maxf(0.1, brake_cap))
                    for i in range(p.overall_ratios.size()):
                        var ratio: float = p.overall_ratios[i]
                        var revolutions: float = speed / (p.wheel_radius_m * TAU) * 60.0 * ratio
                        var shift_speed: float = p.full_load_upshift_rpm * p.wheel_radius_m * TAU / (60.0 * ratio) * 3.6
                        var peak_force: float = p.peak_torque_nm * ratio * p.transmission_efficiency / p.wheel_radius_m
                        var acceleration: float = (minf(peak_force / mass, supported_accel) - climb_g
                            - drag_per_kg - p.rolling_resistance * normal_g)
                        _write(_references, [p.model_name, surface[2], grade, p.mass_kg * load, mass, front, height,
                            speed_kmh, i + 1, ratio, revolutions, shift_speed, peak_force, brake_floor,
                            mu * normal_g * p.lateral_peak_scale, track / (2.0 * height), acceleration])
                        _reference_count += 1

func _measure(car: Car, plane: Basis, grade: float, surface: Array, payload: float, scenario: Array) -> void:
    car.reset_pending = true
    car.brake = 1.0
    car.pedal = 0.0
    car.steering_input = 0.0
    for frame in range(84):
        await physics_frame
    var total := car.wheel_loads.dot(Vector4.ONE)
    var front := (car.wheel_loads.x + car.wheel_loads.y) / maxf(total, 1.0)
    var start: float = scenario[1]
    var normal := plane.y
    var origin := car.global_position
    var initial := car.global_basis
    car.linear_velocity = -plane.z * start
    for wheel in car.wheels:
        wheel.tire.angular_speed = start / car.profile.wheel_radius_m
    car.powertrain.gear = 2 if start >= 9.0 else 1
    var gear := car.powertrain.gear
    var shifts := 0
    var peak_accel := 0.0
    var peak_yaw := 0.0
    var peak_roll := 0.0
    var min_tcs := 1.0
    var speed := start
    var throttle := Ramp.new()
    var steering := Ramp.new()
    var kind: String = scenario[0]
    for frame in range(scenario[2]):
        var steering_request := 0.0
        if kind == "slalom":
            steering_request = 1.0 if frame % 60 < 30 else -1.0
        elif kind == "turn":
            steering_request = 0.60
        car.steering_input = steering.update(steering_request, 0.32, 0.23, DT)
        car.pedal = throttle.update(0.0 if kind == "brake" else (0.32 if kind == "turn" else 1.0), 0.50, 0.22, DT)
        car.brake = 1.0 if kind == "brake" else 0.0
        await physics_frame
        var next_speed := car.linear_velocity.slide(normal).length()
        peak_accel = maxf(peak_accel, absf(next_speed - speed) / DT)
        speed = next_speed
        peak_yaw = maxf(peak_yaw, absf(car.angular_velocity.dot(normal)))
        var roll := rad_to_deg(asin(clampf(car.global_basis.x.dot(normal), -1.0, 1.0)))
        peak_roll = maxf(peak_roll, absf(roll))
        min_tcs = minf(min_tcs, car.traction_fraction)
        shifts += int(gear != car.powertrain.gear)
        gear = car.powertrain.gear
        if kind == "brake" and speed < 0.17:
            break
    var valid := (is_finite(speed) and is_finite(peak_accel) and total > G * car.mass * 0.65
        and initial.y.dot(normal) > 0.85 and peak_roll < 12.0)
    if is_zero_approx(grade):
        valid = valid and absf(front - car.static_front_fraction()) < 0.045
    if kind == "brake":
        valid = valid and speed < start - 1.0
    elif kind == "turn":
        var nominal_load := car.mass * G * 0.25
        var mu := car.surface_grip.coefficient(surface[0], surface[1], 0.0, start, nominal_load, nominal_load)
        var grip_limited_yaw: float = mu * G * plane.y.y * car.profile.lateral_peak_scale / maxf(start, 0.1)
        var minimum_yaw := minf(0.16, grip_limited_yaw * 0.43)
        valid = valid and peak_yaw > minimum_yaw and speed > start - 2.7
    elif surface[2] == "dry":
        valid = valid and speed > start + 0.40
    _flags += int(not valid)
    _run_count += 1
    _write(_measured, [car.name, surface[2], grade, payload, kind, car.mass,
        car.profile.center_of_mass_height_m + car.center_of_mass.y, car.inertia.y, car.static_front_fraction(), front,
        start, speed, car.global_position.distance_to(origin), peak_accel, peak_yaw, peak_roll, shifts, min_tcs,
        "ok" if valid else "review"])

func _write(file: FileAccess, values: Array) -> void:
    var cells := PackedStringArray()
    for value in values:
        cells.append("%.6f" % value if value is float else str(value))
    file.store_csv_line(cells)
