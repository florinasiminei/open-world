extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const Geo := preload("res://native/world/earth_geodesy.gd")
const DAM_GEOMETRY := 1 << 29
const BRIDGE_GEOMETRY := 1 << 28

func _initialize() -> void:
    call_deferred("_capture")

func _capture() -> void:
    var manifest := ""
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--audit-manifest="):
            manifest = arg.trim_prefix("--audit-manifest=")
    var jobs: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest))
    var geometry_only: bool = jobs is Dictionary and jobs.get("geometry_only", false)
    if not jobs is Dictionary or (not geometry_only and RenderingServer.get_current_rendering_method() != "forward_plus"):
        push_error("The DN7C audit needs a manifest and a Vulkan Forward+ renderer.")
        quit(1)
        return
    var folder := manifest.get_base_dir()
    var viewport := SubViewport.new()
    viewport.size = Vector2i(int(jobs.width), int(jobs.height))
    viewport.own_world_3d = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(viewport)
    var sector := Preview.new()
    sector.apply_photo_refinement = bool(jobs.get("photo_refinement", true))
    sector.apply_slope_refinement = bool(jobs.get("slope_refinement", true))
    sector.keep_previous_photo_refinement = bool(jobs.get("keep_previous_photo_refinement", false))
    sector.vidraru_shore_override = String(jobs.get("vidraru_shore", ""))
    sector.corridor_scene_override = String(jobs.get("corridor_scene", ""))
    if not sector.corridor_scene_override.is_empty() \
            and not ResourceLoader.exists(sector.corridor_scene_override, "PackedScene"):
        push_error("Could not load the staged corridor scene.")
        sector.free()
        quit(1)
        return
    viewport.add_child(sector)
    var deadline := Time.get_ticks_msec() + 45000
    while sector.hud_layer == null and Time.get_ticks_msec() < deadline:
        if geometry_only:
            await process_frame
        else:
            await RenderingServer.frame_post_draw
    if sector.hud_layer == null or sector.landmarks == null or sector.camera == null or sector.car == null:
        push_error("Could not load the DN7C drive scene.")
        quit(1)
        return
    sector.set_process(false)
    sector.set_physics_process(false)
    sector.hud_layer.hide()
    sector.car.freeze = true
    sector.car.hide()
    sector.day_clock.set_hour(12.0)
    sector._select_weather(sector.SectorWeather.Mode.CLEAR)
    for child: Node in sector.landmarks.get_children() if jobs.get("probe_structures", true) else []:
        if child is MeshInstance3D:
            var label := String(child.get_meta("structure_label", ""))
            if label in ["Barajul Vidraru", "Trotuare și console Vidraru"]:
                _probe_body(child, DAM_GEOMETRY)
            elif label == "Tablier DN7C":
                _probe_body(child, BRIDGE_GEOMETRY)
    await physics_frame
    await physics_frame
    var space := sector.car.get_world_3d().direct_space_state
    var results: Array[Dictionary] = []
    var default_fov := sector.camera.fov
    var default_time := sector.day_clock.local_seconds
    var default_size := viewport.size
    if geometry_only:
        viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
    elif jobs.get("audit_fast", false):
        viewport.positional_shadow_atlas_size = 1024
        viewport.msaa_3d = Viewport.MSAA_DISABLED
        sector.camera.attributes = null
        sector.sector_environment.sdfgi_enabled = false
        sector.sector_environment.ssil_enabled = false
        sector.sector_environment.volumetric_fog_enabled = false
        sector.graphics.lake_twilight = false
    for job: Dictionary in jobs.views:
        viewport.size = Vector2i(int(job.size[0]), int(job.size[1])) if job.has("size") else default_size
        sector.camera.fov = default_fov
        var station := float(job.get("camera_station_m", job.station_m))
        var center := sector._point(station)
        sector._update_contact_tiles(center)
        await physics_frame
        await physics_frame
        _pose(sector, space, job, center)
        if job.has("ray_pixels"):
            var hits: Array = []
            var camera := sector.camera
            for pixel: Array in job.ray_pixels:
                var screen := Vector2(pixel[0], pixel[1]) * Vector2(viewport.size)
                var origin := camera.project_ray_origin(screen)
                var ray := camera.project_ray_normal(screen)
                var hit := _ray(space, origin, origin + ray * 1600.0, Car.ROAD_LAYER | Car.TERRAIN_LAYER | Car.BARRIER_LAYER | DAM_GEOMETRY | BRIDGE_GEOMETRY)
                hits.append(null if hit.is_empty() else _vector_array(hit.position))
            results.append({"id": job.id, "hits": hits})
            continue
        var previous_sun: Vector3 = sector.day_clock.reference_sun
        sector.day_clock.reference_sun = Vector3.ZERO
        sector.day_clock.local_seconds = default_time
        sector.day_clock.set_hour(float(job.get("hour", 14.0 if job.has("season") else 12.0)))
        if job.has("captured_utc"):
            var captured := String(job.captured_utc).trim_suffix("+00:00").trim_suffix("Z")
            sector.day_clock.local_seconds = Time.get_unix_time_from_datetime_string(captured) + sector.day_clock.UTC_OFFSET_H * 3600.0
        if job.has("season"):
            var altitude_m := sector.camera.position.y + sector.elevation_origin
            sector.weather.mode = sector.SectorWeather.Mode.PRECIPITATION if job.get("precipitation", false) else sector.SectorWeather.Mode.CLEAR
            sector._set_weather_location(station)
            if job.has("captured_utc"):
                sector.weather.reset_at_date(station, altitude_m)
            else:
                sector.weather.reset(int(job.season), station, altitude_m)
            sector.weather_exposure = 1.0
            sector._apply_weather()
        elif previous_sun != Vector3.ZERO or job.has("hour"):
            sector._set_weather_location(station)
            sector.weather.reset_at_date(station, sector.camera.position.y + sector.elevation_origin)
            sector._apply_weather()
        sector._update_daylight()
        if jobs.get("winter_snow", false):
            sector.graphics.mode = sector.Graphics.Mode.NATIVE
            sector.graphics.world_fog = true
            sector.graphics.weather_particles = true
            sector.weather.mode = sector.SectorWeather.Mode.PRECIPITATION
            sector.weather.reset(3, station, center.y + sector.elevation_origin, 0.4)
            sector.weather_exposure = sector._outside_weather(station)
            sector._apply_weather()
            sector._update_daylight()
        var result := {"id": job.id, "camera_station_m": station}
        if jobs.get("camera_metadata", false):
            var transform := sector.camera.get_camera_transform()
            result["camera"] = {"position": _vector_array(transform.origin), "forward": _vector_array(-transform.basis.z),
                "up": _vector_array(transform.basis.y), "fov_deg": sector.camera.fov}
        if job.has("season"):
            result["weather"] = {"season": sector.weather.season_index(), "rain": sector.weather.rain,
                "snow": sector.weather.snow, "snow_line_m": sector.weather.snow_line_m, "storm": sector.weather.storm}
        if job.get("check_vidraru_contact", false):
            result["dam_contact"] = sector.landmarks.audit_vidraru_contact()
        if job.has("sun"):
            result["sun"] = _apply_reference_sun(sector, job, viewport)
        if job.has("inspection_visibility"):
            var visibility := float(job.inspection_visibility)
            sector.sector_environment.volumetric_fog_density *= 1.0 / visibility
            sector.sector_environment.fog_density *= 1.0 / visibility
        match String(job.kind):
            "dam":
                result.merge(_inspect_dam(space, sector, job))
            "portal":
                result.merge(_inspect_portal(space, sector, job))
            "bridge", "bridge_candidate":
                result.merge(_inspect_bridge(space, center))
        var frustum := sector.camera.get_frustum()
        sector.detail_frustum = frustum
        if sector.scan_outcrops != null:
            sector.scan_outcrops.update_near(station, sector._point, sector.maximum_station, sector._near_tunnel, frustum)
        for frame in range(int(jobs.get("settle_frames", 4))):
            if sector.balea_forest != null:
                sector.balea_forest.update_near(sector.camera.global_position, -sector.camera.global_basis.z, frustum)
            sector._update_roadside_plants(station)
            if not jobs.get("audit_fast", false) and (job.kind == "free" or jobs.get("camera_metadata", false)):
                sector._update_lake_reflection()
            await RenderingServer.frame_post_draw
        var path := folder.path_join("frames").path_join(str(job.id) + ".jpg")
        var status := viewport.get_texture().get_image().save_jpg(path, 0.88)
        if status != OK:
            push_error("Could not save " + path + ": " + error_string(status))
            quit(1)
            return
        results.append(result)
    var output := FileAccess.open(folder.path_join("geometry.json"), FileAccess.WRITE)
    if output == null:
        quit(1)
        return
    output.store_string(JSON.stringify(results, "  "))
    output.close()
    print("DN7C audit captured %d views" % results.size())
    quit()

