extends Node3D

const Appearance := preload("res://character/appearance_profile.gd")
const HandIK := preload("res://character/ledge_hand_ik.gd")
const FootIK := preload("res://character/ground_foot_ik.gd")
const MODEL_PATHS := ["res://character/player/adult_male.glb", "res://character/player/adult_female.glb"]
const FIBER := preload("res://character/fiber_material.gdshader")
const EYE := preload("res://character/eye_material.gdshader")
const SkinDetail := preload("res://character/skin_detail.gd")
const Speech := preload("res://character/speech_visemes.gd")
const DEFAULT_SKIN := Color(0.73, 0.56, 0.45, 1.0)
const BODY_HEIGHTS := [1.75549, 1.61543]
const HAIR_IDS := {&"crop": "Crop", &"sweep": "Sweep", &"waves": "Waves"}
const CAPTURED_HAIR := ["user://captured-grooms/adult-pixie-fit.glb", "user://captured-grooms/adult-bob-fit.glb"]
const LEGACY_CAPTURED_HAIR := ["user://captured-grooms/adult-pixie.glb", "user://captured-grooms/adult-bob.glb"]
const HairContact := preload("res://character/hair_contact.gd")
const TorsoStudy := preload("res://character/torso_study.gd")
const SquatStudy := preload("res://character/squat_study.gd")
const MusclePose := preload("res://character/muscle_pose.gd")
const CAPTURED_HAIR_RANGE := 14.0
static var _captured_scenes: Dictionary[int, PackedScene] = {}
const MODEL_HEIGHT_M := 1.824
# Normalized time of maximum left-foot reach in the two Traveler clips.
const TRAVELER_WALK_REACH := 0.675
const TRAVELER_RUN_REACH := 0.742
const PROPORTIONS: Array[StringName] = [
    &"shoulder_width", &"torso_width", &"waist_width", &"hip_width", &"body_fat", &"anatomy_width", &"anatomy_length",
]
const EYE_IDENTITY: Array[StringName] = [&"eye_size", &"eye_tilt", &"eye_opening"]
const BLINK_CHANNELS: Array[StringName] = [&"eyeBlinkLeft", &"eyeBlinkRight"]
const BLINK_CORRECTIONS := [
    [&"eye_size_blink_left", &"eye_tilt_blink_left", &"eye_opening_blink_left"],
    [&"eye_size_blink_right", &"eye_tilt_blink_right", &"eye_opening_blink_right"],
]

@export var character_visual: PackedScene
@export var idle_animation: StringName = &"Idle"
@export var walk_animation: StringName = &"Walk"
@export var run_animation: StringName = &"Run"
@export var jump_animation: StringName = &"Jump"

static var _default_scenes: Dictionary[int, PackedScene] = {}
var _body_index := -1
var _model: Node3D
var _skin: Array[StandardMaterial3D] = []
var _skin_base_textures: Dictionary[StandardMaterial3D, Texture2D] = {}
var _hair_shapes: Dictionary[String, Array] = {}
var _old_hair: MeshInstance3D
var _body_hair: MeshInstance3D
var _arm_fibers: Dictionary[String, MeshInstance3D] = {}
var _tops: Dictionary[String, Array] = {}
var _underwear: Array[MeshInstance3D] = []
var _shoes: MeshInstance3D
var _underwear_preview := false
var _anatomy_preview := false
var _expression_bindings: Dictionary = {}
var _idle_time := 0.0
var _gaze := Vector2.ZERO
var _moisture := 0.0
var _applied_moisture := -1.0
var _sweat := 0.0
var _applied_skin_film := -1.0
var _cloth_materials: Array[StandardMaterial3D] = []
var _strand_displacement := Vector2.ZERO
var _strand_velocity := Vector2.ZERO
var _cloth_deflection := Vector2.ZERO
var _cloth_velocity := Vector2.ZERO
var _hair_material: ShaderMaterial
var _scalp_material: ShaderMaterial
var _body_hair_material: ShaderMaterial
var _eye_material: ShaderMaterial
var voice_input := false
var _speech: Speech
var _wind_world := Vector3.ZERO
var _daylight := 0.60
var _eye_light := 0.60
var _submerged := false
var _effort := 0.0
var _breath_phase := 0.0
var _underwear_tints: Dictionary[StandardMaterial3D, Color] = {}
var _captured_groom: Node3D
var _captured_rest := Transform3D.IDENTITY
var _hair_contact: HairContact
var _torso_study: TorsoStudy
var _squat_study: SquatStudy
var _muscle_pose: MusclePose
var _active_collar := 0.0
var _head_kinematics := Vector3.INF
var _head_velocity := Vector3.ZERO
var _hair_acceleration := Vector3.ZERO
var _scalp_fit: Dictionary[StringName, Transform3D] = {}
var _skeleton: Skeleton3D
var _hips := -1
var _last_hips_y := INF
var _hips_speed := 0.0
var _tissue_offset := 0.0
var _tissue_speed := 0.0
var animations: AnimationPlayer
var appearance: Appearance
var visual: Node3D
var _shape_weights: Dictionary[StringName, float] = {}
var _colors: Dictionary = {}
var _clip: StringName
var _boarding := false
var _cadence := 1.0
var _gait_peak := false
var _hand_ik: HandIK
var _foot_ik: FootIK
var _swim_pitch := 0.0
var _swim_offset := 0.0
var _face_mesh: MeshInstance3D
var _blink_time := 0.0
var _blink_interval := 3.2
var _blink_amount := 0.0

func _ready() -> void:
    if appearance == null:
        appearance = load(Appearance.DEFAULT_PATH) as Appearance
        if appearance == null:
            appearance = Appearance.new()
    visual = Node3D.new()
    add_child(visual)
    if voice_input:
        _speech = Speech.new()
        add_child(_speech)
    if character_visual == null:
        visual.rotation.y = PI
    apply_appearance(appearance)

