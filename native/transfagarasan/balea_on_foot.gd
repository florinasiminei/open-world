extends CharacterBody3D

const Car := preload("res://native/transfagarasan/balea_car.gd")
const Appearance := preload("res://character/appearance_profile.gd")
const Avatar := preload("res://walk_avatar.gd")
const Locomotion := preload("res://character/pedestrian_locomotion.gd")
const FrontDoor := preload("res://native/vehicles/vehicle4em/cad_front_door.gd")
const Traversal := preload("res://native/transfagarasan/balea_ledge_traversal.gd")
const AVATAR_SCENE := preload("res://walk_avatar.tscn")
const GROUND_MASK := Car.ROAD_LAYER | Car.TERRAIN_LAYER
const CLIMB_MASK := GROUND_MASK | Car.BARRIER_LAYER | Traversal.SUPPORT_LAYER
const SOLID_MASK := CLIMB_MASK | Car.VEHICLE_LAYER
const RADIUS_M := 0.30
const HEIGHT_M := 1.94
const FLOOR_SNAP_M := 0.28
const STEP_UP_M := 0.26
const SWIM_ENTER_M := 0.94
const SWIM_EXIT_M := 0.68
const SWIM_CRUISE_MPS := 1.48
const SWIM_FAST_MPS := 2.10
const WALK_MPS := Locomotion.WALK_MPS
const RUN_MPS := Locomotion.RUN_MPS
const JUMP_MPS := 4.25
const JUMP_PREPARE_S := 0.090
const JUMP_BUFFER_S := 0.145
const COYOTE_S := 0.088
const REACH_M := 2.6
const SWING_MASK := GROUND_MASK | Car.BARRIER_LAYER
const OPEN_S := 0.38
const CROSS_S := 0.67
const CLOSE_S := 0.39
const APPROACH_S := 0.46
const ACCESS_OFFSETS := [Vector2.ZERO, Vector2(0.33, 0.0), Vector2(0.05, 0.39),
    Vector2(0.05, -0.36), Vector2(0.34, 0.40), Vector2(0.34, -0.36)]

enum Access { FREE, EXITING, ENTERING }
enum Motion { GROUND, PREPARE, RISE, FALL, LAND, TRAVERSE, SWIM }

var heading := Vector3.FORWARD
var active := false
var access_mode := Access.FREE
var motion := Motion.GROUND
var lake_height_at: Callable
var _avatar: Avatar
var _capsule := CapsuleShape3D.new()
var _clearance := PhysicsShapeQueryParameters3D.new()
var _camera_probe := PhysicsShapeQueryParameters3D.new()
var _orbit_forward := Vector3.FORWARD
var _pitch := 0.19
var _camera_distance := 3.4
var _camera_clear_distance := 3.4
var _camera_pivot_y := INF
var _standing_at := Vector3.ZERO
var _door: FrontDoor
var _access_time := 0.0
var _door_open_fraction := 1.0
var _approach_from := Vector3.ZERO
var _outside := Vector3.ZERO
var _face_forward := Vector3.FORWARD
var _grounded := false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _traversal := Traversal.new()
var _ledge: Traversal.Plan
var _ledge_time := 0.0
var _jump_buffer := 0.0
var _coyote := 0.0
var _takeoff_remaining := 0.0
var _landing_remaining := 0.0
var _landing_duration := 0.20
var _swimming := false
var _water_time := 0.0
var _dive_depth := 0.0
var _dive_input := 0.0
var _bottom_probe := PhysicsRayQueryParameters3D.new()
var _step_hit := KinematicCollision3D.new()
var _step_remaining := 0.0
var _step_direction := Vector3.ZERO
var _locomotion := Locomotion.new()
var _previous_ground_velocity := Vector3.INF

func _ready() -> void:
    collision_layer = 0
    collision_mask = SOLID_MASK
    floor_snap_length = FLOOR_SNAP_M
    _bottom_probe.collision_mask = GROUND_MASK
    floor_constant_speed = true
    floor_max_angle = deg_to_rad(49.0)
    _capsule.radius = RADIUS_M
    _capsule.height = HEIGHT_M
    var collider := CollisionShape3D.new()
    collider.shape = _capsule
    collider.position.y = HEIGHT_M * 0.5
    add_child(collider)
    _clearance.shape = _capsule
    _clearance.collision_mask = SOLID_MASK
    _clearance.exclude = [get_rid()]
    var sphere := SphereShape3D.new()
    sphere.radius = 0.16
    _camera_probe.shape = sphere
    _camera_probe.collision_mask = SOLID_MASK
    _camera_probe.exclude = [get_rid()]
    _avatar = AVATAR_SCENE.instantiate()
    _avatar.voice_input = true
    add_child(_avatar)
    hide()

