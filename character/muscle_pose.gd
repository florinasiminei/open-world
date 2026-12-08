extends RefCounted

var _rig: Skeleton3D
var _joints: Dictionary[StringName, int] = {}
var _rest_torso_in_pelvis: Vector3
var _rest_angles: Dictionary[String, Vector2] = {}
var _rest_thighs: Dictionary[String, Vector3] = {}

func _init(rig: Skeleton3D) -> void:
    _rig = rig
    for suffix in ["Arm", "ForeArm", "Hand", "UpLeg", "Leg", "Foot", "ToeBase"]:
        for side in ["Left", "Right"]:
            var name := StringName(side + suffix)
            _joints[name] = rig.find_bone(name)
    for name: StringName in [&"Hips", &"Spine", &"Neck"]:
        _joints[name] = rig.find_bone(name)
    if _joints.values().has(-1):
        return
    var torso := _rest_direction(&"Spine", &"Neck")
    var inverse_pelvis := rig.get_bone_global_rest(_joints[&"Hips"]).basis.orthonormalized().transposed()
    _rest_torso_in_pelvis = inverse_pelvis * torso
    for side in ["Left", "Right"]:
        var arm := _rest_direction(side + "Arm", side + "ForeArm")
        var shin := _rest_direction(side + "Leg", side + "Foot")
        var foot := _rest_direction(side + "Foot", side + "ToeBase")
        var thigh := _rest_direction(side + "UpLeg", side + "Leg")
        _rest_angles[side] = Vector2(arm.angle_to(torso), shin.angle_to(foot))
        _rest_thighs[side] = inverse_pelvis * thigh

func apply(set_weight: Callable, effort: float, squat: float, definition: float) -> void:
    if _rest_angles.is_empty():
        return
    var torso := _direction(&"Spine", &"Neck")
    # Compare spinal flexion in the pelvis frame so whole-body lean does not
    # trigger lumbar or abdominal contraction on slopes and during swimming.
    var inverse_pelvis := _rig.get_bone_global_pose(_joints[&"Hips"]).basis.orthonormalized().transposed()
    var trunk_flex := smoothstep(0.08, 0.60, (inverse_pelvis * torso).angle_to(_rest_torso_in_pelvis))
    var intensity := clampf(0.82 + definition * 0.16, 0.60, 1.0)
    for side in ["Left", "Right"]:
        var arm := _direction(side + "Arm", side + "ForeArm")
        var forearm := _direction(side + "ForeArm", side + "Hand")
        var thigh := _direction(side + "UpLeg", side + "Leg")
        var shin := _direction(side + "Leg", side + "Foot")
        var toe := _direction(side + "Foot", side + "ToeBase")
        var rest := _rest_angles[side]
        var elbow_angle := arm.angle_to(forearm)
        var knee_angle := thigh.angle_to(shin)
        var shoulder_angle := arm.angle_to(torso)
        var ankle_deviation := shin.angle_to(toe) - rest.y
        var hip_deviation := (inverse_pelvis * thigh).angle_to(_rest_thighs[side])
        var elbow := smoothstep(0.30, 2.20, elbow_angle)
        var knee := smoothstep(0.24, 1.95, knee_angle)
        var raise := smoothstep(0.32, 1.8, PI - shoulder_angle)
        var ankle := smoothstep(0.09, 0.62, absf(ankle_deviation))
        var hip := smoothstep(0.15, 1.6, hip_deviation)
        var values := {
            "biceps": elbow, "triceps": (1.0 - elbow) * maxf(raise, effort) * 0.75,
            "deltoid": raise, "forearm": maxf(elbow * 0.45, effort * 0.55),
            "quadriceps": maxf(knee * 0.77, squat), "hamstrings": maxf(hip * 0.75, knee * 0.54),
            "calf": maxf(ankle * 0.82, knee * 0.28), "glutes": maxf(0.85 * hip, 0.83 * squat),
            "pectorals": 0.65 * raise, "back": maxf(0.67 * trunk_flex, raise * 0.52),
            "abdomen": maxf(trunk_flex * 0.8, squat * 0.63),
        }
        for region in values:
            set_weight.call(StringName("contract_%s_%s" % [region, side.to_lower()]), values[region] * intensity)
        # A knee section already widens at deep flexion on both bundled bodies.
        # Fade the baked radial expansion before that range.
        var correction := {
            "elbow": _pinch(elbow_angle),
            "knee": _pinch(knee_angle) * (1.0 - smoothstep(deg_to_rad(30.0), deg_to_rad(65.0), knee_angle)),
            "ankle": _pinch(ankle_deviation) * 0.62,
            "shoulder": _pinch(shoulder_angle - rest.x),
            "hip": _pinch(hip_deviation),
        }
        for region in correction:
            set_weight.call(StringName("correct_%s_%s" % [region, side.to_lower()]), correction[region])

func _pinch(angle: float) -> float:
    # Equal linear-skinning weights compress the cross section as the bend grows.
    return clampf((1.0 - cos(minf(absf(angle), 2.45) * 0.5)) / 0.52, 0.0, 1.0)

func _direction(a: StringName, b: StringName) -> Vector3:
    return (_rig.get_bone_global_pose(_joints[b]).origin - _rig.get_bone_global_pose(_joints[a]).origin).normalized()

func _rest_direction(a: StringName, b: StringName) -> Vector3:
    return (_rig.get_bone_global_rest(_joints[b]).origin - _rig.get_bone_global_rest(_joints[a]).origin).normalized()