func _load_body(index: int) -> bool:
    var scene := character_visual if character_visual != null else _get_default_scene(index)
    if scene == null:
        push_error("Could not load the DN7C character model.")
        return false
    if _model != null:
        visual.remove_child(_model)
        _model.queue_free()
    _shape_weights.clear()
    _colors.clear()
    _skin.clear()
    _skin_base_textures.clear()
    _cloth_materials.clear()
    _underwear_tints.clear()
    _eye_material = null
    _applied_moisture = -1.0
    _hair_shapes.clear()
    _arm_fibers.clear()
    _tops.clear()
    _underwear.clear()
    _expression_bindings.clear()
    _shoes = null
    _blink_amount = 0.0
    _strand_displacement = Vector2.ZERO
    _strand_velocity = Vector2.ZERO
    _cloth_deflection = Vector2.ZERO
    _cloth_velocity = Vector2.ZERO
    _face_mesh = null
    _old_hair = null
    _body_hair = null
    _captured_groom = null
    _hair_contact = null
    _torso_study = null
    _squat_study = null
    _muscle_pose = null
    _head_kinematics = Vector3.INF
    _scalp_fit.clear()
    _skeleton = null
    _hips = -1
    _last_hips_y = INF
    _hips_speed = 0.0
    _tissue_offset = 0.0
    _tissue_speed = 0.0
    animations = null
    _hand_ik = null
    _foot_ik = null
    _clip = &""
    _hair_material = ShaderMaterial.new()
    _hair_material.shader = FIBER
    _scalp_material = ShaderMaterial.new()
    _scalp_material.shader = FIBER
    _scalp_material.set_shader_parameter("underlay", true)
    _body_hair_material = ShaderMaterial.new()
    _body_hair_material.shader = FIBER
    _model = scene.instantiate()
    visual.add_child(_model)
    for field: StringName in [&"head_width", &"face_length", &"forehead_height", &"forehead_projection", &"temple_width"]:
        var marker := _model.find_child("ScalpFit_" + String(field), true, false) as Node3D
        if marker != null:
            _scalp_fit[field] = _model.global_transform.affine_inverse() * marker.global_transform
    _body_index = index
    for child: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
        if child.mesh is ArrayMesh:
            var array_mesh := child.mesh as ArrayMesh
            for i in array_mesh.get_blend_shape_count():
                var channel := array_mesh.get_blend_shape_name(i)
                if not _expression_bindings.has(channel):
                    _expression_bindings[channel] = []
                _expression_bindings[channel].append([child, i])
        var mesh_name := String(child.name)
        if mesh_name.begins_with("Underwear_"):
            _underwear.append(child)
            var underwear_mat := _copy_surface(child)
            if underwear_mat != null:
                _cloth_materials.append(underwear_mat)
                _underwear_tints[underwear_mat] = underwear_mat.albedo_color
        if mesh_name.begins_with("Fiber_Body_"):
            _arm_fibers[mesh_name.get_slice("_", 2)] = child
            child.material_override = _body_hair_material
            child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            child.visibility_range_end = 5.0
        elif mesh_name.begins_with("Fiber_") or mesh_name.begins_with("Cap_"):
            var style := mesh_name.get_slice("_", 1)
            if not _hair_shapes.has(style):
                _hair_shapes[style] = []
            _hair_shapes[style].append(child)
            child.material_override = _hair_material
            if mesh_name.begins_with("Fiber_"):
                child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                child.visibility_range_end = 14.0
        if mesh_name.begins_with("Top_") or mesh_name.begins_with("Skin_"):
            var outfit := mesh_name.get_slice("_", 1)
            if not _tops.has(outfit):
                _tops[outfit] = []
            _tops[outfit].append(child)
        match mesh_name:
            "Body", "AdultAnatomy", "Skin_shirt", "Skin_tee":
                _prepare_skin(child)
            "Hair":
                _old_hair = child
                _editable_material(child, &"hair_tint")
            "Eyes":
                var eyes := _copy_surface(child)
                if eyes != null and character_visual == null and eyes.albedo_texture != null:
                    _eye_material = ShaderMaterial.new()
                    _eye_material.shader = EYE
                    _eye_material.set_shader_parameter("eye_atlas", eyes.albedo_texture)
                    child.set_surface_override_material(0, _eye_material)
                elif eyes != null:
                    eyes.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
                    eyes.alpha_scissor_threshold = 0.55
                    eyes.cull_mode = BaseMaterial3D.CULL_BACK
                    eyes.roughness = 0.21
                    eyes.metallic_specular = 0.45
                    eyes.clearcoat_enabled = true
                    eyes.clearcoat = 0.36
                    eyes.clearcoat_roughness = 0.11
            "Top_shirt", "Top_tee":
                _editable_material(child, &"jacket_tint")
                if character_visual == null:
                    _bind_fabric_maps(child, index, mesh_name == "Top_tee")
            "Trousers":
                _editable_material(child, &"trousers_tint")
            "Shoes":
                _shoes = child
                var boots := _copy_surface(child)
                if boots != null:
                    boots.normal_scale = 1.0
    var players := _model.find_children("*", "AnimationPlayer", true, false)
    if not players.is_empty():
        animations = players[0]
        _play(idle_animation, 0.0, 1.0, true)
    var skeletons := _model.find_children("*", "Skeleton3D", true, false)
    if not skeletons.is_empty():
        var skeleton := skeletons[0] as Skeleton3D
        _skeleton = skeleton
        _hair_contact = HairContact.new(skeleton)
        skeleton.skeleton_updated.connect(_update_hair_contact)
        if character_visual == null:
            _muscle_pose = MusclePose.new(skeleton)
            skeleton.skeleton_updated.connect(_update_muscles)
        _hips = skeleton.find_bone("Hips")
        _hand_ik = HandIK.new()
        _hand_ik.configure(skeleton)
        skeleton.add_child(_hand_ik)
        _foot_ik = FootIK.new()
        _foot_ik.configure(skeleton, visual)
        skeleton.add_child(_foot_ik)
    return true