func begin(car: Car, profile: Appearance) -> bool:
    for side in [-1, 1]:
        var door := car.front_doors.get(side) as FrontDoor
        if door == null:
            continue
        var swing := door.available_open_fraction(get_world_3d().direct_space_state, SWING_MASK)
        if swing <= 0.0:
            continue
        var feet := _clear_standing_point(door)
        if not feet.is_finite():
            continue
        _start_access(door, feet, swing, Access.EXITING)
        _standing_at = feet
        global_position = feet
        reset_physics_interpolation()
        _orbit_forward = _face_forward.rotated(Vector3.UP, door.side * 0.48)
        _pitch = 0.19
        _camera_clear_distance = _camera_distance
        _camera_pivot_y = INF
        _avatar.apply_appearance(profile)
        active = true
        return true
    return false

func begin_enter(car: Car) -> bool:
    if _ledge != null or _swimming or not _grounded:
        return false
    if global_position.distance_squared_to(car.global_position) > REACH_M * REACH_M:
        return false
    var side := -1 if car.to_local(global_position).x < 0.0 else 1
    var door := car.front_doors.get(side) as FrontDoor
    if door == null:
        return false
    var swing := door.available_open_fraction(get_world_3d().direct_space_state, SWING_MASK)
    if swing <= 0.0:
        return false
    var feet := _clear_standing_point(door, true)
    if not feet.is_finite():
        return false
    _approach_from = global_position
    _start_access(door, feet, swing, Access.ENTERING)
    return true

func _clear_standing_point(door: FrontDoor, entering := false) -> Vector3:
    var space := get_world_3d().direct_space_state
    var body := door.get_parent_node_3d()
    var outward := body.global_basis.x.slide(Vector3.UP).normalized() * door.side
    var aft := body.global_basis.z.slide(Vector3.UP).normalized()
    var hint := door.standing_hint()
    var sill := door.sill_hint()
    var opening := sill + outward * 0.12 + Vector3.UP * 0.48
    for offset: Vector2 in ACCESS_OFFSETS:
        var sample := hint + outward * offset.x + aft * offset.y
        var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(sample + Vector3.UP * 0.72,
            sample - Vector3.UP * 1.15, GROUND_MASK))
        if ground.is_empty() or ground.normal.y < cos(floor_max_angle):
            continue
        var feet: Vector3 = ground.position + Vector3.UP * 0.025
        if entering and feet.distance_squared_to(global_position) > 1.75 * 1.75:
            continue
        _clearance.transform = Transform3D(Basis.IDENTITY, feet + Vector3.UP * (HEIGHT_M * 0.5 + 0.055))
        if not space.intersect_shape(_clearance, 1).is_empty():
            continue
        var waist := feet + Vector3.UP * 0.58
        if not space.intersect_ray(PhysicsRayQueryParameters3D.create(opening, waist, SWING_MASK)).is_empty():
            continue
        if entering and feet.distance_squared_to(global_position) > 0.0025:
            var approach := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.58, waist, SOLID_MASK)
            if not space.intersect_ray(approach).is_empty():
                continue
        return feet
    return Vector3.INF

func _start_access(door: FrontDoor, outside: Vector3, open_fraction: float, mode: Access) -> void:
    _door = door
    _outside = outside
    _door_open_fraction = open_fraction
    _face_forward = (-door.get_parent_node_3d().global_basis.z).slide(Vector3.UP).normalized()
    _access_time = 0.0
    access_mode = mode
    _clear_motion()
    velocity = Vector3.ZERO

