extends SceneTree

const Lighting := preload("res://character/portrait_lighting.gd")
const Avatar := preload("res://walk_avatar.tscn")
const PRESETS := [preload("res://character/andrei.tres"), preload("res://character/mara.tres")]

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var args := OS.get_cmdline_user_args()
    if args.size() != 1 or DisplayServer.get_name() == "headless":
        push_error("Provide one output directory and use a graphics renderer.")
        quit(1)
        return
    var output := ProjectSettings.globalize_path(args[0])
    if DirAccess.make_dir_recursive_absolute(output) != OK:
        quit(1)
        return
    var viewport := SubViewport.new()
    viewport.size = Vector2i(1280, 720)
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
    key.shadow_enabled = true
    viewport.add_child(key)
    var camera := Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 0.21
    viewport.add_child(camera)
    camera.current = true
    var avatar = Avatar.instantiate()
    viewport.add_child(avatar)
    var report := {}
    for model in PRESETS.size():
        var profile = PRESETS[model].duplicate()
        profile.hairstyle_id = &"crop"
        profile.eye_opening = 1.0
        avatar.apply_appearance(profile)
        avatar.animations.play(&"Idle")
        avatar.animations.advance(0.0)
        avatar.animations.seek(0.0, true)
        avatar.animations.pause()
        var centre: Vector3 = Vector3.UP * profile.height_m() * 0.935
        camera.position = centre + Vector3(0.0, 0.015, -1.5)
        camera.look_at(centre)
        for weight: float in [0.0, 1.0]:
            avatar.set_expression(&"eyeBlinkLeft", weight)
            for frame in 8:
                await RenderingServer.frame_post_draw
            var label := "%s-%s" % ["male" if model == 0 else "female", "wink" if weight else "open"]
            if viewport.get_texture().get_image().save_png(output.path_join(label + ".png")) != OK:
                quit(1)
                return
            report[label] = [avatar._face_weight(&"eye_opening_blink_left"), avatar._face_weight(&"eye_opening_blink_right")]
    var file := FileAccess.open(output.path_join("blink.json"), FileAccess.WRITE)
    if file == null:
        quit(1)
        return
    file.store_string(JSON.stringify(report, "\t"))
    file.close()
    quit()
