extends RefCounted

const SCHEMA_VERSION := 1
const SECTION := "journey"
const BASIS_TOLERANCE := 0.02

var path: String

func _init(save_path: String = "user://journey_v1.cfg") -> void:
    path = save_path

static func format_coordinate(direction: Vector3) -> String:
    if not direction.is_finite() or direction.is_zero_approx():
        return "—"
    var radial := direction.normalized()
    var horizontal := Vector2(radial.x, radial.z).length()
    var latitude := snappedf(rad_to_deg(atan2(radial.y, horizontal)), 0.0001)
    var longitude := 0.0 if horizontal < 0.000001 else snappedf(rad_to_deg(atan2(radial.x, -radial.z)), 0.0001)
    return "%.4f° %s · %.4f° %s" % [absf(latitude), "N" if latitude >= 0.0 else "S",
        absf(longitude), "E" if longitude >= 0.0 else "W"]

func load_state() -> Dictionary:
    return _latest(_read_slot(path), _read_slot(path + ".bak")).get("state", {})

func save_state(radial: Vector3, heading: Vector3, driving: bool, route_index: int,
        car_radial: Vector3, car_heading: Vector3, hour: float, weather_mode: int) -> Error:
    return _save({
        "radial": radial, "heading": heading, "driving": driving, "route_index": route_index,
        "car_radial": car_radial, "car_heading": car_heading, "hour": hour, "weather_mode": weather_mode,
    })

func _save(raw: Dictionary) -> Error:
    var state := _validate(raw)
    if state.is_empty():
        return ERR_INVALID_PARAMETER
    var primary := _read_slot(path)
    var alternate_path := path + ".bak"
    var alternate := _read_slot(alternate_path)
    if primary.get("future_version", false) or alternate.get("future_version", false):
        return ERR_FILE_UNRECOGNIZED
    var latest := _latest(primary, alternate)
    var sequence: int = latest.get("sequence", 0)
    if sequence == 9223372036854775807:
        return ERR_INVALID_DATA
    var destination: String = alternate_path if not primary.is_empty() and latest == primary else path
    var staged := "%s.%d.%d.tmp" % [destination, OS.get_process_id(), Time.get_ticks_usec()]
    var file := ConfigFile.new()
    file.set_value(SECTION, "version", SCHEMA_VERSION)
    file.set_value(SECTION, "sequence", sequence + 1)
    file.set_value(SECTION, "state", state)
    var error := file.save(staged)
    if error == OK:
        # The previous generation stays visible. On Windows, rename may remove its destination first.
        error = DirAccess.rename_absolute(staged, destination)
    if error != OK and FileAccess.file_exists(staged):
        DirAccess.remove_absolute(staged)
    return error

func _read_slot(filename: String) -> Dictionary:
    if not FileAccess.file_exists(filename):
        return {}
    var file := ConfigFile.new()
    if file.load(filename) != OK:
        return {}
    var version: Variant = file.get_value(SECTION, "version", 0)
    if not (version is int):
        return {}
    if version > SCHEMA_VERSION:
        return {"future_version": true}
    if version != SCHEMA_VERSION:
        return {}
    var sequence: Variant = file.get_value(SECTION, "sequence", 0)
    var raw_state: Variant = file.get_value(SECTION, "state", {})
    if not (sequence is int) or sequence <= 0 or not (raw_state is Dictionary):
        return {}
    var state := _validate(raw_state)
    return {} if state.is_empty() else {"sequence": sequence, "state": state}

func _latest(primary: Dictionary, alternate: Dictionary) -> Dictionary:
    if alternate.get("sequence", 0) > primary.get("sequence", 0):
        return alternate
    return primary

func _validate(raw: Dictionary) -> Dictionary:
    var a := _basis(raw.get("radial"), raw.get("heading"))
    var b := _basis(raw.get("car_radial"), raw.get("car_heading"))
    var driving: Variant = raw.get("driving")
    var route_index: Variant = raw.get("route_index")
    var hour: Variant = raw.get("hour")
    var weather_mode: Variant = raw.get("weather_mode")
    if a.is_empty() or b.is_empty() or not (driving is bool) or not (route_index is int) or route_index < 0:
        return {}
    if not (hour is float or hour is int) or not is_finite(hour) or hour < 0.0 or hour >= 24.0:
        return {}
    if not (weather_mode is int) or weather_mode < 0:
        return {}
    return {"radial": a[0], "heading": a[1], "driving": driving, "route_index": route_index,
        "car_radial": b[0], "car_heading": b[1], "hour": float(hour), "weather_mode": weather_mode}

func _basis(radial: Variant, heading: Variant) -> Array[Vector3]:
    if not (radial is Vector3) or not (heading is Vector3) or not radial.is_finite() or not heading.is_finite():
        return []
    if absf(radial.length_squared() - 1.0) > BASIS_TOLERANCE or absf(heading.length_squared() - 1.0) > BASIS_TOLERANCE:
        return []
    var normal: Vector3 = radial.normalized()
    var forward: Vector3 = heading.normalized()
    if absf(normal.dot(forward)) > BASIS_TOLERANCE:
        return []
    return [normal, forward.slide(normal).normalized()]
