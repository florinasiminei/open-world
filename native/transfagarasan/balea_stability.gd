extends RefCounted

const MIN_SPEED := 8.0
const MAX_BRAKE_NM := 720.0

var brake_torque := Vector4.ZERO
var drive_fraction := 1.0
var active := false
var _expected_yaw := 0.0

func reset() -> void:
    brake_torque = Vector4.ZERO
    drive_fraction = 1.0
    active = false
    _expected_yaw = 0.0

func step(speed: float, lateral_speed: float, yaw_rate: float, steer: float, wheelbase: float,
        supported: Vector4, handbrake: bool, dt: float, lateral_limit: float) -> void:
    if speed<MIN_SPEED or handbrake or supported.dot(Vector4.ONE)<3.0:
        reset()
        return
    # Right steering and the yaw moment from braking a right wheel are negative around +Y.
    var yaw_limit := lateral_limit * 0.90 / speed
    var reference_yaw := clampf(-speed*tan(steer)/wheelbase,-yaw_limit,yaw_limit)
    # The body still has yaw momentum while the rack crosses neutral.
    # Compare against a short, grip-dependent response rather than an instant change.
    var response_s := lerpf(0.20, 0.12, smoothstep(3.0, 9.0, lateral_limit))
    _expected_yaw = lerpf(_expected_yaw, reference_yaw, 1.0 - exp(-dt / response_s))
    var sideslip := atan2(lateral_speed,speed)
    var yaw_error := _expected_yaw - yaw_rate
    var corrects_excess_yaw := yaw_rate * yaw_error < 0.0
    var error := yaw_error - 0.55 * sideslip if corrects_excess_yaw else yaw_error
    var demand := smoothstep(0.16, 0.58, absf(error)) if corrects_excess_yaw \
        else smoothstep(0.26, 0.71, absf(error)) * 0.68
    # A driver already countersteering is reducing yaw. Reintroduce full
    # intervention at larger sideslip, where the rear may be beyond recovery.
    var countersteer := smoothstep(0.004, 0.042, steer * yaw_rate)
    var controlled_slip := smoothstep(0.055, 0.15, absf(sideslip)) * (1.0 - smoothstep(0.23, 0.36, absf(sideslip)))
    demand *= 1.0 - countersteer * controlled_slip * 0.76
    var reversing_turn := smoothstep(0.04, 0.23, -yaw_rate * reference_yaw / maxf(yaw_limit, 0.05))
    var stable_body := 1.0 - smoothstep(0.075, 0.20, absf(sideslip))
    var transient := reversing_turn * stable_body
    demand *= 1.0 - transient * 0.79
    var on_right := error<0.0
    var selected := (0 if corrects_excess_yaw else 2) + (1 if on_right else 0)
    if supported[selected]<0.5:
        selected = (selected+2)%4
    var goal := Vector4.ZERO
    if supported[selected]>0.5:
        goal[selected] = demand*MAX_BRAKE_NM
    for i in range(4):
        var rate := 20.0 if goal[i] < brake_torque[i] else 12.0
        brake_torque[i] = move_toward(brake_torque[i], goal[i], MAX_BRAKE_NM * rate * dt)
        if supported[i]<0.5:
            brake_torque[i] = 0.0
    var reduction := 0.45 if corrects_excess_yaw else 0.22
    var torque_goal := 1.0 - reduction * demand * (1.0 - 0.72 * transient)
    drive_fraction = move_toward(drive_fraction, torque_goal, dt * (8.0 if torque_goal < drive_fraction else 5.0))
    active = brake_torque.dot(Vector4.ONE)>1.0 or drive_fraction<0.99
