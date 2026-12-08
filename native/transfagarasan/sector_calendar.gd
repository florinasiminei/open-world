extends RefCounted

# Romanian standard time (UTC+2) throughout the simulation. The epoch value
# encodes the displayed Gregorian date, independently of the host time zone.
const UTC_OFFSET_H := 2.0
const SECONDS_PER_DAY := 2700.0
const DAY := 86400.0
const START_DATE := "2026-07-01T15:00:00"
const EVENTS := ["Echinocțiu de primăvară", "Solstițiu de vară", "Echinocțiu de toamnă", "Solstițiu de iarnă"]

var local_seconds := float(Time.get_unix_time_from_datetime_string(START_DATE))
var pending_days := 0.0
var latitude := 45.6
var longitude := 24.6
var grid_meridian := 27.0
var hour: float:
    get: return fposmod(local_seconds, DAY) / 3600.0
var _solar_stamp := -INF
var _ecliptic := 0.0
var _declination := 0.0
var _equation_h := 0.0
var irradiance_scale := 1.0
var _date_day := -1
var _date: Dictionary
var _month_days := 31

func advance(seconds: float) -> void:
    # Y advances whole dates while preserving the time of day and horizon.
    var left := pending_days * exp(-seconds / 17.0)
    var skipped := roundi(pending_days) - roundi(left)
    pending_days = left if left >= 0.5 else 0.0
    local_seconds += seconds * DAY / SECONDS_PER_DAY + skipped * DAY

func set_hour(value: float) -> void:
    local_seconds = floorf(local_seconds / DAY) * DAY + value * 3600.0

func _update_date() -> void:
    var today := floori(local_seconds / DAY)
    if today == _date_day:
        return
    _date_day = today
    _date = Time.get_date_dict_from_unix_time(floori(local_seconds))
    _month_days = _days_in_month(_date.year, _date.month)

static func _days_in_month(year: int, month: int) -> int:
    if month == 2:
        return 29 if year % 4 == 0 and (year % 100 != 0 or year % 400 == 0) else 28
    return 30 if month in [4, 6, 9, 11] else 31

func climate_year() -> int:
    _update_date()
    return int(_date.year) - int(_date.month < 4)

func climate_phase() -> float:
    _update_date()
    return (posmod(int(_date.month) - 4, 12) + (_date.day - 1 + hour / 24.0) / _month_days) / 3.0

func _phase_midnight(phase: float, year: int) -> int:
    var months := phase * 3.0 + 3.0
    var index := floori(months)
    year += floori(index / 12.0)
    var month := posmod(index, 12) + 1
    var day := 1 + floori((months - index) * _days_in_month(year, month))
    return Time.get_unix_time_from_datetime_dict({"year": year, "month": month, "day": day})

func set_climate_phase(phase: float, year: int) -> void:
    local_seconds = _phase_midnight(phase, year) + hour * 3600.0
    pending_days = 0.0

func next_season() -> void:
    var quarter := floorf(climate_phase()) + 1.0
    var year := climate_year()
    var target := _phase_midnight(quarter, year)
    var today := floori(local_seconds / DAY)
    while target / int(DAY) <= today + roundi(pending_days):
        quarter += 1.0
        target = _phase_midnight(quarter, year)
    pending_days = minf(366.0, target / DAY - today)

# Approximate apparent solar coordinates from the U.S. Naval Observatory.
# https://aa.usno.navy.mil/faq/sun_approx
func _update_solar() -> void:
    if local_seconds == _solar_stamp:
        return
    _solar_stamp = local_seconds
    var days := (local_seconds - UTC_OFFSET_H * 3600.0) / DAY - 10957.5
    var anomaly := deg_to_rad(fposmod(357.529 + 0.98560028 * days, 360.0))
    var mean_lon := deg_to_rad(fposmod(280.459 + 0.98564736 * days, 360.0))
    _ecliptic = fposmod(mean_lon + deg_to_rad(1.915 * sin(anomaly) + 0.020 * sin(2.0 * anomaly)), TAU)
    var tilt := deg_to_rad(23.439 - 0.00000036 * days)
    _declination = asin(sin(tilt) * sin(_ecliptic))
    var ra := atan2(cos(tilt) * sin(_ecliptic), cos(_ecliptic))
    _equation_h = angle_difference(ra, mean_lon) * 24.0 / TAU
    var distance := 1.00014 - 0.01671 * cos(anomaly) - 0.00014 * cos(2.0 * anomaly)
    irradiance_scale = 1.0 / (distance * distance)