func step_access(dt: float) -> bool:
    _access_time += dt
    var entering := access_mode == Access.ENTERING
    var open_time := APPROACH_S if entering else OPEN_S
    var climb := maxf(0.0, _door.sill_hint().y - _outside.y - 0.32)
    var close_time := open_time + CROSS_S + minf(climb * 0.65, 0.34)
    var crossing := smoothstep(open_time, close_time, _access_time)
    _door.set_open(_door_open_fraction * smoothstep(open_time - OPEN_S, open_time, _access_time)
        * (1.0 - smoothstep(close_time, close_time + CLOSE_S, _access_time)))
    if entering and _access_time < open_time:
        var approach := _outside - _approach_from
        global_position = _approach_from.lerp(_outside, smoothstep(0.0, open_time, _access_time))
        var direction := approach.slide(Vector3.UP)
        heading = direction.normalized() if direction.length_squared() > 0.014 else _face_forward
        _avatar.pose(Vector3.UP, heading, Vector3.ZERO, approach.length() / open_time, dt)
    else:
        var seated := crossing if entering else 1.0 - crossing
        if seated <= 0.95:
            var seat := _door.seat_hint(0.495 * _avatar.appearance.height_m() / Avatar.MODEL_HEIGHT_M)
            var knees_clear := 4.0 * seated * (1.0 - seated)
            global_position = _outside.lerp(seat, seated) + Vector3.UP * ((0.09 + 0.28 * climb) * knees_clear)
            var lean := sin(seated * PI) * _door.side * 0.92
            heading = _face_forward.rotated(Vector3.UP, lean)
            _avatar.boarding_pose(Vector3.UP, heading, seated, dt)
            if not visible:
                show()
                reset_physics_interpolation()
        else:
            hide()
    if _access_time < close_time + CLOSE_S:
        return false
    _finish_access()
    if not entering:
        recover()
        _avatar.pose(Vector3.UP, heading, Vector3.ZERO, 0.0, dt)
    return entering

func _finish_access() -> void:
    if is_instance_valid(_door):
        _door.set_open(0.0)
    _door = null
    access_mode = Access.FREE

func end() -> void:
    _finish_access()
    _clear_motion()
    active = false
    velocity = Vector3.ZERO
    hide()

func recover() -> void:
    _clear_motion()
    global_position = _standing_at
    velocity = Vector3.ZERO
    _grounded = true
    _coyote = COYOTE_S
    _camera_pivot_y = INF
    reset_physics_interpolation()

func recovery_position() -> Vector3:
    return _standing_at

func apply_appearance(profile: Appearance) -> void:
    _avatar.apply_appearance(profile)

