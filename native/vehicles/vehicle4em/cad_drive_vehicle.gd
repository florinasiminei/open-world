extends RefCounted

const Car := preload("res://native/transfagarasan/balea_car.gd")
const Profile := preload("res://vehicle_profile.gd")
const Steering := preload("res://native/transfagarasan/balea_steering.gd")
const WheelSpec := preload("res://vehicles/wheel_spec.gd")
const FrontDoor := preload("res://native/vehicles/vehicle4em/cad_front_door.gd")
const DATA := "res://build/Vehicle4em/"

# Wheel parts are listed in FL, FR, RL, RR order. Each starts with the tire slot.
const CARS := [
    {"name": "Fiat 500", "file": "fiat-500", "flip": false,
        "wheels": [["Wheel_FL"], ["Wheel_FR"], ["Wheel_RL"], ["Wheel_RR"]],
        "paint": ["BodyCore"], "glass": ["Windshield", "RearWindow", "WindowDoor_L", "WindowDoor_R",
            "WindowQuarter_L", "WindowQuarter_R"], "color": "#9e302c", "mass": 975.0,
        "doors": [["DoorPanel_L", "WindowDoor_L"], ["DoorPanel_R", "WindowDoor_R"]],
        "access_heights": Vector2(0.58, 0.34),
        "torque": 102.0, "power": 51000.0, "power_rpm": 5500.0, "plateau": Vector2(3000.0, 3000.0),
        "overrun_drag": 27.0, "redline": 6200.0, "drive": 1.0, "com": 0.51, "launch_rpm": 2800.0,
        "speed_kmh": 160.0, "turning_circle": 9.3,
        "gears": [3.909, 2.174, 1.480, 1.121, 0.897], "reverse_gear": 3.818, "final_drive": 3.438,
        "front_weight": 0.61, "steer_response": 1.01, "front_response": 1.12, "front_roll": 0.89, "drag_area": 0.71,
        "base_boost": 1.0, "launch_coupling": 0.62, "upshift_rpm": 5700.0, "torque_bias": 1.35,
        "ride_hz": Vector2(1.43, 1.50), "rebound_ratio": 0.76, "minimum_spring_m": 0.205, "lateral_grip": 0.95},
    {"name": "BMW X6", "file": "bmw-x6-inventory", "flip": true,
        "wheels": [["Part06", "Part07"], ["Part12", "Part13"], ["Part08", "Part09"], ["Part10", "Part11"]],
        "paint": ["Part05", "Part17", "Part18", "Part19", "Part20"],
        "doors": [["Part19"], ["Part18"]], "access_heights": Vector2(0.85, 0.53), "color": "#253b58", "mass": 2140.0,
        "torque": 560.0, "power": 190000.0, "power_rpm": 4000.0, "plateau": Vector2(1500.0, 3000.0),
        "overrun_drag": 52.0, "redline": 4900.0, "drive": 0.45, "com": 0.66, "launch_rpm": 1500.0,
        "speed_kmh": 230.0, "turning_circle": 12.8,
        "gears": [5.000, 3.200, 2.143, 1.720, 1.313, 1.000, 0.823, 0.640], "reverse_gear": 3.478, "final_drive": 3.154,
        "front_weight": 0.52, "steer_response": 0.96, "front_response": 1.08, "front_roll": 0.95, "drag_area": 0.9056,
        "base_boost": 0.76, "launch_coupling": 0.48, "upshift_rpm": 4250.0, "torque_bias": 1.50,
        "ride_hz": Vector2(1.36, 1.46), "rebound_ratio": 0.80, "minimum_spring_m": 0.185, "lateral_grip": 0.93},
    {"name": "Mini Cooper", "file": "mini-cooper-inventory", "flip": true,
        "wheels": [["Part15", "Part16", "Part17", "Part18"], ["Part27", "Part28", "Part29", "Part30"],
            ["Part19", "Part20", "Part21", "Part22"], ["Part23", "Part24", "Part25", "Part26"]],
        "paint": ["Part03", "Part05", "Part07", "Part08", "Part33", "Part39"],
        "doors": [["Part39", "Part42"], ["Part33", "Part44"]], "glass": ["Part42", "Part44"],
        "access_heights": Vector2(0.55, 0.34),
        "color": "#235747", "mass": 1150.0,
        "torque": 160.0, "power": 90000.0, "power_rpm": 6000.0, "plateau": Vector2(4250.0, 4250.0),
        "overrun_drag": 35.0, "redline": 6500.0, "drive": 1.0, "com": 0.52, "launch_rpm": 3200.0,
        "speed_kmh": 203.0, "turning_circle": 10.7,
        "gears": [3.214, 1.792, 1.194, 0.914, 0.784, 0.683], "reverse_gear": 3.143, "final_drive": 4.353,
        "front_weight": 0.59, "steer_response": 1.17, "front_response": 1.15, "front_roll": 0.87, "drag_area": 0.64,
        "base_boost": 1.0, "launch_coupling": 0.58, "upshift_rpm": 6250.0, "torque_bias": 1.55,
        "ride_hz": Vector2(1.53, 1.63), "rebound_ratio": 0.86, "minimum_spring_m": 0.206, "lateral_grip": 0.98},
    {"name": "Iveco Daily", "file": "iveco-daily-inventory", "flip": true,
        "wheels": [["Part37"], ["Part38"], ["Part41"], ["Part42"]], "hide": ["Part36", "Part39"],
        "paint": ["Part01", "Part26", "Part30", "Part31"], "color": "#c2c6c8", "mass": 2500.0,
        "doors": [["Part31", "Part35"], ["Part30", "Part34"]], "glass": ["Part34", "Part35"],
        "access_heights": Vector2(1.24, 0.78),
        "torque": 350.0, "power": 107000.0, "power_rpm": 3600.0, "plateau": Vector2(1500.0, 2800.0),
        "overrun_drag": 46.0, "redline": 4200.0, "drive": 0.0, "com": 0.74, "launch_rpm": 1500.0,
        "speed_kmh": 146.0,
        # The final drive is an estimate carried over from the prototype.
        "gears": [5.375, 3.154, 2.041, 1.365, 1.0, 0.791], "reverse_gear": 4.838, "final_drive": 3.55,
        "front_weight": 0.54, "steer_response": 0.78, "front_response": 1.04, "front_roll": 0.98, "drag_area": 1.75,
        "base_boost": 0.74, "launch_coupling": 0.50, "upshift_rpm": 3800.0, "torque_bias": 1.65,
        "ride_hz": Vector2(1.41, 1.51), "rebound_ratio": 0.84, "minimum_spring_m": 0.167, "lateral_grip": 0.84},
]

