extends Node3D

const BOULDER := "res://assets/world/terrain-scans/boulder-01-runtime.glb"
const Car := preload("res://native/transfagarasan/balea_car.gd")
const DetailVisibility := preload("res://native/transfagarasan/balea_detail_visibility.gd")
const STEP_M := 54.0
const RINGS := 9

var source: PackedScene
var alpine_at: Callable
var _active := {}

func update_near(station: float, point_at: Callable, route_end: float, in_tunnel: Callable,
        frustum: Array[Plane]) -> void:
    if station < 0.0:
        return
    var center := floori(station / STEP_M)
    for key: int in _active.keys():
        if absi(key - center) > RINGS:
            var rock: Node3D = _active[key]
            if rock != null:
                rock.queue_free()
            _active.erase(key)
    var space := get_world_3d().direct_space_state
    for key in range(maxi(0, center - RINGS), center + RINGS + 1):
        if _active.has(key):
            continue
        var rng := RandomNumberGenerator.new()
        rng.seed = 91083 + key * 15731
        var at := (float(key) + rng.randf_range(0.20, 0.80)) * STEP_M
        if at >= route_end or in_tunnel.call(at):
            _active[key] = null
            continue
        var track: Vector3 = point_at.call(at)
        var bounds := AABB(track - Vector3(34.0, 5.0, 34.0), Vector3(68.0, 50.0, 68.0))
        if DetailVisibility.intersects(frustum, bounds, 7.0):
            _active[key] = _place(at, track, point_at, space, rng)

func _place(station: float, track: Vector3, point_at: Callable, space: PhysicsDirectSpaceState3D,
        rng: RandomNumberGenerator) -> Node3D:
    var ahead: Vector3 = point_at.call(station + 4.0)
    var along := (ahead - track).slide(Vector3.UP).normalized()
    var across := along.cross(Vector3.UP) * (-1.0 if rng.randf() < 0.5 else 1.0)
    for side in [across, -across]:
        var foot: Vector3 = track + side * rng.randf_range(11.5, 23.0)
        var ground_ray := PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 30.0, foot - Vector3.UP * 4.0,
            Car.TERRAIN_LAYER)
        var hit := space.intersect_ray(ground_ray)
        if hit.is_empty() or hit.normal.y > 0.88 or hit.position.y < track.y + 1.6:
            continue
        var cover: Color = alpine_at.call(hit.position) if alpine_at.is_valid() else Color.TRANSPARENT
        var alpine := cover.a > 0.0
        if alpine and (cover.b > 0.5 or (cover.r < 0.5 and hit.normal.y > 0.70)):
            continue
        # A nearby hairpin may bring another road onto the same hillside.
        var clear := true
        for station_edge in [-4.5, 0.0, 4.5]:
            var probe := foot + along * float(station_edge)
            ground_ray.from = probe + Vector3.UP * 30.0
            ground_ray.to = probe - Vector3.UP * 12.0
            ground_ray.collision_mask = Car.ROAD_LAYER
            if not space.intersect_ray(ground_ray).is_empty():
                clear = false
                break
        if not clear:
            continue
        if source == null:
            if ResourceLoader.exists(BOULDER, "PackedScene"):
                source = load(BOULDER) as PackedScene
            if source == null:
                # The standalone launcher can encounter a newly installed GLB
                # before the editor has populated its import cache.
                var document := GLTFDocument.new()
                var state := GLTFState.new()
                if document.append_from_file(ProjectSettings.globalize_path(BOULDER), state) != OK:
                    return null
                var model := document.generate_scene(state)
                if model == null:
                    return null
                var packed := PackedScene.new()
                if packed.pack(model) == OK:
                    source = packed
                model.free()
            if source == null:
                return null
        var rock := source.instantiate() as Node3D
        if rock == null:
            return null
        add_child(rock)
        var downhill := Vector3(hit.normal).slide(Vector3.UP).normalized()
        var size := rng.randf_range(1.4, 2.5)
        rock.rotation.y = rng.randf_range(-PI, PI)
        rock.scale = Vector3(size, size * rng.randf_range(0.82, 1.12), size * rng.randf_range(0.85, 1.14))
        # Bury part of the scanned volume against the uphill side of the terrain.
        rock.position = hit.position - downhill * size * 0.16 - Vector3.UP * size * 0.26
        return rock
    return null