func step(input: Vector2, running: bool, jump: bool, dt: float, swim_vertical := 0.0) -> void:
    if _ledge != null:
        _step_ledge(dt)
        return
    var right := _orbit_forward.cross(Vector3.UP)
    var wish := right * input.x + _orbit_forward * input.y
    if _step_water(wish, running, swim_vertical, dt):
        return
    var direction := wish.normalized()
    var horizontal := velocity.slide(Vector3.UP)
    var was_grounded := _grounded
    _coyote = COYOTE_S if was_grounded else maxf(0.0, _coyote - dt)
    _jump_buffer = JUMP_BUFFER_S if jump else maxf(0.0, _jump_buffer - dt)
    _landing_remaining = maxf(0.0, _landing_remaining - dt)
    if _jump_buffer > 0.0 and _takeoff_remaining <= 0.0 and _landing_remaining < 0.06 and _coyote > 0.0:
        _jump_buffer = 0.0
        if was_grounded:
            var toward := direction if not direction.is_zero_approx() else heading
            _ledge = _traversal.probe(self, toward, RADIUS_M, _avatar.appearance.height_m(), CLIMB_MASK)
            if _ledge != null:
                _ledge_time = 0.0
                _coyote = 0.0
                _step_ledge(dt)
                return
        _takeoff_remaining = JUMP_PREPARE_S if was_grounded else dt
        _landing_remaining = 0.0
    var previous_heading := heading
    heading = _locomotion.turn(heading, wish, horizontal, was_grounded, dt)
    var floor_normal := get_floor_normal() if was_grounded and is_on_floor() else Vector3.UP
    horizontal = _locomotion.move(horizontal, heading, wish, running, was_grounded, floor_normal, dt)
    var vertical := velocity.y - _gravity * dt
    if _takeoff_remaining > 0.0:
        _takeoff_remaining -= dt
        if _takeoff_remaining <= 0.0:
            vertical = JUMP_MPS
            _coyote = 0.0
            _takeoff_remaining = 0.0
    if was_grounded and is_on_wall() and vertical <= 0.0 and direction.dot(heading) > 0.35:
        _step_small_obstacle(direction)
    if _step_remaining > 0.0:
        _step_remaining = maxf(0.0, _step_remaining - dt) if wish.dot(_step_direction) > 0.10 else 0.0
        if vertical > 0.0:
            _step_remaining = 0.0
        elif _step_remaining > 0.0:
            vertical = 0.0
        floor_snap_length = 0.0 if _step_remaining > 0.0 else FLOOR_SNAP_M
    velocity = horizontal + Vector3.UP * vertical
    move_and_slide()
    _grounded = is_on_floor() or _step_remaining > 0.0
    if _grounded and not was_grounded and vertical < -1.15:
        _landing_duration = lerpf(0.17, 0.34, smoothstep(2.0, 7.5, -vertical))
        _landing_remaining = _landing_duration
    var travel := get_real_velocity()
    if is_on_floor():
        travel = (travel - get_platform_velocity()).slide(get_floor_normal())
    else:
        travel = travel.slide(Vector3.UP)
    var acceleration := Vector3.ZERO
    if _grounded and _previous_ground_velocity.is_finite():
        acceleration = (travel - _previous_ground_velocity) / maxf(dt, 0.0001)
    _previous_ground_velocity = travel if _grounded else Vector3.INF
    var bank := clampf(acceleration.dot(heading.cross(Vector3.UP)) * 0.023, -0.14, 0.14)
    var pitch := clampf(acceleration.dot(heading) * 0.016, -0.10, 0.13)
    # When braking into a turn the direction of motion can lag behind the torso.
    # Use that difference for a small anticipatory lean, faded out at low speed.
    if _grounded and travel.length() > 0.2:
        var alignment := travel.slide(Vector3.UP).normalized().signed_angle_to(heading, Vector3.UP)
        bank += clampf(alignment * 0.045, -0.055, 0.055) * smoothstep(0.2, 1.3, travel.length())
        bank = clampf(bank, -0.16, 0.16)
    # Each foot travels a short arc around the hips during a stationary turn.
    var pivot_speed := 0.16 * previous_heading.angle_to(heading) / maxf(dt, 0.0001)
    _pose_motion(maxf(travel.length(), pivot_speed), bank, dt, pitch)

func _step_small_obstacle(direction: Vector3) -> void:
    # Check head clearance and landing support before lifting the capsule.
    # Only the vertical offset is applied; horizontal motion keeps its normal speed.
    var rise := Vector3.UP * STEP_UP_M
    var look_ahead := direction * (RADIUS_M + 0.09)
    var raised := global_transform.translated(rise)
    if test_move(global_transform, rise) or test_move(raised, look_ahead):
        return
    var reach := Vector3.DOWN * (STEP_UP_M + 0.06)
    if test_move(raised.translated(look_ahead), reach, _step_hit) and _step_hit.get_normal().y > 0.69:
        var lift := STEP_UP_M + _step_hit.get_travel().y
        if lift > 0.032:
            var collision := move_and_collide(Vector3.UP * minf(lift + 0.016, STEP_UP_M))
            if collision == null:
                _step_remaining = 0.22
                _step_direction = direction

func _pose_motion(speed: float, bank: float, dt: float, pitch := 0.0) -> void:
    if _takeoff_remaining > 0.0:
        motion = Motion.PREPARE
        _avatar.action_pose(heading, &"Takeoff", _avatar.action_rate(&"Takeoff", JUMP_PREPARE_S), 0.04, dt)
    elif not _grounded:
        motion = Motion.RISE if velocity.y > 0.15 else Motion.FALL
        var clip := &"Jump" if motion == Motion.RISE else &"Fall"
        _avatar.action_pose(heading, clip, 1.0, 0.09, dt)
    elif _landing_remaining > 0.0:
        motion = Motion.LAND
        _avatar.action_pose(heading, &"Land", _avatar.action_rate(&"Land", _landing_duration), 0.06, dt)
    else:
        motion = Motion.GROUND
        _avatar.set_walk_bank(bank, dt, pitch)
        _avatar.pose(Vector3.UP, heading, Vector3.ZERO, speed, dt)
        _avatar.ground_feet(self, CLIMB_MASK, heading, speed, dt)