func _probe_body(mesh_instance: MeshInstance3D, layer: int) -> void:
    var shape := mesh_instance.mesh.create_trimesh_shape()
    shape.backface_collision = true
    var collider := CollisionShape3D.new()
    collider.shape = shape
    var body := StaticBody3D.new()
    body.collision_layer = layer
    body.collision_mask = 0
    body.add_child(collider)
    mesh_instance.add_child(body)

func _apply_reference_sun(sector: Preview, job: Dictionary, viewport: SubViewport) -> Dictionary:
    var sample: Dictionary = job.sun
    var azimuth := deg_to_rad(float(sample.grid_azimuth_deg))
    var elevation := deg_to_rad(float(sample.elevation_deg))
    var measured_direction := Vector3(sin(azimuth) * cos(elevation), sin(elevation), -cos(azimuth) * cos(elevation))
    var sky_direction := measured_direction
    var method := "timestamp"
    if job.has("sun_uv"):
        var pixel: Array = job.sun_uv
        sky_direction = sector.camera.project_ray_normal(Vector2(pixel[0], pixel[1]) * Vector2(viewport.size))
        method = "image_glare_anchor"
    sector.day_clock.reference_sun = sky_direction
    # Derive the corresponding apparent solar time when an image anchor
    # overrides the timestamp, using true east and north at the photo location.
    var solar_hour := float(sample.solar_hour)
    if method == "image_glare_anchor":
        var convergence := deg_to_rad(float(job.grid_heading_deg) - float(job.heading_deg))
        var true_direction := sky_direction.rotated(Vector3.UP, convergence)
        var latitude := deg_to_rad(float(job.lat))
        var equator := cos(latitude) * true_direction.y + sin(latitude) * true_direction.z
        solar_hour = fposmod(12.0 + rad_to_deg(atan2(-true_direction.x, equator)) / 15.0, 24.0)
    if not job.has("captured_utc"):
        sector.day_clock.set_hour(solar_hour)
    sector._update_daylight()
    sector._update_lake_reflection()
    return {"method": method, "timestamp_basis": job.timestamp_basis, "solar_hour": solar_hour,
        "applied_elevation_deg": rad_to_deg(asin(sector.sector_sun.basis.z.y)),
        "applied_grid_azimuth_deg": fposmod(rad_to_deg(atan2(sky_direction.x, -sky_direction.z)), 360.0),
        "timestamp_delta_deg": rad_to_deg(sky_direction.angle_to(measured_direction))}