func _prepare_skin(mesh: MeshInstance3D) -> void:
    var skin := _copy_surface(mesh)
    if skin != null:
        skin.metallic = 0.0
        skin.metallic_specular = 0.29
        skin.clearcoat_enabled = true
        skin.normal_scale = 0.93
        skin.detail_enabled = true
        skin.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
        skin.detail_normal = SkinDetail.normal_texture(mesh.name == &"Body")
        skin.detail_mask = SkinDetail.normal_mask()
        skin.uv2_scale = Vector3(0.65, 0.65, 1.0) if mesh.name == &"Body" else Vector3(0.83, 0.83, 1.0)
        skin.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
        if character_visual == null and mesh.name in [&"Body", &"AdultAnatomy"]:
            var skin_atlas := "female" if _body_index == 1 else "male"
            var pigmentation := SkinDetail.load_texture("res://character/player/%s_skin_albedo.png" % skin_atlas)
            if pigmentation != null:
                skin.albedo_texture = pigmentation
            skin.normal_texture = SkinDetail.load_texture("res://character/player/hm08_skin_normal.png")
            skin.normal_enabled = skin.normal_texture != null
            skin.normal_scale = 0.82
            skin.roughness_texture = SkinDetail.load_texture("res://character/player/hm08_skin_roughness.png")
            skin.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
            skin.detail_enabled = not skin.normal_enabled
        _skin.append(skin)
        _skin_base_textures[skin] = skin.albedo_texture
        if RenderingServer.get_current_rendering_method() == "forward_plus":
            skin.subsurf_scatter_enabled = true
            skin.subsurf_scatter_skin_mode = character_visual != null
            skin.subsurf_scatter_strength = 0.27
            if character_visual == null:
                skin.subsurf_scatter_texture = SkinDetail.load_texture("res://character/player/hm08_skin_scatter.png")
                skin.subsurf_scatter_transmittance_enabled = true
                skin.subsurf_scatter_transmittance_color = Color(0.94, 0.43, 0.32)
                skin.subsurf_scatter_transmittance_depth = 0.012
                skin.subsurf_scatter_transmittance_boost = 0.14
                skin.subsurf_scatter_transmittance_texture = SkinDetail.load_texture("res://character/player/hm08_skin_translucency.png")
    if mesh.name == &"Body":
        _face_mesh = mesh

static func _get_default_scene(index: int) -> PackedScene:
    if _default_scenes.has(index):
        return _default_scenes[index]
    var path: String = MODEL_PATHS[index]
    var scene := load(path) as PackedScene if ResourceLoader.exists(path, "PackedScene") else null
    if scene == null:
        var document := GLTFDocument.new()
        var state := GLTFState.new()
        if document.append_from_file(ProjectSettings.globalize_path(path), state) != OK:
            return null
        var model := document.generate_scene(state)
        if model == null:
            return null
        var packed := PackedScene.new()
        if packed.pack(model) == OK:
            scene = packed
        model.free()
    if scene != null:
        _default_scenes[index] = scene
    return scene

func _copy_surface(mesh: MeshInstance3D) -> StandardMaterial3D:
    var original := mesh.get_active_material(0) as StandardMaterial3D
    if original == null:
        return null
    var material := original.duplicate() as StandardMaterial3D
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    mesh.set_surface_override_material(0, material)
    return material

func _editable_material(mesh: MeshInstance3D, field: StringName) -> void:
    var material := _copy_surface(mesh)
    if material == null:
        return
    if field == &"hair_tint":
        material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
        material.alpha_scissor_threshold = 0.44
        material.roughness = 0.86
        material.metallic_specular = 0.12
    else:
        material.normal_scale = 1.06
        material.metallic_specular = 0.24
        _cloth_materials.append(material)
    if not _colors.has(field):
        _colors[field] = []
    _colors[field].append(material)

func _bind_fabric_maps(mesh: MeshInstance3D, index: int, alternate: bool) -> void:
    var fabric := mesh.get_surface_override_material(0) as StandardMaterial3D
    if fabric == null:
        return
    var sex := "female" if index == 1 else "male"
    var stem := "res://character/player/%s_casualsuit%02d" % [sex, 2 if alternate else 1]
    fabric.normal_texture = SkinDetail.load_texture(stem + "_normal.png")
    fabric.normal_enabled = fabric.normal_texture != null
    fabric.normal_scale = 0.72
    fabric.ao_texture = SkinDetail.load_texture(stem + "_ao.png")
    fabric.ao_enabled = fabric.ao_texture != null

func apply_appearance(profile: Appearance) -> void:
    if profile == null:
        return
    appearance = profile
    if visual == null:
        return
    var index := profile.body_model_index() if character_visual == null else 0
    if index != _body_index and not _load_body(index):
        return
    var model_scale := Vector3.ONE * (profile.height_m() / _model_height())
    if not visual.scale.is_equal_approx(model_scale):
        clear_feet()
        visual.scale = model_scale
    for fields: Array[StringName] in [PROPORTIONS, Appearance.FACE_FIELDS]:
        for field in fields:
            _set_shape_weight(field, Appearance.signed_weight(profile.get(field)))
    for field in Appearance.PAIRED_BODY_FIELDS:
        var channel: StringName = Appearance.PAIRED_BODY_FIELDS[field]
        var amount := Appearance.signed_weight(profile.get(field))
        _set_shape_weight(channel + &"_up", maxf(amount, 0.0))
        _set_shape_weight(channel + &"_down", maxf(-amount, 0.0))
    if _eye_material != null:
        _eye_material.set_shader_parameter("iris_color", profile.iris_tint)
        _eye_material.set_shader_parameter("illumination", _eye_light)
    if _face_mesh != null:
        for side in BLINK_CHANNELS.size():
            _apply_blink_correction(side, _face_weight(BLINK_CHANNELS[side]))
    for field in _colors:
        var tint: Color = profile.get(field)
        if field == &"hair_tint":
            # The hair card already contains the default hair color.
            tint = Color(minf(tint.r / 0.16, 1.8), minf(tint.g / 0.11, 1.8), minf(tint.b / 0.08, 1.8))
        for material: StandardMaterial3D in _colors[field]:
            material.albedo_color = Color(tint, 1.0)
    _apply_material_details(profile)
    _applied_moisture = -1.0
    update_moisture(_moisture, 0.0)

