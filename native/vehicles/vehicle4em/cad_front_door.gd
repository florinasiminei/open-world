extends Node3D

const OPEN_RADIANS := deg_to_rad(58.0)
const MIN_OPEN_FRACTION := 0.64

var side: float
var closed_transform: Transform3D
var aperture: AABB
var _hinge_axis := Vector3.UP
var _seat_height_m := 0.54
var _sill_height_m := 0.34
var _swing_probes := PackedVector3Array()

func setup(panel: AABB, hinge: Vector3, door_side: float, access_heights: Vector2) -> void:
    side = door_side
    aperture = panel
    position = hinge
    closed_transform = transform
    _seat_height_m = access_heights.x
    _sill_height_m = access_heights.y
    _hinge_axis = Vector3(-side * 0.085, 1.0, -0.025).normalized()
    var center := aperture.get_center()
    for height: float in [0.20, 0.63]:
        for depth: float in [0.57, 0.93]:
            var shell := Vector3(center.x, aperture.position.y + aperture.size.y * height,
                aperture.position.z + aperture.size.z * depth)
            _swing_probes.append(shell - hinge)

func set_open(fraction: float) -> void:
    basis = closed_transform.basis * Basis(_hinge_axis, side * OPEN_RADIANS * clampf(fraction, 0.0, 1.0))

func available_open_fraction(space: PhysicsDirectSpaceState3D, mask: int) -> float:
    var hinge := get_parent_node_3d().global_transform * closed_transform
    var available := 1.0
    for point in _swing_probes:
        var previous := hinge * point
        var previous_fraction := 0.0
        for fraction: float in [0.33, 0.66, 0.83, 1.0]:
            var next := hinge * point.rotated(_hinge_axis, side * OPEN_RADIANS * fraction)
            var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(previous, next, mask))
            if not hit.is_empty():
                var along := previous.distance_to(hit.position) / maxf(previous.distance_to(next), 0.001)
                available = minf(available, lerpf(previous_fraction, fraction, along) - 0.07)
                if available < MIN_OPEN_FRACTION:
                    return 0.0
                break
            previous = next
            previous_fraction = fraction
    return available

func standing_hint() -> Vector3:
    var body := get_parent_node_3d()
    var edge := aperture.position.x if side < 0.0 else aperture.end.x
    return body.to_global(Vector3(edge + side * 0.63, 0.0, aperture.end.z + 0.10))

func seat_hint(pelvis_in_pose_m: float) -> Vector3:
    return get_parent_node_3d().to_global(Vector3(aperture.get_center().x * 0.51,
        _seat_height_m - pelvis_in_pose_m,
        aperture.get_center().z + 0.15))

func sill_hint() -> Vector3:
    return get_parent_node_3d().to_global(Vector3(aperture.get_center().x, _sill_height_m,
        aperture.get_center().z + 0.12))
