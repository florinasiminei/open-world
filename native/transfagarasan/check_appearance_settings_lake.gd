extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const Appearance := preload("res://character/appearance_profile.gd")
const Graphics := preload("res://graphics_profile.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const LANDMARKS := "res://assets/world/dn7c-landmarks.json"
var _output := "user://dn7c-appearance-audit"

func _initialize() -> void:
    call_deferred("_check")

func _check() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--output="):
            _output = arg.trim_prefix("--output=")
    if DisplayServer.get_name() == "headless":
        push_error("The appearance and lake audit requires a graphics renderer.")
        quit(1)
        return
    if RenderingServer.get_current_rendering_method() != "forward_plus" or DirAccess.make_dir_recursive_absolute(_output) != OK:
        quit(1)
        return
    var viewport := SubViewport.new()
    viewport.size = Vector2i(1280, 720)
    viewport.own_world_3d = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(viewport)
    var scene := Preview.new()
    viewport.add_child(scene)
    var deadline := Time.get_ticks_msec() + 45000
    while scene.hud_layer == null and Time.get_ticks_msec() < deadline:
        await RenderingServer.frame_post_draw
    if scene.landmarks == null or scene.balea_forest == null or scene.hud_layer == null:
        push_error("Could not load DN7C. Pass --route=dn7c_full.")
        quit(1)
        return
    scene.set_process(false)
    scene.set_physics_process(false)
    scene.car.freeze = true
    scene.fps_label.hide()
    scene.appearance = Appearance.new()
    var face_ok := await _check_face(viewport, scene)
    var settings_ok := await _check_settings(viewport, scene)
    var lake_ok := await _check_lake(viewport, scene)
    quit(0 if face_ok and settings_ok and lake_ok else 1)

func _check_face(viewport: SubViewport, scene: Preview) -> bool:
    scene._set_paused(true)
    scene._open_appearance_editor()
    var editor := scene.appearance_editor
    var face := editor._avatar._face_mesh
    var capture_ok := await _capture(viewport, "face-neutral.png")
    var valid := 0
    for field in Appearance.FACE_FIELDS:
        var index := face.find_blend_shape_by_name(field)
        if index < 0 or not editor._shape_sliders.has(field):
            continue
        var slider := editor._shape_sliders[field] as HSlider
        slider.value = 0.75
        var expands := is_equal_approx(face.get_blend_shape_value(index), 0.75)
        slider.value = -0.75
        var contracts := is_equal_approx(face.get_blend_shape_value(index), -0.75)
        slider.value = 0.0
        valid += int(expands and contracts)
    editor._shape_sliders[&"jaw_width"].value = 0.9
    editor._shape_sliders[&"nose_projection"].value = 0.9
    editor._shape_sliders[&"eye_size"].value = -0.75
    editor._shape_sliders[&"eye_tilt"].value = 0.75
    editor._shape_sliders[&"eye_opening"].value = 0.75
    editor._shape_sliders[&"lip_volume"].value = 0.85
    var edited := editor._draft
    editor._view(0.64)
    capture_ok = await _capture(viewport, "face-edited.png") and capture_ok
    editor._avatar._blink_time = editor._avatar._blink_interval - 0.095
    editor._avatar._update_blink(0.0)
    var blink := editor._avatar._face_weight(&"eyeBlinkLeft")
    var correction := editor._avatar._face_weight(&"eye_opening_blink_left")
    var blink_ok := blink >= 0.95 and is_equal_approx(correction, blink * edited.eye_opening)
    var path := _output.path_join("face-profile.tres")
    var saved := ResourceSaver.save(edited, path) == OK
    var restored := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Appearance if saved else null
    if restored != null:
        scene.walker = scene.WalkController.new()
        scene.car_world.add_child(scene.walker)
        scene._apply_appearance_profile(restored)
    else:
        scene._close_appearance_editor()
    var applied := restored != null and is_equal_approx(scene.walker._avatar.appearance.jaw_width, 0.9)
    scene._set_paused(false)
    print("Signed face controls: %d / %d; blink correction: %s; saved profile applied: %s" %
        [valid, Appearance.FACE_FIELDS.size(), blink_ok, applied])
    return capture_ok and blink_ok and applied and valid == Appearance.FACE_FIELDS.size()

func _check_settings(viewport: SubViewport, scene: Preview) -> bool:
    scene._set_paused(true)
    scene._open_graphics_settings()
    var menu := scene.graphics_settings
    var format := FileAccess.open(_output.path_join("graphics-legacy.cfg"), FileAccess.WRITE)
    if format == null:
        return false
    format.store_string("[render]\nmode=2\n")
    format.close()
    var legacy := Graphics.new()
    legacy.restore(_output.path_join("graphics-legacy.cfg"))
    var legacy_ok := legacy.mode == Graphics.Mode.NATIVE and legacy.reflection_mode == Graphics.Reflection.ADAPTIVE
    var display_ok := await _capture(viewport, "settings.png")
    var profile: Graphics = menu._draft
    profile.scale_override = 0.80
    profile.screen_bounce = false
    profile.shadow_override_m = 400.0
    var path := _output.path_join("graphics-roundtrip.cfg")
    var saved := profile.save_settings(path) == OK
    var loaded := Graphics.new()
    loaded.restore(path)
    scene._apply_graphics_settings(loaded)
    scene._set_paused(false)
    var applied := is_equal_approx(viewport.scaling_3d_scale, 0.80) and not scene.sector_environment.ssil_enabled \
        and is_equal_approx(scene.sector_sun.directional_shadow_max_distance, 400.0)
    print("Settings fields: %d; legacy loaded: %s; roundtrip applied: %s" % [menu._controls.size(), legacy_ok, applied])
    return menu._controls.size() == Graphics.FIELDS.size() and saved and legacy_ok and applied and display_ok

func _check_lake(viewport: SubViewport, scene: Preview) -> bool:
    scene.car.hide()
    scene.hud_layer.hide()
    scene.graphics.mode = Graphics.Mode.NATIVE
    scene.graphics.scale_override = 1.0
    scene.graphics.reflection_mode = Graphics.Reflection.ADAPTIVE
    scene._apply_lighting_quality()
    scene.weather.wetness = 0.0
    scene.weather.wind = Vector3(0.55, 0.0, 0.4)
    scene.weather.storm = 0.02
    scene.weather.cloud_cover = 0.74
    scene.weather.cloud_high = Vector3(0.64, 0.30, 0.02)
    scene.weather.cloud_middle = Vector3(0.71, 0.42, 0.05)
    scene.weather.cloud_low = Vector4(0.08, 0.04, 0.12, 0.0)
    scene.camera.position = scene._point(8500.0) + Vector3.UP * 3.0
    scene.camera.look_at(scene._point(8540.0) + Vector3.UP * 2.0)
    RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
    scene._update_reflection_quality()
    scene._update_lake_reflection()
    var dry := not scene.sector_environment.ssr_enabled
    var idle_mirror := not scene.lake_reflection.is_active()
    var adaptive_ms := await _gpu_median(viewport)
    scene.graphics.reflection_mode = Graphics.Reflection.ALWAYS
    scene._update_reflection_quality()
    var always_ms := await _gpu_median(viewport)
    scene.graphics.reflection_mode = Graphics.Reflection.ADAPTIVE
    print("Dry render GPU, adaptive %.3f ms, always %.3f ms" % [adaptive_ms, always_ms])
    var sun := scene.day_clock
    sun.set_hour(sun.solar_noon() + sun._hour_offset(scene.sector_latitude, -1.6))
    var direction := sun.solar_direction(scene.sector_latitude)
    var lake := _lake_position(scene, Vector2(direction.x, direction.z).normalized())
    if not lake.is_finite():
        push_error("Could not find a Vidraru shoreline test point.")
        return false
    scene.camera.position = lake + Vector3.UP * 6.0
    scene.camera.look_at(lake + Vector3.UP * 26.0 + direction.slide(Vector3.UP).normalized() * 220.0)
    scene.camera.fov = 70.0
    scene._update_contact_tiles(lake)
    await physics_frame
    await physics_frame
    scene._apply_weather()
    scene._update_daylight()
    scene._update_reflection_quality()
    scene._update_lake_reflection()
    await RenderingServer.frame_post_draw
    scene._update_reflection_quality()
    var mirror_only := scene.lake_reflection.is_active() and not scene.sector_environment.ssr_enabled
    if not mirror_only:
        push_error("Could not activate the reflected camera at Vidraru.")
        return false
    var reflector := scene.lake_reflection
    var mirror_view := reflector.capture_viewport()
    var level := reflector._water_level
    var water: ShaderMaterial = scene.landmarks._lake_materials[level]
    var original_projection: Projection = water.get_shader_parameter("reflection_projection")
    scene.camera.rotate_y(0.13)
    scene._update_lake_reflection()
    var same_frame_pair: bool = mirror_view == reflector.capture_viewport() \
        and original_projection != water.get_shader_parameter("reflection_projection") \
        and water.get_shader_parameter("reflection_view") == mirror_view.get_texture()
    await RenderingServer.frame_post_draw
    var pan_start := scene.camera.global_transform
    var synchronized_motion := await _same_frame_reflection(viewport, scene, mirror_view, water)
    scene.camera.global_transform = pan_start
    scene.camera.rotate_y(-0.13)
    scene._update_lake_reflection()
    await RenderingServer.frame_post_draw
    var reflected_forest := scene.lake_reflection._forest
    var frustum := scene.camera.get_frustum()
    for i in range(108):
        scene.balea_forest.update_near(scene.camera.position, -scene.camera.basis.z, frustum)
        scene._update_lake_reflection()
        await RenderingServer.frame_post_draw
    var new_capture := await _capture(viewport, "vidraru-apus.png")
    var current := viewport.get_texture().get_image()
    _probe_bank(scene, lake.y)
    var depths := _probe_water_column(scene, lake, direction.slide(Vector3.UP).normalized())
    var shore_masks := scene.landmarks._water_masks.size() == 2
    print("Both lakes share shoreline masks between renderer and physics: ", shore_masks)
    RenderingServer.viewport_set_measure_render_time(mirror_view.get_viewport_rid(), true)
    mirror_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    var capture_ms := await _gpu_median(mirror_view)
    reflected_forest.hide()
    var terrain_only_ms := await _gpu_median(mirror_view)
    var no_trees := await _capture(viewport, "vidraru-apus-reflexie-fara-copaci.png")
    var plain_reflection := viewport.get_texture().get_image()
    var forest_delta := _water_luma_delta(plain_reflection, current)
    reflected_forest.show()
    mirror_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
    scene.graphics.lake_twilight = false
    scene._update_lake_reflection()
    var ssr_fallback := scene.sector_environment.ssr_enabled
    var base_capture := await _capture(viewport, "vidraru-apus-ssr.png")
    var baseline := viewport.get_texture().get_image()
    var delta := _water_luma_delta(baseline, current)
    scene.graphics.lake_twilight = true
    var across := direction.slide(Vector3.UP).normalized()
    scene.camera.position = lake + across * 120.0 + Vector3.UP * 4.8
    scene.camera.look_at(lake + across * 900.0 + Vector3.UP * 52.0)
    scene.camera.fov = 53.0
    for i in range(16):
        scene._update_lake_reflection()
        await RenderingServer.frame_post_draw
    var vista := await _capture(viewport, "vidraru-apus-deschis.png")
    sun.set_hour(14.5)
    scene._update_daylight()
    var close_shore := lake - across * 28.0
    var shore_direction := across.cross(Vector3.UP).normalized()
    scene.camera.position = close_shore + Vector3.UP * 3.2
    scene.camera.look_at(close_shore + shore_direction * 37.0 + across * 49.0 - Vector3.UP * 1.8)
    scene.camera.fov = 63.0
    for i in range(18):
        scene._update_lake_reflection()
        await RenderingServer.frame_post_draw
    var shore_capture := await _capture(viewport, "vidraru-mal-zi.png")
    scene.camera.position = lake - Vector3.UP * 2.0
    scene.camera.look_at(lake + across * 12.0 + Vector3.UP * 5.0)
    scene._update_underwater_environment()
    var submerged_fog := scene.camera.environment == scene._underwater_environment
    scene._update_lake_reflection()
    var underwater_capture := await _capture(viewport, "vidraru-sub-apa.png")
    var orbit_ok := await _orbit_water_probe(viewport, scene, lake, across)
    var season_cut_ok := await _lake_season_cut(scene)
    var winter_ok := await _reflected_tree_seasons(scene)
    scene.camera.position = scene._point(8500.0) + Vector3.UP * 3.0
    scene._update_underwater_environment()
    var dry_camera := scene.camera.environment == null
    scene._update_lake_reflection()
    var distant_mirror := not scene.lake_reflection.is_active()
    print("SSR dry off: %s; fallback at Vidraru: %s; plane off away from water: %s" %
        [dry, ssr_fallback, idle_mirror and distant_mirror])
    print("Vidraru mirror %dx%d, %d updates, median GPU capture %.3f ms, water luma change %.4f" %
        [mirror_view.size.x, mirror_view.size.y, scene.lake_reflection.update_count, capture_ms, delta])
    print("Vidraru reflected forest: %d trees resident, terrain-only GPU %.3f ms, water luma change %.5f" %
        [reflected_forest.tree_count, terrain_only_ms, forest_delta])
    print("Submerged camera enters and leaves underwater fog: %s" % [submerged_fog and dry_camera])
    var forest_ok := reflected_forest.tree_count > 100 and no_trees and forest_delta > 0.0005
    return dry and ssr_fallback and idle_mirror and distant_mirror and same_frame_pair and synchronized_motion and new_capture and base_capture \
        and vista and shore_capture and delta > 0.002 and forest_ok and depths and shore_masks \
        and submerged_fog and dry_camera and underwater_capture and orbit_ok and season_cut_ok and winter_ok

func _same_frame_reflection(viewport: SubViewport, scene: Preview, mirror: SubViewport, water: ShaderMaterial) -> bool:
    var marker := ColorRect.new()
    marker.size = Vector2(32.0, 32.0)
    mirror.add_child(marker)
    var readout := ColorRect.new()
    readout.size = Vector2(16.0, 16.0)
    var shader := Shader.new()
    shader.code = "shader_type canvas_item; uniform sampler2D source; void fragment() { COLOR = texture(source, vec2(0.015)); }"
    var material := ShaderMaterial.new()
    material.shader = shader
    material.set_shader_parameter("source", mirror.get_texture())
    readout.material = material
    viewport.add_child(readout)
    var correct_pixels := 0
    var correct_projections := 0
    for frame in range(24):
        var red := frame % 2 == 0
        marker.color = Color.RED if red else Color.GREEN
        if frame < 8:
            scene.camera.rotate_y(0.025)
        elif frame < 16:
            scene.camera.global_position += scene.camera.global_basis.x * 0.032
            scene.camera.fov += 0.023
        var prior: Projection = water.get_shader_parameter("reflection_projection")
        scene._update_lake_reflection()
        var current: Projection = water.get_shader_parameter("reflection_projection")
        correct_projections += int((current != prior) == (frame < 16))
        await RenderingServer.frame_post_draw
        var pixel := viewport.get_texture().get_image().get_pixel(7, 7)
        correct_pixels += int(pixel.r > 0.8 and pixel.g < 0.15 if red else pixel.g > 0.8 and pixel.r < 0.15)
    marker.hide()
    readout.hide()
    marker.queue_free()
    readout.queue_free()
    print("Same-frame reflection · tagged GPU pixels %d / 24, projections %d / 24" % [correct_pixels, correct_projections])
    return correct_pixels == 24 and correct_projections == 24

func _orbit_water_probe(viewport: SubViewport, scene: Preview, lake: Vector3, across: Vector3) -> bool:
    scene.camera.position = lake - across * 84.0 + Vector3.UP * 8.0
    scene._update_underwater_environment()
    scene.camera.fov = 70.0
    scene.camera.look_at(lake + across * 90.0)
    for frame in range(10):
        scene._update_lake_reflection()
        await RenderingServer.frame_post_draw
    var flips := 0
    var handoffs := 0
    var last := scene.lake_reflection.is_active()
    var last_ssr := scene.sector_environment.ssr_enabled
    var samples := PackedFloat32Array()
    var previous := -1.0
    var peak_frame := -1
    var peak_seen := 0.0
    var target := lake + across * 65.0
    for frame in range(144):
        var azimuth := TAU * float(frame) / 144.0
        var bearing := across.rotated(Vector3.UP, azimuth)
        scene.camera.look_at(scene.camera.position + bearing * 150.0 - Vector3.UP * 5.0)
        scene._update_lake_reflection()
        await RenderingServer.frame_post_draw
        var current := scene.lake_reflection.is_active()
        var current_ssr := scene.sector_environment.ssr_enabled
        flips += int(last != current)
        handoffs += int(last_ssr != current_ssr)
        last = current
        last_ssr = current_ssr
        var pixel := Vector2i(scene.camera.unproject_position(target))
        var screen := Rect2i(Vector2i.ONE * 3, viewport.size - Vector2i.ONE * 6)
        if not screen.has_point(pixel) or scene.camera.is_position_behind(target):
            previous = -1.0
            continue
        var image := viewport.get_texture().get_image()
        var mean := 0.0
        for offset in [Vector2i(-2, 0), Vector2i(0, -2), Vector2i.ZERO, Vector2i(0, 2), Vector2i(2, 0)]:
            mean += image.get_pixelv(pixel + offset).get_luminance() / 5.0
        if previous >= 0.0:
            var delta := absf(mean - previous)
            samples.append(delta)
            if delta > peak_seen:
                peak_seen = delta
                peak_frame = frame
        previous = mean
    samples.sort()
    var peak := samples[-1] if not samples.is_empty() else 0.0
    var p90 := samples[int(0.90 * (samples.size() - 1))] if not samples.is_empty() else 0.0
    print("Lake orbit · 360°, %d planar transitions, %d SSR transitions, %d water samples, p90 luma delta %.5f, peak %.5f at frame %d"
        % [flips, handoffs, samples.size(), p90, peak, peak_frame])
    return flips == 0 and handoffs == 0 and samples.size() >= 30

func _lake_season_cut(scene: Preview) -> bool:
    var reflector := scene.lake_reflection
    var previous := scene.day_clock.local_seconds
    var updates := reflector.update_count
    scene.day_clock.set_climate_phase(3.42, scene.weather.climate_year)
    scene._update_lake_reflection()
    await RenderingServer.frame_post_draw
    var lake := scene.landmarks._lake_materials[reflector._water_level] as ShaderMaterial
    var same_season := is_equal_approx(reflector._forest._materials[1].get_shader_parameter("season_phase"), scene.weather.phase)
    var published: bool = reflector.update_count > updates and lake.get_shader_parameter("reflection_ready")
    scene.day_clock.local_seconds = previous
    scene._update_lake_reflection()
    await RenderingServer.frame_post_draw
    print("Lake season switch publishes a winter frame with no summer history: ", same_season and published)
    return same_season and published

func _reflected_tree_seasons(scene: Preview) -> bool:
    var forest := scene.lake_reflection._forest
    if forest == null or forest._materials.size() <= scene.balea_forest.FIR:
        return false
    var probe := SubViewport.new()
    probe.size = Vector2i(640, 320)
    probe.own_world_3d = true
    probe.msaa_3d = Viewport.MSAA_2X
    probe.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(probe)
    var camera := Camera3D.new()
    camera.position = Vector3(0, 2.8, 11)
    camera.environment = Environment.new()
    camera.environment.background_mode = Environment.BG_COLOR
    camera.environment.background_color = Color.BLACK
    probe.add_child(camera)
    var materials: Array[ShaderMaterial] = []
    for kind in [1, scene.balea_forest.FIR]:
        var material := forest._materials[kind].duplicate() as ShaderMaterial
        materials.append(material)
        material.set_shader_parameter("water_level", -2.0)
        material.set_shader_parameter("sunlight", Vector3.UP)
        material.set_shader_parameter("haze_color", Vector3.ZERO)
        material.set_shader_parameter("snow_line", 1000000.0)
        material.set_shader_parameter("storm", 0.0)
        var instance := MultiMeshInstance3D.new()
        instance.material_override = material
        instance.multimesh = MultiMesh.new()
        instance.multimesh.mesh = QuadMesh.new()
        instance.multimesh.transform_format = MultiMesh.TRANSFORM_3D
        instance.multimesh.use_custom_data = true
        instance.multimesh.instance_count = 1
        instance.multimesh.custom_aabb = AABB(Vector3(-12, -1, -5), Vector3(24, 10, 10))
        var x := -3.2 if kind == 1 else 3.2
        instance.multimesh.set_instance_transform(0, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 5.3), Vector3(x, 0, 0)))
        instance.multimesh.set_instance_custom_data(0, Color(0.5, float(kind) / scene.balea_forest.INSTANCE_SPECIES_RANGE, 0.1))
        probe.add_child(instance)
    camera.make_current()
    var coverage: Array[Vector2i] = []
    for phase in [1.0, 3.42]:
        for material in materials:
            material.set_shader_parameter("season_phase", phase)
        await RenderingServer.frame_post_draw
        await RenderingServer.frame_post_draw
        var image := probe.get_texture().get_image()
        image.save_png(_output.path_join("arbori-reflectati-vara.png" if phase < 2.0 else "arbori-reflectati-iarna.png"))
        var pixels := Vector2i.ZERO
        for y in range(0, image.get_height(), 2):
            for x in range(0, image.get_width(), 2):
                if image.get_pixel(x, y).get_luminance() > 0.04:
                    if x < image.get_width() / 2:
                        pixels.x += 1
                    else:
                        pixels.y += 1
        coverage.append(pixels)
    probe.queue_free()
    print("Reflected crown pixels, beech/fir · summer %s, winter %s" % [coverage[0], coverage[1]])
    return (coverage[0].x > 50 and coverage[1].x > 3 and coverage[1].x < coverage[0].x * 0.56
        and coverage[0].y > 50 and absf(coverage[1].y - coverage[0].y) < coverage[0].y * 0.09)

