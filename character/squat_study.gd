extends SkeletonModifier3D

const LimbIK := preload("res://character/ledge_hand_ik.gd")

var depth := 0.0
var _hips := -1
var _spine := -1
var _legs: Array[Vector3i] = []
var _arms: Array[Vector3i] = []
var _foot_plants: Array[Transform3D] = []
var _hip_start := Vector3.ZERO
var _leg_length := 0.0
var heel_drift := 0.0
var hip_drop := 0.0
var knee_flexion := 0.0

func configure(rig: Skeleton3D) -> void:
    _hips = rig.find_bone(&"Hips")
    _spine = rig.find_bone(&"Spine")
    for side in ["Left", "Right"]:
        var leg := Vector3i(rig.find_bone(side + "UpLeg"), rig.find_bone(side + "Leg"), rig.find_bone(side + "Foot"))
        var arm := Vector3i(rig.find_bone(side + "Arm"), rig.find_bone(side + "ForeArm"), rig.find_bone(side + "Hand"))
        if _is_chain(leg):
            _legs.append(leg)
        if _is_chain(arm):
            _arms.append(arm)
    active = false

func set_depth(amount: float) -> void:
    depth = clampf(amount, 0.0, 1.0)
    active = depth > 0.001 and _hips >= 0 and _spine >= 0 and _legs.size() == 2
    if not active:
        _foot_plants.clear()

func _process_modification_with_delta(_dt: float) -> void:
    var rig := get_skeleton()
    var hips := rig.get_bone_global_pose(_hips)
    if _foot_plants.is_empty():
        _capture_stance(rig, hips.origin)
    hip_drop = _leg_length * 0.46 * depth
    hips.origin = _hip_start + Vector3(0, -hip_drop, -_leg_length * 0.19 * depth)
    rig.set_bone_global_pose(_hips, hips)

    var spine := rig.get_bone_global_pose(_spine)
    var hinge := Basis(Vector3.RIGHT, deg_to_rad(35.0) * depth)
    rig.set_bone_global_pose(_spine, Transform3D(hinge * spine.basis, spine.origin))
    var riser := rig.get_bone_global_pose(_spine).origin
    knee_flexion = 0.0
    heel_drift = 0.0
    for i in _legs.size():
        var leg := _legs[i]
        var planted := _foot_plants[i]
        var outward := signf(planted.origin.x - hips.origin.x)
        var bend := Vector3(outward * 0.26, 0.0, 1.0)
        LimbIK.solve_limb(rig, leg, planted.origin, bend, 1.0)
        var ankle := rig.get_bone_global_pose(leg.z)
        heel_drift = maxf(heel_drift, ankle.origin.distance_to(planted.origin))
        rig.set_bone_global_pose(leg.z, Transform3D(planted.basis, ankle.origin))
        var hip_joint := rig.get_bone_global_pose(leg.x).origin
        var knee := rig.get_bone_global_pose(leg.y).origin
        var bend_angle := (knee - hip_joint).angle_to(ankle.origin - knee)
        knee_flexion = maxf(knee_flexion, rad_to_deg(bend_angle))
    for arm in _arms:
        var hand := rig.get_bone_global_pose(arm.z).origin
        var side := signf(rig.get_bone_global_pose(arm.x).origin.x - riser.x)
        var guard := riser + _leg_length * Vector3(side * 0.13, 0.27, 0.47)
        LimbIK.solve_limb(rig, arm, hand.lerp(guard, depth * 0.95), Vector3(side, -1.0, 0.0), 0.8)

func _capture_stance(rig: Skeleton3D, hips: Vector3) -> void:
    _hip_start = hips
    _leg_length = 0.0
    for leg in _legs:
        var foot := rig.get_bone_global_pose(leg.z)
        var thigh := rig.get_bone_global_pose(leg.x).origin
        var knee := rig.get_bone_global_pose(leg.y).origin
        _leg_length += (thigh.distance_to(knee) + knee.distance_to(foot.origin)) * 0.5
        _foot_plants.append(foot)

func _is_chain(chain: Vector3i) -> bool:
    return mini(chain.x, mini(chain.y, chain.z)) >= 0
