extends RefCounted

const PROBE_REACH_M := 0.91
const HAND_HALF_SPAN_M := 0.19
const MAX_VAULT_DROP_M := 0.84
const LANDING_LIFT_M := 0.045
const SUPPORT_LAYER := 16

class Plan:
    var start: Vector3
    var approach: Vector3
    var lift: Vector3
    var transfer: Vector3
    var landing: Vector3
    var heading: Vector3
    var left_hand: Vector3
    var right_hand: Vector3
    var duration: float
    var vault: bool

    func at(progress: float) -> Vector3:
        if progress < 0.16:
            return start.lerp(approach, smoothstep(0.0, 0.16, progress))
        if progress < 0.52:
            return approach.lerp(lift, smoothstep(0.16, 0.52, progress))
        if progress < 0.80:
            return lift.lerp(transfer, smoothstep(0.52, 0.80, progress))
        return transfer.lerp(landing, smoothstep(0.80, 1.0, progress))

func probe(body: CharacterBody3D, forward: Vector3, radius: float, stature: float, mask: int) -> Plan:
    var space := body.get_world_3d().direct_space_state
    var feet := body.global_position
    var scale := stature / 1.80
    var face := _ray(space, feet + Vector3.UP * 0.30, feet + Vector3.UP * 0.30 + forward * PROBE_REACH_M, mask)
    if face.is_empty() or absf(face.normal.y) > 0.39:
        return null
    var outward: Vector3 = face.normal.slide(Vector3.UP).normalized()
    if outward.dot(-forward) < 0.69:
        return null
    forward = -outward
    var across := forward.cross(Vector3.UP)
    var lip: Vector3 = face.position + forward * 0.065
    var top := _top(space, lip, feet.y + 1.63 * scale, feet.y + 0.34, mask)
    if top.is_empty():
        return null
    var top_y: float = top.position.y
    var height := top_y - feet.y
    if height < 0.37 or height > 1.58 * scale:
        return null
    var left := _top(space, lip - across * HAND_HALF_SPAN_M, top_y + 0.16, top_y - 0.16, mask)
    var right := _top(space, lip + across * HAND_HALF_SPAN_M, top_y + 0.16, top_y - 0.16, mask)
    if left.is_empty() or right.is_empty():
        return null

    var landing_probe := lip + forward * (radius + 0.36)
    var support := _top(space, landing_probe, top_y + 0.24, maxf(feet.y - 0.25, top_y - MAX_VAULT_DROP_M), mask)
    if support.is_empty():
        return null
    var landing_y: float = support.position.y
    var over_obstacle := top_y - landing_y > 0.27
    if over_obstacle and height > 0.87 * scale:
        return null
    if not _has_wide_support(space, support.position, across, forward, mask):
        return null

    var plan := Plan.new()
    plan.start = feet
    var face_gap: float = (face.position - feet).dot(forward) - radius - 0.075
    plan.approach = feet + forward * clampf(face_gap, 0.0, 0.28)
    plan.lift = Vector3(plan.approach.x, top_y + 0.12, plan.approach.z)
    plan.landing = support.position + Vector3.UP * LANDING_LIFT_M
    plan.transfer = Vector3(plan.landing.x, maxf(plan.lift.y, plan.landing.y + 0.085), plan.landing.z)
    plan.heading = forward
    plan.left_hand = left.position + Vector3.UP * 0.035
    plan.right_hand = right.position + Vector3.UP * 0.035
    plan.vault = height <= 0.87 * scale
    plan.duration = lerpf(0.60, 0.90, height / (0.87 * scale)) if plan.vault \
        else lerpf(0.97, 1.26, smoothstep(0.87, 1.58 * scale, height))
    var from := body.global_transform
    var points := [plan.approach, plan.lift, plan.transfer, plan.landing]
    for point: Vector3 in points:
        if body.test_move(from, point - from.origin, null, 0.007):
            return null
        from.origin = point
    return plan

func _top(space: PhysicsDirectSpaceState3D, point: Vector3, high: float, low: float, mask: int) -> Dictionary:
    var hit := _ray(space, Vector3(point.x, high, point.z), Vector3(point.x, low, point.z), mask)
    if not hit.is_empty() and hit.normal.y >= 0.74:
        return hit
    return {}

func _has_wide_support(space: PhysicsDirectSpaceState3D, feet: Vector3, across: Vector3, forward: Vector3,
        mask: int) -> bool:
    for offset: Vector3 in [-across * 0.23, across * 0.23, forward * 0.23, -forward * 0.21]:
        if _top(space, feet + offset, feet.y + 0.15, feet.y - 0.20, mask).is_empty():
            return false
    return true

func _ray(space: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3, mask: int) -> Dictionary:
    return space.intersect_ray(PhysicsRayQueryParameters3D.create(start, end, mask))
