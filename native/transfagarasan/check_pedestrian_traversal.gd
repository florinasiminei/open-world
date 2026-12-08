extends SceneTree

const Walk := preload("res://native/transfagarasan/balea_on_foot.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const DT := 1.0 / 120.0
var _failures := 0
var _capture_dir := ""
var _camera: Camera3D
var _reach_error := INF

func _initialize() -> void:
    call_deferred("_run")

func _check(condition: bool, label: String) -> void:
    _failures += int(not condition)
    print(("PASS " if condition else "FAIL ") + label)

func _run() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--capture-dir="):
            _capture_dir = arg.trim_prefix("--capture-dir=")
    if not _capture_dir.is_empty() and DisplayServer.get_name() != "headless":
        _set_capture_scene()
    var floor := _box(Vector3(0, -0.5, 0), Vector3(80, 1, 80), Car.TERRAIN_LAYER)
    var actor := Walk.new()
    root.add_child(actor)
    actor.show()
    var clips := actor._avatar.animations.get_animation_list()
    var includes_all := true
    for clip in ["Idle", "Walk", "Run", "Takeoff", "Jump", "Fall", "Land", "Vault", "Mantle", "Board", "Tread", "Swim"]:
        includes_all = includes_all and clips.has(clip)
    _check(includes_all, "All locomotion and entry clips loaded from Traveler")
    var hand_rig := actor._avatar._hand_ik
    _check(hand_rig != null and hand_rig._arms.size() == 2 and hand_rig._arms[0].z >= 0
        and hand_rig._arms[1].z >= 0, "Both shoulder, elbow and wrist chains mapped")
    hand_rig.modification_processed.connect(_measure_grip.bind(hand_rig))

    await _place(actor, Vector3.ZERO)
    for i in range(24):
        await physics_frame
        actor.step(Vector2.ZERO, false, false, DT)
    var foot_rig := actor._avatar._foot_ik
    _check(foot_rig._legs.size() == 2 and foot_rig._anchors[0].is_finite()
        and foot_rig._anchors[1].is_finite() and foot_rig._weights[0] > 0.25,
        "Feet find and hold the physical floor (%s, %s)" % [str(foot_rig._anchors), str(foot_rig._weights)])
    for i in range(90):
        await physics_frame
        actor.step(Vector2.UP * -1.0, true, false, DT)
    _check(actor.is_on_floor() and absf(actor.velocity.z + Walk.RUN_MPS) < 0.08,
        "Progressive acceleration reaches running speed")
    await _check_reversal(actor)
    _check_gait_phase(actor)
    var motor := Walk.Locomotion.new()
    var slope := Vector3(0, 1, 0.8).normalized()
    var uphill := motor.move(Vector3.FORWARD * Walk.RUN_MPS, Vector3.FORWARD, Vector3.FORWARD, true, true, slope, 1.0)
    var contour := motor.move(Vector3.RIGHT * Walk.RUN_MPS, Vector3.RIGHT, Vector3.RIGHT, true, true, slope, 1.0)
    _check(uphill.length() < contour.length() * 0.8 and is_equal_approx(contour.length(), Walk.RUN_MPS),
        "Uphill speed decreases while traversing the contour retains level speed")
    _check(motor.move(uphill, Vector3.BACK, Vector3.ZERO, false, false, Vector3.UP, DT).is_equal_approx(uphill),
        "Releasing input in flight preserves horizontal momentum")
    await _place(actor, Vector3.ZERO)
    var jump := await _attempt(actor, Vector2.ZERO, 160, "salt")
    var phases: Array = jump.phases
    _check(phases == [Walk.Motion.PREPARE, Walk.Motion.RISE, Walk.Motion.FALL, Walk.Motion.LAND, Walk.Motion.GROUND]
        and actor.is_on_floor(), "Jump plays preparation, lift, fall and impact in order")
    _check(jump.peak > 0.78 and jump.peak < 1.0, "Jump apex %.3f m" % jump.peak)

    var ledge := _box(Vector3(0, 0.62, -1.68), Vector3(2.2, 1.24, 2.0), Car.BARRIER_LAYER)
    await _place(actor, Vector3.ZERO)
    _reach_error = INF
    var climb := await _attempt(actor, Vector2(0, 1), 165, "catarare")
    _check(climb.traversal == &"Mantle" and absf(actor.global_position.y - 1.24) < 0.07
        and actor.is_on_floor(), "Mantle reaches a 1.24 m platform")
    _check(climb.grip > 0.70, "Hands engage the ledge during mantle")
    if _camera != null:
        _check(_reach_error < 0.16, "Closest bilateral wrist contact %.3f m" % _reach_error)
    ledge.queue_free()

    var rail := _box(Vector3(0, 0.30, -0.68), Vector3(2.5, 0.60, 0.18), Car.BARRIER_LAYER)
    await _place(actor, Vector3.ZERO)
    var vault := await _attempt(actor, Vector2(0, 1), 145, "parapet")
    _check(vault.traversal == &"Vault" and actor.global_position.z < -1.12
        and actor.is_on_floor(), "Vault clears 0.60 m barrier and lands on the far side")
    rail.queue_free()

    var collision_face := _strip(Vector3(-1.25, 0.0, -0.59), Vector3(1.25, 0.0, -0.59),
        Vector3(-1.25, 0.77, -0.59), Vector3(1.25, 0.77, -0.59), Car.BARRIER_LAYER)
    var collision_top := _strip(Vector3(-1.25, 0.77, -0.59), Vector3(1.25, 0.77, -0.59),
        Vector3(-1.25, 0.77, -0.76), Vector3(1.25, 0.77, -0.76), Walk.Traversal.SUPPORT_LAYER)
    await _place(actor, Vector3.ZERO)
    var roadside := await _attempt(actor, Vector2(0, 1), 145)
    _check(roadside.traversal == &"Vault" and actor.global_position.z < -1.12,
        "DN7C-style road rail accepts the pedestrian-only cap")
    collision_face.queue_free()
    collision_top.queue_free()

    var tall := _box(Vector3(0, 1.0, -1.68), Vector3(2.2, 2.0, 2.0), Car.BARRIER_LAYER)
    await _place(actor, Vector3.ZERO)
    var rejected := await _attempt(actor, Vector2(0, 1), 130)
    _check(rejected.traversal.is_empty() and actor.global_position.z > -0.57,
        "Tall wall blocks traversal")
    tall.queue_free()
    var low := _box(Vector3(0, 0.55, -1.68), Vector3(2.2, 1.10, 2.0), Car.BARRIER_LAYER)
    var roof := _box(Vector3(0, 2.45, -1.68), Vector3(2.2, 0.20, 2.0), Car.BARRIER_LAYER)
    await _place(actor, Vector3.ZERO)
    var blocked := await _attempt(actor, Vector2(0, 1), 130)
    _check(blocked.traversal.is_empty(), "Insufficient clearance above a ledge rejects traversal")
    low.queue_free()
    roof.queue_free()
    floor.queue_free()
    var platform := _box(Vector3(0, -0.5, 5), Vector3(12, 1, 11.85), Car.TERRAIN_LAYER)
    var cliff_rail := _box(Vector3(0, 0.30, -0.68), Vector3(2.5, 0.60, 0.18), Car.BARRIER_LAYER)
    await _place(actor, Vector3.ZERO)
    var drop := await _attempt(actor, Vector2(0, 1), 135)
    _check(drop.traversal.is_empty(), "Vault rejects a drop with no landing support")
    platform.queue_free()
    cliff_rail.queue_free()
    await _check_swimming(actor)
    quit(0 if _failures == 0 else 1)

func _check_reversal(actor: Walk) -> void:
    var slowest := Walk.RUN_MPS
    for i in range(160):
        await physics_frame
        actor.step(Vector2.UP, true, false, DT)
        if i == 0:
            _check(actor.heading.angle_to(Vector3.FORWARD) < deg_to_rad(1.0) and actor.velocity.z < 0.0,
                "Opposite input begins a pivot while retaining forward momentum")
        slowest = minf(slowest, actor.velocity.slide(Vector3.UP).length())
    _check(slowest < Walk.WALK_MPS and actor.velocity.z > Walk.RUN_MPS - 0.10,
        "Running reversal brakes before accelerating back to full speed")
    var release := actor.global_position
    for i in range(75):
        await physics_frame
        actor.step(Vector2.ZERO, false, false, DT)
    _check(actor.velocity.slide(Vector3.UP).length() < 0.01 and actor.global_position.distance_to(release) < 1.2,
        "Release from a run brings the capsule to rest")

func _check_gait_phase(actor: Walk) -> void:
    var avatar := actor._avatar
    var player := avatar.animations
    avatar._play(&"Walk", 0.0, 1.0, true)
    player.seek(player.get_animation(&"Walk").length * 0.94, true)
    avatar._play(&"Run", 0.23, 1.0, true)
    var run_phase := player.current_animation_position / player.current_animation_length
    avatar._play(&"Walk", 0.22, 1.0, true)
    var walk_phase := player.current_animation_position / player.current_animation_length
    _check(absf(run_phase - 0.007) < 0.002 and absf(walk_phase - 0.94) < 0.002,
        "Walk and run transfer the same stride across the cycle boundary and back")

func _check_swimming(actor: Walk) -> void:
    _box(Vector3(0, -0.5, 1.7), Vector3(8, 1, 9.0), Car.TERRAIN_LAYER)
    var bank := _box(Vector3(0, -1.31, -5.0), Vector3(8, 0.45, 5.4), Car.TERRAIN_LAYER)
    bank.rotation.x = -0.40
    _box(Vector3(0, -2.52, -17.3), Vector3(8, 0.75, 20.0), Car.TERRAIN_LAYER)
    actor.lake_height_at = func(at: Vector3) -> float: return 0.0 if at.z < -2.9 else INF
    await _place(actor, Vector3(0, 0.0, -1.0))
    for i in range(410):
        await physics_frame
        actor.step(Vector2(0, 1), false, false, DT)
    _check(actor.is_swimming() and actor._avatar._clip == &"Swim" and actor.global_position.z < -5.7,
        "Walker transitions to a stroke on the submerged bank (%s %s)" % [str(actor.global_position), actor._avatar._clip])
    for i in range(160):
        await physics_frame
        actor.step(Vector2.ZERO, false, false, DT)
    _check(actor.is_swimming() and actor._avatar._clip == &"Tread" and absf(actor.velocity.y) < 0.25
        and actor.global_position.y > -1.45, "Buoyancy maintains the surface during treading (%s %s)" % [str(actor.global_position), actor._avatar._clip])
    for i in range(260):
        await physics_frame
        actor.step(Vector2.ZERO, false, false, DT, -1.0)
    _check(actor.global_position.y < -1.63 and actor.global_position.y > -2.35 and actor.is_swimming(),
        "Diving meets the submerged bed (%s)" % str(actor.global_position))
    for i in range(260):
        await physics_frame
        actor.step(Vector2.ZERO, false, false, DT, 1.0)
    _check(actor.global_position.y > -1.22 and actor.is_swimming(),
        "Ascent returns to surface buoyancy (%s)" % str(actor.global_position))
    for i in range(690):
        await physics_frame
        actor.step(Vector2(0, -1), false, false, DT)
    _check(not actor.is_swimming() and actor.is_on_floor() and actor.global_position.z > -2.9,
        "Walker climbs onto the shallows and returns to land (%s %s)" % [str(actor.global_position), actor._avatar._clip])

func _place(actor: Walk, at: Vector3) -> void:
    await physics_frame
    actor._standing_at = at + Vector3.UP * 0.025
    actor.heading = Vector3.FORWARD
    actor.recover()
    for i in range(8):
        await physics_frame
        actor.step(Vector2.ZERO, false, false, DT)

func _attempt(actor: Walk, direction: Vector2, frames: int, capture := "") -> Dictionary:
    var phases: Array[Walk.Motion] = []
    var peak := actor.global_position.y
    var grip := 0.0
    var traversal := &""
    for i in range(frames):
        await physics_frame
        actor.step(direction if i < 10 else Vector2.ZERO, false, i == 0, DT)
        if phases.is_empty() or phases[-1] != actor.motion:
            phases.append(actor.motion)
        if actor.motion == Walk.Motion.TRAVERSE:
            traversal = actor._avatar._clip
            grip = maxf(grip, actor._avatar._hand_ik.influence)
        peak = maxf(peak, actor.global_position.y)
        if _camera != null and not capture.is_empty() and i in [8, 24, 42, 64, 86, 108]:
            _camera.look_at(Vector3(0, 1.23 + actor.global_position.y * 0.45, actor.global_position.z * 0.65))
            await RenderingServer.frame_post_draw
            var path := _capture_dir.path_join("%s-%03d.png" % [capture, i])
            if root.get_texture().get_image().save_png(path) != OK:
                _check(false, "Saved " + path)
    return {"phases": phases, "peak": peak, "grip": grip, "traversal": traversal}

func _box(center: Vector3, size: Vector3, layer: int) -> StaticBody3D:
    var body := StaticBody3D.new()
    body.collision_layer = layer
    body.collision_mask = 0
    body.position = center
    var collider := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = size
    collider.shape = shape
    body.add_child(collider)
    root.add_child(body)
    if _camera != null:
        var mesh := MeshInstance3D.new()
        var box := BoxMesh.new()
        box.size = size
        mesh.mesh = box
        var material := StandardMaterial3D.new()
        material.albedo_color = Color("#40535a") if layer == Car.TERRAIN_LAYER else Color("#bcaa91")
        material.roughness = 0.83
        mesh.material_override = material
        body.add_child(mesh)
    return body

func _strip(a: Vector3, b: Vector3, c: Vector3, d: Vector3, layer: int) -> StaticBody3D:
    var body := StaticBody3D.new()
    body.collision_layer = layer
    body.collision_mask = 0
    var collider := CollisionShape3D.new()
    var shape := ConcavePolygonShape3D.new()
    shape.set_faces(PackedVector3Array([a, b, c, b, d, c]))
    shape.backface_collision = true
    collider.shape = shape
    body.add_child(collider)
    root.add_child(body)
    return body

func _set_capture_scene() -> void:
    if DirAccess.make_dir_recursive_absolute(_capture_dir) != OK:
        _check(false, "Capture folder created")
        return
    var world := WorldEnvironment.new()
    world.environment = Environment.new()
    world.environment.background_mode = Environment.BG_COLOR
    world.environment.background_color = Color("#283740")
    world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    world.environment.ambient_light_color = Color("#ccd9e9")
    world.environment.ambient_light_energy = 0.72
    root.add_child(world)
    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-42, -50, 0)
    light.shadow_enabled = true
    root.add_child(light)
    _camera = Camera3D.new()
    _camera.position = Vector3(5.15, 2.45, 0.55)
    _camera.fov = 43.0
    root.add_child(_camera)
    _camera.make_current()

func _measure_grip(hand_rig: SkeletonModifier3D) -> void:
    if hand_rig.influence < 0.70:
        return
    var skeleton := hand_rig.get_skeleton()
    var error := 0.0
    for i in range(hand_rig._arms.size()):
        var wrist_index: int = hand_rig._arms[i].z
        var wrist := skeleton.global_transform * skeleton.get_bone_global_pose(wrist_index).origin
        error = maxf(error, wrist.distance_to(hand_rig._targets[i]))
    _reach_error = minf(_reach_error, error)
