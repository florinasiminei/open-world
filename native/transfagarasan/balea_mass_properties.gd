extends RefCounted

var mass: float
var center: Vector3
var inertia: Vector3

func _init(base_mass: float, base_center: Vector3, base_inertia: Vector3) -> void:
    mass = base_mass
    center = base_center
    inertia = base_inertia

func add_load(load_kg: float, load_center: Vector3, load_size: Vector3) -> void:
    if load_kg <= 0.0:
        return
    var combined := mass + load_kg
    var new_center := center.lerp(load_center, load_kg / combined)
    var body_offset := center - new_center
    var load_offset := load_center - new_center
    inertia += _moments(body_offset * body_offset) * mass
    inertia += (_moments(load_offset * load_offset) + _moments(load_size * load_size) / 12.0) * load_kg
    mass = combined
    center = new_center

static func _moments(squared: Vector3) -> Vector3:
    return Vector3(squared.y + squared.z, squared.x + squared.z, squared.x + squared.y)
