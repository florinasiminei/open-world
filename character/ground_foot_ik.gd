extends SkeletonModifier3D

const LimbIK := preload("res://character/ledge_hand_ik.gd")

var _legs: Array[Vector3i] = []
var _anchors: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _targets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _normals: Array[Vector3] = [Vector3.UP, Vector3.UP]
var _weights := PackedFloat32Array([0.0, 0.0])
var _releasing := [false, false]
var _visual: Node3D
var _rest_ankle_heights := PackedFloat32Array()
var _query := PhysicsRayQueryParameters3D.new()
var _forward := Vector3.FORWARD

func configure(skeleton: Skeleton3D, visual: Node3D) -> void:
    active = false
    _visual = visual
    for side in ["Left", "Right"]:
        var chain := Vector3i(-1, -1, -1)
        for i in range(skeleton.get_bone_count()):
            var name := str(skeleton.get_bone_name(i))
            if name.ends_with(side + "UpLeg"):
                chain.x = i
            elif name.ends_with(side + "Leg"):
                chain.y = i
            elif name.ends_with(side + "Foot"):
                chain.z = i
        if mini(chain.x, mini(chain.y, chain.z)) < 0:
            return
        _legs.append(chain)
        var rest := skeleton.to_global(skeleton.get_bone_global_rest(chain.z).origin)
        _rest_ankle_heights.append(clampf(visual.to_local(rest).y, 0.065, 0.15))

func sole_height(index: int) -> float:
    return _rest_ankle_heights[index] * _visual.global_basis.y.length()

func sample_ground(body: CharacterBody3D, mask: int, heading: Vector3, speed: float, dt: float) -> void:
    var skeleton := get_skeleton()
    if _legs.size() != 2 or skeleton == null:
        return
    _forward = heading
    var space := body.get_world_3d().direct_space_state
    _query.collision_mask = mask
    for i in range(2):
        var ankle := skeleton.global_transform * skeleton.get_bone_global_pose(_legs[i].z).origin
        var sole := sole_height(i)
        var lift := ankle.y - body.global_position.y - sole
        var stance := 1.0 - smoothstep(0.035, 0.15, lift)
        var anchor := _anchors[i]
        var max_reach := lerpf(0.17, 0.25, clampf(speed / 4.1, 0.0, 1.0))
        var offset := Vector2(anchor.x - ankle.x, anchor.z - ankle.z).length() if anchor.is_finite() else 0.0
        if stance < 0.28 or (anchor.is_finite() and offset > max_reach):
            _releasing[i] = true
        if _releasing[i]:
            _weights[i] = move_toward(_weights[i], 0.0, dt * 13.0)
            if _weights[i] <= 0.001:
                _anchors[i] = Vector3.INF
                _releasing[i] = false
            continue
        if not anchor.is_finite():
            _query.from = Vector3(ankle.x, body.global_position.y + 0.33, ankle.z)
            _query.to = _query.from - Vector3.UP * 0.63
            var hit := space.intersect_ray(_query)
            if hit.is_empty() or Vector3(hit.normal).y < 0.52:
                _anchors[i] = Vector3.INF
                _weights[i] = move_toward(_weights[i], 0.0, dt * 13.0)
                continue
            anchor = hit.position + Vector3.UP * sole
            _anchors[i] = anchor
            _normals[i] = hit.normal
        _targets[i] = anchor
        _weights[i] = move_toward(_weights[i], stance * 0.82, dt * 11.0)
    active = _weights[0] > 0.001 or _weights[1] > 0.001

func clear() -> void:
    active = false
    _anchors.fill(Vector3.INF)
    _weights.fill(0.0)
    _releasing.fill(false)

func _process_modification_with_delta(_delta: float) -> void:
    var skeleton := get_skeleton()
    var inverse := skeleton.global_transform.affine_inverse()
    var bend_hint := inverse.basis * _forward
    for i in range(2):
        if _weights[i] > 0.001:
            var ankle := skeleton.get_bone_global_pose(_legs[i].z)
            var target := ankle.origin.lerp(inverse * _targets[i], _weights[i])
            LimbIK.solve_limb(skeleton, _legs[i], target, bend_hint)
            # Keep the animated foot roll and add only a limited slope correction.
            var solved := skeleton.get_bone_global_pose(_legs[i].z)
            var up := (inverse.basis * Vector3.UP).normalized()
            var normal := (inverse.basis * _normals[i]).normalized()
            var slope := Quaternion(up, normal).slerp(Quaternion.IDENTITY, 1.0 - _weights[i] * 0.61)
            skeleton.set_bone_global_pose(_legs[i].z, Transform3D(Basis(slope) * ankle.basis, solved.origin))
