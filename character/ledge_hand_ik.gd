extends SkeletonModifier3D

var _arms: Array[Vector3i] = []
var _targets := [Vector3.ZERO, Vector3.ZERO]

func configure(skeleton: Skeleton3D) -> void:
    for side in ["Left", "Right"]:
        var indices := Vector3i(-1, -1, -1)
        for i in range(skeleton.get_bone_count()):
            var name := str(skeleton.get_bone_name(i))
            if name.ends_with(side + "Arm"):
                indices.x = i
            elif name.ends_with(side + "ForeArm"):
                indices.y = i
            elif name.ends_with(side + "Hand"):
                indices.z = i
        _arms.append(indices)
    active = false

func set_grip(left: Vector3, right: Vector3, weight: float) -> void:
    _targets[0] = left
    _targets[1] = right
    influence = weight
    active = weight > 0.001

func _process_modification_with_delta(_delta: float) -> void:
    var skeleton := get_skeleton()
    if skeleton == null:
        return
    var to_skeleton := skeleton.global_transform.affine_inverse()
    for i in range(_arms.size()):
        var chain := _arms[i]
        if chain.x >= 0 and chain.y >= 0 and chain.z >= 0:
            solve_limb(skeleton, chain, to_skeleton * _targets[i], Vector3.DOWN)

static func solve_limb(skeleton: Skeleton3D, chain: Vector3i, target: Vector3, bend_hint: Vector3,
        bend_weight := 0.0) -> void:
    var shoulder := skeleton.get_bone_global_pose(chain.x)
    var elbow := skeleton.get_bone_global_pose(chain.y)
    var wrist := skeleton.get_bone_global_pose(chain.z)
    var upper := elbow.origin - shoulder.origin
    var lower := wrist.origin - elbow.origin
    var reach := target - shoulder.origin
    var length_upper := upper.length()
    var length_lower := lower.length()
    if reach.length_squared() < 0.00001 or minf(length_upper, length_lower) < 0.01:
        return
    var axis := reach.normalized()
    var distance := clampf(reach.length(), absf(length_upper - length_lower) + 0.002, length_upper + length_lower - 0.003)
    var elbow_direction := upper.slide(axis)
    if bend_weight > 0.0:
        var target_bend := bend_hint.slide(axis).normalized()
        if not elbow_direction.is_zero_approx() and not target_bend.is_zero_approx():
            elbow_direction = elbow_direction.normalized().slerp(target_bend, bend_weight)
        else:
            elbow_direction = target_bend
    if elbow_direction.length_squared() < 0.0001:
        elbow_direction = bend_hint.slide(axis)
    if elbow_direction.length_squared() < 0.0001:
        elbow_direction = Vector3.RIGHT.slide(axis)
    var along := (length_upper * length_upper - length_lower * length_lower + distance * distance) / (2.0 * distance)
    var bend := sqrt(maxf(0.0, length_upper * length_upper - along * along))
    var upper_target := axis * along + elbow_direction.normalized() * bend
    var upper_rotation := Basis(Quaternion(upper.normalized(), upper_target.normalized()))
    skeleton.set_bone_global_pose(chain.x, Transform3D(upper_rotation * shoulder.basis, shoulder.origin))
    var forearm := skeleton.get_bone_global_pose(chain.y)
    var moved_wrist := skeleton.get_bone_global_pose(chain.z).origin - forearm.origin
    var lower_target := shoulder.origin + axis * distance - forearm.origin
    if moved_wrist.length_squared() > 0.00001 and lower_target.length_squared() > 0.00001:
        var lower_rotation := Basis(Quaternion(moved_wrist.normalized(), lower_target.normalized()))
        skeleton.set_bone_global_pose(chain.y, Transform3D(lower_rotation * forearm.basis, forearm.origin))