func _model_height() -> float:
    return BODY_HEIGHTS[maxi(0, _body_index)]

func _apply_material_details(profile: Appearance) -> void:
    var style: String = HAIR_IDS.get(profile.hairstyle_id, "Sweep")
    var wants_capture := profile.hairstyle_id in [&"", &"captured"] and character_visual == null
    if wants_capture and _captured_groom == null:
        _attach_captured_groom()
    var show_capture := wants_capture and _captured_groom != null
    if _captured_groom != null:
        _captured_groom.visible = show_capture
        var scale_delta := Vector3.ZERO
        var translation := Vector3.ZERO
        for field: StringName in _scalp_fit:
            var weight := Appearance.signed_weight(profile.get(field))
            var fit := _scalp_fit[field]
            scale_delta += (fit.basis.get_scale() - Vector3.ONE) * weight
            translation += fit.origin * weight
        var skull_fit := Transform3D(Basis.from_scale(Vector3.ONE + scale_delta), translation)
        _captured_groom.transform = _captured_rest * skull_fit
    _hair_material.set_shader_parameter("thin_scan_fibers", show_capture and capture_path(_body_index) == CAPTURED_HAIR[_body_index])
    var show_original := not show_capture and (profile.hairstyle_id in [&"", &"classic"] or _hair_shapes.is_empty())
    if _old_hair != null:
        _old_hair.visible = show_original or show_capture
        _old_hair.visibility_range_begin = CAPTURED_HAIR_RANGE if show_capture else 0.0
    if _face_mesh != null:
        var groom_clearance := _face_mesh.find_blend_shape_by_name(&"groom_clearance")
        if groom_clearance >= 0:
            _face_mesh.set_blend_shape_value(groom_clearance, 0.0 if show_original else 1.0)
    for name: String in _hair_shapes:
        for mesh: MeshInstance3D in _hair_shapes[name]:
            mesh.visible = not show_capture and not show_original and name == style
            if show_capture and name == "Sweep" and String(mesh.name).begins_with("Cap_"):
                mesh.visible = true
                mesh.material_override = _scalp_material
                mesh.visibility_range_end = CAPTURED_HAIR_RANGE
            elif String(mesh.name).begins_with("Cap_"):
                mesh.material_override = _hair_material
                mesh.visibility_range_end = 0.0
    _hair_material.set_shader_parameter("pigment", profile.hair_tint)
    _hair_material.set_shader_parameter("groom_volume", profile.hair_volume)
    _scalp_material.set_shader_parameter("pigment", profile.hair_tint)
    _scalp_material.set_shader_parameter("scalp_color", profile.skin_tint)
    var outfit := "tee" if profile.clothes_id == &"tee" and _tops.has("tee") else "shirt"
    _active_collar = 0.0 if _underwear_preview or _anatomy_preview else (0.008 if outfit == "tee" else 0.019)
    _update_hair_contact()
    for name: String in _tops:
        for mesh: MeshInstance3D in _tops[name]:
            mesh.visible = name == outfit and not (_underwear_preview or _anatomy_preview)
    for garment in _underwear:
        garment.visible = _underwear_preview and not _anatomy_preview
    if _shoes != null:
        _shoes.visible = not (_underwear_preview or _anatomy_preview)
    var density := clampf(profile.body_hair_density, 0.0, 1.0)
    var bare_arms := _underwear_preview or _anatomy_preview
    var forearms := "bare" if bare_arms and _arm_fibers.has("bare") else outfit
    for name: String in _arm_fibers:
        _arm_fibers[name].visible = name == forearms and density > 0.0
    _body_hair = _arm_fibers.get(forearms)
    if not _arm_fibers.is_empty():
        _body_hair_material.set_shader_parameter("density", density)
        _body_hair_material.set_shader_parameter("pigment", profile.hair_tint.lerp(profile.skin_tint, 0.17))
    var tone := profile.skin_tint
    for material: StandardMaterial3D in _skin:
        material.albedo_color = Color(
            minf(1.52, tone.r / DEFAULT_SKIN.r), minf(1.62, tone.g / DEFAULT_SKIN.g),
            minf(1.72, tone.b / DEFAULT_SKIN.b), 1.0)
        var customized := SkinDetail.load_texture("res://character/player/torso_reference_albedo.png") if profile.skin_profile == &"torso_reference" and _body_index == 1 and character_visual == null else null
        material.albedo_texture = customized if customized != null else _skin_base_textures[material]

func set_underwear_preview(enabled: bool) -> void:
    _underwear_preview = enabled
    if appearance != null and visual != null:
        _apply_material_details(appearance)

func set_anatomy_preview(enabled: bool) -> void:
    if enabled != _anatomy_preview:
        _anatomy_preview = enabled
        if appearance != null and visual != null:
            _apply_material_details(appearance)

func set_torso_study(raising: float, lean: float, turn: float) -> void:
    rotation.y = turn
    if _torso_study == null and raising > 0.0 and _skeleton != null:
        _torso_study = TorsoStudy.new()
        _torso_study.configure(_skeleton)
        _skeleton.add_child(_torso_study)
    if _torso_study != null:
        _torso_study.raise_amount = raising
        _torso_study.lean_amount = lean
        _torso_study.active = raising > 0.001