func season_index() -> int:
    _update_solar()
    return floori(_ecliptic / (PI * 0.5))

func next_season_event() -> void:
    # Bracket the first quarter crossing, including the wrap at the March equinox.
    var current := season_index()
    var low := local_seconds
    var high := low + 96.0 * DAY
    for i in range(32):
        local_seconds = (low + high) * 0.5
        if season_index() == current:
            low = local_seconds
        else:
            high = local_seconds
    local_seconds = high + 0.01
    pending_days = 0.0

func solar_noon() -> float:
    _update_solar()
    return 12.0 + UTC_OFFSET_H - longitude / 15.0 - _equation_h

func solar_direction(lat_deg: float, render_seconds: float = 0.0) -> Vector3:
    var angle := (hour + render_seconds * 24.0 / SECONDS_PER_DAY - solar_noon()) * TAU / 24.0
    return _horizontal(lat_deg, angle, _declination)

func _horizontal(lat_deg: float, angle: float, declination: float) -> Vector3:
    var lat := deg_to_rad(lat_deg)
    var east := -cos(declination) * sin(angle)
    var meridian := cos(declination) * cos(angle)
    var up := sin(lat) * sin(declination) + cos(lat) * meridian
    var south := sin(lat) * meridian - cos(lat) * sin(declination)
    var convergence := atan(tan(deg_to_rad(longitude - grid_meridian)) * sin(lat))
    return Vector3(east, up, south).rotated(Vector3.UP, convergence).normalized()

func equatorial_basis() -> Basis:
    var days := (local_seconds - UTC_OFFSET_H * 3600.0) / DAY - 10957.5
    var sidereal := deg_to_rad(fposmod(280.4606 + 360.98564737 * days + longitude, 360.0))
    return Basis(_horizontal(latitude, sidereal, 0.0), _horizontal(latitude, sidereal - PI / 2.0, 0.0),
        _horizontal(latitude, sidereal, PI / 2.0))

func moon_direction(equatorial: Basis) -> Vector3:
    # Leading periodic terms of lunar longitude, latitude and distance.
    var days := (local_seconds - UTC_OFFSET_H * 3600.0) / DAY - 10957.5
    var anomaly := deg_to_rad(134.963 + 13.064993 * days)
    var lon := deg_to_rad(218.316 + 13.176396 * days + 6.289 * sin(anomaly))
    var lat := deg_to_rad(5.128 * sin(deg_to_rad(93.272 + 13.229350 * days)))
    var distance_km := 385001.0 - 20905.0 * cos(anomaly)
    var ecliptic := Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
    var geocentric := equatorial * ecliptic.rotated(Vector3.RIGHT, deg_to_rad(23.439))
    return (geocentric * distance_km - Vector3.UP * 6371.0).normalized()

func _hour_offset(lat_deg: float, elevation: float) -> float:
    _update_solar()
    var lat := deg_to_rad(lat_deg)
    var target := (sin(deg_to_rad(elevation)) - sin(lat) * sin(_declination)) / maxf(0.000001, cos(lat) * cos(_declination))
    return acos(clampf(target, -1.0, 1.0)) * 24.0 / TAU

func next_solar_phase(lat_deg: float) -> void:
    var noon := solar_noon()
    var offset := _hour_offset(lat_deg, -0.833)
    for target: float in [noon - offset, noon, noon + offset, 23.0]:
        if target > hour + 0.12:
            set_hour(target)
            return
    set_hour(24.0)
    set_hour(solar_noon() - _hour_offset(lat_deg, -0.833))

func clock_text() -> String:
    var minute := floori(hour * 60.0)
    return "%02d:%02d" % [minute / 60, minute % 60]

func date_text() -> String:
    _update_date()
    return "%02d.%02d.%04d" % [_date.day, _date.month, _date.year]
