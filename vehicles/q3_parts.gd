extends RefCounted

const WheelSpec := preload("res://vehicles/wheel_spec.gd")
const BODY_MODEL := "res://assets/vehicles/q3/body.glb"
const HOOD_PAINT := "res://assets/vehicles/q3/hood-paint.glb"
const HOOD_CARBON := "res://assets/vehicles/q3/hood-carbon.glb"
const ENGINE_STANDARD := preload("res://assets/vehicles/q3/engine-35-tdi.tres")
const ENGINE_LAB := preload("res://assets/vehicles/q3/engine-lab.tres")
const SUSPENSION_ROAD := preload("res://assets/vehicles/q3/suspension-road.tres")
const SUSPENSION_FIRM := preload("res://assets/vehicles/q3/suspension-firm.tres")
const WHEEL_17 := preload("res://assets/vehicles/q3/wheel-17.tres")
const WHEEL_19 := preload("res://assets/vehicles/q3/wheel-19.tres")
const BODY_MOUNTS := {
    &"door_fl": "DoorFront_L",
    &"door_fr": "DoorFront_R",
    &"door_rl": "DoorRear_L",
    &"door_rr": "DoorRear_R",
    &"liftgate": "Tailgate",
    &"windshield": "Windshield",
    &"quarter_glass_l": "WindowQuarter_L",
    &"quarter_glass_r": "WindowQuarter_R",
    &"headlamp_l": "HeadlampAssembly_L",
    &"headlamp_r": "HeadlampAssembly_R",
    &"tail_lamp_l": "TailLampAssembly_L",
    &"tail_lamp_r": "TailLampAssembly_R",
    &"rear_bumper": "RearBumperAssembly",
    &"grille": "Singleframe",
    &"hood": "Hood",
    &"fender_l": "Fender_L",
    &"fender_r": "Fender_R",
    &"quarter_l": "Quarter_L",
    &"quarter_r": "Quarter_R",
    &"roof": "RoofPanel",
    &"front_bumper": "FrontBumperAssembly",
    &"interior": "Interior",
    &"body_core": "BodyCore",
}
const WHEEL_MOUNTS := [&"wheel_fl", &"wheel_fr", &"wheel_rl", &"wheel_rr"]

class LampEmission:
    var materials: Array[BaseMaterial3D] = []
    var active: bool
    var idle_energy: float
    var active_energy: float

    func _init(body: Node3D, patterns: PackedStringArray, idle: float, lit: float, enabled: bool = false) -> void:
        active = enabled
        idle_energy = idle
        active_energy = lit
        for pattern in patterns:
            for node in body.find_children(pattern, "MeshInstance3D", true, false):
                var lamp := node as MeshInstance3D
                for index in range(lamp.mesh.get_surface_count()):
                    var original := lamp.get_active_material(index) as BaseMaterial3D
                    if original == null:
                        continue
                    var material := original.duplicate() as BaseMaterial3D
                    material.emission_enabled = true
                    material.emission_energy_multiplier = active_energy if active else idle_energy
                    lamp.set_surface_override_material(index, material)
                    materials.append(material)

    func set_active(enabled: bool) -> void:
        if enabled == active:
            return
        active = enabled
        for material in materials:
            material.emission_energy_multiplier = active_energy if active else idle_energy

static func wheel_set(id: StringName) -> WheelSpec:
    match id:
        &"s_line_19":
            return WHEEL_19
        &"road_17":
            return WHEEL_17
    return null

static func load_model(path: String) -> Node3D:
    if ResourceLoader.exists(path, "PackedScene"):
        var packed := ResourceLoader.load(path, "PackedScene") as PackedScene
        if packed != null:
            return packed.instantiate() as Node3D
    if not FileAccess.file_exists(path):
        push_error("Missing Audi Blender asset: " + path)
        return null
    var document := GLTFDocument.new()
    var state := GLTFState.new()
    var result := document.append_from_file(ProjectSettings.globalize_path(path), state)
    if result != OK:
        push_error("Could not import %s: %s" % [path, error_string(result)])
        return null
    return document.generate_scene(state) as Node3D

static func body_mounts(body: Node3D) -> Dictionary:
    var mounts: Dictionary = {}
    for slot in BODY_MOUNTS:
        var node := body.find_child(BODY_MOUNTS[slot], true, false) as Node3D
        if node != null:
            mounts[slot] = node
    return mounts

static func brake_lights(body: Node3D) -> LampEmission:
    return LampEmission.new(body, PackedStringArray(["BrakeLight_*"]), 0.65, 3.2)

static func headlights(body: Node3D) -> LampEmission:
    return LampEmission.new(body, PackedStringArray(["*LED*guide*", "*DRL*chevron*"]), 0.0, 1.35, true)