func set_squat_study(depth: float) -> void:
    if _squat_study == null and depth > 0.0 and _skeleton != null:
        _squat_study = SquatStudy.new()
        _squat_study.configure(_skeleton)
        _skeleton.add_child(_squat_study)
    if _squat_study != null:
        _squat_study.set_depth(depth)
        set_expression(&"squat_load", smoothstep(0.10, 0.91, depth))

func _update_muscles() -> void:
    var load := _squat_study.depth if _squat_study != null and _squat_study.active else 0.0
    _muscle_pose.apply(_set_shape_weight, _effort, load, Appearance.signed_weight(appearance.muscle_definition))

func set_expression(channel: StringName, amount: float) -> void:
    var weight := clampf(Appearance.signed_weight(amount), 0.0, 1.0)
    _set_shape_weight(channel, weight)
    var side := BLINK_CHANNELS.find(channel)
    if side >= 0 and appearance != null:
        _apply_blink_correction(side, weight)

func _set_shape_weight(channel: StringName, weight: float) -> void:
    if not _expression_bindings.has(channel):
        return
    # The bundled locomotion clips animate bones only. Custom scenes may have
    # animation tracks that also write these weights.
    if character_visual == null:
        if _shape_weights.get(channel, INF) == weight:
            return
        _shape_weights[channel] = weight
    for binding: Array in _expression_bindings[channel]:
        binding[0].set_blend_shape_value(binding[1], weight)

func update_environment(exposure: float, wind: Vector3, light_level: float, underwater: bool, dt: float) -> void:
    _wind_world = wind
    _daylight = clampf(light_level, 0.0, 1.0)
    _submerged = underwater
    update_moisture(exposure, dt)

func update_moisture(exposure: float, dt: float) -> void:
    var target := clampf(exposure, 0.0, 1.0)
    var evaporation := 0.029 + minf(_wind_world.length(), 12.0) * 0.0017 + _daylight * 0.012
    _moisture = move_toward(_moisture, target, dt * (0.25 if target > _moisture else evaporation))
    var sweat_target := smoothstep(0.42, 0.94, _effort) * 0.34
    _sweat = move_toward(_sweat, sweat_target, dt * (0.027 if sweat_target > _sweat else 0.008))
    var film := _moisture + _sweat * (1.0 - _moisture)
    var film_settled := film != _applied_skin_film and (film == 0.0 or film == 1.0)
    if absf(film - _applied_skin_film) > 0.004 or film_settled or _applied_moisture < 0.0:
        _applied_skin_film = film
        var coating := smoothstep(0.0, 1.0, film)
        for skin in _skin:
            skin.roughness = lerpf(0.61, 0.49, film)
            skin.clearcoat = lerpf(0.025, 0.16, coating)
            skin.clearcoat_roughness = lerpf(0.54, 0.37, coating)
            skin.metallic_specular = lerpf(0.26, 0.29, film)
            if character_visual == null and skin.normal_enabled:
                skin.normal_scale = lerpf(0.91, 0.73, film)
    if absf(_moisture - _applied_moisture) < 0.006 and (_moisture == _applied_moisture or _moisture != target):
        return
    _applied_moisture = _moisture
    _hair_material.set_shader_parameter("wetness", _moisture)
    _scalp_material.set_shader_parameter("wetness", _moisture)
    _body_hair_material.set_shader_parameter("wetness", _moisture)
    for cards: StandardMaterial3D in _colors.get(&"hair_tint", []):
        cards.roughness = lerpf(0.86, 0.49, _moisture)
        cards.metallic_specular = lerpf(0.12, 0.35, _moisture)
    for underwear_mat: StandardMaterial3D in _underwear_tints:
        underwear_mat.albedo_color = _underwear_tints[underwear_mat].darkened(_moisture * 0.24)
    for fabric in _cloth_materials:
        fabric.roughness = lerpf(0.78, 0.67, _moisture)
        fabric.metallic_specular = lerpf(0.24, 0.27, _moisture)
    for field in [&"jacket_tint", &"trousers_tint"]:
        var tint: Color = appearance.get(field)
        for fabric: StandardMaterial3D in _colors.get(field, []):
            fabric.albedo_color = Color(tint.darkened(_moisture * 0.24), 1.0)

func animate_face(dt: float, camera: Camera3D, resting: bool, demand := 0.0, speed := 0.0) -> void:
    if _face_mesh == null:
        return
    _update_blink(dt)
    _idle_time = fposmod(_idle_time + dt, TAU * 60.0)
    _effort = lerpf(_effort, demand, 1.0 - exp(-dt * (0.46 if demand > _effort else 0.15)))
    var relative_air := _wind_world + global_basis.z.normalized() * speed
    _animate_fibers(relative_air, dt)
    _animate_clothing(relative_air, speed, dt)
    if _hips >= 0:
        var hip_position := _skeleton.get_bone_global_pose(_hips).origin
        _animate_tissue(_skeleton.to_global(hip_position).y, dt)
    _animate_breath_and_voice(dt)
    _animate_eyes_and_expression(relative_air, dt, camera, resting)
    _update_expression_surface()

func _update_expression_surface() -> void:
    var jaw := _face_weight(&"jawOpen")
    var smile := maxf(_face_weight(&"mouthSmileLeft"), _face_weight(&"mouthSmileRight"))
    var brow := maxf(_face_weight(&"browDownLeft"), _face_weight(&"browDownRight"))
    var squint := maxf(_face_weight(&"eyeSquintLeft"), _face_weight(&"eyeSquintRight"))
    set_expression(&"wrinkle_brow", brow)
    set_expression(&"wrinkle_crows", maxf(smile, squint))
    set_expression(&"wrinkle_nasolabial", maxf(smile, jaw * 0.35))
    set_expression(&"wrinkle_lips", jaw)

func _face_weight(channel: StringName) -> float:
    var index := _face_mesh.find_blend_shape_by_name(channel)
    return _face_mesh.get_blend_shape_value(index) if index >= 0 else 0.0