static func make_car(index: int, road_pose: Transform3D) -> Car:
    var config: Dictionary = CARS[index]
    var base := DATA + String(config.file)
    var path := base + ("-doors.glb" if index == 0 else "-review.glb")
    var geometry: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + "-geometry.json"))
    if not geometry is Dictionary:
        push_error("Could not read the Vehicle4em geometry: " + base)
        return null
    var imported := _load_vehicle_scene(path)
    if imported == null:
        return null
    var frame := Basis(Vector3.UP, PI) if config.flip else Basis.IDENTITY
    var bounds: Dictionary = {}
    for part: Dictionary in geometry.parts:
        var limits: Array = part.bounds_m
        var low := frame * Vector3(limits[0][0], limits[2][0], -limits[1][1])
        var high := frame * Vector3(limits[0][1], limits[2][1], -limits[1][0])
        var box := AABB(low.min(high), (high - low).abs())
        bounds[part.slot] = bounds[part.slot].merge(box) if bounds.has(part.slot) else box
    var centers: Array[Vector3] = []
    var radius := 0.0
    var width := 0.0
    for slots: Array in config.wheels:
        if not bounds.has(slots[0]):
            imported.free()
            push_error("Missing CAD wheel bounds for " + String(slots[0]))
            return null
        var tire_box: AABB = bounds[slots[0]]
        width += tire_box.size.x * 0.25
        radius += tire_box.size.y * 0.125
        centers.append(tire_box.get_center())
        for slot: String in slots:
            if imported.find_child(slot, true, false) == null:
                imported.free()
                push_error("Missing CAD wheel node " + slot)
                return null
    var origin := (centers[0] + centers[1] + centers[2] + centers[3]) * 0.25 - Vector3.UP * radius
    var profile := _profile(config, centers, radius, width)
    var mounts: Array[Node3D] = []
    var rubber := _material(Color("#202224"), 0.93)
    rubber.metallic_specular = 0.12
    var rim := _material(Color("#aeb4b9"), 0.32, 0.68)
    var integrated := ShaderMaterial.new()
    integrated.shader = preload("res://native/vehicles/vehicle4em/cad_integrated_wheel.gdshader")
    integrated.set_shader_parameter("tire_radius_m", radius)
    for i in range(centers.size()):
        var wheel := Node3D.new()
        wheel.name = "CAD wheel %d" % (i + 1)
        var slots: Array = config.wheels[i]
        for slot: String in slots:
            var anchor := imported.find_child(slot, true, false) as Node3D
            var local := Transform3D(frame, -centers[i]) * imported.transform * _transform_in(anchor, imported)
            for descendant: Node in anchor.find_children("*", "", true, false):
                descendant.owner = null
            anchor.owner = null
            anchor.get_parent().remove_child(anchor)
            wheel.add_child(anchor)
            anchor.transform = local
            if index == 0:
                for mesh in _meshes(anchor):
                    mesh.material_override = rubber if mesh.get_aabb().size.y > radius * 1.78 else rim
            elif index == 3:
                for mesh in _meshes(anchor):
                    var in_mesh := _transform_in(mesh, wheel).affine_inverse()
                    mesh.material_override = integrated
                    mesh.set_instance_shader_parameter("hub_in_mesh", in_mesh.origin)
                    mesh.set_instance_shader_parameter("axle_in_mesh", (in_mesh.basis * Vector3.RIGHT).normalized())
                    mesh.set_instance_shader_parameter("metres_per_unit", pow(absf(in_mesh.basis.determinant()), -1.0 / 3.0))
            else:
                _paint(anchor, rubber if slot == slots[0] else rim)
        centers[i] -= origin
        mounts.append(wheel)

    imported.transform = Transform3D(frame, -origin) * imported.transform
    var body := Node3D.new()
    body.add_child(imported)
    var paint := _material(Color(String(config.color)), 0.34, 0.25)
    for slot: String in config.paint:
        _paint(imported.find_child(slot, true, false) as Node3D, paint)
    var glass := _material(Color("#23343e"), 0.22, 0.25)
    for slot: String in config.get("glass", []):
        _paint(imported.find_child(slot, true, false) as Node3D, glass)
    for slot: String in config.get("hide", []):
        var embedded := imported.find_child(slot, true, false) as Node3D
        if embedded != null:
            embedded.hide()
    var hull_bounds: AABB = bounds[config.paint[0]]
    for slot: String in config.paint:
        hull_bounds = hull_bounds.merge(bounds[slot])
    var hull_size := Vector3(hull_bounds.size.x * 0.88, 0.48, hull_bounds.size.z * 0.9)
    var hull_center := hull_bounds.get_center() - origin
    hull_center.y = 0.025
    var wheels := WheelSpec.new()
    wheels.id = &"cad_original"
    wheels.label = "Roți din STEP"
    wheels.radius_m = radius
    wheels.width_m = width
    wheels.inertia_kg_m2 = 1.4 * pow(radius / 0.34, 3.0)
    var pose := road_pose.translated(Vector3.UP * (profile.center_of_mass_height_m + 0.045))
    var car := Car.new()
    car.chassis_setup.minimum_length_m = config.minimum_spring_m
    car.setup_cad(profile, body, mounts, centers, wheels, AABB(hull_center - hull_size * 0.5, hull_size),
        config.drive, pose, config.ride_hz, config.rebound_ratio, hull_bounds.size.y)
    for i in range(2):
        var side := -1 if i == 0 else 1
        var door := _mount_front_door(body, imported, config.doors[i], bounds, origin, side, paint, config.access_heights)
        if door != null:
            car.front_doors[side] = door
    return car

