extends RefCounted

const TREAD_HEAT_CAPACITY_J_K := 8800.0
const WEAR_ENERGY_SCALE_J := 3.8e8

var temperature_c := 15.0
var wear := 0.0
var distance_m := 0.0
var _initialized := false

func grip_scale(ambient_c: float, wetness: float, standing_depth_m: float) -> float:
    var tread_c := temperature_c if _initialized else ambient_c
    var cold_loss := 0.11 * (1.0 - smoothstep(-18.0, 20.0, tread_c))
    var heat_loss := 0.16 * smoothstep(85.0, 135.0, tread_c)
    var wet_penalty := maxf(smoothstep(0.20, 1.0, wetness), smoothstep(0.001, 0.008, standing_depth_m))
    var worn := smoothstep(0.18, 1.0, wear)
    return (1.0 - cold_loss - heat_loss) * (1.0 - worn * lerpf(0.045, 0.26, wet_penalty))

func advance(dt: float, ambient_c: float, speed: float, contact_load: float,
        slip_power_w: float, wetness: float) -> void:
    if not _initialized:
        temperature_c = ambient_c
        _initialized = true
    var rolling_power := 0.011*contact_load*speed
    var heat_input := 0.41*rolling_power + 0.57*maxf(0.0,slip_power_w)
    var cooling_w_k := 13.0+1.12*speed+27.0*wetness
    var equilibrium := ambient_c+heat_input/cooling_w_k
    temperature_c = lerpf(temperature_c,equilibrium,
        1.0-exp(-dt*cooling_w_k/TREAD_HEAT_CAPACITY_J_K))
    wear = minf(1.0,wear+(rolling_power+2.7*maxf(0.0,slip_power_w))*dt/WEAR_ENERGY_SCALE_J)
    if contact_load>0.0:
        distance_m += speed*dt
