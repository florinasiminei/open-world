extends Node3D
## Lookout trees and the shared photographic palette of the western face.

const CLIFF_PHOTO := "res://assets/world/terrain-scans/vidraru-cliff-reference.jpg"
static var _photo: Texture2D

const BEECH := preload("res://assets/world/vegetation/balea-forest/european-beech-1.glb")
const FIR := preload("res://assets/world/vegetation/mature-fir-roadside.glb")

var _datum := 0.0
var _trees: Array[Node3D] = []

func build(datum: float) -> void:
    name = "Escarpamentul vestic al lacului Vidraru"
    _datum = datum
    # Trees stand below the lookout on the dry side of the road cut.
    _tree(FIR, Vector3(733.5, 832.5 - datum, 26571.5), 32.7, 14)
    _tree(BEECH, Vector3(730.8, 831.3 - datum, 26569.7), 33.0, 9)

func _tree(model: PackedScene, foot: Vector3, height: float, seed: int) -> void:
    var tree := model.instantiate() as Node3D
    add_child(tree)
    var parts := _tree_meshes(tree)
    if parts.is_empty():
        tree.queue_free()
        return
    var transform_to_tree := tree.global_transform.affine_inverse()
    var first := parts[0] as MeshInstance3D
    var bounds := (transform_to_tree * first.global_transform) * first.get_aabb()
    for part: MeshInstance3D in parts:
        bounds = bounds.merge((transform_to_tree * part.global_transform) * part.get_aabb())
        part.visibility_range_end = 720.0
    if bounds.size.y < 0.01:
        tree.queue_free()
        return
    var factor := height / bounds.size.y
    tree.rotation.y = float(seed) * 2.19
    tree.scale = Vector3.ONE * factor
    var root := Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
    tree.position = foot - tree.basis * root
    _trees.append(tree)

func _tree_meshes(tree: Node3D) -> Array[Node]:
    var parts := tree.find_children("*", "MeshInstance3D", true, false)
    if tree is MeshInstance3D:
        parts.append(tree)
    return parts

func apply_cliff_photo(material: ShaderMaterial) -> void:
    if _photo == null:
        if ResourceLoader.exists(CLIFF_PHOTO, "Texture2D"):
            _photo = load(CLIFF_PHOTO) as Texture2D
        elif FileAccess.file_exists(CLIFF_PHOTO):
            var image := Image.load_from_file(ProjectSettings.globalize_path(CLIFF_PHOTO))
            if image != null and not image.is_empty():
                image.generate_mipmaps()
                _photo = ImageTexture.create_from_image(image)
    if _photo != null:
        material.set_shader_parameter("vidraru_cliff_photo", _photo)
        material.set_shader_parameter("vidraru_photo_enabled", true)
        material.set_shader_parameter("vidraru_photo_datum", _datum)

func add_reflection_geometry(parent: Node, material: ShaderMaterial) -> void:
    apply_cliff_photo(material)
    for tree in _trees:
        for part: MeshInstance3D in _tree_meshes(tree):
            var reflected := MeshInstance3D.new()
            reflected.mesh = part.mesh
            reflected.transform = part.global_transform
            reflected.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            parent.add_child(reflected)
