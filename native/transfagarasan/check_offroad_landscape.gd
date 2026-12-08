extends SceneTree

# Only the measured mountainside cell, vehicle physics and route lookup are loaded.
class Probe extends "res://native/transfagarasan/preview.gd":
    func _ready() -> void:
        set_process(false)
        set_physics_process(false)
        set_process_input(false)

func _initialize() -> void:
    call_deferred("_verify")

func _verify() -> void:
    var sector := Probe.new()
    root.add_child(sector)
    if not sector._open_registered_sector() or not sector._load_route():
        quit(1)
        return
    var road_pose := sector._road_pose(118450.0)
    var target := road_pose.origin + Vector3.RIGHT * 2200.0
    var packed := load(sector.data_dir + "corridor_render.scn") as PackedScene
    if packed == null:
        push_error("Generated corridor render is missing")
        quit(1)
        return
    var layout := packed.instantiate() as Node3D
    var chosen: MeshInstance3D
    var best := INF
    for candidate: MeshInstance3D in layout.get_node("landscape").get_children():
        var d := Vector2(candidate.position.x - target.x, candidate.position.z - target.z).length_squared()
        if d < best:
            best = d
            chosen = candidate
    if chosen == null:
        layout.free()
        push_error("Generated corridor has no landscape cells")
        quit(1)
        return
    var group := Node3D.new()
    sector.add_child(group)
    chosen.owner = null
    chosen.get_parent().remove_child(chosen)
    group.add_child(chosen)
    layout.free()
    var point := Vector3.INF
    var faces := chosen.mesh.get_faces()
    for i in range(0, faces.size(), 3):
        var normal := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).normalized()
        var slope := rad_to_deg(acos(clampf(absf(normal.y), 0.0, 1.0)))
        if slope >= 12.0 and slope <= 32.0:
            point = chosen.to_global((faces[i] + faces[i + 1] + faces[i + 2]) / 3.0)
            break
    if not point.is_finite() or sector.route_progress.project_station(point) >= 0.0:
        push_error("Could not select an off-road slope")
        quit(1)
        return
    sector.landscape_contacts = sector.CorridorContactTiles.new(960.0)
    sector.landscape_contacts.register(group, sector.Car.TERRAIN_LAYER, sector.SurfaceGrip.Surface.SOIL)
    sector._update_contact_tiles(point)
    await physics_frame
    await physics_frame
    var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 5, point + Vector3.DOWN * 5,
        sector.Car.TERRAIN_LAYER)
    var ground := root.world_3d.direct_space_state.intersect_ray(ray)
    if ground.is_empty() or point.distance_to(ground.position) > 0.05:
        push_error("Landscape collider does not coincide with the generated slope")
        quit(1)
        return
    # Keep terrain streaming, vehicle integration and the manual recovery handler live.
    sector.interactive = false
    sector.progress_refresh_s = 1000.0
    sector.camera = Camera3D.new()
    sector.camera_attributes = CameraAttributesPractical.new()
    sector.add_child(sector.camera)
    sector.car = sector.CadDrive.make_car(0, Transform3D(Basis.IDENTITY, point + Vector3.UP * 105.0))
    if sector.car == null:
        push_error("Could not load the first drivable production vehicle")
        quit(1)
        return
    sector.add_child(sector.car)
    sector.recent_road_pose = road_pose.translated(Vector3.UP * (sector.car.profile.center_of_mass_height_m + 0.045))
    sector.has_recent_road_pose = true
    var frames_fast := 0
    var consecutive_fast := 0
    var contacted := false
    for i in range(1000):
        await physics_frame
        sector._process(1.0 / Engine.physics_ticks_per_second)
        if sector.car.global_position.distance_to(road_pose.origin) < 10:
            push_error("Airborne vehicle automatically returned to the road")
            quit(1)
            return
        consecutive_fast = consecutive_fast + 1 if sector.car.linear_velocity.y < -15.0 else 0
        frames_fast = maxi(frames_fast, consecutive_fast)
        if sector.car.grounded_wheels > 0:
            contacted = true
            break
    var key := InputEventKey.new()
    key.physical_keycode = KEY_R
    key.pressed = true
    sector._viewer_input(key)
    for i in range(3):
        await physics_frame
    var recovered := sector.car.global_position.distance_to(sector.recent_road_pose.origin) < 0.5
    var fast_seconds := float(frames_fast) / Engine.physics_ticks_per_second
    print("Off-road slope %.1f°, consecutive descent above 15 m/s %.2f s, wheel contact %s, R recovery %s"
        % [rad_to_deg(Vector3.UP.angle_to(ground.normal)), fast_seconds, contacted, recovered])
    quit(0 if fast_seconds > 1.7 and contacted and recovered else 1)
