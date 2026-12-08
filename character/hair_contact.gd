extends RefCounted

var skeleton: Skeleton3D
var _head: int
var _neck: int
var _left_arm: int
var _right_arm: int

func _init(rig: Skeleton3D) -> void:
    skeleton = rig
    _head = rig.find_bone(&"Head")
    _neck = rig.find_bone(&"Neck")
    _left_arm = rig.find_bone(&"LeftArm")
    _right_arm = rig.find_bone(&"RightArm")

func update(material: ShaderMaterial, scale_factor: float, body_width: float, neck_radius: float, collar: float) -> void:
    if mini(mini(_head, _neck), mini(_left_arm, _right_arm)) < 0:
        return
    var neck := _position(_neck)
    var head := _position(_head)
    var left := _position(_left_arm)
    var right := _position(_right_arm)
    var shoulders := (left + right) * 0.5
    var up := (head - shoulders).normalized()
    var centre := shoulders - up * (0.036 * scale_factor)
    var adjustment := scale_factor * collar
    material.set_shader_parameter("neck_base", neck.lerp(shoulders, 0.60))
    material.set_shader_parameter("neck_top", head + up * (0.009 * scale_factor))
    material.set_shader_parameter("groom_crown", head + up * (0.095 * scale_factor))
    material.set_shader_parameter("groom_up", up)
    material.set_shader_parameter("neck_radius", scale_factor * neck_radius + adjustment)
    material.set_shader_parameter("shoulder_center", centre)
    material.set_shader_parameter("shoulder_left", centre.lerp(left, body_width) - up * (0.032 * scale_factor))
    material.set_shader_parameter("shoulder_right", centre.lerp(right, body_width) - up * (0.032 * scale_factor))
    material.set_shader_parameter("shoulder_radius", 0.055 * scale_factor + adjustment)
    material.set_shader_parameter("cloth_lift", adjustment)

func _position(bone: int) -> Vector3:
    return skeleton.to_global(skeleton.get_bone_global_pose(bone).origin)

func head_position() -> Vector3:
    return _position(_head) if _head >= 0 else skeleton.global_position
