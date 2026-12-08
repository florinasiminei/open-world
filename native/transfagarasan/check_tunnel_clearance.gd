extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")

func _initialize() -> void:
    call_deferred("_verify")

func _verify() -> void:
    var sector := Preview.new()
    root.add_child(sector)
    for frame in range(10):
        await physics_frame
    if sector.registered_sector == null or sector.car == null:
        push_error("Could not load the DN7C sector")
        quit(1)
        return
    sector.set_process(false)
    var widths := PackedFloat32Array()
    var csv := FileAccess.open(sector.data_dir.path_join("dn7c.csv"), FileAccess.READ)
    if csv != null:
        csv.get_csv_line()
        while csv.get_position() < csv.get_length():
            var row := csv.get_csv_line()
            if row.size() >= 10:
                widths.append(row[9].to_float())
        csv.close()
    if widths.size() != sector.stations.size():
        push_error("Could not match corridor widths to the route samples")
        quit(1)
        return
    var space := sector.car.get_world_3d().direct_space_state
    var road := PhysicsRayQueryParameters3D.new()
    road.collision_mask = Car.ROAD_LAYER
    var forward := PhysicsRayQueryParameters3D.new()
    forward.collision_mask = Car.TERRAIN_LAYER | Car.BARRIER_LAYER
    var roof := PhysicsRayQueryParameters3D.new()
    roof.collision_mask = Car.BARRIER_LAYER
    var cover := PhysicsRayQueryParameters3D.new()
    cover.collision_mask = Car.TERRAIN_LAYER
    var package: Variant = JSON.parse_string(FileAccess.get_file_as_string(sector.data_dir.path_join("sector.json")))
    var galleries: Array[Vector2] = []
    for shell: Dictionary in package.mesh.tunnel_spans:
        if shell.route_index == 0 and shell.get("kind") == "avalanche_gallery":
            galleries.append(Vector2(shell.start_m, shell.end_m))
    var counts := Vector4i.ZERO
    var cover_checks := 0
    var missing_cover := 0
    var gallery_probes := 0
    var gallery_open := 0
    var gallery_both_open := 0
    var gallery_terrain_hits := 0
    for span in sector.registered_sector.tunnels:
        var gallery := false
        for mapped in galleries:
            if span.x >= mapped.x and span.y <= mapped.y + 0.01:
                gallery = true
                break
        var slices := maxi(2, ceili((span.y - span.x) / 2.0))
        var first_failure := INF
        var before := counts
        for i in range(-1, slices + 1):
            var station := lerpf(span.x, span.y, (i + 0.5) / slices)
            if (i + 1) % 25 == 0:
                sector._update_contact_tiles(sector._point(station))
                await physics_frame
                await physics_frame
            var center := sector._point(station)
            var along := (sector._point(station + 0.75) - sector._point(station - 0.75)).normalized()
            var across := along.cross(Vector3.UP).normalized()
            var before_slice := counts
            var inside := i >= 0 and i < slices
            var next := clampi(sector.stations.bsearch(station), 1, sector.stations.size() - 1)
            var blend := clampf(inverse_lerp(sector.stations[next - 1], sector.stations[next], station), 0.0, 1.0)
            var half_width := lerpf(widths[next - 1], widths[next], blend) * 0.5
            var edge := half_width + (0.46 if inside else -0.15)
            for lateral in [-edge, edge]:
                var point := center + across * float(lateral)
                road.from = point + Vector3.UP * 0.55
                road.to = point - Vector3.UP * 0.45
                counts.x += 1
                if space.intersect_ray(road).is_empty():
                    counts.y += 1
            for lateral in [-2.4, 0.0, 2.4]:
                var point := center + across * float(lateral)
                road.from = point + Vector3.UP * 0.55
                road.to = point - Vector3.UP * 0.45
                counts.x += 1
                if space.intersect_ray(road).is_empty():
                    counts.y += 1
                for height in [0.55, 1.45, 2.6]:
                    forward.from = point + Vector3.UP * float(height) - along * 2.1
                    forward.to = point + Vector3.UP * float(height) + along * 2.1
                    if not space.intersect_ray(forward).is_empty():
                        counts.z += 1
            if inside:
                roof.from = center + Vector3.UP * 3.2
                roof.to = center + Vector3.UP * 6.0
                roof.hit_back_faces = true
                if space.intersect_ray(roof).is_empty():
                    counts.w += 1
                if gallery and minf(station - span.x, span.y - station) > 5.0:
                    var sides_clear := 0
                    for direction in [-1.0, 1.0]:
                        var air := center + Vector3.UP * 2.8
                        forward.from = air
                        forward.to = air + across * float(direction) * (half_width + 1.8)
                        var obstruction := space.intersect_ray(forward)
                        if obstruction.is_empty():
                            sides_clear += 1
                        elif (obstruction.collider.collision_layer & Car.TERRAIN_LAYER) != 0:
                            gallery_terrain_hits += 1
                    gallery_probes += 1
                    if sides_clear == 1:
                        gallery_open += 1
                    elif sides_clear == 2:
                        gallery_both_open += 1
                if not gallery and minf(station - span.x, span.y - station) <= 4.0:
                    for lateral in [-1.40, 0.0, 1.40]:
                        var point := center + across * float(lateral)
                        cover.from = point + Vector3.UP * 120.0
                        cover.to = point + Vector3.UP * 4.6
                        cover_checks += 1
                        if space.intersect_ray(cover).is_empty():
                            missing_cover += 1
                            first_failure = minf(first_failure, station)
            if counts.y != before_slice.y or counts.z != before_slice.z or counts.w != before_slice.w:
                first_failure = minf(first_failure, station)
        if first_failure < INF:
            var difference := counts - before
            print("Tunnel at km %.3f: first failure at %.2f m, missing road %d, obstructions %d, missing roof %d"
                % [span.x / 1000.0, first_failure, difference.y, difference.z, difference.w])
    print("DN7C covered sections %d (%d lateral gallery) · road samples %d, missing road %d, blocked clearance rays %d, missing roof %d, portal cover %d/%d"
        % [sector.registered_sector.tunnels.size(), galleries.size(), counts.x, counts.y, counts.z, counts.w,
            cover_checks - missing_cover, cover_checks])
    print("Gallery · one open flank in %d/%d sections, both open %d, terrain hits %d"
        % [gallery_open, gallery_probes, gallery_both_open, gallery_terrain_hits])

    var reservoir_level: float = package.vidraru_water_level_m
    var crest_end: float = package.vidraru_crest_station_m[1]
    var min_deck := INF
    var deck_samples := 0
    sector._update_contact_tiles(sector._point(crest_end + 72.0))
    await physics_frame
    await physics_frame
    for index in range(81):
        var station := crest_end + index * 2.0
        var center := sector._point(station)
        var tangent := (sector._point(station + 0.75) - sector._point(station - 0.75)).normalized()
        var side := tangent.cross(Vector3.UP).normalized()
        for offset in [-2.4, 0.0, 2.4]:
            var sample := center + side * float(offset)
            road.from = sample + Vector3.UP
            road.to = sample - Vector3.UP
            var hit := space.intersect_ray(road)
            if not hit.is_empty():
                min_deck = minf(min_deck, hit.position.y + sector.elevation_origin)
                deck_samples += 1
    print("Vidraru Jolt · %d/243 deck contacts, minimum %.3f m, reservoir %.2f m" % [deck_samples, min_deck, reservoir_level])
    var cover_ok := counts.x > 0 and counts.y == 0 and counts.z == 0 and counts.w == 0 and missing_cover == 0
    var gallery_ok := gallery_probes > 0 and gallery_open > gallery_probes * 0.5
    quit(0 if cover_ok and gallery_ok and deck_samples == 243 and min_deck >= reservoir_level + 0.9 else 1)
