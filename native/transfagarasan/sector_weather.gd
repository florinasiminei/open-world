extends RefCounted

const Calendar := preload("res://native/transfagarasan/sector_calendar.gd")

enum Mode { AUTOMATIC, CLEAR, PRECIPITATION }

const SEASON_NAMES := ["Primăvară", "Vară", "Toamnă", "Iarnă"]
# Calendar is anchored at April, July, October and January by the existing season selector.
const MONTHLY_SEA_LEVEL_C := [16.0, 21.0, 25.0, 27.0, 25.0, 19.0, 13.0, 5.0, 0.0, -2.0, -0.5, 6.0]
const MONTHLY_SNOW_LINES := [1660.0, 2250.0, 2760.0, 3070.0, 2990.0, 2570.0, 1920.0, 1050.0, 350.0, 75.0, 200.0, 940.0]
const FIRST_CLIMATE_YEAR := 2026
const PRECIPITATION_BIAS := [0.08, -0.02, 0.12, 0.06]
const FRONT_CYCLE_S := 7200.0
const FRONT_EPOCH := 1782918000.0 # 2026-07-01 15:00 on the local calendar

var calendar: Calendar
var phase: float:
    get: return calendar.climate_phase()
var climate_year: int:
    get: return calendar.climate_year()
var front_offset := 180.0
var cloud_travel := Vector3.ZERO
var particle_seconds := 0.0
# Explicit edits and restores invalidate skylight even in a paused frame.
var revision := 0
var humidity := 0.0
var storm := 0.2
var rain := 0.0
var snow := 0.0
var snow_air_line_m := 4000.0
var wetness := 0.0
var frost := 0.0
var snow_line_m := 3070.0
var snowpack := 0.0
var snowpack_line_m := 4000.0
var air_c := 15.0
var wind := Vector3.ZERO
var daylight := 0.8
var fog := 0.0
var cloud_high := Vector3.ZERO
var cloud_middle := Vector3.ZERO
var cloud_low := Vector4.ZERO
var cloud_growth := Vector2.ZERO
var cloud_cover := 0.0
var mode: int = Mode.AUTOMATIC
var _front := FastNoiseLite.new()

func _init(clock: Calendar = null) -> void:
    calendar = clock if clock != null else Calendar.new()
    _front.seed = 734219
    _front.frequency = 0.0024
    _front.fractal_octaves = 2

func reset(season: int, station_m: float, altitude_m: float, solar_height: float = NAN) -> void:
    calendar.set_climate_phase(float(season), climate_year)
    reset_at_date(station_m, altitude_m, solar_height)

func reset_at_date(station_m: float, altitude_m: float, solar_height: float = NAN) -> void:
    revision += 1
    snow_line_m = _monthly_value(MONTHLY_SNOW_LINES) + _year_anomaly() * 105.0
    snowpack = 0.0
    snowpack_line_m = 4000.0
    _sample(station_m, altitude_m, solar_height, 0.0, true)
    wetness = rain * 0.83
    frost = _freezing_fraction() * wetness

func set_mode(next_mode: int, station_m: float, altitude_m: float, solar_height: float = NAN) -> void:
    revision += 1
    mode = next_mode
    _sample(station_m, altitude_m, solar_height, 0.0, true)

func next_season() -> void:
    calendar.next_season()

func season_name() -> String:
    return SEASON_NAMES[season_index()]

func season_index() -> int:
    return calendar.season_index()

func deposited_snow(datum: float = 0.0) -> Vector2:
    return Vector2(snowpack, snowpack_line_m - datum)

func direct_transmission() -> float:
    return lerpf(1.0, 0.22, cloud_cover * storm)

func foliage() -> float:
    return exp(-1.72 * pow(angle_difference(TAU * phase / 4.0, TAU * 2.13 / 4.0), 2.0))

func spring_bloom() -> float:
    return exp(-2.2 * pow(angle_difference(TAU * phase / 4.0, TAU * 0.20 / 4.0), 2.0))

func autumn_litter() -> float:
    return exp(-1.45 * pow(angle_difference(TAU * phase / 4.0, TAU * 2.34 / 4.0), 2.0))

func summer_dryness() -> float:
    return _season_value([0.06, 0.81, 0.21, 0.0]) * (1.0 - 0.64 * wetness)

func plant_dormancy() -> float:
    return _season_value([0.06, 0.0, 0.27, 1.0])

func summer_heat() -> float:
    var summer := exp(-2.0 * pow(angle_difference(TAU * phase / 4.0, TAU / 4.0), 2.0))
    var surface_c := air_c + 22.0 * daylight * (1.0 - storm) - wetness * 12.0
    return summer * smoothstep(25.0, 40.0, surface_c) * (1.0 - smoothstep(0.0, 0.18, rain))

