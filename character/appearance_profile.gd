extends Resource

const SAVE_PATH := "user://dn7c_appearance.tres"
const DEFAULT_PATH := "res://character/default_appearance.tres"
const PAIRED_BODY_FIELDS: Dictionary[StringName, StringName] = {
    &"body_fat": &"body_fat",
    &"muscle_definition": &"muscle",
    &"ribcage_depth": &"ribcage_depth",
    &"bust_volume": &"bust_volume",
    &"glute_volume": &"glute_volume",
    &"thigh_volume": &"thigh_volume",
    &"leg_definition": &"leg_definition",
    &"fat_abdominal": &"fat_abdominal",
    &"fat_gluteofemoral": &"fat_gluteofemoral",
    &"fat_upper_body": &"fat_upper_body",
}
const FACE_FIELDS: Array[StringName] = [
    &"forehead_height", &"forehead_projection", &"temple_width", &"cheek_volume", &"eye_opening",
    &"head_width", &"face_length", &"jaw_width", &"cheekbone_height", &"chin_projection", &"chin_width",
    &"eye_spacing", &"eye_size", &"eye_tilt", &"eyebrow_height",
    &"nose_width", &"nose_projection", &"nose_bridge_depth", &"nose_tip_height",
    &"mouth_width", &"mouth_height", &"lip_volume", &"ear_size",
]

## Zero is the neutral shape.
@export_group("Corp")
@export_enum("Masculin", "Feminin") var body_model := 0
@export_range(-1.0, 1.0, 0.01) var stature := 0.0
@export_range(-1.0, 1.0, 0.01) var body_fat := 0.0
@export_range(-1.0, 1.0, 0.01) var fat_abdominal := 0.0
@export_range(-1.0, 1.0, 0.01) var fat_gluteofemoral := 0.0
@export_range(-1.0, 1.0, 0.01) var fat_upper_body := 0.0
@export_range(-1.0, 1.0, 0.01) var shoulder_width := 0.0
@export_range(-1.0, 1.0, 0.01) var torso_width := 0.0
@export_range(-1.0, 1.0, 0.01) var ribcage_depth := 0.0
@export_range(-1.0, 1.0, 0.01) var bust_volume := 0.0
@export_range(-1.0, 1.0, 0.01) var waist_width := 0.0
@export_range(-1.0, 1.0, 0.01) var hip_width := 0.0
@export_range(-1.0, 1.0, 0.01) var glute_volume := 0.0
@export_range(-1.0, 1.0, 0.01) var thigh_volume := 0.0
@export_range(-1.0, 1.0, 0.01) var leg_definition := 0.0
@export_range(-1.0, 1.0, 0.01) var arm_length := 0.0
@export_range(-1.0, 1.0, 0.01) var leg_length := 0.0
@export_range(-1.0, 1.0, 0.01) var muscle_definition := 0.0

@export_group("Față")
@export_range(-1.0, 1.0, 0.01) var forehead_height := 0.0
@export_range(-1.0, 1.0, 0.01) var forehead_projection := 0.0
@export_range(-1.0, 1.0, 0.01) var temple_width := 0.0
@export_range(-1.0, 1.0, 0.01) var cheek_volume := 0.0
@export_range(-1.0, 1.0, 0.01) var eye_opening := 0.0
@export_range(-1.0, 1.0, 0.01) var head_width := 0.0
@export_range(-1.0, 1.0, 0.01) var face_length := 0.0
@export_range(-1.0, 1.0, 0.01) var jaw_width := 0.0
@export_range(-1.0, 1.0, 0.01) var cheekbone_height := 0.0
@export_range(-1.0, 1.0, 0.01) var chin_projection := 0.0
@export_range(-1.0, 1.0, 0.01) var chin_width := 0.0
@export_range(-1.0, 1.0, 0.01) var eye_spacing := 0.0
@export_range(-1.0, 1.0, 0.01) var eye_size := 0.0
@export_range(-1.0, 1.0, 0.01) var eye_tilt := 0.0
@export_range(-1.0, 1.0, 0.01) var eyebrow_height := 0.0
@export_range(-1.0, 1.0, 0.01) var nose_width := 0.0
@export_range(-1.0, 1.0, 0.01) var nose_projection := 0.0
@export_range(-1.0, 1.0, 0.01) var nose_bridge_depth := 0.0
@export_range(-1.0, 1.0, 0.01) var nose_tip_height := 0.0
@export_range(-1.0, 1.0, 0.01) var mouth_width := 0.0
@export_range(-1.0, 1.0, 0.01) var mouth_height := 0.0
@export_range(-1.0, 1.0, 0.01) var lip_volume := 0.0
@export_range(-1.0, 1.0, 0.01) var ear_size := 0.0

@export_group("Culori și stil")
@export var skin_tint := Color(0.73, 0.56, 0.45, 1.0)
@export var skin_profile: StringName = &""
@export var iris_tint := Color(0.28, 0.36, 0.30, 1.0)
@export var hair_tint := Color(0.16, 0.11, 0.08, 1.0)
@export var hairstyle_id: StringName = &""
@export_range(0.0, 1.0, 0.01) var hair_volume := 0.5
@export_range(0.0, 1.0, 0.01) var body_hair_density := 0.42
@export var clothes_id: StringName = &""
@export var jacket_tint := Color("#596978")
@export var trousers_tint := Color("#343d49")
@export var helmet_tint := Color("#e9d8b6")

@export_group("Anatomie adultă")
@export_range(-1.0, 1.0, 0.01) var anatomy_length := 0.0
@export_range(-1.0, 1.0, 0.01) var anatomy_width := 0.0

func height_m() -> float:
    return (1.70 if body_model_index() == 1 else 1.80) + signed_weight(stature) * 0.16

func body_model_index() -> int:
    return clampi(body_model, 0, 1)

static func signed_weight(value: float) -> float:
    return clampf(value, -1.0, 1.0) if is_finite(value) else 0.0
