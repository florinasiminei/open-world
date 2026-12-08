extends RefCounted

var angle := 0.0
var geometric_angle := 0.0

static func lock_from_turning_circle_degrees(turning_circle_m: float, wheelbase_m: float,
        front_track_m: float, tire_width_m: float, fallback_degrees: float) -> float:
    # Treat the diameter as curb-to-curb. The outer tire edge is half a
    # tire width beyond the center of the outer front wheel's path.
    var outer_wheel_radius := 0.5 * (turning_circle_m - tire_width_m)
    if outer_wheel_radius <= wheelbase_m or wheelbase_m <= 0.0:
        return fallback_degrees
    var rear_center_radius := sqrt(outer_wheel_radius * outer_wheel_radius - wheelbase_m * wheelbase_m)
    rear_center_radius -= front_track_m * 0.5
    return rad_to_deg(atan2(wheelbase_m, rear_center_radius)) if rear_center_radius > 0.0 else fallback_degrees

func reset() -> void:
    angle = 0.0
    geometric_angle = 0.0

func step(input: float, speed: float, low_speed_lock: float, dt: float, wheelbase: float,
        available_lateral_mps2: float, response: float, compliance_rad_per_mps2: float = 0.0) -> void:
    var speed_sq := speed * speed
    # The curvature is limited by the tires. The rack also needs headroom
    # for the slip angle required to generate force at the front axle.
    var demand := clampf(input, -1.0, 1.0)
    var fast := smoothstep(13.0, 52.0, absf(speed))
    var high_speed := smoothstep(19.0, 42.0, absf(speed))
    demand = signf(demand) * pow(absf(demand), lerpf(1.06, 1.35, fast) - 0.22 * high_speed)
    var lateral_limit := available_lateral_mps2 * (lerpf(0.94, 0.88, fast) + 0.10 * high_speed)
    var corner_lock := atan2(wheelbase * lateral_limit, speed_sq)
    var geometric_target := demand * minf(low_speed_lock, corner_lock)
    var lateral_target := minf(lateral_limit,
        absf(tan(geometric_target)) * speed_sq / wheelbase)
    var slip_gain := lerpf(0.91, 0.82, fast) + 0.20 * high_speed
    var slip_allowance := clampf(lateral_target * compliance_rad_per_mps2 * slip_gain,
        0.0, deg_to_rad(lerpf(2.65, 3.4, high_speed)))
    var target := clampf(geometric_target + signf(demand) * slip_allowance * smoothstep(5.0, 16.0, absf(speed)),
        -low_speed_lock, low_speed_lock)
    var unwinding := absf(target) < absf(angle) or angle * target < 0.0
    var rate := (12.0 if unwinding else lerpf(9.4, 7.8, fast) + 1.2 * high_speed) * response
    var blend := 1.0 - exp(-rate * dt)
    angle = lerpf(angle, target, blend)
    geometric_angle = lerpf(geometric_angle, geometric_target, blend)

func at_wheel(wheelbase: float, lateral_offset: float) -> float:
    if absf(angle)<=0.001:
        return 0.0
    var direction := signf(angle)
    var radius := wheelbase/tan(absf(angle))
    return direction*atan2(wheelbase,radius-direction*lateral_offset)
