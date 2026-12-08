extends SkeletonModifier3D

const HandIK := preload("res://character/ledge_hand_ik.gd")

var _arms: Array[Vector3i] = []
var _clavicles: PackedInt32Array = []
var _middle_fingers: PackedInt32Array = []
var _spine := -1
var _head := -1
var raise_amount := 0.0
var lean_amount := 0.0

func configure(skeleton: Skeleton3D) -> void:
    _spine = skeleton.find_bone(&"Spine1")
    _head = skeleton.find_bone(&"Head")
    for side in ["Left", "Right"]:
        _clavicles.append(skeleton.find_bone(side + "Shoulder"))
        _middle_fingers.append(skeleton.find_bone(side + "HandMiddle1"))
        _arms.append(Vector3i(skeleton.find_bone(side + "Arm"),
            skeleton.find_bone(side + "ForeArm"), skeleton.find_bone(side + "Hand")))
    active = false

func _process_modification_with_delta(_dt: float) -> void:
    var skeleton := get_skeleton()
    if _spine < 0 or _head < 0 or raise_amount < 0.001:
        return
    var spine := skeleton.get_bone_global_pose(_spine)
    var lean := Basis(Vector3.BACK, deg_to_rad(10.0) * lean_amount)
    skeleton.set_bone_global_pose(_spine, Transform3D(lean * spine.basis, spine.origin))
    var head := skeleton.get_bone_global_pose(_head).origin
    for i in _arms.size():
        var chain := _arms[i]
        if mini(mini(chain.x, chain.y), chain.z) < 0:
            continue
        var clavicle := _clavicles[i]
        if clavicle >= 0:
            var clavicle_pose := skeleton.get_bone_global_pose(clavicle)
            clavicle_pose.origin.y += 0.012 * raise_amount
            skeleton.set_bone_global_pose(clavicle, clavicle_pose)
        var wrist := skeleton.get_bone_global_pose(chain.z).origin
        var side := 1.0 if i == 0 else -1.0
        var shoulder := skeleton.get_bone_global_pose(chain.x).origin
        var elbow := skeleton.get_bone_global_pose(chain.y).origin
        var reach := shoulder.distance_to(elbow) + elbow.distance_to(wrist)
        var overhead := head + Vector3(side * reach * 0.13, reach * (0.50 + side * 0.04), reach * (0.19 + side * 0.085))
        HandIK.solve_limb(skeleton, chain, wrist.lerp(overhead, raise_amount),
            Vector3(side, 0.0, 0.17), smoothstep(0.20, 0.68, raise_amount))
        var middle := _middle_fingers[i]
        if middle >= 0:
            var hand := skeleton.get_bone_global_pose(chain.z)
            var current := (skeleton.get_bone_global_pose(middle).origin - hand.origin).normalized()
            if not current.is_zero_approx():
                var target := Vector3(side * 0.38, 0.86, 0.33).normalized()
                var correction := Quaternion.IDENTITY.slerp(Quaternion(current, target), 0.68 * raise_amount)
                skeleton.set_bone_global_pose(chain.z, Transform3D(Basis(correction) * hand.basis, hand.origin))
