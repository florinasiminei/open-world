extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const ChaseCamera := preload("res://native/transfagarasan/balea_chase_camera.gd")
const Forest := preload("res://native/transfagarasan/balea_forest.gd")
const AvatarScene := preload("res://walk_avatar.tscn")
const DT := 1.0 / 60.0
var _output := "user://dn7c-presentation"
var _sample_count := 12
var _station_override := -1.0
var _capture_size := Vector2i(960, 540)

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--output="):
            _output = arg.trim_prefix("--output=")
        elif arg.begins_with("--samples="):
            _sample_count = clampi(int(arg.trim_prefix("--samples=")), 3, 240)
        elif arg.begins_with("--station="):
            _station_override = float(arg.trim_prefix("--station="))
        elif arg.begins_with("--size="):
            var size := arg.trim_prefix("--size=").split("x")
            if size.size() == 2:
                _capture_size = Vector2i(int(size[0]), int(size[1])).clamp(Vector2i(320, 180), Vector2i(3840, 2160))
    if RenderingServer.get_current_rendering_method() != "forward_plus" or DirAccess.make_dir_recursive_absolute(_output) != OK:
        push_error("The presentation audit requires Vulkan Forward+ and a writable output directory.")
        quit(1)
        return
    var viewport := SubViewport.new()
    viewport.size = _capture_size
    viewport.own_world_3d = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(viewport)
    var sector := Preview.new()
    viewport.add_child(sector)
    for i in range(120):
        await RenderingServer.frame_post_draw
        if sector.hud_layer != null:
            break
    if sector.balea_forest == null or sector.car == null or sector.hud_layer == null:
        push_error("Could not start the DN7C audit scene. Pass --route=dn7c_full.")
        quit(1)
        return
    sector.set_process(false)
    sector.set_physics_process(false)
    sector.hud_layer.hide()
    sector.car.freeze = true
    sector.car.hide()
    sector.graphics.mode = sector.Graphics.Mode.NATIVE
    sector._apply_lighting_quality()
    sector.weather.mode = sector.SectorWeather.Mode.CLEAR
    sector.day_clock.set_hour(14.4)
    sector._update_daylight()
    RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
    var shadow_ok := await _inspect_shadows(viewport, sector)
    var avatar_ok := await _inspect_avatar(viewport, sector)
    var camera_ok := _inspect_camera(sector)
    print("Presentation output: ", ProjectSettings.globalize_path(_output))
    quit(0 if shadow_ok and avatar_ok and camera_ok else 1)

func _inspect_shadows(viewport: SubViewport, sector: Preview) -> bool:
    var csv := FileAccess.open(_output.path_join("forest.csv"), FileAccess.WRITE)
    if csv == null:
        return false
    csv.store_csv_line(PackedStringArray(["station_m", "new_margin_m", "proxy_batches", "old_gpu_ms", "new_gpu_ms", "luma_difference"]))
    var start := _station_override if _station_override >= 0.0 else sector.balea_forest.anchor_m - 320.0
    var captures_ok := true
    var proxy_samples := 0
    for i in range(_sample_count):
        var station := clampf(start + i * 18.0, sector.minimum_station, sector.maximum_station)
        var camera := sector.camera
        camera.position = sector._point(station) + Vector3.UP * 2.4
        camera.look_at(sector._point(station + 21.0) + Vector3.UP * 1.8)
        var frustum := camera.get_frustum()
        sector.detail_frustum = frustum
        sector._update_contact_tiles(camera.position)
        for frame in range(14 if i == 0 else 4):
            sector.balea_forest.update_near(camera.position, -camera.basis.z, frustum)
            sector._update_roadside_plants(station)
            await RenderingServer.frame_post_draw
        if i == 0:
            await create_timer(Forest.CANOPY_ARRIVAL_S + 0.1).timeout
        var proxies: Array[MultiMeshInstance3D] = []
        var detailed: Array[MultiMeshInstance3D] = []
        for node: MultiMeshInstance3D in sector.balea_forest.find_children("*", "MultiMeshInstance3D", true, false):
            if node.material_override is ShaderMaterial and node.material_override.shader == Forest.CROWN_SHADOW:
                proxies.append(node)
            elif node.get_instance_shader_parameter("has_shadow_proxy") == true:
                detailed.append(node)
        proxy_samples += int(not proxies.is_empty())
        var new_distance := sector.sector_sun.directional_shadow_max_distance
        var new_fade := sector.sector_sun.directional_shadow_fade_start
        var new_ms := await _gpu_sample(viewport)
        var current := viewport.get_texture().get_image()
        for proxy in proxies:
            proxy.hide()
        for batch in detailed:
            batch.set_instance_shader_parameter("has_shadow_proxy", false)
            batch.visibility_range_end = 122.0
            batch.visibility_range_end_margin = 24.0
        sector.sector_sun.directional_shadow_max_distance = 175.0
        sector.sector_sun.directional_shadow_fade_start = 0.48
        var old_ms := await _gpu_sample(viewport)
        var previous := viewport.get_texture().get_image()
        for proxy in proxies:
            proxy.show()
        for batch in detailed:
            batch.set_instance_shader_parameter("has_shadow_proxy", true)
            batch.visibility_range_end = 205.0
            batch.visibility_range_end_margin = 18.0
        sector.sector_sun.directional_shadow_max_distance = new_distance
        sector.sector_sun.directional_shadow_fade_start = new_fade
        csv.store_csv_line(PackedStringArray([str(station), str(new_distance), str(proxies.size()),
            "%.3f" % old_ms, "%.3f" % new_ms, "%.5f" % _luma_difference(previous, current)]))
        if i == 0 or i == _sample_count / 2 or i == _sample_count - 1:
            var name := _output.path_join("forest-%06d" % roundi(station))
            captures_ok = previous.save_png(name + "-baseline.png") == OK and captures_ok
            captures_ok = current.save_png(name + "-current.png") == OK and captures_ok
    print("Forest samples with prepared shadow crowns: %d / %d" % [proxy_samples, _sample_count])
    return captures_ok and proxy_samples == _sample_count