func _step_water(wish: Vector3, running: bool, swim_vertical: float, dt: float) -> bool:
    if not lake_height_at.is_valid():
        return false
    var feet := global_position
    var level: float = lake_height_at.call(feet)
    var transition_depth := SWIM_EXIT_M if _swimming else SWIM_ENTER_M
    if not is_finite(level) or level - feet.y < transition_depth:
        _set_swimming(false)
        return false
    # Test the physical bank in front of the current capsule. This lets a
    # swimmer rise onto shallows while the dry-land motor takes over.
    var probe := feet + wish.limit_length() * (0.25 if _swimming else 0.0)
    _bottom_probe.from = Vector3(probe.x, level + 0.10, probe.z)
    _bottom_probe.to = _bottom_probe.from - Vector3.UP * 1.65
    var bed := get_world_3d().direct_space_state.intersect_ray(_bottom_probe)
    var bottom := float(bed.position.y) if not bed.is_empty() else -INF
    if not _swimming and level - bottom < SWIM_ENTER_M:
        return false
    _set_swimming(true)
    _water_time += dt
    var direction := wish.normalized()
    if not direction.is_zero_approx():
        var turn := heading.signed_angle_to(direction, Vector3.UP)
        heading = heading.rotated(Vector3.UP, clampf(turn, -3.4 * dt, 3.4 * dt))
    var thrust := direction * minf(wish.length(), 1.0) * (SWIM_FAST_MPS if running else SWIM_CRUISE_MPS)
    if _dive_depth > 0.4 and not is_finite(lake_height_at.call(probe)):
        thrust = Vector3.ZERO
        _dive_depth = 0.0
    var planar := velocity.slide(Vector3.UP).lerp(thrust, 1.0 - exp(-2.8 * dt))
    var bob := sin(_water_time * TAU * 0.78) * 0.035
    var float_depth := _avatar.appearance.height_m() * 0.60
    var depth_now := maxf(0.0, level - feet.y - float_depth)
    if absf(swim_vertical) > 0.01:
        _dive_depth = maxf(0.0, depth_now - swim_vertical * 0.58)
    elif absf(_dive_input) > 0.01:
        _dive_depth = depth_now
    _dive_input = swim_vertical
    var target_y := maxf(level - float_depth - _dive_depth + bob, minf(bottom + 0.04, level + 0.03))
    var buoyancy := (target_y - feet.y) * 19.0 - velocity.y * 8.7
    var lift := clampf(velocity.y + buoyancy * dt, -2.8, 2.6)
    velocity = planar + Vector3.UP * lift
    move_and_slide()
    var speed := get_real_velocity().slide(Vector3.UP).length()
    var head_offset := move_toward(level - global_position.y, float_depth, depth_now) + 0.17 + bob
    _avatar.swim_pose(heading, speed, head_offset, dt, absf(swim_vertical) * smoothstep(0.1, 0.6, depth_now))
    return true

func _set_swimming(value: bool) -> void:
    if _swimming == value:
        return
    _swimming = value
    _locomotion.reset()
    _previous_ground_velocity = Vector3.INF
    floor_snap_length = 0.0 if value else FLOOR_SNAP_M
    motion_mode = MOTION_MODE_FLOATING if value else MOTION_MODE_GROUNDED
    if value:
        motion = Motion.SWIM
        _grounded = false
        _coyote = 0.0
        _jump_buffer = 0.0
        _takeoff_remaining = 0.0
        _landing_remaining = 0.0
        _water_time = 0.0
        _dive_depth = 0.0
        _dive_input = 0.0
        _step_remaining = 0.0
        velocity.y = clampf(velocity.y, -2.8, 2.6)

func update_surface_exposure(rain_exposure: float, dt: float, wind := Vector3.ZERO, daylight := 0.6) -> void:
    _avatar.update_environment(1.0 if _swimming else rain_exposure, wind, daylight, _swimming and _dive_depth > 0.26, dt)

func is_swimming() -> bool:
    return _swimming

func swim_wake() -> float:
    return clampf(0.12 + velocity.slide(Vector3.UP).length() * 0.44, 0.0, 1.0) * (1.0 - smoothstep(0.12, 0.9, _dive_depth))

