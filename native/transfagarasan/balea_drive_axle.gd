extends RefCounted

# The differential redistributes the shaft torque. Grip limits the usable
# force at the contact patch, while the remaining torque accelerates the wheel.
static func split(commanded_nm: float, contact_capacity_nm: Vector2, bias_ratio: float) -> Vector2:
    var half := absf(commanded_nm) * 0.5
    var left_is_weaker := contact_capacity_nm.x < contact_capacity_nm.y
    var weaker := minf(contact_capacity_nm.x, contact_capacity_nm.y)
    var stronger := maxf(contact_capacity_nm.x, contact_capacity_nm.y)
    var bias := maxf(1.0, bias_ratio)
    var max_bias_shift := half * (bias - 1.0) / (bias + 1.0)
    var shift := minf(max_bias_shift, minf(maxf(0.0, half - weaker), maxf(0.0, stronger - half)))
    var left := half - shift if left_is_weaker else half + shift
    return Vector2(left, 2.0 * half - left) * signf(commanded_nm)
