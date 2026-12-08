extends SceneTree

const Avatar := preload("res://walk_avatar.tscn")
const Profile := preload("res://character/appearance_profile.gd")
const MusclePose := preload("res://character/muscle_pose.gd")

var _failures := 0

func _initialize() -> void:
    run.call_deferred()

func check(condition: bool, message: String) -> void:
    if not condition:
        _failures += 1
        push_error(message)

func run() -> void:
    var avatar = Avatar.instantiate()
    root.add_child(avatar)
    for model in 2:
        var profile := Profile.new()
        profile.body_model = model
        avatar.apply_appearance(profile)
        if avatar._face_mesh == null or avatar._skeleton == null or avatar._foot_ik == null:
            check(false, "Playable body, skeleton and foot IK are required")
            continue
        var rig: Skeleton3D = avatar._skeleton
        var face: MeshInstance3D = avatar._face_mesh
        var outfit: MeshInstance3D = avatar._tops["shirt"][0]
        check_stature(avatar, profile, rig)
        check_controls(avatar, profile, outfit)
        check_blink(avatar, profile)
        check_cloth_step(avatar)
        check_mesh(face, avatar._model_height())
        var neutral := Profile.new()
        neutral.body_model = model
        avatar.apply_appearance(neutral)
        avatar.animations.stop()
        rig.reset_bone_poses()
        check_drivers(rig)
        if DisplayServer.get_name() != "headless":
            check_knee_section(face, rig)
    avatar.free()
    print("Avatar deformation failures: %d" % _failures)
    quit(1 if _failures else 0)

func check_stature(avatar: Node3D, profile: Profile, rig: Skeleton3D) -> void:
    var feet: SkeletonModifier3D = avatar._foot_ik
    var neutral_sole: float = feet.sole_height(0)
    var neutral_height := profile.height_m()
    var ankle := rig.get_bone_global_rest(rig.find_bone(&"LeftFoot")).origin
    var hips := rig.get_bone_global_rest(rig.find_bone(&"Hips")).origin
    var height_fraction := (hips.y - ankle.y) / float(avatar._model_height())
    # Rig pivots are approximate landmarks; this broad guard catches broken
    # metre units and implausible leg/trunk splits without treating them as scans.
    check(height_fraction > 0.41 and height_fraction < 0.58, "Hip-to-ankle ratio: %f" % height_fraction)
    var max_sole_error := 0.0
    for stature in [-1.0, 1.0]:
        profile.stature = stature
        avatar.apply_appearance(profile)
        var expected := neutral_sole * profile.height_m() / neutral_height
        max_sole_error = maxf(max_sole_error, absf(float(feet.sole_height(0)) - expected))
        check(is_equal_approx(feet.sole_height(0), expected), "Stature scales the planted-ankle target")
        check(is_equal_approx(avatar.visual.scale.y * avatar._model_height(), profile.height_m()),
            "Visual stature matches the profile in metres")
    print("Model %d hip-to-ankle/stature %.3f, max scaled sole error %.3f mm" %
        [profile.body_model, height_fraction, max_sole_error * 1000.0])

func check_controls(avatar: Node3D, profile: Profile, outfit: MeshInstance3D) -> void:
    profile.body_fat = 1.75
    profile.fat_abdominal = -0.35
    profile.ribcage_depth = 0.45
    profile.stature = NAN
    profile.waist_width = NAN
    avatar.apply_appearance(profile)
    for channel: StringName in [&"body_fat_up", &"fat_abdominal_down", &"ribcage_depth_up"]:
        var expected: float = {&"body_fat_up": 1.0, &"fat_abdominal_down": 0.35, &"ribcage_depth_up": 0.45}[channel]
        var index := outfit.find_blend_shape_by_name(channel)
        check(index >= 0 and is_equal_approx(outfit.get_blend_shape_value(index), expected)
            and is_equal_approx(avatar._face_weight(channel), expected), "Combined control follows body and clothing: " + channel)
    check(is_finite(avatar.visual.scale.y) and is_zero_approx(avatar._face_weight(&"waist_width")),
        "Non-finite stature and signed morphs resolve to neutral")
    profile.body_fat = -1.75
    avatar.apply_appearance(profile)
    check(is_zero_approx(avatar._face_weight(&"body_fat_up")) and is_equal_approx(avatar._face_weight(&"body_fat_down"), 1.0),
        "Crossing neutral clears the opposite body-fat target")

