extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const Patch := preload("res://native/transfagarasan/balea_contact_patch.gd")

func _initialize() -> void:
    call_deferred("_verify")

func _verify() -> void:
    var sector := Preview.new()
    root.add_child(sector)
    for frame in range(60):
        await physics_frame
        if sector.car != null:
            break
    if sector.car == null or sector.registered_sector.potholes.is_empty():
        quit(1)
        return
    sector.set_process(false)
    sector.set_physics_process(false)
    sector.car.freeze = true
    var candidates: Array[Dictionary] = sector.registered_sector.potholes.duplicate()
    candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.depth_m > b.depth_m)
    var sample := Patch.new()
    var contact := Patch.Contact.new()
    var space := sector.car.get_world_3d().direct_space_state
    var radius: float = sector.car.profile.wheel_radius_m
    var width: float = sector.car.profile.wheel_width_m
    var count := 0
    var deepest := 0.0
    var failures := 0
    for defect: Dictionary in candidates.slice(0, 10):
        var station := float(defect.station_m)
        sector._update_contact_tiles(sector._point(station))
        await physics_frame
        await physics_frame
        var forward := (sector._point(station + 0.5) - sector._point(station - 0.5)).slide(Vector3.UP).normalized()
        var floor_y := float(defect.floor_local_y)
        var center := Vector3(defect.east_m, floor_y, defect.south_m)
        var ray := PhysicsRayQueryParameters3D.create(center + Vector3.UP, center - Vector3.UP,
            Patch.ROAD_LAYER | Patch.TERRAIN_LAYER)
        var hit := space.intersect_ray(ray)
        var origin := center + Vector3.UP * (radius + 0.25 + float(defect.depth_m))
        var half_chord: float = sector.car.chassis_setup.profile_half_chord_m
        if hit.is_empty() or not sample.sample(space, contact, origin, Vector3.UP, forward, radius, width, half_chord, 0.85):
            failures += 1
            continue
        var measured := center.y + float(defect.depth_m) - float(hit.position.y)
        var wheel_drop := contact.length - 0.25
        deepest = maxf(deepest, measured)
        count += 1
        if measured < float(defect.depth_m) * 0.82 or wheel_drop < measured * 0.70:
            failures += 1
        print("Pothole km %.3f · authored %.3f m · asphalt %.3f m · wheel footprint %.3f m"
            % [station / 1000.0, defect.depth_m, measured, wheel_drop])
    print("Pothole contact · %d probes, %d failures, deepest %.3f m" % [count, failures, deepest])
    var droop := await _roll_through(sector, candidates[0])
    quit(0 if count == 10 and failures == 0 and deepest > 0.29 and droop > 0.075 else 1)

func _roll_through(sector: Preview, defect: Dictionary) -> float:
    var car := sector.car
    var station := float(defect.station_m)
    var before := station - float(defect.half_length_m) - 3.2
    var pose := sector._road_pose(before)
    var side := pose.basis.x
    var wheel_index := 1 if defect.offset_m > 0.0 else 0
    var wheel := car.wheels[wheel_index]
    pose.origin = sector._point(before) + side * (float(defect.offset_m) - wheel.anchor.x)
    car.spawn = pose.translated(Vector3.UP * (car.profile.center_of_mass_height_m + 0.045))
    sector._update_contact_tiles(pose.origin)
    car.reset_pending = true
    car.freeze = false
    for frame in range(150):
        await physics_frame
    var rest := wheel.length
    var speed := 4.5
    car.brake = 0.0
    car.profile.overrun_drag_nm_at_2500 = 0.0
    var center := Vector2(defect.east_m, defect.south_m)
    var hub_start := wheel.hub.global_position
    var path := (Vector3(center.x, hub_start.y, center.y) - hub_start).normalized()
    car.linear_velocity = path * speed
    car.powertrain.gear = 2
    for rolling_wheel in car.wheels:
        rolling_wheel.tire.angular_speed = speed / car.profile.wheel_radius_m
    var droop := 0.0
    var home_distance := INF
    for frame in range(240):
        await physics_frame
        var hub := wheel.hub.global_position
        var gap := center.distance_to(Vector2(hub.x, hub.z))
        if gap <= float(defect.half_length_m):
            droop = maxf(droop, wheel.length - rest)
            home_distance = minf(gap, home_distance)
    print("Physical wheel at km %.3f · %.3f m of droop at up to %.2f km/h, closest %.2f m to pit center"
        % [station / 1000.0, droop, speed * 3.6, home_distance])
    return droop