func advance(seconds: float, station_m: float, altitude_m: float, solar_height: float = NAN) -> void:
    calendar.advance(seconds)
    _sample(station_m, altitude_m, solar_height, seconds, false)
    cloud_travel += wind * seconds
    particle_seconds += seconds

func _sample(station_m: float, altitude_m: float, solar_height: float, dt: float, immediate: bool) -> void:
    if is_nan(solar_height):
        solar_height = calendar.solar_direction(calendar.latitude).y
    var front_time := (calendar.local_seconds - FRONT_EPOCH) * Calendar.SECONDS_PER_DAY / Calendar.DAY + front_offset
    var angle := fposmod(front_time, FRONT_CYCLE_S) * TAU / FRONT_CYCLE_S
    var front := _front.get_noise_3d(station_m * 0.065, cos(angle) * 820.0, sin(angle) * 820.0)
    var region := (0.56 * sin(angle * 5.0 + station_m * 0.00019)
        + 0.27 * sin(angle * 13.0 - station_m * 0.00032 + 1.7))
    # Synoptic systems vary across successive cycles as well as along the road.
    var synoptic := _front.get_noise_2d(station_m * 0.027, front_time * 0.12)
    var anomaly := _year_anomaly()
    var local_cloud := clampf(0.43 + 0.59 * front + 0.54 * region + _season_value(PRECIPITATION_BIAS)
        + 0.28 * synoptic - 0.024 * anomaly, 0.02, 0.99)
    match mode:
        Mode.CLEAR: local_cloud = minf(local_cloud, 0.10)
        Mode.PRECIPITATION: local_cloud = maxf(local_cloud, 0.84)
    var cloud_weight := 1.0 if immediate else _response(dt, 7.0)
    storm = lerpf(storm, local_cloud, cloud_weight)
    daylight = smoothstep(-0.15, 0.42, solar_height)
    cloud_cover = smoothstep(0.08, 0.76, storm)
    var sunlight := maxf(0.0, solar_height) * direct_transmission() * calendar.irradiance_scale
    humidity = clampf(0.48 + 0.42 * storm + 0.08 * synoptic + 0.11 * (1.0 - daylight), 0.25, 1.0)
    var sea_level_c := _monthly_value(MONTHLY_SEA_LEVEL_C) + anomaly + 4.0 * (daylight - 0.65) + 3.0 * (sunlight - 0.4) - 2.5 * (storm - 0.30)
    air_c = sea_level_c - altitude_m * 0.0065
    snow_air_line_m = (sea_level_c - 2.4) / 0.0065
    var precipitation := smoothstep(0.53, 0.88, storm)
    var as_snow := 1.0 - smoothstep(-0.7, 2.4, air_c)
    rain = precipitation * (1.0 - as_snow)
    snow = precipitation * as_snow
    _update_snowpack(altitude_m, dt)
    var line_goal := _monthly_value(MONTHLY_SNOW_LINES) + anomaly * 105.0 - 180.0 * precipitation
    var old_line := snow_line_m
    snow_line_m = lerpf(old_line, line_goal, _response(dt, 32.0 if line_goal > old_line else 20.0))
    var melt := smoothstep(0.2, 5.0, air_c) * exp(-absf(snow_line_m - altitude_m) / 190.0)
    melt *= maxf(0.0, snow_line_m - old_line) / maxf(dt, 0.001) * 0.017
    var incoming := 0.10 * rain + melt
    var drying := (0.008 + 0.023 * sunlight + 0.012 * (1.0 - humidity) + 0.009 * smoothstep(1.0, 13.0, air_c)) * (1.0 - rain * 0.86)
    var rate := incoming + drying
    wetness = lerpf(wetness, incoming / rate, _response(dt, 1.0 / rate))
    var freezing := _freezing_fraction() * wetness
    frost = lerpf(frost, freezing, _response(dt, 10.0 if freezing > frost else 22.0))
    var mist := smoothstep(0.72, 0.96, humidity) * (1.0 - 0.45 * daylight)
    var bank := 0.5 + 0.5 * sin(station_m * 0.00067 + angle * 9.0)
    fog = clampf(mist * (0.35 + 0.55 * bank) + precipitation * 0.35, 0.0, 1.0)
    _sample_clouds(angle, station_m, bank, precipitation)
    var gust := sin(angle * 183.0) * 1.7 + sin(angle * 601.0) * 0.45
    var heading := -0.55 + 0.7 * front + 0.24 * sin(angle * 3.0)
    wind = Vector3(cos(heading), 0.0, sin(heading)) * maxf(0.45, lerpf(1.7, 12.0, storm * storm) + gust)

func _freezing_fraction() -> float:
    return 1.0 - smoothstep(-2.2, 0.7, air_c)

