extends Resource

enum Surface { ASPHALT, CONCRETE, GRAVEL, SOIL, MUD, SNOW }
const COLLIDER_TAG := &"balea_surface"

# X is the dry/firm peak, Y its retained fraction at full saturation.
@export var asphalt := Vector2(1.16,0.80)
@export var concrete := Vector2(1.07,0.79)
@export var gravel := Vector2(0.64,0.72)
@export var soil := Vector2(0.57,0.63)
@export var mud := Vector2(0.43,0.57)
@export var snow := Vector2(0.31,0.69)

func rolling_multiplier(material: int) -> float:
    match material:
        Surface.CONCRETE: return 0.96
        Surface.GRAVEL: return 1.65
        Surface.SOIL: return 2.25
        Surface.MUD: return 4.10
        Surface.SNOW: return 2.70
        _: return 1.0

func coefficient(material: int, wetness: float, standing_depth: float, speed: float,
        load: float, nominal_load: float, water_onset_mps: float = 19.0, max_water_loss: float = 0.25) -> float:
    var response := _response(material)
    var load_factor := clampf(pow(maxf(load, 250.0) / maxf(1.0, nominal_load), -0.085), 0.86, 1.08)
    var wet_grip := response.x*lerpf(1.0,response.y,clampf(wetness,0.0,1.0))
    var pooled_depth := smoothstep(0.002,0.030,standing_depth)
    var onset := maxf(water_onset_mps, 1.0)
    var dynamic_loss := clampf(max_water_loss, 0.0, 0.90) * lerpf(0.20, 1.0,
        smoothstep(0.64 * onset, 1.48 * onset, absf(speed)))
    return wet_grip * load_factor * (1.0 - pooled_depth * dynamic_loss)

func _response(material: int) -> Vector2:
    match material:
        Surface.ASPHALT: return asphalt
        Surface.CONCRETE: return concrete
        Surface.GRAVEL: return gravel
        Surface.MUD: return mud
        Surface.SNOW: return snow
        _: return soil
