extends "res://journey_state.gd"

const Weather := preload("res://native/transfagarasan/sector_weather.gd")

func _init(save_path: String = "user://dn7c_drive_v1.cfg") -> void:
    super(save_path)

func save_drive(state: Dictionary) -> Error:
    return _save(state)

func _validate(raw: Dictionary) -> Dictionary:
    var route_id: Variant = raw.get("route_id")
    var anchor: Variant = raw.get("anchor_m")
    var hour: Variant = raw.get("hour")
    var position: Variant = raw.get("position")
    var heading: Variant = raw.get("heading")
    var vehicle: Variant = raw.get("vehicle")
    var surface: Variant = raw.get("surface")
    var season: Variant = raw.get("season", 1)
    if not route_id is String or route_id.is_empty() or not _in_range(anchor, 0.0, 41000000.0) \
            or not _in_range(hour, 0.0, 24.0) or float(hour) == 24.0:
        return {}
    if not position is Vector3 or not position.is_finite() or not heading is Vector3 or not heading.is_finite():
        return {}
    if absf(heading.y) > 0.001 or absf(heading.length_squared() - 1.0) > BASIS_TOLERANCE:
        return {}
    if not vehicle is int or vehicle < 0 or not surface is int or surface < 0 or surface > 2 \
            or not season is int or season < 0 or season > 3:
        return {}
    var result := {"route_id": route_id, "anchor_m": float(anchor), "hour": float(hour), "position": position,
        "heading": heading.normalized(), "vehicle": vehicle, "surface": surface, "season": season}
    if _in_range(raw.get("weather_step"), 0.0, 0.1):
        result["weather_step"] = raw.weather_step
    var weather_mode: Variant = raw.get("weather_mode")
    if weather_mode is int and Weather.Mode.values().has(weather_mode):
        result["weather_mode"] = weather_mode
    var weather: Variant = raw.get("weather")
    if (weather is Dictionary and _valid_calendar(weather)
            and _in_range(weather.get("snow_line_m"), -250.0, 3300.0) and _in_range(weather.get("wetness"), 0.0, 1.0)
            and _in_range(weather.get("storm"), 0.0, 1.0) and _in_range(weather.get("frost"), 0.0, 1.0)
            and _in_range(weather.get("snowpack", 0.0), 0.0, 1.0)
            and _in_range(weather.get("snowpack_line_m", 4000.0), -250.0, 4000.0)):
        result["weather"] = weather
    return result

func _valid_calendar(weather: Dictionary) -> bool:
    if weather.has("local_seconds"):
        var travel: Variant = weather.get("cloud_travel")
        return (_in_range(weather.local_seconds, 0.0, 253402300799.0)
            and _in_range(weather.get("pending_days"), 0.0, 366.0)
            and _in_range(weather.get("front_offset"), -7200.0, 7200.0)
            and _in_range(weather.get("particle_seconds"), 0.0, 1.0e11)
            and travel is Vector3 and travel.is_finite())
    return (_in_range(weather.get("phase"), 0.0, 4.0)
        and _in_range(weather.get("remaining"), 0.0, 4.0) and _in_range(weather.get("elapsed"), 0.0, 7200.0)
        and weather.get("climate_year", Weather.FIRST_CLIMATE_YEAR) is int
        and _in_range(weather.get("climate_year", Weather.FIRST_CLIMATE_YEAR), 1970, 9998))

func _in_range(value: Variant, low: float, high: float) -> bool:
    return (value is float or value is int) and is_finite(value) and value >= low and value <= high
