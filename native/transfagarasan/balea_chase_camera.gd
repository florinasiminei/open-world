extends RefCounted

const Car := preload("res://native/transfagarasan/balea_car.gd")
enum View { CHASE, FRONT_QUARTER, REAR_QUARTER, HOOD }
const DISTANCE_SCALES := [0.74, 1.0, 1.34]
const LOWEST_ORBIT_PITCH := -0.70
const LOW_CLEARANCE_M := 0.36
const MOUSE_RADIANS_PER_PIXEL := Vector2(0.0034, 0.0028)

var _heading := Vector3.FORWARD
var _pivot := Vector3.ZERO
var _vertical_speed := 0.0
var _boom_length := 0.0
var _orbit_yaw := 0.0
var _orbit_pitch := 0.0
var _orbit_radius := 0.0
var _look_offset := Vector3.ZERO
var _mouse_pending := Vector2.ZERO
var _free_look := Vector2.ZERO
var _mouse_idle := INF
var _returning := false
var _free_locked := false
var _clearance := 1.0
var _ground_ray := PhysicsRayQueryParameters3D.new()
var _probe := PhysicsShapeQueryParameters3D.new()

func _init() -> void:
    var lens_clearance := SphereShape3D.new()
    lens_clearance.radius = 0.27
    _probe.shape = lens_clearance
    _probe.margin = 0.035
    _probe.collision_mask = Car.ROAD_LAYER | Car.TERRAIN_LAYER | Car.BARRIER_LAYER
    _ground_ray.collision_mask = Car.ROAD_LAYER | Car.TERRAIN_LAYER

func orbit(relative: Vector2) -> void:
    _mouse_pending += relative * MOUSE_RADIANS_PER_PIXEL

func reset_orbit() -> void:
    _mouse_pending = Vector2.ZERO
    _free_look = Vector2.ZERO
    _mouse_idle = INF
    _returning = false
    _free_locked = false

func update(camera: Camera3D, car: Car, pose: Transform3D, delta: float, snap: bool,
        orbit_view: int, cinematic: bool, distance_level: int = 1,
        quick_look_yaw: float = 0.0) -> void:
    var car_forward := (-pose.basis.z).slide(Vector3.UP).normalized()
    if car_forward.is_zero_approx():
        car_forward = _heading
    var planar_velocity := car.linear_velocity.slide(Vector3.UP)
    var speed := planar_velocity.length()
    var previous_yaw := atan2(_heading.x, -_heading.z)
    var goal_yaw := atan2(car_forward.x, -car_forward.z)
    var yaw_error := absf(angle_difference(previous_yaw, goal_yaw))
    var yaw_response := lerpf(7.0, 10.0, smoothstep(0.12, 0.85, yaw_error))
    if orbit_view == View.CHASE:
        # Let the car turn into the corner before the boom catches up.
        yaw_response = lerpf(2.15, 5.2, smoothstep(0.45, 1.40, yaw_error))
    var yaw := goal_yaw if snap else lerp_angle(previous_yaw, goal_yaw, 1.0 - exp(-delta * yaw_response))
    var heading_change := angle_difference(previous_yaw, yaw) if not snap else 0.0
    if _free_locked and not _returning and orbit_view != View.HOOD and is_zero_approx(quick_look_yaw):
        _orbit_yaw += heading_change
    _update_free_look(heading_change, speed, delta, orbit_view)
    var quick_look := not is_zero_approx(quick_look_yaw)
    var look_yaw := quick_look_yaw if quick_look else _free_look.x
    var mouse_pitch := 0.0 if quick_look else _free_look.y
    _heading = Vector3(sin(yaw), 0.0, -cos(yaw))
    var pivot_goal := pose.origin + Vector3.UP * 0.78
    _follow_pivot(pivot_goal, delta, snap, orbit_view != View.CHASE)
    var extent: float = car.profile.wheelbase_m
    var zoom: float = DISTANCE_SCALES[distance_level]
    var distance := (4.55 + extent * 0.38 + smoothstep(2.0, 33.0, speed) * 0.65) * zoom
    var elevation := (1.38 + extent * 0.18) * lerpf(1.0, zoom, 0.64)
    var orbit_target := 0.0
    var forward_speed := planar_velocity.dot(car_forward)
    var turn_weight := smoothstep(3.0, 16.0, forward_speed) * smoothstep(0.70, 0.96, pose.basis.y.y)
    var look_ahead_angle := clampf(car.angular_velocity.y * 0.035, -0.05, 0.05) * turn_weight
    var look_ahead := _heading.rotated(Vector3.UP, look_ahead_angle)
    var look_target := _pivot + look_ahead * (1.35 + smoothstep(2.0, 28.0, speed) * 2.25) + Vector3.UP * 0.12
    var fov := 59.0 + smoothstep(6.0, 34.0, speed) * 8.0
    if orbit_view == View.HOOD:
        orbit_target = PI
        distance = extent * lerpf(0.52, 0.68, distance_level * 0.5)
        elevation = -0.07
        var hood_yaw := clampf(look_yaw, -1.32, 1.32)
        var hood_pitch := clampf(-mouse_pitch, -0.70, 0.65)
        var gaze := _heading.rotated(Vector3.UP, hood_yaw) * cos(hood_pitch) + Vector3.UP * sin(hood_pitch)
        look_target = _pivot + _heading * distance + Vector3.UP * elevation + gaze * 32.0
        fov = 66.0 + smoothstep(6.0, 34.0, speed) * 7.0
    elif orbit_view == View.FRONT_QUARTER or orbit_view == View.REAR_QUARTER:
        orbit_target = deg_to_rad(139.0 if orbit_view == View.FRONT_QUARTER else 41.0)
        distance = extent * 2.18 * zoom
        elevation = 1.1 * lerpf(1.0, zoom, 0.5)
        look_target = _pivot
        fov = 49.0
    elif cinematic:
        orbit_target = deg_to_rad(13.0)
        distance += 1.9
        fov -= 9.0
    var boom_pitch := atan2(elevation, distance)
    var boom_radius := Vector2(distance, elevation).length()
    if orbit_view != View.HOOD:
        orbit_target += look_yaw
        boom_pitch = clampf(boom_pitch + mouse_pitch, -0.50, 1.18)
        var framing := smoothstep(0.025, 0.55, Vector2(look_yaw, mouse_pitch * 1.4).length())
        var look_height := lerpf(0.12, -0.15, smoothstep(0.22, 0.65, -mouse_pitch))
        look_target = look_target.lerp(_pivot + Vector3.UP * look_height, framing)

    var orbit_weight := 1.0 - exp(-delta * (37.0 if _mouse_idle < 0.12 else 18.0))
    _orbit_yaw = orbit_target if snap else lerp_angle(_orbit_yaw, orbit_target, orbit_weight)
    _orbit_pitch = boom_pitch if snap else lerpf(_orbit_pitch, boom_pitch, orbit_weight)
    _orbit_radius = boom_radius if snap else lerpf(_orbit_radius, boom_radius, orbit_weight)
    var look_offset := look_target - _pivot
    _look_offset = look_offset if snap else _look_offset.lerp(look_offset, orbit_weight)
    look_target = _pivot + _look_offset
    var outward := -_heading.rotated(Vector3.UP, _orbit_yaw)
    var offset := (outward * cos(_orbit_pitch) + Vector3.UP * sin(_orbit_pitch)) * _orbit_radius

    var origin := pivot_goal
    var desired := _pivot + offset
    var space := car.get_world_3d().direct_space_state
    if orbit_view != View.HOOD and desired.y < origin.y + 0.24:
        _ground_ray.from = Vector3(desired.x, maxf(desired.y + 0.85, origin.y + 0.65), desired.z)
        _ground_ray.to = Vector3(desired.x, minf(desired.y - 0.5, origin.y - 2.8), desired.z)
        var ground := space.intersect_ray(_ground_ray)
        if not ground.is_empty():
            desired.y = maxf(desired.y, float(ground.position.y) + LOW_CLEARANCE_M)
    var motion := desired - origin
    var full_length := motion.length()
    if full_length <= 0.001:
        return
    var safe_length := _safe_length(space, origin, motion, full_length)
    var clear_ratio := safe_length / full_length
    _clearance = clear_ratio if snap or clear_ratio < _clearance \
        else lerpf(_clearance, clear_ratio, 1.0 - exp(-delta * 5.2))
    _boom_length = full_length * _clearance
    camera.position = origin + motion * _clearance
    camera.fov = fov if snap else lerpf(camera.fov, fov, 1.0 - exp(-delta * 3.0))
    if camera.position.distance_squared_to(look_target) > 0.001:
        camera.look_at(look_target, Vector3.UP)