func _animate_tissue(hips_y: float, dt: float) -> void:
    if not is_finite(_last_hips_y) or dt <= 0.0 or dt > 0.12 or absf(hips_y - _last_hips_y) > 0.30:
        _hips_speed = 0.0
        _tissue_offset = 0.0
        _tissue_speed = 0.0
    else:
        var speed := lerpf(_hips_speed, (hips_y - _last_hips_y) / dt, 1.0 - exp(-14.0 * dt))
        var acceleration := clampf((speed - _hips_speed) / dt, -16.0, 16.0)
        _hips_speed = speed
        var body_fat := Appearance.signed_weight(appearance.body_fat)
        var muscle := Appearance.signed_weight(appearance.muscle_definition)
        var compliance := clampf(0.62 + body_fat * 0.30 - muscle * 0.18, 0.22, 1.0)
        var target := compliance * acceleration / 16.0
        var omega := lerpf(22.0, 13.0, compliance)
        var difference := _tissue_offset - target
        var impulse := _tissue_speed + omega * difference
        var decay := exp(-omega * dt)
        _tissue_offset = target + (difference + impulse * dt) * decay
        _tissue_speed = (_tissue_speed - omega * impulse * dt) * decay
    _last_hips_y = hips_y
    _set_shape_weight(&"tissue_settle", clampf(_tissue_offset, -1.0, 1.0))
    var lower_compliance := clampf(0.7 + Appearance.signed_weight(appearance.body_fat) * 0.20
        + Appearance.signed_weight(appearance.fat_gluteofemoral) * 0.28, 0.2, 1.0)
    _set_shape_weight(&"glute_settle", clampf((_tissue_offset - _tissue_speed * 0.044) * lower_compliance, -1.0, 1.0))

func _animate_fibers(relative_air: Vector3, dt: float) -> void:
    var sway := Vector2(relative_air.x, relative_air.z).limit_length(12.0) * 0.0022
    sway *= (1.0 - 0.65 * _moisture) * (0.18 if _submerged else 1.0)
    # Exact critically damped response for a constant forcing over one frame.
    var omega := lerpf(9.0, 6.0, _moisture)
    var offset := _strand_displacement - sway
    var impulse := _strand_velocity + omega * offset
    var decay := exp(-omega * dt)
    _strand_displacement = sway + (offset + impulse * dt) * decay
    _strand_velocity = (_strand_velocity - omega * impulse * dt) * decay
    _hair_material.set_shader_parameter("strand_motion", _strand_displacement)
    if _hair_contact != null:
        var head := _hair_contact.head_position()
        var speed := Vector3.ZERO
        var acceleration := Vector3.ZERO
        if dt > 0.0 and dt < 0.15 and _head_kinematics.is_finite() and head.distance_to(_head_kinematics) < .24:
            speed = _head_velocity.lerp((head - _head_kinematics) / dt, 1.0 - exp(-10.0 * dt))
            acceleration = ((speed - _head_velocity) / dt).limit_length(9.0)
        _head_kinematics = head
        _head_velocity = speed
        _hair_acceleration = _hair_acceleration.lerp(acceleration, 1.0 - exp(-8.0 * dt))
        _hair_material.set_shader_parameter("head_acceleration", _hair_acceleration)

func _update_hair_contact() -> void:
    if _hair_contact == null or appearance == null:
        return
    var scale_factor := visual.global_basis.y.length()
    var width := clampf(1.0 + appearance.shoulder_width * .13 + appearance.muscle_definition * .045, .78, 1.24)
    var neck := (0.047 if _body_index == 1 else 0.052) + appearance.body_fat * .007 + appearance.head_width * .004
    _hair_contact.update(_hair_material, scale_factor, width, neck, _active_collar)

func _animate_clothing(relative_air: Vector3, speed: float, dt: float) -> void:
    var local_air := global_basis.orthonormalized().inverse() * relative_air
    var side_load := clampf(local_air.x / 9.0, -1.0, 1.0)
    var drape := Vector2(maxf(-side_load, 0.0), maxf(side_load, 0.0))
    if speed > 0.1 and animations != null and animations.is_playing() and animations.current_animation_length > 0.0:
        var gait := sin(TAU * animations.current_animation_position / animations.current_animation_length)
        drape += Vector2(maxf(gait, 0.0), maxf(-gait, 0.0)) * clampf(speed / 5.0, 0.0, 0.65)
    drape = drape.clamp(Vector2.ZERO, Vector2.ONE) * (1.0 - 0.65 * _moisture)
    _advance_cloth_spring(drape, clampf(dt, 0.0, 0.25))
    set_expression(&"cloth_left", _cloth_deflection.x)
    set_expression(&"cloth_right", _cloth_deflection.y)

func _advance_cloth_spring(target: Vector2, dt: float) -> void:
    # Exact underdamped spring response while the wind/gait target is constant.
    # Both wet and dry stiffness exceed the square of the damping rate.
    const DAMPING := 6.0
    var stiffness := lerpf(95.0, 58.0, _moisture)
    var frequency := sqrt(stiffness - DAMPING * DAMPING)
    var displacement := _cloth_deflection - target
    var cosine := cos(frequency * dt)
    var sine_over_frequency := sin(frequency * dt) / frequency
    var decay := exp(-DAMPING * dt)
    _cloth_deflection = target + decay * (displacement * cosine
        + (_cloth_velocity + DAMPING * displacement) * sine_over_frequency)
    _cloth_velocity = decay * (_cloth_velocity * cosine
        - (stiffness * displacement + DAMPING * _cloth_velocity) * sine_over_frequency)

func _animate_breath_and_voice(dt: float) -> void:
    _breath_phase = fposmod(_breath_phase + dt * TAU * lerpf(0.23, 0.55, _effort), TAU)
    var breath := 0.5 - 0.5 * cos(_breath_phase)
    set_expression(&"breathing", breath * lerpf(0.50, 1.0, _effort) * (0.15 if _submerged else 1.0))
    var voice := Vector3.ZERO
    if _speech != null:
        voice = _speech.sample(dt, not _submerged and Input.is_physical_key_pressed(KEY_F7) and DisplayServer.window_is_focused())
        set_expression(&"mouthFunnel", voice.y)
        set_expression(&"mouthStretchLeft", voice.z)
        set_expression(&"mouthStretchRight", voice.z)
    set_expression(&"jawOpen", maxf(voice.x, 0.0 if _submerged else _effort * (0.045 + 0.11 * breath)))

