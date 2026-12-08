extends RefCounted

const WALK_MPS := 1.65
const RUN_MPS := 4.1
const GROUND_TURN_ACCEL := 35.0 # rad/s²
const AIR_TURN_ACCEL := 9.0

var yaw_rate := 0.0

func reset() -> void:
    yaw_rate = 0.0

func turn(heading: Vector3, wish: Vector3, velocity: Vector3, grounded: bool, dt: float) -> Vector3:
    var angle := 0.0
    if not wish.is_zero_approx():
        angle = heading.signed_angle_to(wish.normalized(), Vector3.UP)
        # Keep the chosen pivot side when the input is almost directly behind.
        if absf(angle) > PI - 0.04 and absf(yaw_rate) > 0.2:
            angle = absf(angle) * signf(yaw_rate)
    var accel := GROUND_TURN_ACCEL if grounded else AIR_TURN_ACCEL
    var limit := lerpf(8.8, 4.2, smoothstep(0.3, RUN_MPS, velocity.length())) if grounded else 2.5
    var desired_rate := signf(angle) * minf(limit, sqrt(2.0 * accel * absf(angle)))
    yaw_rate = move_toward(yaw_rate, desired_rate, accel * dt)
    var step := yaw_rate * dt
    if not wish.is_zero_approx() and signf(step) == signf(angle) and absf(step) >= absf(angle):
        step = angle
        yaw_rate = 0.0
    return heading.rotated(Vector3.UP, step).normalized()

func move(horizontal: Vector3, heading: Vector3, wish: Vector3, running: bool,
        grounded: bool, floor_normal: Vector3, dt: float) -> Vector3:
    var strength := minf(wish.length(), 1.0)
    var direction := wish.normalized()
    var facing := smoothstep(-0.15, 0.85, heading.dot(direction))
    var speed := RUN_MPS if running else WALK_MPS
    if not grounded:
        if strength <= 0.0:
            return horizontal
        return horizontal.lerp(heading * speed * strength * facing, 1.0 - exp(-0.73 * dt))
    # Rise per metre in the direction of travel. Traversing a contour stays level.
    var grade := -floor_normal.dot(direction) / maxf(floor_normal.y, 0.5)
    var uphill := smoothstep(0.03, 1.0, grade)
    var steep_descent := smoothstep(0.20, 1.0, -grade)
    speed *= 1.0 - 0.43 * uphill - 0.24 * steep_descent
    var target := heading * speed * strength * facing
    var accelerating := horizontal.dot(target - horizontal) >= 0.0 and strength > 0.0
    var response := (7.2 if running else 5.8) if accelerating else 8.7
    return horizontal.move_toward(target, response * dt)