func _water_luma_delta(a: Image, b: Image) -> float:
    var delta := 0.0
    var count := 0
    for y in range(448, 710, 7):
        for x in range(160, 1110, 7):
            delta += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
            count += 1
    return delta / maxi(1, count)

func _lake_position(scene: Preview, toward_sun: Vector2) -> Vector3:
    var data: Array = JSON.parse_string(FileAccess.get_file_as_string(LANDMARKS))
    for landmark: Dictionary in data:
        if landmark.name != "Lacul Vidraru":
            continue
        var points := scene.landmarks._local_boundary(landmark.coordinates, scene.registered_sector)
        var best := Vector2.INF
        var best_reach := 0.0
        for chainage in range(65000, 80500, 190):
            var north := scene._point(float(chainage)).z
            var east := -INF
            for i in range(points.size()):
                var a := points[i]
                var b := points[(i + 1) % points.size()]
                if (a.y > north) != (b.y > north):
                    east = maxf(east, lerpf(a.x, b.x, inverse_lerp(a.y, b.y, north)))
            var shore := Vector2(east, north) + toward_sun * 65.0
            if not shore.is_finite() or not Geometry2D.is_point_in_polygon(shore, points):
                continue
            var reach := 0.0
            for distance_m in range(70, 6500, 70):
                if not Geometry2D.is_point_in_polygon(shore + toward_sun * float(distance_m), points):
                    break
                reach = float(distance_m)
            if reach > best_reach:
                best_reach = reach
                best = shore
        print("Vidraru open water toward sunset: ", best_reach, " m")
        return Vector3(best.x, float(landmark.elevation_m) - scene.elevation_origin, best.y)
    return Vector3.INF