func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, mask: int) -> Dictionary:
    var query := PhysicsRayQueryParameters3D.create(from, to, mask)
    query.hit_back_faces = true
    return space.intersect_ray(query)

func _vector_array(value: Vector3) -> Array:
    return [value.x, value.y, value.z]

func _pose(sector: Preview, space: PhysicsDirectSpaceState3D, job: Dictionary, center: Vector3) -> void:
    var at := float(job.get("camera_station_m", job.station_m))
    var tangent: Vector3 = sector._point(at + 1.0) - sector._point(at - 1.0)
    var side := tangent.cross(Vector3.UP).normalized()
    var camera: Camera3D = sector.camera
    if job.has("camera_local"):
        var pose: Dictionary = job.camera_local
        camera.position = Vector3(pose.position[0], pose.position[1], pose.position[2])
        var forward := Vector3(pose.forward[0], pose.forward[1], pose.forward[2])
        var up := Vector3(pose.up[0], pose.up[1], pose.up[2])
        camera.basis = Basis.looking_at(forward, up)
        camera.fov = float(pose.fov_deg)
        return
    if job.has("camera_gps"):
        camera.position = _geographic_point(sector, job.camera_gps)
        camera.look_at(_geographic_point(sector, job.target_gps), Vector3.UP)
        camera.fov = float(job.fov_deg)
        return
    if job.has("camera_xz") and job.get("grid_heading_deg") != null:
        var azimuth := deg_to_rad(float(job.grid_heading_deg))
        var point: Array = job.camera_xz
        azimuth += deg_to_rad(float(job.get("heading_offset_deg", 0.0)))
        var pitch := deg_to_rad(float(job.get("pitch_deg", -2.0)))
        var heading := Vector3(sin(azimuth), 0.0, -cos(azimuth))
        var driver_side := 1.0 if tangent.dot(heading) >= 0.0 else -1.0
        var route_direction := float(job.get("camera_route_direction", driver_side))
        var local_road := center + side * route_direction * float(job.get("lateral_m", 1.50))
        var gps := Vector3(point[0], center.y, point[1])
        var road_point := local_road if job.get("road_camera", false) or job.has("camera_station_m") else gps
        var road_hit := _ray(space, road_point + Vector3.UP * 5.0, road_point - Vector3.UP * 5.0, Car.ROAD_LAYER)
        if road_hit.is_empty():
            road_point = local_road
            road_hit = _ray(space, road_point + Vector3.UP * 5.0, road_point - Vector3.UP * 5.0, Car.ROAD_LAYER)
        if not road_hit.is_empty():
            road_point = road_hit.position
        camera.position = road_point + Vector3.UP * float(job.get("camera_height_m", 1.65))
        if job.get("road_camera", false):
            var course: Vector3 = (sector._point(at + route_direction * 12.0) - center).slide(Vector3.UP).normalized()
            if not course.is_zero_approx():
                heading = course if job.has("camera_route_direction") else course.lerp(heading, 0.3).normalized()
        camera.basis = Basis.looking_at(heading + Vector3.UP * tan(pitch), Vector3.UP)
        if job.has("fov_deg"):
            camera.fov = float(job.fov_deg)
        return
    var look_sign := float(job.get("direction", 1.0))
    var kind := String(job.kind)
    camera.position = center + Vector3.UP * 1.69 + side * look_sign * 1.48
    var target: Vector3 = sector._point(at + look_sign * 24.0) + Vector3.UP * 1.32
    if kind == "portal":
        target = sector._point(float(job.target_m)) + Vector3.UP * 2.45
    elif kind in ["bridge", "bridge_candidate"]:
        var a := center + side * 13.0
        var b := center - side * 13.0
        var first := _ray(space, a + Vector3.UP * 20.0, a - Vector3.UP * 28.0, Car.TERRAIN_LAYER)
        var second := _ray(space, b + Vector3.UP * 20.0, b - Vector3.UP * 28.0, Car.TERRAIN_LAYER)
        var left := a.y - 28.0 if first.is_empty() else float(first.position.y)
        var right := b.y - 28.0 if second.is_empty() else float(second.position.y)
        var high := left if left < right else right
        camera.position = a if left < right else b
        camera.position.y = maxf(center.y + 1.1, high + 1.7)
        target = center - Vector3.UP * 0.5
    if camera.position.distance_squared_to(target) < 0.25:
        target = camera.position - side.cross(Vector3.UP) * look_sign
    camera.look_at(target, Vector3.UP)