func _step_ledge(dt: float) -> void:
    _ledge_time += dt
    var progress := clampf(_ledge_time / _ledge.duration, 0.0, 1.0)
    var start := global_position
    var desired := _ledge.at(progress)
    move_and_collide(desired - start, false, 0.007)
    velocity = (global_position - start) / dt
    if global_position.distance_squared_to(desired) > 0.032 * 0.032:
        _clear_motion()
        _grounded = false
        _pose_motion(0.0, 0.0, dt)
        return
    var turn := heading.signed_angle_to(_ledge.heading, Vector3.UP)
    heading = heading.rotated(Vector3.UP, clampf(turn, -dt * 10.0, dt * 10.0))
    var clip := &"Vault" if _ledge.vault else &"Mantle"
    var push := smoothstep(0.22, 0.47, progress) * (1.0 - smoothstep(0.51, 0.63, progress))
    var tuck := (_ledge.lift.y - _ledge.start.y) * (0.22 if _ledge.vault else 0.44)
    var lean := (_ledge.heading * (0.065 if _ledge.vault else 0.18) - Vector3.UP * tuck) * push
    var grip := smoothstep(0.10, 0.28, progress) * (1.0 - smoothstep(0.51, 0.66, progress))
    _avatar.grip_ledge(_ledge.left_hand, _ledge.right_hand, grip * (0.50 if _ledge.vault else 0.95))
    _avatar.action_pose(heading, clip, _avatar.action_rate(clip, _ledge.duration), 0.10, dt, lean)
    motion = Motion.TRAVERSE
    if progress >= 1.0:
        var stepped_down := _ledge.vault and _ledge.transfer.y - _ledge.landing.y > 0.24
        _clear_motion()
        _grounded = true
        if stepped_down:
            _landing_remaining = 0.16
            _landing_duration = 0.16
        velocity = Vector3.ZERO

func _clear_motion() -> void:
    _set_swimming(false)
    _locomotion.reset()
    _previous_ground_velocity = Vector3.INF
    _avatar.clear_feet()
    _step_remaining = 0.0
    floor_snap_length = FLOOR_SNAP_M
    _ledge = null
    motion = Motion.GROUND
    _takeoff_remaining = 0.0
    _landing_remaining = 0.0
    _jump_buffer = 0.0
    _coyote = 0.0
    _avatar.grip_ledge(Vector3.ZERO, Vector3.ZERO, 0.0)

func orbit(relative: Vector2) -> void:
    _orbit_forward = _orbit_forward.rotated(Vector3.UP, -relative.x * 0.0034)
    _pitch = clampf(_pitch + relative.y * 0.0028, -0.32, 1.08)

func zoom(distance_delta: float) -> void:
    _camera_distance = clampf(_camera_distance + distance_delta, 1.8, 5.2)

func position_camera(camera: Camera3D, dt: float) -> void:
    var pivot := get_global_transform_interpolated().origin + _avatar.position * (0.32 if _swimming else 0.58) \
        + Vector3.UP * (_avatar.appearance.height_m() * (0.65 if _swimming else 0.78))
    if not is_finite(_camera_pivot_y):
        _camera_pivot_y = pivot.y
    var rate := 18.0 if motion == Motion.GROUND else 11.0
    _camera_pivot_y = clampf(lerpf(_camera_pivot_y, pivot.y, 1.0 - exp(-dt * rate)), pivot.y - 0.26, pivot.y + 0.26)
    pivot.y = _camera_pivot_y
    var boom_direction := -_orbit_forward * cos(_pitch) + Vector3.UP * sin(_pitch)
    _camera_probe.transform = Transform3D(Basis.IDENTITY, pivot)
    _camera_probe.motion = boom_direction * _camera_distance
    var clearance := get_world_3d().direct_space_state.cast_motion(_camera_probe)
    var target := _camera_distance
    if clearance.size() == 2 and clearance[0] < 1.0:
        target = maxf(_camera_distance * clearance[0] - 0.07, 0.25)
    _camera_clear_distance = minf(target,
        lerpf(_camera_clear_distance, target, 1.0 - exp(-dt * 13.0)))
    camera.fov = 66.0
    camera.global_position = pivot + boom_direction * _camera_clear_distance
    camera.look_at(pivot, Vector3.UP)