func _animate_eyes_and_expression(relative_air: Vector3, dt: float, camera: Camera3D, resting: bool) -> void:
    _eye_light = lerpf(_eye_light, _daylight, 1.0 - exp(-dt * (3.8 if _daylight > _eye_light else 1.2)))
    if _eye_material != null:
        _eye_material.set_shader_parameter("illumination", _eye_light)
    var squint := 0.36 if _submerged else smoothstep(2.5, 11.0, relative_air.dot(global_basis.z.normalized())) * 0.19 + smoothstep(0.70, 1.0, _eye_light) * 0.10
    set_expression(&"eyeSquintLeft", squint * (1.0 - _blink_amount))
    set_expression(&"eyeSquintRight", squint * (1.0 - _blink_amount))
    var target := Vector2.ZERO
    if is_instance_valid(camera) and resting:
        var eye_line := visual.to_local(camera.global_position) - Vector3.UP * _model_height() * 0.93
        var direction := eye_line.normalized()
        var attention := smoothstep(0.35, 0.88, direction.z)
        target = Vector2(direction.x * 2.7, direction.y * 2.0).clamp(Vector2(-0.75, -0.75), Vector2(0.75, 0.75)) * attention
    if resting:
        target += Vector2(sin(_idle_time * 1.13) * 0.065, sin(_idle_time * 0.61) * 0.035)
    var expression := (0.5 + 0.5 * sin(_idle_time * 0.71 + sin(_idle_time * 0.24))) if resting else 0.0
    set_expression(&"browInnerUp", expression * 0.10)
    set_expression(&"mouthDimpleLeft", expression * 0.065)
    set_expression(&"mouthDimpleRight", expression * 0.04)
    _gaze = _gaze.lerp(target, 1.0 - exp(-10.0 * dt))
    set_expression(&"eyeLookOutLeft", maxf(_gaze.x, 0.0))
    set_expression(&"eyeLookInRight", maxf(_gaze.x, 0.0))
    set_expression(&"eyeLookOutRight", maxf(-_gaze.x, 0.0))
    set_expression(&"eyeLookInLeft", maxf(-_gaze.x, 0.0))
    for side in ["Left", "Right"]:
        set_expression(StringName("eyeLookUp" + side), maxf(_gaze.y, 0.0))
        set_expression(StringName("eyeLookDown" + side), maxf(-_gaze.y, 0.0))

func preview_idle(dt: float, camera: Camera3D) -> void:
    animate_face(dt, camera, true)

func _attach_captured_groom() -> void:
    if _skeleton == null or _body_index < 0:
        return
    var path := capture_path(_body_index)
    if not FileAccess.file_exists(path):
        return
    var head := _skeleton.find_bone("Head")
    if head < 0:
        head = _skeleton.find_bone("mixamorig_Head")
    if head < 0:
        return
    var groom := _captured_scenes.get(_body_index) as PackedScene
    if groom == null:
        var document := GLTFDocument.new()
        var state := GLTFState.new()
        if document.append_from_file(ProjectSettings.globalize_path(path), state) != OK:
            return
        var model := document.generate_scene(state)
        if model == null:
            return
        groom = PackedScene.new()
        var packed := groom.pack(model)
        model.free()
        if packed != OK:
            return
        _captured_scenes[_body_index] = groom
    var mount := BoneAttachment3D.new()
    mount.bone_idx = head
    _skeleton.add_child(mount)
    _captured_groom = groom.instantiate()
    mount.add_child(_captured_groom)
    var avatar_to_skeleton := _skeleton.global_transform.affine_inverse() * visual.global_transform
    _captured_rest = _skeleton.get_bone_global_rest(head).affine_inverse() * avatar_to_skeleton
    _captured_groom.transform = _captured_rest
    for mesh: MeshInstance3D in _captured_groom.find_children("*", "MeshInstance3D", true, false):
        var scan := mesh.get_active_material(0) as StandardMaterial3D
        if scan != null and scan.albedo_texture != null and path == CAPTURED_HAIR[_body_index]:
            _scalp_material.set_shader_parameter("measured_coverage", scan.albedo_texture)
            _scalp_material.set_shader_parameter("use_measured_coverage", true)
        mesh.material_override = _hair_material
        mesh.extra_cull_margin = 0.10
        mesh.visibility_range_end = CAPTURED_HAIR_RANGE
        mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func capture_path(index: int) -> String:
    return CAPTURED_HAIR[index] if FileAccess.file_exists(CAPTURED_HAIR[index]) else LEGACY_CAPTURED_HAIR[index]

func pose(up: Vector3, heading: Vector3, p: Vector3, speed: float, dt: float, airborne: bool = false) -> void:
    _settle_swim(0.0, 0.0, dt)
    position = p + up * _swim_offset
    basis = Basis(heading.cross(up), up, -heading).orthonormalized() * Basis(Vector3.RIGHT, -_swim_pitch)
    animate_face(dt, get_viewport().get_camera_3d(), speed < 0.15 and not airborne, clampf(speed / 4.3, 0.0, 1.0), speed)
    _gait_peak = speed > (2.18 if _gait_peak else 2.54)
    if airborne:
        _play(jump_animation, 0.12, 1.0, false)
    elif _gait_peak:
        var scaled := speed * _model_height() / appearance.height_m()
        _cadence = lerpf(_cadence, clampf(scaled / 4.1, 0.60, 1.30), 1.0 - exp(-10.0 * dt))
        _play(run_animation, 0.23, _cadence, true)
    elif speed > (0.08 if _clip == walk_animation else 0.15):
        var scaled := speed * _model_height() / appearance.height_m()
        _cadence = lerpf(_cadence, clampf(scaled / 1.35, 0.25, 1.58), 1.0 - exp(-10.0 * dt))
        _play(walk_animation, 0.22, _cadence, true)
    else:
        _play(idle_animation, 0.16, 1.0, true)