func _geographic_point(sector: Preview, gps: Array) -> Vector3:
    var reference := sector.registered_sector
    var en := Geo.lat_lon_utm(gps[0], gps[1], reference.utm_zone, reference.south)
    return Vector3(en[0] - reference.east_origin_m, gps[2] - sector.elevation_origin,
        reference.north_origin_m - en[1])

func _inspect_bridge(space: PhysicsDirectSpaceState3D, center: Vector3) -> Dictionary:
    var support := _ray(space, center - Vector3.UP * 0.08, center - Vector3.UP * 4.0, BRIDGE_GEOMETRY)
    var terrain := _ray(space, center - Vector3.UP * 0.10, center - Vector3.UP * 60.0, Car.TERRAIN_LAYER)
    return {"has_deck_structure": not support.is_empty(),
        "ground_below_m": null if terrain.is_empty() else snappedf(center.y - terrain.position.y, 0.01)}

func _inspect_dam(space: PhysicsDirectSpaceState3D, sector: Preview, job: Dictionary) -> Dictionary:
    var samples := 0
    var intrusions: Array[Dictionary] = []
    for index in range(int(job.scan_count)):
        var station := lerpf(float(job.scan_begin_m), float(job.scan_end_m), index / maxf(float(job.scan_count) - 1.0, 1.0))
        var center: Vector3 = sector._point(station)
        var tangent: Vector3 = sector._point(station + 0.8) - sector._point(station - 0.8)
        var side := tangent.cross(Vector3.UP).normalized()
        for lateral in [-2.7, -1.35, 0.0, 1.35, 2.7]:
            var point := center + side * float(lateral)
            var asphalt := _ray(space, point + Vector3.UP, point - Vector3.UP, Car.ROAD_LAYER)
            var concrete := _ray(space, point + Vector3.UP * 1.2, point - Vector3.UP, DAM_GEOMETRY)
            if asphalt.is_empty():
                continue
            samples += 1
            if not concrete.is_empty() and concrete.position.y > asphalt.position.y + 0.015:
                intrusions.append({"station_m": snappedf(station, 0.01), "offset_m": lateral,
                    "above_road_m": snappedf(concrete.position.y - asphalt.position.y, 0.001)})
    return {"asphalt_probes": samples, "concrete_intrusions": intrusions}

func _inspect_portal(space: PhysicsDirectSpaceState3D, sector: Preview, job: Dictionary) -> Dictionary:
    var missing: Array[Dictionary] = []
    var portal := float(job.target_m)
    var direction := float(job.direction)
    for inset: float in [0.7, 2.0, 3.8, 6.0]:
        var station := portal + inset * direction
        var point: Vector3 = sector._point(station)
        var tangent: Vector3 = sector._point(station + 1.0) - sector._point(station - 1.0)
        var side := tangent.cross(Vector3.UP).normalized()
        for lateral in [-2.4, -1.2, 0.0, 1.2, 2.4]:
            var at := point + side * float(lateral)
            var terrain := _ray(space, at + Vector3.UP * 90.0, at + Vector3.UP * 4.45, Car.TERRAIN_LAYER)
            var lining := _ray(space, at + Vector3.UP * 3.2, at + Vector3.UP * 6.2, Car.BARRIER_LAYER)
            if terrain.is_empty() and not lining.is_empty():
                missing.append({"station_m": snappedf(station, 0.01), "offset_m": lateral, "depth_m": inset})
    return {"cover_probes": 20, "uncovered_lining": missing}
