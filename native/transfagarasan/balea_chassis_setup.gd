extends Resource

@export_group("Hard points and suspension")
@export var cup_above_body_origin_m := 0.12
@export var free_length_m := 0.455
@export var minimum_length_m := 0.23
@export_range(0.1, 10.0, 0.1, "suffix:m/s") var max_extension_mps := 2.4
@export var spring_front_n_m := 47500.0
@export var spring_rear_n_m := 35000.0
@export var damper_bump_n_s_m := 3450.0
@export var damper_rebound_n_s_m := 2440.0
@export var bump_stop_engagement_m := 0.035
@export var bump_stop_n_m := 156000.0
@export var bar_front_n_m := 8200.0
@export var bar_rear_n_m := 5200.0
@export var roll_damper_n_s_m := 580.0
@export_range(1.0, 1.4, 0.01) var roll_to_pitch_stiffness := 1.12
@export_range(0.0, 1.5, 0.01) var diagonal_support := 0.90

@export_group("Contact and brakes")
@export var profile_half_chord_m := 0.11
@export var front_brake_nm := 2550.0
@export var rear_brake_nm := 1550.0
@export var parking_brake_nm := 2500.0
@export_range(0.0, 1.0, 0.01) var moving_parking_brake_fraction := 0.34
@export_range(0.05, 2.0, 0.01, "suffix:s") var parking_brake_apply_s := 0.42
@export_range(0.05, 2.0, 0.01, "suffix:s") var parking_brake_release_s := 0.19

var _damper_front_scale := 1.0
var _damper_rear_scale := 1.0
var _pitch_arm := Vector4.ZERO
var _roll_arm := Vector4.ZERO
var _static_pitch_per_g := 0.0
var _extra_roll_stiffness := 0.0
var _diagonal_stiffness := 0.0
var _pitch_damping := 0.0
var _roll_damping := 0.0

func tune_ride(mass: float, front_fraction: float, ride_hz: Vector2, rebound_ratio: float) -> void:
    var corner_mass := Vector2(front_fraction, 1.0 - front_fraction) * (mass * 0.5)
    var rate_rad := ride_hz * TAU
    spring_front_n_m = corner_mass.x * rate_rad.x * rate_rad.x
    spring_rear_n_m = corner_mass.y * rate_rad.y * rate_rad.y
    var critical := 2.0 * corner_mass * rate_rad
    var average_critical := (critical.x + critical.y) * 0.5
    damper_bump_n_s_m = 0.32 * average_critical
    damper_rebound_n_s_m = rebound_ratio * average_critical
    _damper_front_scale = critical.x / average_critical
    _damper_rear_scale = critical.y / average_critical

func spring_force(compression: float, overtravel: float, speed: float, front: bool) -> float:
    var rate := spring_front_n_m if front else spring_rear_n_m
    var damper := damper_bump_n_s_m if speed >= 0.0 else damper_rebound_n_s_m
    damper *= _damper_front_scale if front else _damper_rear_scale
    # A smooth blow-off reduces the incremental damping of sharp road impacts.
    var shaft_speed := absf(speed)
    var knee := 0.22 if speed >= 0.0 else 0.32
    var high_speed_fraction := 0.26 if speed >= 0.0 else 0.48
    var effective_speed := shaft_speed * (high_speed_fraction
        + (1.0 - high_speed_fraction) / (1.0 + shaft_speed / knee))
    var stop_force := 0.0
    if bump_stop_engagement_m > 0.0:
        var stop_travel := maxf(compression - (free_length_m - minimum_length_m - bump_stop_engagement_m), 0.0)
        stop_force = 0.5 * bump_stop_n_m * stop_travel * stop_travel / bump_stop_engagement_m
    stop_force += bump_stop_n_m * overtravel
    return clampf(rate * compression + damper * effective_speed * signf(speed) + stop_force, 0.0, 18500.0)