func _gpu_sample(viewport: SubViewport) -> float:
    var samples := PackedFloat32Array()
    for i in range(8):
        await RenderingServer.frame_post_draw
        if i >= 3:
            samples.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid()))
    samples.sort()
    return samples[samples.size() >> 1]

func _luma_difference(a: Image, b: Image) -> float:
    # Exclude sky and sample the same pixels because both camera and sun are fixed.
    var difference := 0.0
    var count := 0
    var step := maxi(2, a.get_width() / 120)
    for y in range(a.get_height() / 2, a.get_height(), step):
        for x in range(0, a.get_width(), step):
            difference += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
            count += 1
    return difference / float(count)

func _inspect_avatar(viewport: SubViewport, sector: Preview) -> bool:
    var avatar := AvatarScene.instantiate() as Node3D
    var feet := sector._point(sector.balea_forest.anchor_m) + Vector3.UP * 0.05
    sector.car.get_parent().add_child(avatar)
    avatar.global_position = feet
    var camera := sector.camera
    camera.fov = 43.0
    var okay := true
    var triangle_count := 0
    for mesh: MeshInstance3D in avatar.find_children("*", "MeshInstance3D", true, false):
        triangle_count += mesh.mesh.get_faces().size() / 3
    for view in range(2):
        camera.position = feet + (Vector3(0.52, 1.68, -1.22) if view == 0 else Vector3(-1.9, 1.42, 3.1))
        camera.look_at(feet + Vector3.UP * (1.58 if view == 0 else 1.02))
        for frame in range(8):
            await RenderingServer.frame_post_draw
        okay = viewport.get_texture().get_image().save_png(_output.path_join("traveler-%d.png" % view)) == OK and okay
    avatar.queue_free()
    print("Imported traveler triangles: ", triangle_count)
    return okay and triangle_count > 30000

func _inspect_camera(sector: Preview) -> bool:
    var csv := FileAccess.open(_output.path_join("chase.csv"), FileAccess.WRITE)
    if csv == null:
        return false
    csv.store_csv_line(PackedStringArray(["speed_kmh", "yaw_rate_rad_s", "time_s", "old_horizontal_pivot_error_m",
        "new_horizontal_pivot_error_m", "boom_m"]))
    var car := sector.car
    var camera := sector.camera
    var peak_old := 0.0
    var peak_current := 0.0
    var origin := sector._point(sector.balea_forest.anchor_m) + Vector3.UP * 75.0
    for speed in [4.0, 15.0, 28.0, 40.0]:
        for rate in [-0.38, 0.0, 0.38]:
            var chase := ChaseCamera.new()
            var position := origin
            var baseline_pivot := origin
            for frame in range(121):
                var elapsed := float(frame) * DT
                var yaw: float = rate * elapsed
                var orientation := Basis(Vector3.UP, yaw)
                car.linear_velocity = -orientation.z * speed
                car.angular_velocity = Vector3.UP * rate
                if frame > 0:
                    position += car.linear_velocity * DT
                    baseline_pivot = baseline_pivot.lerp(position, 1.0 - exp(-DT * 20.0))
                chase.update(camera, car, Transform3D(orientation, position), DT, frame == 0,
                    ChaseCamera.View.CHASE, false)
                var old_error := baseline_pivot.distance_to(position)
                var error := (chase._pivot - position).slide(Vector3.UP).length()
                peak_old = maxf(peak_old, old_error)
                peak_current = maxf(peak_current, error)
                csv.store_csv_line(PackedStringArray([str(speed * 3.6), str(rate), "%.4f" % elapsed,
                    "%.4f" % old_error, "%.4f" % error, "%.4f" % chase._boom_length]))
    print("Chase pivot error, previous model %.3f m, current %.3f m" % [peak_old, peak_current])
    return peak_current <= 0.01
