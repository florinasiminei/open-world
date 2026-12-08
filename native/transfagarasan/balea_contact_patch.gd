extends RefCounted

const SurfaceGrip := preload("res://native/transfagarasan/balea_surface_grip.gd")
const ROAD_LAYER := 1
const TERRAIN_LAYER := 2
const FOOTPRINT_SAMPLES := [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]

class Contact:
    var position := Vector3.ZERO
    var normal := Vector3.UP
    var length := 0.0
    var surface_id: int = SurfaceGrip.Surface.SOIL

var _ray := PhysicsRayQueryParameters3D.new()

func _init() -> void:
    _ray.collision_mask = ROAD_LAYER | TERRAIN_LAYER

# The vehicle is already excluded by the collision mask. Each wheel owns its result.
func sample(space: PhysicsDirectSpaceState3D, result: Contact, origin: Vector3, up: Vector3,
        forward: Vector3, radius: float, width: float, half_chord: float, max_length: float) -> bool:
    var chord := minf(half_chord,radius*0.88)
    var across := forward.cross(up).normalized() * (width * 0.38)
    var best_hit: Dictionary = {}
    var best_length := INF
    var center_hit: Dictionary = {}
    for footprint: Vector2 in FOOTPRINT_SAMPLES:
        var along := footprint.x*chord
        # Tread shoulders are rounded, so a side ray reaches slightly less far.
        var shoulder := absf(footprint.y) * minf(width * 0.058, 0.014)
        var reach := sqrt(maxf(0.0,radius*radius-along*along)) - shoulder
        _ray.from = origin+forward*along+across*footprint.y
        _ray.to = _ray.from-up*(max_length+reach)
        var hit := space.intersect_ray(_ray)
        if hit.is_empty():
            continue
        var normal: Vector3 = hit.normal
        if normal.dot(up) <= 0.12:
            continue
        var point: Vector3 = hit.position
        var length := (_ray.from-point).dot(up)-reach
        if footprint == Vector2.ZERO:
            center_hit = hit
        elif not center_hit.is_empty() and hit.rid == center_hit.rid:
            var center_point: Vector3 = center_hit.position
            var center_normal: Vector3 = center_hit.normal
            if normal.dot(center_normal) > 0.985 and absf((point - center_point).dot(center_normal)) < 0.012:
                # On a continuous plane, steering or tilting the footprint
                # should not move the load arm to a different shoulder ray.
                continue
        if length < best_length:
            best_hit = hit
            best_length = length
    if best_hit.is_empty():
        return false
    result.position = best_hit.position
    result.normal = best_hit.normal
    result.length = best_length
    var collider := best_hit.get("collider") as CollisionObject3D
    result.surface_id = SurfaceGrip.Surface.SOIL
    if collider != null:
        var fallback := SurfaceGrip.Surface.ASPHALT if collider.collision_layer & ROAD_LAYER else SurfaceGrip.Surface.SOIL
        result.surface_id = int(collider.get_meta(SurfaceGrip.COLLIDER_TAG, fallback))
    return true
