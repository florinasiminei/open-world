extends SceneTree

const Avatar := preload("res://walk_avatar.tscn")
const Lighting := preload("res://character/portrait_lighting.gd")
const Profile := preload("res://character/appearance_profile.gd")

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
    viewport.size = Vector2i(1280, 900)
    viewport.own_world_3d = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    viewport.msaa_3d = Viewport.MSAA_4X
    root.add_child(viewport)
    var world := WorldEnvironment.new()
    world.environment = Lighting.create_environment()
    viewport.add_child(world)
    var key := DirectionalLight3D.new()
    key.rotation_degrees = Vector3(-25, -40, 0)
    key.light_energy = 0.8
    key.shadow_enabled = true
    viewport.add_child(key)
    var avatar := Avatar.instantiate()
    var profile := Profile.new()
    profile.body_model = 1
    profile.hairstyle_id = &"crop"
    profile.clothes_id = &"tee"
    avatar.appearance = profile
    viewport.add_child(avatar)
    avatar.animations.play(&"Idle")
    avatar.animations.advance(0.0)
    avatar.animations.seek(0.0, true)
    avatar.animations.pause()
    var camera := Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    viewport.add_child(camera)
    camera.current = true
    for label in ["posterior", "profile", "squat"]:
        var target := Vector3.UP * (0.66 if label == "squat" else 1.08)
        var offset := Vector3(1.7, 0.07, 0.08)
        if label == "posterior":
            offset = Vector3(0.25, 0.07, 1.7)
        elif label == "squat":
            offset = Vector3(1.55, 0.07, 0.85)
            avatar.set_squat_study(0.94)
        camera.size = 1.38 if label == "squat" else 0.98
        camera.position = target + offset
        camera.look_at(target)
        for frame in 15:
            await RenderingServer.frame_post_draw
        if viewport.get_texture().get_image().save_png(output.path_join(label + ".png")) != OK:
            quit(1)
            return
    quit()
