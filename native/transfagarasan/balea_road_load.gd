extends RefCounted

const STANDARD_DENSITY_KG_M3 := 1.225

static func air_density(elevation_m: float, air_c: float) -> float:
    var altitude := clampf(elevation_m, -450.0, 9000.0)
    var pressure_pa := 101325.0 * pow(1.0 - altitude * 0.0000225577, 5.2559)
    return pressure_pa / (287.05 * clampf(air_c + 273.15, 215.0, 330.0))

static func drag(relative_air: Vector3, drag_area_m2: float, density: float) -> Vector3:
    return -relative_air * (0.5 * density * drag_area_m2 * relative_air.length())

static func rolling(forward_speed: float, load_n: float, coefficient: float) -> float:
    return maxf(0.0, load_n) * coefficient * clampf(forward_speed / 0.48, -1.0, 1.0)