func check_blink(avatar: Node3D, profile: Profile) -> void:
    profile.eye_opening = 1.0
    avatar.apply_appearance(profile)
    for i in 9:
        var closure := i / 8.0
        avatar.set_expression(&"eyeBlinkLeft", closure)
        check(is_equal_approx(avatar._face_weight(&"eye_opening_blink_left"), closure)
            and is_zero_approx(avatar._face_weight(&"eye_opening_blink_right")),
            "A unilateral blink applies a continuous correction on its own side")
    profile.eye_opening = -0.4
    avatar.apply_appearance(profile)
    check(is_equal_approx(avatar._face_weight(&"eye_opening_blink_left"), -0.4),
        "Editing identity during closure reapplies the signed corrective")
    avatar.set_expression(&"eyeBlinkLeft", 0.0)
    check(is_zero_approx(avatar._face_weight(&"eye_opening_blink_left")), "Reopening clears the corrective")

func check_cloth_step(avatar: Node3D) -> void:
    for moisture in [0.0, 1.0]:
        avatar._moisture = moisture
        avatar._cloth_deflection = Vector2.ZERO
        avatar._cloth_velocity = Vector2.ZERO
        var target := Vector2(0.2, 0.65)
        avatar._advance_cloth_spring(target, 0.25)
        var displacement: Vector2 = avatar._cloth_deflection
        var velocity: Vector2 = avatar._cloth_velocity
        avatar._cloth_deflection = Vector2.ZERO
        avatar._cloth_velocity = Vector2.ZERO
        for i in 30:
            avatar._advance_cloth_spring(target, 1.0 / 120.0)
        check(displacement.distance_to(avatar._cloth_deflection) < 0.00001
            and velocity.distance_to(avatar._cloth_velocity) < 0.00001, "Cloth is independent of frame partition for constant input")
        for i in 16:
            avatar._advance_cloth_spring(Vector2.ZERO, 0.25)
        check(Vector2(avatar._cloth_deflection).length() < 0.00001, "Cloth settles after the load is removed")

func check_mesh(face: MeshInstance3D, model_height: float) -> void:
    var mesh := face.mesh as ArrayMesh
    if mesh == null or mesh.get_surface_count() == 0:
        check(false, "Playable body requires an indexed ArrayMesh")
        return
    var crown := -INF
    for surface in mesh.get_surface_count():
        var arrays := mesh.surface_get_arrays(surface)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
        var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
        var valid := not vertices.is_empty() and normals.size() == vertices.size() and not indices.is_empty() and indices.size() % 3 == 0
        for i in vertices.size():
            crown = maxf(crown, vertices[i].y)
            valid = valid and vertices[i].is_finite() and normals[i].is_finite() and absf(normals[i].length() - 1.0) < 0.01
        for index in indices:
            valid = valid and index >= 0 and index < vertices.size()
        check(valid, "Body mesh has finite positions, unit normals and valid triangle indices")
    check(absf(crown - model_height) < 0.002, "Rest mesh crown agrees with the model's metric calibration")

func check_drivers(rig: Skeleton3D) -> void:
    var driver := MusclePose.new(rig)
    var weights := {}
    var collect := func(channel: StringName, value: float) -> void: weights[channel] = value
    driver.apply(collect, 0.0, 0.0, 0.0)
    var neutral := weights.duplicate()
    check(neutral.size() == 32, "All muscle and corrective channels evaluate")
    var hip := rig.find_bone(&"Hips")
    var pose := rig.get_bone_global_pose(hip)
    rig.set_bone_global_pose(hip, Transform3D(Basis(Vector3.RIGHT, 0.55) * pose.basis, pose.origin))
    driver.apply(collect, 0.0, 0.0, 0.0)
    var difference := 0.0
    for channel in neutral:
        difference = maxf(difference, absf(float(neutral[channel]) - float(weights[channel])))
    check(difference < 0.0001, "Rigid pelvis tilt preserves local muscle and joint weights")
    print("Maximum rigid-tilt weight change: %.6f" % difference)
    rig.reset_bone_poses()
    var previous := 0.0
    for step in 91:
        var correction := driver._pinch(deg_to_rad(step))
        check(correction >= previous and correction - previous < 0.013, "Joint corrective ramps continuously")
        previous = correction
    check(previous > 0.5 and previous < 0.6, "90-degree joint bend activates the radial corrective")