func axle_loads(loads: Vector2, lengths: Vector2, shaft_speeds: Vector2, front: bool) -> Vector2:
    # A differential damper resists roll rate while leaving common axle travel free.
    var rate := bar_front_n_m if front else bar_rear_n_m
    var differential_speed := clampf(shaft_speeds.x - shaft_speeds.y, -0.65, 0.65)
    var demand := (lengths.y - lengths.x) * rate + roll_damper_n_s_m * differential_speed
    var donor := loads.y if demand >= 0.0 else loads.x
    var transfer := signf(demand) * minf(absf(demand), donor * 0.82)
    return loads + Vector2(transfer,-transfer)

func configure_body_motion(mass: float, front_fraction: float, wheelbase: float, tracks: Vector2,
        body_inertia: Vector3) -> void:
    var wheelbase_m := maxf(wheelbase, 0.3)
    var track := tracks.clamp(Vector2(0.3, 0.3), Vector2(5.0, 5.0))
    var pitch_arm := 0.5 / wheelbase_m
    _pitch_arm = Vector4(pitch_arm, pitch_arm, -pitch_arm, -pitch_arm)
    _static_pitch_per_g = (mass * 0.5 / wheelbase_m
        * (front_fraction / spring_front_n_m - (1.0 - front_fraction) / spring_rear_n_m))
    var pitch_stiffness := (2.0 * spring_front_n_m * spring_rear_n_m / (spring_front_n_m + spring_rear_n_m)
        * wheelbase_m * wheelbase_m)
    var front_roll := (spring_front_n_m * 0.5 + bar_front_n_m) * track.x * track.x
    var rear_roll := (spring_rear_n_m * 0.5 + bar_rear_n_m) * track.y * track.y
    var roll_stiffness := front_roll + rear_roll
    var front_arm := front_roll / roll_stiffness / track.x
    var rear_arm := rear_roll / roll_stiffness / track.y
    _roll_arm = Vector4(front_arm, -front_arm, rear_arm, -rear_arm)
    _extra_roll_stiffness = maxf(0.0, pitch_stiffness * roll_to_pitch_stiffness - roll_stiffness)
    _diagonal_stiffness = diagonal_support * (roll_stiffness + _extra_roll_stiffness)
    _pitch_damping = 0.10 * 2.0 * sqrt(pitch_stiffness * body_inertia.x)
    _roll_damping = 0.16 * 2.0 * sqrt((roll_stiffness + _extra_roll_stiffness) * body_inertia.z)

func body_motion_loads(loads: Vector4, compression: Vector4, shaft_speeds: Vector4, gravity: float) -> Vector4:
    var pitch := compression.dot(_pitch_arm) - _static_pitch_per_g * gravity
    var roll := compression.dot(_roll_arm)
    var pitch_sq := pitch * pitch
    var roll_sq := roll * roll
    const SOFTNESS_SQUARED := 0.0000373
    var norm := pitch_sq + roll_sq + SOFTNESS_SQUARED
    # Gradient of a smooth spring energy, active only in combined pitch and roll.
    var joint := _diagonal_stiffness / (norm * norm)
    var pitch_torque := joint * pitch * roll_sq * (roll_sq + SOFTNESS_SQUARED)
    var roll_torque := joint * roll * pitch_sq * (pitch_sq + SOFTNESS_SQUARED)
    pitch_torque += _pitch_damping * clampf(shaft_speeds.dot(_pitch_arm), -0.5, 0.5)
    roll_torque += _extra_roll_stiffness * roll + _roll_damping * clampf(shaft_speeds.dot(_roll_arm), -0.5, 0.5)
    var transfer := _pitch_arm * pitch_torque + _roll_arm * roll_torque
    var lightest := minf(minf(loads.x, loads.y), minf(loads.z, loads.w))
    var allowed := smoothstep(0.0, 0.055, lightest / maxf(1.0, loads.dot(Vector4.ONE)))
    for i in range(4):
        if transfer[i] < 0.0:
            allowed = minf(allowed, loads[i] / -transfer[i])
    return loads + transfer * allowed