static func _mount_front_door(body: Node3D, imported: Node3D, slots: Array, bounds: Dictionary,
        origin: Vector3, side: int, paint: Material, access_heights: Vector2) -> FrontDoor:
    var panel := AABB()
    var parts: Array[Node3D] = []
    for part_name: String in slots:
        var part := imported.find_child(part_name, true, false) as Node3D
        if part == null:
            return null
        var region := bounds.get(part_name, AABB()) as AABB
        if part is MeshInstance3D and part_name.begins_with("DoorPanel_"):
            var panel_mesh := part as MeshInstance3D
            panel_mesh.set_surface_override_material(0, paint)
            var local_box: AABB = _transform_in(part, body) * panel_mesh.get_aabb()
            region = AABB(local_box.position + origin, local_box.size)
        if region.has_volume():
            panel = panel.merge(region) if panel.has_volume() else region
        parts.append(part)
    if not panel.has_volume():
        return null
    panel.position -= origin
    var pivot := Vector3(panel.get_center().x + side * 0.027, panel.position.y + panel.size.y * 0.61,
        panel.position.z + 0.064)
    var door := FrontDoor.new()
    door.name = "FrontDoor_L" if side < 0 else "FrontDoor_R"
    body.add_child(door)
    door.setup(panel, pivot, side, access_heights)
    for part in parts:
        var local := _transform_in(part, body)
        for descendant: Node in part.find_children("*", "", true, false):
            descendant.owner = null
        part.owner = null
        part.get_parent().remove_child(part)
        door.add_child(part)
        part.transform = door.closed_transform.affine_inverse() * local
    return door

