extends SceneTree

const FaceChannels := preload("res://character/face_channels.gd")

const Lighting := preload("res://character/portrait_lighting.gd")
const Avatar := preload("res://walk_avatar.tscn")
const Profile := preload("res://character/appearance_profile.gd")
const Speech := preload("res://character/speech_visemes.gd")
const PRESETS := [preload("res://character/andrei.tres"), preload("res://character/mara.tres")]
const TORSO_REFERENCE := preload("res://character/torso_reference.tres")
const OUTPUT := "res://build/avatar-audit"

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, message: String) -> bool:
    if not ok:
        push_error(message)
    return ok

func check_audio() -> bool:
    var probe := Speech.new()
    root.add_child(probe)
    var tone := AudioStreamWAV.new()
    tone.format = AudioStreamWAV.FORMAT_16_BITS
    tone.mix_rate = 24000
    var pcm := PackedByteArray()
    pcm.resize(24000 * 2)
    for i in 24000:
        pcm.encode_s16(i * 2, roundi(sin(TAU * 400.0 * i / 24000.0) * 12000.0))
    tone.data = pcm
    tone.loop_mode = AudioStreamWAV.LOOP_FORWARD
    tone.loop_end = 24000
    probe.start_analysis(tone)
    probe.set_process(false)
    await create_timer(0.30).timeout
    var weights := probe.sample(0.1, true)
    var ok := check(weights.x > 0.2 and weights.y > weights.z, "Muted audio bus drives rounded vowel")
    var release := probe.sample(1.0, false)
    ok = check(release.length() < 0.001 and probe.stream == null, "Voice releases after input stops") and ok
    probe.free()
    return ok

func advance_pose(camera: Camera3D, avatar: Node3D, walking: bool) -> void:
    if walking:
        avatar.pose(Vector3.UP, Vector3.FORWARD, Vector3.ZERO, 1.35, 1.0 / 60.0)
    else:
        avatar.preview_idle(1.0 / 60.0, camera)

func sample(camera: Camera3D, avatar: Node3D, viewport: SubViewport, label: String, walking := false) -> Dictionary:
    for frame in 24:
        advance_pose(camera, avatar, walking)
        await RenderingServer.frame_post_draw
    var samples := PackedFloat64Array()
    var last := Time.get_ticks_usec()
    for frame in 90:
        advance_pose(camera, avatar, walking)
        await RenderingServer.frame_post_draw
        var now := Time.get_ticks_usec()
        samples.append((now - last) * 0.001)
        last = now
    samples.sort()
    var path := "%s/%s.png" % [OUTPUT, label]
    var error := viewport.get_texture().get_image().save_png(path)
    return {
        "shot": label,
        "error": error,
        "frame_ms_p50": snappedf(samples[45], 0.01),
        "frame_ms_p95": snappedf(samples[85], 0.01),
        "draw_calls": viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
        "primitives": viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
        "surface_water": avatar._moisture,
        "adapted_eye_light": snappedf(avatar._eye_light, 0.001),
    }

