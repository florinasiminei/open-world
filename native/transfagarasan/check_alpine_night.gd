extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")

func _initialize() -> void:
    call_deferred("_capture")

func _capture() -> void:
    var output := "res://build/DN7C/alpine-night-audit"
    var baseline := "--baseline" in OS.get_cmdline_user_args()
    DirAccess.make_dir_recursive_absolute(output)
    var viewport := SubViewport.new()
    viewport.size = Vector2i(1280, 720)
    viewport.own_world_3d = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(viewport)
    var scene := Preview.new()
    viewport.add_child(scene)
    for frame in range(120):
        await RenderingServer.frame_post_draw
        if scene.hud_layer != null:
            break
    if scene.hud_layer == null:
        quit(1)
        return
    scene.set_process(false)
    scene.set_physics_process(false)
    scene.hud_layer.hide()
    scene.car.hide()
    scene.car.freeze = true
    scene.day_clock.set_hour(22.0)
    scene.weather.reset(3, 120289.0, 2130.0, scene.day_clock.solar_direction(scene.sector_latitude).y)
    scene.weather.mode = scene.SectorWeather.Mode.CLEAR
    scene._apply_weather()
    scene._update_daylight()
    if baseline:
        var fog := scene.weather.fog * lerpf(0.06, 1.0, scene.weather_exposure)
        scene.sector_environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
        scene.sector_environment.ambient_light_sky_contribution = 0.10
        scene.sector_environment.ambient_light_energy = 0.18
        scene.sector_environment.sdfgi_energy = 0.54
        scene.sector_environment.ssil_intensity = 0.32
        scene.sector_environment.fog_light_color = Color("#222e4c")
        scene.sector_environment.fog_depth_begin = lerpf(180.0, 28.0, fog)
        scene.sector_environment.fog_depth_curve = lerpf(1.65, 1.20, fog)
        for material in scene.landscape_materials:
            material.set_shader_parameter("night_landscape_fill", 0.0)
    for at: float in [120248.0, 120289.0, 114417.0, 114508.0, 114577.0]:
        var gallery := at < 115000.0
        if baseline and gallery:
            continue
        if gallery:
            scene.day_clock.set_hour(14.0)
            scene._update_daylight()
        var camera := scene.camera
        camera.position = scene._point(at) + Vector3.UP * (1.65 if gallery else 1.1)
        var target := scene._point(at + (13.0 if gallery else -31.0)) + Vector3.UP * (2.5 if gallery else 12.0)
        camera.look_at(target)
        scene._update_contact_tiles(camera.position)
        for frame in range(58):
            var frustum := camera.get_frustum()
            scene.balea_forest.update_near(camera.position, -camera.basis.z, frustum)
            await RenderingServer.frame_post_draw
        var label := ("baseline" if baseline else ("galerie" if gallery else "noapte")) + "-%d.jpg" % int(at)
        if viewport.get_texture().get_image().save_jpg(output.path_join(label), 0.95) != OK:
            quit(1)
            return
        print("%s · solar=%s, SDFGI energy=%.3f, SSIL=%.3f" % [label, scene.sector_sun.visible,
            scene.sector_environment.sdfgi_energy, scene.sector_environment.ssil_intensity])
    quit()