func check_knee_section(face: MeshInstance3D, rig: Skeleton3D) -> void:
    var thigh := rig.find_bone(&"LeftUpLeg")
    var knee := rig.find_bone(&"LeftLeg")
    var ankle := rig.find_bone(&"LeftFoot")
    var rest := section_area(face, rig, thigh, knee, ankle)
    var pose := rig.get_bone_global_pose(knee)
    var channel := face.find_blend_shape_by_name(&"correct_knee_left")
    var driver := MusclePose.new(rig)
    var apply_knee := func(name: StringName, weight: float) -> void:
        if name == &"correct_knee_left":
            face.set_blend_shape_value(channel, weight)
    for angle in [30.0, 60.0, 90.0, 120.0]:
        rig.set_bone_global_pose(knee, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(angle)) * pose.basis, pose.origin))
        var uncorrected := section_area(face, rig, thigh, knee, ankle)
        driver.apply(apply_knee, 0.0, 0.0, 0.0)
        var corrected := section_area(face, rig, thigh, knee, ankle)
        face.set_blend_shape_value(channel, 0.0)
        check(rest > 0.0 and uncorrected > 0.0 and corrected > 0.0, "Bent knee section is measurable")
        if angle == 30.0:
            check(absf(corrected - rest) < absf(uncorrected - rest), "Shallow correction recovers knee cross-section")
        elif angle >= 90.0:
            check(is_equal_approx(corrected, uncorrected), "Deep flexion adds no radial knee expansion")
        print("Knee section in cm², rest %.1f, %d° without corrective %.1f, with corrective %.1f" %
            [rest * 10000.0, angle, uncorrected * 10000.0, corrected * 10000.0])
    rig.reset_bone_poses()

func section_area(face: MeshInstance3D, rig: Skeleton3D, thigh: int, knee: int, ankle: int) -> float:
    var probe := MeshInstance3D.new()
    face.add_child(probe)
    probe.mesh = face.bake_mesh_from_current_blend_shape_mix()
    if probe.mesh == null:
        probe.free()
        return 0.0
    probe.skin = face.skin
    probe.skeleton = probe.get_path_to(rig)
    var baked := probe.bake_mesh_from_current_skeleton_pose()
    probe.free()
    if baked == null:
        return 0.0
    var joint := face.to_local(rig.to_global(rig.get_bone_global_pose(knee).origin))
    var upper := face.to_local(rig.to_global(rig.get_bone_global_pose(thigh).origin))
    var lower := face.to_local(rig.to_global(rig.get_bone_global_pose(ankle).origin))
    var axis := ((joint - upper).normalized() + (lower - joint).normalized()).normalized()
    var arrays := baked.surface_get_arrays(0)
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var area := 0.0
    for i in range(0, indices.size(), 3):
        var a := vertices[indices[i]] - joint
        var b := vertices[indices[i + 1]] - joint
        var c := vertices[indices[i + 2]] - joint
        if ((a + b + c) / 3.0).length_squared() > 0.12 * 0.12:
            continue
        var da := axis.dot(a)
        var db := axis.dot(b)
        var dc := axis.dot(c)
        if minf(da, minf(db, dc)) >= 0.0 or maxf(da, maxf(db, dc)) < 0.0:
            continue
        var intersections := PackedVector3Array()
        if (da < 0.0) != (db < 0.0):
            intersections.append(a.lerp(b, da / (da - db)))
        if (db < 0.0) != (dc < 0.0):
            intersections.append(b.lerp(c, db / (db - dc)))
        if (dc < 0.0) != (da < 0.0):
            intersections.append(c.lerp(a, dc / (dc - da)))
        var direction := (b - a).cross(c - a).cross(axis)
        var orientation := signf(direction.dot(intersections[1] - intersections[0]))
        area += orientation * axis.dot(intersections[0].cross(intersections[1]))
    return absf(area) * 0.5
