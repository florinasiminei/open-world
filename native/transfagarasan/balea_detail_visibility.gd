extends RefCounted

static func intersects(frustum: Array[Plane], bounds: AABB, margin_m: float = 0.0) -> bool:
    if frustum.is_empty():
        return false
    var center := bounds.get_center()
    var half_size := bounds.size * 0.5
    for plane in frustum:
        var support := plane.normal.abs().dot(half_size)
        if plane.distance_to(center) > support + margin_m:
            return false
    return true