func action_pose(heading: Vector3, clip: StringName, rate: float, blend: float, dt: float,
        visual_offset := Vector3.ZERO) -> void:
    clear_feet()
    _settle_swim(0.0, 0.0, dt)
    position = visual_offset + Vector3.UP * _swim_offset
    basis = Basis.looking_at(heading) * Basis(Vector3.RIGHT, -_swim_pitch)
    animate_face(dt, get_viewport().get_camera_3d(), false, 0.68)
    set_walk_bank(0.0, dt)
    _play(clip, blend, rate, false)

func swim_pose(heading: Vector3, speed: float, head_y: float, dt: float, stroke_input := 0.0) -> void:
    clear_feet()
    var stroke := maxf(smoothstep(0.16, 1.45, speed), stroke_input * 0.45)
    var pitch := lerpf(0.09, 1.35, stroke)
    _settle_swim(pitch, head_y - cos(pitch) * appearance.height_m(), dt)
    position = Vector3.UP * _swim_offset
    basis = Basis.looking_at(heading) * Basis(Vector3.RIGHT, -_swim_pitch)
    set_walk_bank(0.0, dt)
    animate_face(dt, get_viewport().get_camera_3d(), false, lerpf(0.32, 0.95, stroke), speed)
    if stroke_input > 0.4 or speed > (0.32 if _clip == &"Swim" else 0.48):
        _play(&"Swim", 0.24, lerpf(0.78, 1.23, stroke), true)
    else:
        _play(&"Tread", 0.26, 1.0, true)

func _settle_swim(pitch: float, offset: float, dt: float) -> void:
    var response := 1.0 - exp(-9.0 * dt)
    _swim_pitch = lerpf(_swim_pitch, pitch, response)
    _swim_offset = lerpf(_swim_offset, offset, response)

func ground_feet(body: CharacterBody3D, mask: int, heading: Vector3, speed: float, dt: float) -> void:
    if _foot_ik != null:
        _foot_ik.sample_ground(body, mask, heading, speed, dt)

func clear_feet() -> void:
    if _foot_ik != null:
        _foot_ik.clear()

func action_rate(clip: StringName, duration: float) -> float:
    if animations != null and animations.has_animation(clip):
        return animations.get_animation(clip).length / maxf(duration, 0.02)
    return 1.0

func set_walk_bank(target: float, dt: float, pitch := 0.0) -> void:
    if visual != null:
        var blend := 1.0 - exp(-10.0 * dt)
        visual.rotation.z = lerpf(visual.rotation.z, target, blend)
        visual.rotation.x = lerpf(visual.rotation.x, pitch, blend)

func grip_ledge(left: Vector3, right: Vector3, weight: float) -> void:
    if _hand_ik != null:
        _hand_ik.set_grip(left, right, weight)

func _update_blink(dt: float) -> void:
    if _face_mesh == null or not _expression_bindings.has(BLINK_CHANNELS[0]) or not _expression_bindings.has(BLINK_CHANNELS[1]):
        return
    _blink_time += dt
    var blink := (smoothstep(_blink_interval - 0.16, _blink_interval - 0.10, _blink_time)
        * (1.0 - smoothstep(_blink_interval - 0.09, _blink_interval, _blink_time)))
    if not is_equal_approx(blink, _blink_amount):
        _blink_amount = blink
        for channel in BLINK_CHANNELS:
            set_expression(channel, blink)
    if _blink_time >= _blink_interval:
        _blink_time = 0.0
        _blink_interval = lerpf(2.6, 5.0, absf(sin(_blink_interval * 6.217)))

func _apply_blink_correction(side: int, closure: float) -> void:
    for i in EYE_IDENTITY.size():
        var identity := Appearance.signed_weight(appearance.get(EYE_IDENTITY[i]))
        _set_shape_weight(BLINK_CORRECTIONS[side][i], identity * closure)

func boarding_pose(up: Vector3, heading: Vector3, fraction_seated: float, dt := 0.0) -> void:
    clear_feet()
    _swim_pitch = 0.0
    _swim_offset = 0.0
    if visual != null:
        visual.rotation.x = 0.0
        visual.rotation.z = 0.0
    position = Vector3.ZERO
    basis = Basis(heading.cross(up), up, -heading).orthonormalized()
    animate_face(dt, get_viewport().get_camera_3d(), false, 0.24)
    if animations == null or not animations.has_animation(&"Board"):
        return
    if not _boarding:
        animations.play(&"Board", 0.0)
        animations.advance(0.0)
        animations.pause()
        _boarding = true
    animations.seek(fraction_seated * animations.get_animation(&"Board").length, true)

func _play(clip: StringName, blend: float, rate: float, loop: bool) -> void:
    if animations == null or not animations.has_animation(clip):
        return
    if _clip != clip or _boarding:
        var next := animations.get_animation(clip)
        var phase := -1.0
        var changing_gait := (_clip == walk_animation and clip == run_animation
            or _clip == run_animation and clip == walk_animation)
        if changing_gait and not _boarding and animations.current_animation == _clip and animations.current_animation_length > 0.0:
            phase = animations.current_animation_position / animations.current_animation_length
            if character_visual == null:
                var offset := TRAVELER_RUN_REACH - TRAVELER_WALK_REACH
                phase += offset if clip == run_animation else -offset
            phase = fposmod(phase, 1.0)
        next.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
        animations.play(clip, blend)
        if phase >= 0.0:
            animations.seek(phase * next.length)
        _clip = clip
        _boarding = false
    animations.speed_scale = rate


