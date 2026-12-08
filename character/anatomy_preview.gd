extends Node3D

const Appearance := preload("res://character/appearance_profile.gd")
const SCENES := ["res://character/player/anatomy_male.glb", "res://character/player/anatomy_female.glb"]

var _index := -1
var _scene: Node3D
var _meshes: Array[MeshInstance3D] = []
var _skin := StandardMaterial3D.new()

func _ready() -> void:
    rotation.y = PI
    _skin.roughness = 0.55
    _skin.metallic_specular = 0.29
    if RenderingServer.get_current_rendering_method() == "forward_plus":
        _skin.subsurf_scatter_enabled = true
        _skin.subsurf_scatter_skin_mode = true
        _skin.subsurf_scatter_strength = 0.14

func apply_profile(profile: Appearance) -> void:
    var index := clampi(profile.body_model, 0, SCENES.size() - 1)
    if index != _index and not _load_model(index):
        return
    _skin.albedo_color = profile.skin_tint
    for mesh in _meshes:
        _morph(mesh, &"body_fat_up", maxf(0.0, profile.body_fat))
        _morph(mesh, &"body_fat_down", maxf(0.0, -profile.body_fat))
        _morph(mesh, &"muscle_up", maxf(0.0, profile.muscle_definition))
        _morph(mesh, &"muscle_down", maxf(0.0, -profile.muscle_definition))
        _morph(mesh, &"anatomy_length", profile.anatomy_length)
        _morph(mesh, &"anatomy_width", profile.anatomy_width)

func _load_model(index: int) -> bool:
    var path: String = SCENES[index]
    var imported := load(path) as PackedScene
    if imported == null:
        return false
    if _scene != null:
        remove_child(_scene)
        _scene.queue_free()
    _scene = imported.instantiate()
    _meshes.clear()
    add_child(_scene)
    for node: MeshInstance3D in _scene.find_children("*", "MeshInstance3D", true, false):
        node.material_override = _skin
        _meshes.append(node)
    _index = index
    return true

func _morph(mesh: MeshInstance3D, field: StringName, value: float) -> void:
    var index := mesh.find_blend_shape_by_name(field)
    if index >= 0:
        mesh.set_blend_shape_value(index, clampf(value, -1.0, 1.0))
