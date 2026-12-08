extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const WARMUP_FRAMES := 70
const SAMPLE_FRAMES := 96
const SIZE := Vector2i(2560, 1440)

func _initialize() -> void:
    call_deferred("_measure")

func _measure() -> void:
    if RenderingServer.get_current_rendering_method() != "forward_plus":
        push_error("The day/night render comparison needs the Forward+ Vulkan renderer.")
        quit(1)
        return
    var viewport := SubViewport.new()
    viewport.size = SIZE
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    viewport.own_world_3d = true
    root.add_child(viewport)
    var sector := Preview.new()
    viewport.add_child(sector)
    for frame in range(120):
        await RenderingServer.frame_post_draw
        if sector.car != null and sector.balea_forest != null and sector.hud_layer != null:
            break
    if sector.balea_forest == null or sector.car == null:
        push_error("Bâlea Cascadă and the vehicle are required for the comparison.")
        quit(1)
        return
    sector.jump_to_station(sector.balea_forest.anchor_m)
    sector.weather.mode = sector.SectorWeather.Mode.CLEAR
    sector.graphics.mode = sector.Graphics.Mode.NATIVE
    sector._apply_lighting_quality()
    sector.day_clock.set_hour(12.0)
    sector._update_daylight()
    RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
    await create_timer(2.5).timeout
    sector.set_process(false)
    sector.set_physics_process(false)
    sector.car.freeze = true
    var foliage: Array[GeometryInstance3D] = []
    var modes: Array[int] = []
    for group in [sector.balea_forest, sector.roadside_plants]:
        for mesh: MultiMeshInstance3D in group.find_children("*", "MultiMeshInstance3D", true, false):
            if mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
                foliage.append(mesh)
                modes.append(mesh.cast_shadow)

    var day := await _sample(viewport, "day")
    for i in range(foliage.size()):
        if modes[i] == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
            foliage[i].hide()
        else:
            foliage[i].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var no_tree_shadow := await _sample(viewport, "day without tree shadows")
    for i in range(foliage.size()):
        if modes[i] == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
            foliage[i].show()
        else:
            foliage[i].cast_shadow = modes[i]
    sector.sector_sun.shadow_enabled = false
    var no_sun_shadow := await _sample(viewport, "day without sun shadows")
    sector.sector_sun.shadow_enabled = true
    sector.day_clock.set_hour(23.0)
    sector._update_daylight()
    var night := await _sample(viewport, "night")
    print("Balea GPU differences · day minus trees %.2f ms, day minus solar shadow %.2f ms, day minus night %.2f ms" %
        [day - no_tree_shadow, day - no_sun_shadow, day - night])
    quit(0 if day > 0.0 and no_tree_shadow > 0.0 and no_sun_shadow > 0.0 and night > 0.0 else 1)

func _sample(viewport: SubViewport, label: String) -> float:
    print("Render phase: " + label)
    for frame in range(WARMUP_FRAMES):
        await RenderingServer.frame_post_draw
    var times := PackedFloat32Array()
    for frame in range(SAMPLE_FRAMES):
        await RenderingServer.frame_post_draw
        var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid())
        if gpu_ms > 0.0:
            times.append(gpu_ms)
    if times.is_empty():
        return 0.0
    times.sort()
    var middle := times[times.size() / 2]
    var p95 := times[ceili(times.size() * 0.95) - 1]
    var info := Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
    print("Render phase %s · %dx%d, GPU median %.2f ms, p95 %.2f ms, visible %d, shadow %d" %
        [label, viewport.size.x, viewport.size.y, middle, p95, viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, info),
        viewport.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, info)])
    return middle
