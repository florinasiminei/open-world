extends Resource

enum Mode { BALANCED, PERFORMANCE, NATIVE }
enum Reflection { ADAPTIVE, ALWAYS, OFF }
enum AntiAlias { AUTOMATIC, SMAA, TAA, OFF }

const SETTINGS_PATH := "user://dn7c_graphics.cfg"
const BINDABLE := {"W": KEY_W, "A": KEY_A, "S": KEY_S, "D": KEY_D, "F": KEY_F, "B": KEY_B,
    "M": KEY_M, "V": KEY_V, "C": KEY_C, "R": KEY_R}
const RESERVED := [KEY_Q, KEY_E, KEY_X, KEY_T, KEY_Y, KEY_P]
const FIELDS := [
    &"mode", &"scale_override", &"window_mode", &"window_resolution", &"vsync_default", &"fps_limit",
    &"anti_alias", &"sun_shadows", &"shadow_override_m", &"reflection_mode", &"lake_twilight",
    &"weather_ambient_occlusion", &"indirect_light", &"screen_bounce", &"weather_bloom",
    &"world_fog", &"weather_particles", &"forest_quality", &"detailed_clouds",
    &"master_volume", &"camera_sensitivity", &"invert_camera_y", &"autosave", &"pause_on_focus_loss",
    &"show_minimap", &"show_fps", &"reduce_motion", &"bindings",
]

@export_range(0.5, 1.0, 0.01) var full_scale := 1.0
@export_range(0.5, 1.0, 0.01) var balanced_scale := 0.80
@export_range(0.5, 1.0, 0.01) var fast_scale := 0.70
@export var vsync_default := true
@export var sun_shadows := true
@export_range(0.0, 800.0, 1.0) var shadow_distance_m := 310.0
@export_enum("Off", "2x", "4x", "8x") var msaa := 0
@export var weather_reflections := true
@export var weather_volumetric_fog := true
@export var weather_ambient_occlusion := true
@export var weather_particles := true
@export var weather_bloom := true

var mode := Mode.BALANCED
var scale_override := 0.0
var window_mode := -1
var window_resolution := Vector2i.ZERO
var fps_limit := 0
var anti_alias := AntiAlias.AUTOMATIC
var reflection_mode := Reflection.ADAPTIVE
var shadow_override_m := 0.0
var lake_twilight := true
var indirect_light := true
var screen_bounce := true
var world_fog := true
var forest_quality := 0
var detailed_clouds := true
var master_volume := 1.0
var camera_sensitivity := 1.0
var invert_camera_y := false
var autosave := true
var pause_on_focus_loss := false
var show_minimap := true
var show_fps := false
var reduce_motion := false
var bindings := {}

func restore(path := SETTINGS_PATH) -> void:
    var file := ConfigFile.new()
    if file.load(path) != OK:
        return
    for field: StringName in FIELDS:
        var fallback: Variant = get(field)
        var value: Variant = file.get_value("render", field, fallback)
        if typeof(value) == typeof(fallback):
            set(field, value)
    if not Mode.values().has(mode):
        mode = Mode.BALANCED
    if not Reflection.values().has(reflection_mode):
        reflection_mode = Reflection.ADAPTIVE
    if not AntiAlias.values().has(anti_alias):
        anti_alias = AntiAlias.AUTOMATIC
    if window_mode not in [-1, 0, 3]:
        window_mode = -1
    if window_resolution.x < 640 or window_resolution.y < 360:
        window_resolution = Vector2i.ZERO
    scale_override = clampf(scale_override, 0.5, 1.0) if scale_override > 0.0 else 0.0
    shadow_override_m = clampf(shadow_override_m, 0.0, 450.0)
    fps_limit = clampi(fps_limit, 0, 360)
    forest_quality = clampi(forest_quality, 0, 3)
    master_volume = clampf(master_volume, 0.0, 1.0) if is_finite(master_volume) else 1.0
    camera_sensitivity = clampf(camera_sensitivity, 0.35, 2.0) if is_finite(camera_sensitivity) else 1.0
    var stored := bindings
    bindings = {}
    for action: String in BINDABLE:
        var stored_key: Variant = stored.get(action, 0)
        if stored_key is int and stored_key >= KEY_A and stored_key <= KEY_Z and stored_key not in RESERVED:
            bindings[action] = stored_key
    for action: String in bindings:
        if not can_bind(action, key(action)):
            bindings.clear()
            break

func key(action: String) -> Key:
    return int(bindings.get(action, BINDABLE[action])) as Key

func can_bind(action: String, candidate: Key) -> bool:
    if candidate < KEY_A or candidate > KEY_Z or candidate in RESERVED:
        return false
    for other: String in BINDABLE:
        if other != action and key(other) == candidate:
            return false
    return true

func save_settings(path := SETTINGS_PATH) -> Error:
    var file := ConfigFile.new()
    for field: StringName in FIELDS:
        file.set_value("render", field, get(field))
    return file.save(path)

func render_scale() -> float:
    if scale_override > 0.0:
        return scale_override
    match mode:
        Mode.NATIVE: return full_scale
        Mode.PERFORMANCE: return fast_scale
        _: return balanced_scale

func forest_distance_scale() -> float:
    if forest_quality > 0:
        return [0.50, 0.69, 1.0][forest_quality - 1]
    return 1.0 if mode == Mode.NATIVE else (0.50 if mode == Mode.PERFORMANCE else 0.69)