func _capture(viewport: SubViewport, name: String) -> bool:
    for i in range(6):
        await RenderingServer.frame_post_draw
    return viewport.get_texture().get_image().save_png(_output.path_join(name)) == OK

func _gpu_median(viewport: SubViewport) -> float:
    var times := PackedFloat32Array()
    for frame in range(24):
        await RenderingServer.frame_post_draw
        if frame >= 9:
            times.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid()))
    times.sort()
    return times[times.size() >> 1]

func _probe_bank(scene: Preview, water_height: float) -> void:
    var counts := {"submerged_ground": 0, "mapped_wet_dem_exposed": 0, "dry_land": 0}
    var space := scene.camera.get_world_3d().direct_space_state
    for y in range(460, 690, 18):
        for x in range(830, 1240, 25):
            var pixel := Vector2(x, y)
            var start := scene.camera.project_ray_origin(pixel)
            var direction := scene.camera.project_ray_normal(pixel)
            var ray := PhysicsRayQueryParameters3D.create(start, start + direction * 800.0, Car.TERRAIN_LAYER)
            var hit := space.intersect_ray(ray)
            if hit.is_empty():
                continue
            var ground: Vector3 = hit.position
            var mapped := scene.landmarks.is_submerged(Vector3(ground.x, water_height - 0.1, ground.z))
            if mapped and ground.y < water_height:
                counts.submerged_ground += 1
            elif mapped:
                counts.mapped_wet_dem_exposed += 1
            else:
                counts.dry_land += 1
    print("Vidraru near-bank samples: ", counts)

func _probe_water_column(scene: Preview, lake: Vector3, direction: Vector3) -> bool:
    var depths := PackedFloat32Array()
    var space := scene.camera.get_world_3d().direct_space_state
    for metres in [0.0, 40.0, 120.0, 240.0, 360.0]:
        var point: Vector3 = lake + direction * metres
        if not is_finite(scene.landmarks.lake_height_at(point)):
            continue
        var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 5.0, point - Vector3.UP * 180.0, Car.TERRAIN_LAYER)
        var hit := space.intersect_ray(ray)
        if not hit.is_empty():
            depths.append(lake.y - Vector3(hit.position).y)
    print("Vidraru physical water column depths (m): ", depths)
    depths.sort()
    return not depths.is_empty() and depths[-1] > 2.0