func _update_snowpack(altitude_m: float, dt: float) -> void:
    if dt <= 0.0:
        return
    var settle := snow * (1.0 - smoothstep(0.65, 2.4, air_c))
    var melt_rate := (0.0014 + rain * 0.016) * smoothstep(-0.2, 8.0, air_c)
    if settle > 0.005:
        var new_line := clampf(altitude_m + (air_c - 1.15) / 0.0065, -250.0, 4000.0)
        if snowpack < 0.005:
            snowpack_line_m = new_line
        elif new_line < snowpack_line_m:
            snowpack_line_m = lerpf(snowpack_line_m, new_line, _response(dt, 9.0))
    snowpack = clampf(snowpack + (settle * (1.0 - snowpack) / 18.0 - snowpack * melt_rate) * dt, 0.0, 1.0)

func _sample_clouds(angle: float, station_m: float, bank: float, precipitation: float) -> void:
    var upper_air := 0.5 + 0.5 * _front.get_noise_3d(station_m * 0.017 + 210.0, cos(angle) * 367.0, sin(angle) * 367.0)
    var sunny := 1.0 - smoothstep(0.50, 0.86, storm)
    var cap := smoothstep(0.26, 0.6, storm) * sunny
    var convective := smoothstep(0.10, 0.88, daylight) * smoothstep(2.0, 21.0, air_c)
    var thunder := smoothstep(0.56, 0.91, storm) * smoothstep(0.10, 0.68, convective * (0.56 + bank * 0.54))
    var stratiform := precipitation * (1.0 - thunder * 0.88)
    var sheet := smoothstep(0.39, 0.72, storm)
    cloud_growth = Vector2(angle * 61.0, angle * 101.0)
    var available := smoothstep(0.10, 0.35, storm)
    # WMO order within the high, middle and low altitude bands.
    cloud_high = Vector3(available * sunny * lerpf(0.10, 0.92, upper_air),
        cap * lerpf(0.13, 0.76, bank), sheet * (1.0 - precipitation * 0.65) * 0.78)
    cloud_middle = Vector3(cap * lerpf(0.34, 1.0, upper_air), sheet * (1.0 - thunder * 0.63) * 0.83, stratiform)
    cloud_low = Vector4(cap * lerpf(0.38, 0.97, bank),
        fog * (1.0 - thunder * 0.68) * (1.0 - daylight * 0.38),
        sunny * lerpf(0.16, 0.94, convective) * smoothstep(0.15, 0.48, storm), thunder)

func snapshot() -> Dictionary:
    return {"local_seconds": calendar.local_seconds, "pending_days": calendar.pending_days,
        "cloud_travel": cloud_travel, "front_offset": front_offset, "particle_seconds": particle_seconds, "storm": storm,
        "wetness": wetness, "frost": frost, "snow_line_m": snow_line_m,
        "snowpack": snowpack, "snowpack_line_m": snowpack_line_m}

func restore(state: Dictionary, station_m: float, altitude_m: float, solar_height: float = NAN) -> void:
    if state.has("local_seconds"):
        calendar.local_seconds = state.local_seconds
        calendar.pending_days = state.pending_days
        cloud_travel = state.cloud_travel
        front_offset = state.front_offset
        particle_seconds = state.particle_seconds
    else:
        var year: int = state.get("climate_year", FIRST_CLIMATE_YEAR)
        calendar.set_climate_phase(state.phase, year)
        var target_day := calendar._phase_midnight(state.phase + state.remaining, year)
        calendar.pending_days = maxf(0.0, floorf(target_day / Calendar.DAY) - floorf(calendar.local_seconds / Calendar.DAY))
        var front_time := (calendar.local_seconds - FRONT_EPOCH) * Calendar.SECONDS_PER_DAY / Calendar.DAY
        front_offset = state.elapsed - fposmod(front_time, FRONT_CYCLE_S)
        cloud_travel = Vector3.ZERO
        particle_seconds = 0.0
    revision += 1
    storm = state.storm
    wetness = state.wetness
    frost = state.frost
    snow_line_m = state.snow_line_m
    snowpack = state.get("snowpack", 0.0)
    snowpack_line_m = state.get("snowpack_line_m", 4000.0)
    _sample(station_m, altitude_m, solar_height, 0.0, false)

func _season_value(values: Array) -> float:
    var base := floori(phase)
    return lerpf(values[posmod(base, 4)], values[posmod(base + 1, 4)], smoothstep(0.0, 1.0, phase - base))

func _monthly_value(values: Array) -> float:
    var month := phase * 3.0
    var index := floori(month)
    return lerpf(values[posmod(index, 12)], values[posmod(index + 1, 12)], smoothstep(0.0, 1.0, month - index))

func _year_anomaly() -> float:
    var year_offset := float(climate_year - FIRST_CLIMATE_YEAR)
    var current := sin(year_offset * 2.47) * 1.8
    var following := sin((year_offset + 1.0) * 2.47) * 1.8
    return lerpf(current, following, smoothstep(0.0, 4.0, phase))

static func _response(dt: float, time_constant: float) -> float:
    return 1.0 - exp(-dt / time_constant)
