extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const Abutment := preload("res://native/transfagarasan/vidraru_abutment.gd")
const Geo := preload("res://native/world/earth_geodesy.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")

func _initialize() -> void:
    call_deferred("_check")

func _check() -> void:
    var output := "res://build/DN7C/vidraru-abutment-audit"
    if DirAccess.make_dir_recursive_absolute(output) != OK:
        quit(1)
        return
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
    var addition: Node3D
    if scene.landmarks != null:
        for node in scene.landmarks.get_children():
            if node is Abutment:
                addition = node
                break
    if addition == null or scene.camera == null:
        push_error("Could not load the Vidraru abutment in the DN7C scene.")
        quit(1)
        return
    scene.set_process(false)
    scene.set_physics_process(false)
    scene.hud_layer.hide()
    scene.car.freeze = true
    scene.car.hide()
    scene.weather.mode = scene.SectorWeather.Mode.CLEAR
    scene.day_clock.set_hour(14.5)
    scene._update_daylight()
    var station := 61320.0
    var origin := _point(scene, 45.36629, 24.62935, 837.0)
    var target := _point(scene, 45.36630, 24.63188, 848.0)
    scene.camera.position = origin
    scene.camera.look_at(target)
    scene.camera.fov = 67.0
    scene._update_contact_tiles(origin)
    await physics_frame
    await physics_frame
    var space := scene.camera.get_world_3d().direct_space_state
    var bedrock := space.intersect_ray(PhysicsRayQueryParameters3D.create(
        addition.position + Vector3.UP * (910.0 - scene.elevation_origin),
        addition.position + Vector3.UP * (810.0 - scene.elevation_origin), Car.TERRAIN_LAYER))
    var rock_elevation := Vector3(bedrock.get("position", Vector3.INF)).y + scene.elevation_origin
    var mast_top := addition.position + Vector3.UP * (Abutment.MAST_BASE_M + 46.0 - scene.elevation_origin)
    var visible := scene.camera.is_position_in_frustum(mast_top)
    var blocked := 0
    var road_hits := 0
    for at in range(61295, 61610, 2):
        var road := scene._point(float(at))
        var forward := scene._point(float(at) + 1.0) - road
        var side := forward.cross(Vector3.UP).normalized()
        for offset in [-3.1, 0.0, 3.1]:
            var sample := road + side * float(offset)
            var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(sample + Vector3.UP * 3.0,
                sample - Vector3.UP * 0.20, Car.ROAD_LAYER | Car.TERRAIN_LAYER))
            if not hit.is_empty():
                var collider := hit.collider as Node
                road_hits += int(collider is CollisionObject3D and (collider.collision_layer & Car.ROAD_LAYER) != 0)
                if addition.is_ancestor_of(collider):
                    blocked += 1
                    print("Road overlap at %.0f m, offset %.1f m, %s" % [at, offset, collider.get_parent().name])
    var view := scene.camera.get_frustum()
    for frame in range(26):
        if scene.balea_forest != null:
            scene.balea_forest.update_near(origin, -scene.camera.basis.z, view)
        scene._update_lake_reflection()
        await RenderingServer.frame_post_draw
    var current := viewport.get_texture().get_image().save_jpg(output.path_join("vidraru-din-vest.jpg"), 0.95)
    addition.hide()
    for material in scene.landscape_materials:
        material.set_shader_parameter("vidraru_rock_transition", false)
    for frame in range(10):
        await RenderingServer.frame_post_draw
    var baseline := viewport.get_texture().get_image().save_jpg(output.path_join("vidraru-fara-repere.jpg"), 0.95)
    print("Vidraru · km %.2f, mast in frame: %s, rock %.2f m, road hits %d, abutment obstructions %d" %
        [station / 1000.0, visible, rock_elevation, road_hits, blocked])
    quit(0 if visible and rock_elevation > 851.0 and rock_elevation < 859.0 and blocked == 0
        and road_hits > 400 and current == OK and baseline == OK else 1)

func _point(scene: Preview, lat: float, lon: float, elevation: float) -> Vector3:
    var sector := scene.registered_sector
    var easting := Geo.lat_lon_utm(lat, lon, sector.utm_zone, sector.south)
    return Vector3(easting[0] - sector.east_origin_m, elevation - sector.elevation_origin_m,
        sector.north_origin_m - easting[1])