func _update_free_look(heading_change: float, speed: float, dt: float, view: int) -> void:
    var mouse_active := not _mouse_pending.is_zero_approx()
    var was_locked := _free_locked and not _returning
    if mouse_active:
        _mouse_idle = 0.0
        _returning = false
        _free_locked = true
    else:
        _mouse_idle += dt
    if view == View.HOOD:
        _free_look.x = clampf(_free_look.x - _mouse_pending.x, -1.32, 1.32)
    elif was_locked:
        # Retain the view in world space while the vehicle turns under the camera.
        _free_look.x = wrapf(_free_look.x + heading_change - _mouse_pending.x, -PI, PI)
    else:
        _free_look.x = wrapf(_free_look.x - _mouse_pending.x, -PI, PI)
    _free_look.y = clampf(_free_look.y + _mouse_pending.y, LOWEST_ORBIT_PITCH, 0.88)
    _mouse_pending = Vector2.ZERO
    var delay := 3.0 if _free_look.y < -0.28 else 1.8
    if not mouse_active and _mouse_idle > delay and speed > 2.4:
        _returning = true
        var blend := 1.0 - exp(-dt * lerpf(1.8, 3.0, smoothstep(2.4, 25.0, speed)))
        _free_look.x = lerp_angle(_free_look.x, 0.0, blend)
        _free_look.y = lerpf(_free_look.y, 0.0, blend)
        if _free_look.length_squared() < 0.000025:
            _free_look = Vector2.ZERO
            _free_locked = false

func _follow_pivot(goal: Vector3, delta: float, snap: bool, inspecting: bool) -> void:
    if snap:
        _pivot = goal
        _vertical_speed = 0.0
        return
    # The body already supplies its interpolated horizontal pose each frame.
    # A second filter here pulls the camera away from the car as speed increases.
    _pivot.x = goal.x
    _pivot.z = goal.z
    # Exact critically damped step for the current target height.
    var response := 19.0 if inspecting else 12.0
    var offset := _pivot.y - goal.y
    var change := (_vertical_speed + response * offset) * delta
    var decay := exp(-response * delta)
    var next_offset := (offset + change) * decay
    var bounded_offset := clampf(next_offset, -0.32, 0.32)
    _pivot.y = goal.y + bounded_offset
    _vertical_speed = (_vertical_speed - response * change) * decay if next_offset == bounded_offset else 0.0

func _safe_length(space: PhysicsDirectSpaceState3D, origin: Vector3, motion: Vector3, full_length: float) -> float:
    _probe.transform = Transform3D(Basis.IDENTITY, origin)
    _probe.motion = motion
    var available := space.cast_motion(_probe)
    if available.size() == 2 and available[0] < 1.0:
        return maxf(0.0, full_length * available[0] - 0.06)
    return full_length