static func _load_vehicle_scene(path: String) -> Node3D:
    # Godot's imported scene carries generated LOD indices and its optimized depth mesh.
    if ResourceLoader.exists(path, "PackedScene"):
        var packed := load(path) as PackedScene
        if packed != null:
            return packed.instantiate() as Node3D
    var document := GLTFDocument.new()
    var state := GLTFState.new()
    var result := document.append_from_file(ProjectSettings.globalize_path(path), state)
    if result != OK:
        push_error("Could not load %s: %s" % [path, error_string(result)])
        return null
    return document.generate_scene(state) as Node3D

static func _transform_in(node: Node3D, ancestor: Node3D) -> Transform3D:
    # The result is expressed inside the ancestor's frame.
    var combined := Transform3D.IDENTITY
    while node != ancestor:
        combined = node.transform * combined
        node = node.get_parent_node_3d()
    return combined

static func _material(color: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = roughness
    material.metallic = metallic
    return material

static func _paint(node: Node3D, material: Material) -> void:
    for mesh in _meshes(node):
        mesh.material_override = material

static func _meshes(node: Node3D) -> Array[MeshInstance3D]:
    var result: Array[MeshInstance3D] = []
    if node != null:
        if node is MeshInstance3D:
            result.append(node)
        for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
            result.append(mesh)
    return result

static func _profile(config: Dictionary, centers: Array[Vector3], radius: float, width: float) -> Profile:
    var profile := Profile.new()
    profile.model_name = config.name
    profile.mass_kg = config.mass
    profile.center_of_mass_height_m = config.com
    profile.lateral_peak_scale = config.lateral_grip
    profile.front_static_weight_fraction = config.front_weight
    profile.steering_response = config.steer_response
    profile.front_cornering_response = config.front_response
    profile.front_roll_stiffness_scale = config.front_roll
    profile.drag_area_m2 = config.drag_area
    profile.wheelbase_m = absf((centers[2].z + centers[3].z - centers[0].z - centers[1].z) * 0.5)
    profile.front_track_m = absf(centers[1].x - centers[0].x)
    profile.rear_track_m = absf(centers[3].x - centers[2].x)
    profile.wheel_radius_m = radius
    profile.wheel_width_m = width
    if config.has("turning_circle"):
        profile.steering_limit_degrees = Steering.lock_from_turning_circle_degrees(
            config.turning_circle, profile.wheelbase_m, profile.front_track_m, width, profile.steering_limit_degrees)
    profile.peak_torque_nm = config.torque
    profile.peak_power_w = config.power
    profile.peak_power_rpm = config.power_rpm
    profile.overrun_drag_nm_at_2500 = config.overrun_drag
    profile.redline_rpm = config.redline
    profile.base_boost_fraction = config.base_boost
    profile.launch_coupling = config.launch_coupling
    profile.launch_rpm_at_full_throttle = config.launch_rpm
    profile.full_load_upshift_rpm = config.upshift_rpm
    profile.axle_torque_bias_ratio = config.torque_bias
    profile.torque_plateau_from_rpm = config.plateau.x
    profile.torque_plateau_to_rpm = config.plateau.y
    var final_drive: float = config.final_drive
    var overall_ratios := PackedFloat32Array()
    for gear_ratio: float in config.gears:
        overall_ratios.append(gear_ratio * final_drive)
    profile.overall_ratios = overall_ratios
    profile.reverse_ratio = config.reverse_gear * final_drive
    profile.asphalt_max_mps = config.speed_kmh / 3.6
    return profile