func run() -> void:
    var directory := ProjectSettings.globalize_path(OUTPUT)
    DirAccess.make_dir_recursive_absolute(directory)
    var viewport := SubViewport.new()
    viewport.size = Vector2i(2560, 1440)
    viewport.own_world_3d = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    viewport.msaa_3d = Viewport.MSAA_4X
    root.add_child(viewport)
    var environment := WorldEnvironment.new()
    environment.environment = Lighting.create_environment()
    viewport.add_child(environment)
    var key := DirectionalLight3D.new()
    key.rotation_degrees = Vector3(-28, 147, 0)
    key.light_energy = 0.70
    key.light_angular_distance = 1.2
    key.shadow_enabled = true
    viewport.add_child(key)
    var camera := Camera3D.new()
    viewport.add_child(camera)
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.current = true
    var avatar = Avatar.instantiate()
    viewport.add_child(avatar)
    var results: Array[Dictionary] = []
    var valid := await check_audio()
    for model in 2:
        var profile := PRESETS[model].duplicate() as Profile
        avatar.apply_appearance(profile)
        valid = check(avatar._body_index == model and avatar._face_mesh != null, "Body loaded") and valid
        if not valid:
            quit(1)
            return
        var face: MeshInstance3D = avatar._face_mesh
        valid = check(avatar._scalp_fit.size() == 5, "Skull and forehead calibrate the scalp") and valid
        for field in [&"forehead_height", &"forehead_projection", &"temple_width", &"cheek_volume", &"eye_opening"]:
            valid = check(avatar._face_mesh.find_blend_shape_by_name(field) >= 0, "Geometry for " + field) and valid
        valid = check(is_equal_approx(float(avatar._hair_material.get_shader_parameter("groom_volume")), profile.hair_volume),
            "The selected groom receives the profile volume") and valid
        var groom_before: Transform3D = avatar._captured_groom.transform if avatar._captured_groom != null else Transform3D.IDENTITY
        var saved_width := profile.head_width
        profile.head_width = 0.77
        avatar.apply_appearance(profile)
        if avatar._captured_groom != null:
            valid = check(not avatar._captured_groom.transform.is_equal_approx(groom_before), "CT roots follow skull width") and valid
        var fibers: MeshInstance3D = avatar._hair_shapes["Sweep"][0]
        var width_channel := fibers.find_blend_shape_by_name(&"head_width")
        valid = check(width_channel >= 0 and is_equal_approx(fibers.get_blend_shape_value(width_channel), 0.77), "Bundled groom fits skull width") and valid
        profile.head_width = saved_width
        avatar.apply_appearance(profile)
        if avatar._captured_groom != null:
            var measured: bool = avatar._scalp_material.get_shader_parameter("use_measured_coverage")
            var capture_path: String = avatar.capture_path(model)
            if capture_path == avatar.CAPTURED_HAIR[model]:
                valid = check(measured, "Captured groom uses measured scalp density") and valid
            profile.hairstyle_id = &"crop"
            avatar.apply_appearance(profile)
            valid = check(not avatar._captured_groom.visible and avatar._hair_shapes["Crop"][0].visible, "Changing the selected groom refits its layer") and valid
            profile.hairstyle_id = &""
            avatar.apply_appearance(profile)
        var original_outfit := profile.clothes_id
        profile.clothes_id = &"tee"
        avatar.apply_appearance(profile)
        var neck_tee: float = avatar._hair_material.get_shader_parameter("neck_radius")
        profile.clothes_id = &""
        avatar.apply_appearance(profile)
        var neck_shirt: float = avatar._hair_material.get_shader_parameter("neck_radius")
        avatar.set_underwear_preview(true)
        var neck_open: float = avatar._hair_material.get_shader_parameter("neck_radius")
        valid = check(neck_shirt > neck_tee and neck_tee > neck_open and neck_open > 0.036, "Hair contact fits the collar, tee and bare shoulders") and valid
        avatar.set_underwear_preview(false)
        profile.clothes_id = original_outfit
        avatar.apply_appearance(profile)
        var skin: StandardMaterial3D = avatar._skin[0]
        valid = check(skin.normal_enabled and skin.normal_texture.get_width() == 4096 and skin.roughness_texture != null, "Baked skin surface maps") and valid
        valid = check(skin.subsurf_scatter_texture != null and skin.subsurf_scatter_transmittance_enabled
            and skin.subsurf_scatter_transmittance_texture != null, "Native skin has separate scatter and thickness maps") and valid
        var thickness := skin.subsurf_scatter_transmittance_texture.get_image()
        var alpha_range := Vector2(1.0, 0.0)
        for y in range(0, thickness.get_height(), 7):
            for x in range(0, thickness.get_width(), 7):
                var weight := thickness.get_pixel(x, y).a
                alpha_range = Vector2(minf(alpha_range.x, weight), maxf(alpha_range.y, weight))
        valid = check(alpha_range.y - alpha_range.x > 0.2, "Transmittance varies by region in alpha") and valid
        valid = check(avatar.animations.get_animation_list().size() == 12, "All locomotion clips loaded") and valid
        valid = check(avatar._underwear.size() > 0, "Separate underwear") and valid
        for channel in [&"jawOpen", &"eyeBlinkLeft", &"body_fat_up", &"nose_width", &"breathing"]:
            valid = check(face.find_blend_shape_by_name(channel) >= 0, "Missing shape %s" % channel) and valid
        valid = check(FaceChannels.CHANNELS.size() == 52, "52 input channels") and valid
        for channel in FaceChannels.CHANNELS:
            var bindings: Array = avatar._expression_bindings.get(channel, [])
            valid = check(not bindings.is_empty(), "Anatomical asset binds " + channel) and valid
            avatar.set_expression(channel, 0.62)
            for binding in bindings:
                valid = check(is_equal_approx(binding[0].get_blend_shape_value(binding[1]), 0.62),
                    "The face rig applies " + channel) and valid
            avatar.set_expression(channel, 0.0)
        for field in [&"fat_abdominal", &"fat_gluteofemoral", &"fat_upper_body"]:
            profile.set(field, 0.37)
        avatar.apply_appearance(profile)
        for field in [&"fat_abdominal", &"fat_gluteofemoral", &"fat_upper_body"]:
            valid = check(is_equal_approx(avatar._face_weight(String(field) + "_up"), 0.37),
                "Localized adipose volume applies independently") and valid
            profile.set(field, 0.0)
        avatar.apply_appearance(profile)
        var resting_depth := profile.ribcage_depth
        var resting_bust := profile.bust_volume
        for fit in [-0.36, 0.53]:
            profile.ribcage_depth = fit
            profile.bust_volume = fit if model == 1 else 0.0
            avatar.apply_appearance(profile)
            var channels: Array[String] = ["ribcage_depth"]
            if model == 1:
                channels.append("bust_volume")
            for name in channels:
                var channel := name + ("_up" if fit > 0 else "_down")
                var meshes: Array = [face, avatar._tops["shirt"][0], avatar._tops["tee"][0]]
                if model == 1:
                    meshes.append(avatar._model.find_child("Underwear_top", true, false))
                for mesh: MeshInstance3D in meshes:
                    var index := mesh.find_blend_shape_by_name(channel)
                    valid = check(index >= 0 and is_equal_approx(mesh.get_blend_shape_value(index), absf(fit)),
                        "%s shares %s" % [mesh.name, channel]) and valid
        if model == 1:
            avatar.apply_appearance(TORSO_REFERENCE)
            valid = check(avatar._skin[0].albedo_texture != avatar._skin_base_textures[avatar._skin[0]], "Reference appearance uses the adapted albedo") and valid
            var thorax := Vector3.UP * TORSO_REFERENCE.height_m() * 0.79
            camera.size = 0.84
            camera.position = thorax + Vector3(1.40, 0.05, -0.46)
            camera.look_at(thorax)
            results.append(await sample(camera, avatar, viewport, "torso-female-profile"))
            camera.position = thorax + Vector3(0.18, 0.06, -1.60)
            camera.look_at(thorax)
            results.append(await sample(camera, avatar, viewport, "torso-female-front"))
            avatar.set_torso_study(1.0, 0.80, 0.0)
            valid = check(avatar._torso_study != null and avatar._torso_study.active, "Torso study applies an articulated raised-arm pose") and valid
            camera.size = 1.08
            var raised_centre := thorax + Vector3.UP * 0.08
            camera.position = raised_centre + Vector3(0.30, 0.06, -1.60)
            camera.look_at(raised_centre)
            results.append(await sample(camera, avatar, viewport, "torso-female-raised"))
            avatar.set_torso_study(0.0, 0.0, 0.0)
            var garment: MeshInstance3D = avatar._tops["tee"][0]
            for name in [&"glute_volume_up", &"thigh_volume_up", &"leg_definition_up"]:
                var body_channel := face.find_blend_shape_by_name(name)
                var pants_channel := garment.find_blend_shape_by_name(name)
                valid = check(body_channel >= 0 and pants_channel >= 0
                    and face.get_blend_shape_value(body_channel) > 0.0
                    and is_equal_approx(face.get_blend_shape_value(body_channel), garment.get_blend_shape_value(pants_channel)),
                    "Reference body and trousers share %s" % name) and valid
            var hips_view := Vector3.UP * TORSO_REFERENCE.height_m() * 0.48
            var floor := MeshInstance3D.new()
            var floor_mesh := PlaneMesh.new()
            floor_mesh.size = Vector2(125.0, 125.0)
            floor.mesh = floor_mesh
            var floor_surface := StandardMaterial3D.new()
            floor_surface.albedo_color = Color("#343c47")
            floor_surface.roughness = 0.96
            floor.material_override = floor_surface
            if avatar._shoes != null:
                floor.position.y = avatar._shoes.to_global(avatar._shoes.get_aabb().position).y - 0.003
            viewport.add_child(floor)
            camera.size = 1.65
            camera.position = hips_view + Vector3(1.40, 0.10, 1.10)
            camera.look_at(hips_view)
            results.append(await sample(camera, avatar, viewport, "lower-body-standing"))
            var resting_quad := avatar._face_weight(&"contract_quadriceps_left") as float
            avatar.set_squat_study(0.94)
            camera.size = 1.60
            hips_view = Vector3.UP * TORSO_REFERENCE.height_m() * 0.38
            camera.position = hips_view + Vector3(1.70, 0.08, -0.78)
            camera.look_at(hips_view)
            results.append(await sample(camera, avatar, viewport, "lower-body-squat"))
            floor.queue_free()
            var squat: Node = avatar._squat_study
            valid = check(squat.hip_drop > 0.29 and squat.knee_flexion > 85.0 and squat.heel_drift < 0.008,
                "Deep squat keeps ankles planted while hips and knees flex") and valid
            var contracting_quad := avatar._face_weight(&"contract_quadriceps_left") as float
            var knee_corrective := avatar._face_weight(&"correct_knee_left") as float
            valid = check(knee_corrective < 0.01, "Deep knee flexion releases the radial expansion") and valid
            var fitted_quad := garment.find_blend_shape_by_name(&"contract_quadriceps_left")
            valid = check(contracting_quad > resting_quad + 0.25 and fitted_quad >= 0
                and is_equal_approx(garment.get_blend_shape_value(fitted_quad), contracting_quad),
                "Quadriceps activation follows squat and transfers to trousers") and valid
            var load_channel := garment.find_blend_shape_by_name(&"squat_load")
            valid = check(load_channel >= 0 and garment.get_blend_shape_value(load_channel) > 0.95,
                "Squat loads the same fitted garment deformation") and valid
            avatar.set_squat_study(0.0)
            valid = check(not squat.active and load_channel >= 0 and is_zero_approx(garment.get_blend_shape_value(load_channel)),
                "Standing clears the squat model deformation") and valid
        profile.ribcage_depth = resting_depth
        profile.bust_volume = resting_bust
        avatar.apply_appearance(profile)
        avatar.set_underwear_preview(true)
        valid = check(avatar._face_mesh == face and face.visible and avatar._underwear[0].visible, "Independent fitting") and valid
        avatar.set_anatomy_preview(true)
        valid = check(avatar._face_mesh == face and face.visible and not avatar._underwear[0].visible and not avatar._tops["shirt"][0].visible, "Same playable body in anatomy view") and valid
        var anatomy_mesh: MeshInstance3D = face if model == 1 else avatar._model.find_child("AdultAnatomy", true, false)
        profile.anatomy_length = 0.38
        avatar.apply_appearance(profile)
        var length_index := anatomy_mesh.find_blend_shape_by_name(&"anatomy_length") if anatomy_mesh else -1
        valid = check(length_index >= 0 and is_equal_approx(anatomy_mesh.get_blend_shape_value(length_index), 0.38), "Playable adult anatomy reads the saved profile") and valid
        camera.size = 2.10
        var mid := Vector3.UP * profile.height_m() * 0.5
        camera.position = mid + Vector3(0.36, 0.05, -2.0)
        camera.look_at(mid)
        results.append(await sample(camera, avatar, viewport, "anatomy-%d" % model))
        avatar.set_anatomy_preview(false)
        profile.body_fat = 0.42
        profile.muscle_definition = -0.47
        avatar.apply_appearance(profile)
        var fat_shape := face.find_blend_shape_by_name(&"body_fat_up")
        valid = check(fat_shape >= 0 and is_equal_approx(face.get_blend_shape_value(fat_shape), 0.42), "Body morph applied") and valid
        for strength in [-0.47, 0.63]:
            profile.muscle_definition = strength
            avatar.apply_appearance(profile)
            var shape := &"muscle_up" if strength > 0 else &"muscle_down"
            for mesh: MeshInstance3D in [face, avatar._underwear[0], avatar._tops["shirt"][0], avatar._body_hair]:
                var index := mesh.find_blend_shape_by_name(shape)
                valid = check(index >= 0 and is_equal_approx(mesh.get_blend_shape_value(index), absf(strength)), "%s follows %s" % [mesh.name, shape]) and valid
        valid = check(avatar._body_hair.visible and avatar._body_hair.name == &"Fiber_Body_bare", "Bare forearms in underwear") and valid
        valid = check(avatar._eye_material != null, "Textured eye shader loaded") and valid
        for side in ["left", "right"]:
            for group in ["biceps", "triceps", "deltoid", "forearm", "quadriceps", "hamstrings",
                    "calf", "glutes", "pectorals", "back", "abdomen"]:
                var name := "contract_%s_%s" % [group, side]
                valid = check(face.find_blend_shape_by_name(name) >= 0, "Muscle geometry for " + name) and valid
        avatar.set_expression(&"browDownLeft", 0.65)
        avatar.set_expression(&"mouthSmileRight", 0.48)
        avatar.set_expression(&"jawOpen", 0.30)
        avatar._update_expression_surface()
        valid = check(is_equal_approx(avatar._face_weight(&"wrinkle_brow"), 0.65)
            and is_equal_approx(avatar._face_weight(&"wrinkle_nasolabial"), 0.48)
            and is_equal_approx(avatar._face_weight(&"wrinkle_lips"), 0.30),
            "Expression weights drive baked facial wrinkles") and valid
        var face_center := Vector3.UP * profile.height_m() * 0.92
        camera.size = 0.34
        camera.position = face_center + Vector3(0.39, 0.06, -1.5)
        camera.look_at(face_center)
        results.append(await sample(camera, avatar, viewport, "expression-%d" % model))
        avatar.set_expression(&"browDownLeft", 0.0)
        avatar.set_expression(&"mouthSmileRight", 0.0)
        avatar.set_expression(&"jawOpen", 0.0)
        avatar._update_expression_surface()
        if not valid:
            quit(1)
            return
        avatar.update_environment(1.0, Vector3.RIGHT * 8.0, 0.04, true, 5.0)
        for step in 80:
            avatar.swim_pose(Vector3.FORWARD, 1.4, 1.4, 0.05)
        valid = check(avatar._effort > 0.7 and avatar._strand_displacement.x > 0.0, "Swim effort and wind-driven groom") and valid
        valid = check(avatar._eye_material.get_shader_parameter("illumination") < 0.08, "Pupil adapts in dim light") and valid
        valid = check(avatar._hair_material.get_shader_parameter("wetness") == 1.0 and avatar._skin[0].clearcoat > 0.12, "Wet skin and hair") and valid
        var garment: MeshInstance3D = avatar._tops["shirt"][0]
        var flow := garment.find_blend_shape_by_name(&"cloth_right")
        valid = check(flow >= 0 and garment.get_blend_shape_value(flow) > 0.1 and face.find_blend_shape_by_name(&"cloth_right") < 0, "Wind deforms garment independently") and valid
        var tissue := face.find_blend_shape_by_name(&"tissue_settle")
        avatar._animate_tissue(1.0, 0.2)
        for step in 7:
            avatar._animate_tissue(1.0 + 0.0015 * step * step, 1.0 / 60.0)
        valid = check(tissue >= 0 and face.get_blend_shape_value(tissue) > 0.01 and is_equal_approx(face.get_blend_shape_value(tissue), garment.get_blend_shape_value(garment.find_blend_shape_by_name(&"tissue_settle"))), "Pelvis acceleration deforms body and fitted garment") and valid
        var underwear_mat: StandardMaterial3D = avatar._underwear[0].get_surface_override_material(0)
        valid = check(is_equal_approx(underwear_mat.roughness, 0.67), "Wet underwear") and valid
        avatar.update_environment(0.0, Vector3.ZERO, 0.6, false, 0.0)
        for step in 180:
            avatar.pose(Vector3.UP, Vector3.FORWARD, Vector3.ZERO, 0.0, 0.2)
            avatar.update_moisture(0.0, 0.2)
        valid = check(avatar._effort < 0.01 and avatar._strand_displacement.length() < 0.0001 and avatar._applied_moisture == 0.0, "Recovery in dry still air") and valid
        var chest: MeshInstance3D = avatar._tops["shirt"][0]
        valid = check(is_equal_approx(face.get_blend_shape_value(face.find_blend_shape_by_name("breathing")), chest.get_blend_shape_value(chest.find_blend_shape_by_name("breathing"))), "Garment follows breathing") and valid
        camera.size = 2.10
        camera.position = mid + Vector3(0.36, 0.05, -2.0)
        camera.look_at(mid)
        results.append(await sample(camera, avatar, viewport, "fitting-%d" % model))
        avatar.set_underwear_preview(false)
        avatar.update_moisture(1.0, 5.0)
        valid = check(avatar._skin[0].clearcoat > 0.12, "Moisture changes the skin material") and valid
        avatar.update_moisture(0.0, 30.0)
        avatar.animations.play("Idle")
        camera.size = 2.10
        var centre := Vector3.UP * profile.height_m() * 0.50
        camera.position = centre + Vector3(0.36, 0.05, -2.0)
        camera.look_at(centre)
        results.append(await sample(camera, avatar, viewport, "body-%d" % model))
        camera.size = 0.37
        centre = Vector3.UP * profile.height_m() * 0.92
        camera.position = centre + Vector3(0.30, 0.04, -1.5)
        camera.look_at(centre)
        results.append(await sample(camera, avatar, viewport, "face-%d" % model))
        var key_pose := key.rotation_degrees
        var key_energy := key.light_energy
        key.rotation_degrees = Vector3(-21, -32, 0)
        key.light_energy = 1.15
        results.append(await sample(camera, avatar, viewport, "skin-rim-%d" % model))
        key.rotation_degrees = key_pose
        key.light_energy = key_energy
        var hair_centre := Vector3.UP * profile.height_m() * 0.90
        camera.position = hair_centre + Vector3(1.40, 0.12, -0.85)
        camera.look_at(hair_centre)
        camera.size = 0.45
        results.append(await sample(camera, avatar, viewport, "hair-fit-%d" % model))
        camera.size = 0.37
        camera.position = centre + Vector3(0.30, 0.04, -1.5)
        camera.look_at(centre)
        avatar.update_environment(1.0, Vector3(4.0, 0.0, 6.0), 0.22, false, 5.0)
        results.append(await sample(camera, avatar, viewport, "rain-%d" % model))
        avatar.update_environment(0.0, Vector3.ZERO, 0.60, false, 40.0)
        avatar.animations.play("Walk")
        camera.size = 2.10
        centre = Vector3.UP * profile.height_m() * 0.50
        camera.position = centre + Vector3(1.40, 0.06, -1.60)
        camera.look_at(centre)
        results.append(await sample(camera, avatar, viewport, "walk-%d" % model, true))
    for result in results:
        valid = check(result.error == OK, "Render saved") and valid
    var report := {
        "gpu": RenderingServer.get_video_adapter_name(),
        "renderer": RenderingServer.get_current_rendering_method(),
        "resolution": [viewport.size.x, viewport.size.y],
        "samples": results,
    }
    var file := FileAccess.open(directory.path_join("benchmark.json"), FileAccess.WRITE)
    if file == null:
        quit(1)
        return
    file.store_string(JSON.stringify(report, "\t"))
    file.close()
    print(JSON.stringify(report))
    quit(0 if valid else 1)
