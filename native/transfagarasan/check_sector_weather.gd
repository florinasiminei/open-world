extends SceneTree

const Weather := preload("res://native/transfagarasan/sector_weather.gd")
const Daylight := preload("res://native/transfagarasan/sector_daylight.gd")
const Preview := preload("res://native/transfagarasan/preview.gd")
const Precipitation := preload("res://native/transfagarasan/sector_precipitation.gd")

func _initialize() -> void:
    call_deferred("_verify")

func _check_astronomy() -> bool:
    var clock := Daylight.new()
    clock.local_seconds = Time.get_unix_time_from_datetime_string("2026-01-01T00:00:00")
    # USNO 2026 Earth seasons, converted from UTC to the displayed UTC+2.
    var references := ["2026-03-20T16:46:00", "2026-06-21T10:24:00",
        "2026-09-23T02:05:00", "2026-12-21T22:50:00"]
    var max_error := 0.0
    var lengths := PackedFloat64Array()
    for i in range(4):
        clock.next_season_event()
        if clock.season_index() != i:
            return false
        var error := absf(clock.local_seconds - Time.get_unix_time_from_datetime_string(references[i])) / 60.0
        max_error = maxf(max_error, error)
        lengths.append(2.0 * clock._hour_offset(45.6, 0.0))
    clock.local_seconds = Time.get_unix_time_from_datetime_string("2028-02-28T23:59:00")
    clock.set_hour(clock.hour + 0.25)
    var leap_day := clock.date_text() == "29.02.2028"
    clock.advance(clock.SECONDS_PER_DAY)
    var rollover := leap_day and clock.date_text() == "01.03.2028" and absf(clock.hour * 60 - 14.0) < 0.001
    print("Season events vs USNO: max %.1f min; daylight hours %s; leap day %s" % [max_error, lengths, rollover])
    return (max_error < 30.0 and absf(lengths[0] - 12.0) < 0.02 and absf(lengths[2] - 12.0) < 0.02
        and lengths[1] > 15.0 and lengths[3] < 9.0 and rollover)

func _check_replay(sector: Preview) -> bool:
    var state := sector.weather.snapshot()
    var remainder := sector.weather_step
    for i in range(60):
        sector._advance_weather(1.0 / 30.0)
    var expected := sector.weather.snapshot()
    var at := sector.nearest_station_m
    sector.weather.restore(state, at, sector._actor_position().y + sector.elevation_origin)
    sector.weather_step = remainder
    for i in range(288):
        sector._advance_weather(1.0 / 144.0)
    var matched := expected == sector.weather.snapshot()
    print("Weather state after two seconds at 30 and 144 FPS: ", matched)
    return matched

func _check_drive_save() -> bool:
    var session := preload("res://native/transfagarasan/drive_session.gd").new(
        "user://calendar-check-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()])
    var old := {"phase": 3.0, "remaining": 0.4, "elapsed": 12.0, "storm": 0.76, "wetness": 0.64,
        "snow_line_m": 250.0, "frost": 0.02, "snowpack": 0.31, "climate_year": 2026}
    var drive := {"hour": 23.5, "season": 3, "route_id": "dn7c_full", "anchor_m": 0.0, "vehicle": 0,
        "surface": 0, "position": Vector3.ZERO, "heading": Vector3.FORWARD, "weather": old}
    var valid := session.save_drive(drive) == OK
    var saved := session.load_state()
    var weather := Weather.new()
    weather.calendar.set_hour(saved.hour)
    weather.restore(saved.weather, 1000.0, 800.0)
    valid = valid and weather.calendar.date_text() == "01.01.2027" and weather.calendar.hour == 23.5
    valid = valid and weather.calendar.pending_days > 0 and is_equal_approx(weather.snowpack, old.snowpack)
    weather.advance(0.1, 1000.0, 800.0)
    drive.weather = weather.snapshot()
    valid = valid and session.save_drive(drive) == OK
    saved = session.load_state()
    var copy := Weather.new()
    copy.restore(saved.weather, 1000.0, 800.0)
    copy.advance(0.1, 1000.0, 800.0)
    weather.advance(0.1, 1000.0, 800.0)
    valid = valid and absf(copy.calendar.local_seconds - weather.calendar.local_seconds) < 0.001
    valid = valid and copy.cloud_travel.is_equal_approx(weather.cloud_travel) and is_equal_approx(copy.storm, weather.storm)
    DirAccess.remove_absolute(session.path)
    DirAccess.remove_absolute(session.path + ".bak")
    print("Legacy migration and saved weather continuation: ", valid)
    return valid

func _check_sky_pixels(sector: Preview) -> bool:
    if DisplayServer.get_name() == "headless":
        return true
    var view := SubViewport.new()
    view.size = Vector2i(128, 96)
    view.world_3d = sector.camera.get_world_3d()
    view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(view)
    var probe := Camera3D.new()
    probe.cull_mask = 0
    view.add_child(probe)
    probe.global_position = sector.camera.global_position
    probe.look_at(probe.global_position + Vector3.UP, Vector3.FORWARD)
    var levels := PackedFloat64Array()
    for hour: float in [12.0, 0.0]:
        sector.day_clock.set_hour(hour)
        sector._select_weather(Weather.Mode.CLEAR)
        for i in range(8):
            await RenderingServer.frame_post_draw
        var pixels := view.get_texture().get_image()
        pixels.resize(1, 1, Image.INTERPOLATE_LANCZOS)
        levels.append(pixels.get_pixel(0, 0).get_luminance())
    view.queue_free()
    print("Rendered sky luminance at noon and midnight: ", levels)
    return levels[0] > levels[1] + 0.1

func _verify() -> void:
    var astronomy_ok := _check_astronomy()
    var save_ok := _check_drive_save()
    var lowland := Weather.new()
    var alpine := Weather.new()
    lowland.mode = Weather.Mode.PRECIPITATION
    alpine.mode = Weather.Mode.PRECIPITATION
    lowland.reset(0, 115700.0, 450.0, 0.03)
    alpine.reset(0, 115700.0, 2050.0, 0.03)
    var elevation_ok := lowland.rain > 0.65 and alpine.snow > 0.65 and lowland.air_c - alpine.air_c > 10.0
    var automatic := Weather.new()
    automatic.reset(1, 115700.0, 700.0, 0.63)
    var auto_rain := 0.0
    var auto_clear := 1.0
    for i in range(7200):
        automatic.advance(1.0, 115700.0, 700.0, 0.63)
        auto_rain = maxf(auto_rain, automatic.rain)
        auto_clear = minf(auto_clear, automatic.rain)
    var auto_ok := auto_rain > 0.12 and auto_clear < 0.025
    lowland.wetness = 0.75
    lowland.mode = Weather.Mode.AUTOMATIC
    lowland.storm = 0.2
    lowland.advance(0.10, 0.0, 350.0, 0.65)
    var first_wet := lowland.wetness
    for i in range(120):
        lowland.advance(0.25, 0.0, 350.0, 0.65)
    var wet_ok := first_wet > 0.73 and lowland.wetness < first_wet - 0.20

    var sun := Daylight.new()
    var seasons := Weather.new(sun)
    sun.set_hour(12.0)
    seasons.reset(3, 115700.0, 1150.0, 0.40)
    var winter_noon := sun.solar_direction(45.6).y
    var initial_line := seasons.snow_line_m
    seasons.next_season()
    var no_jump := absf(seasons.phase - 3.0) < 0.01 and seasons.snow_line_m == initial_line
    var max_line_step := 0.0
    for i in range(1600):
        var old := seasons.snow_line_m
        seasons.advance(0.1, 115700.0, 1150.0, 0.40)
        max_line_step = maxf(max_line_step, absf(seasons.snow_line_m - old))
    var spring_noon := sun.solar_direction(45.6).y
    var season_ok := (no_jump and seasons.phase < 0.02 and seasons.snow_line_m > initial_line + 1050.0
        and max_line_step < 12.0 and spring_noon > winter_noon + 0.18)
    var restored := Weather.new()
    restored.restore(seasons.snapshot(), 115700.0, 1150.0, 0.40)
    var restore_ok := restored.snapshot() == seasons.snapshot()
    var month_probe := Weather.new()
    month_probe.mode = Weather.Mode.PRECIPITATION
    month_probe.reset(3, 115700.0, 1150.0, 0.18)
    var january_line := month_probe.snow_air_line_m
    month_probe.calendar.set_climate_phase(11.0 / 3.0, month_probe.climate_year)
    month_probe.set_mode(month_probe.mode, 115700.0, 1150.0, 0.18)
    var march_line := month_probe.snow_air_line_m
    var first_march := month_probe.snapshot()
    month_probe.calendar.set_climate_phase(month_probe.phase, month_probe.climate_year + 1)
    month_probe.set_mode(month_probe.mode, 115700.0, 1150.0, 0.18)
    var year_difference := absf(month_probe.snow_air_line_m - march_line)
    month_probe.restore(first_march, 115700.0, 1150.0, 0.18)
    var calendar_ok := march_line > january_line + 700.0 and year_difference > 35.0 \
        and is_equal_approx(month_probe.snow_air_line_m, march_line) and seasons.climate_year == Weather.FIRST_CLIMATE_YEAR + 1
    var low_snow := Weather.new()
    low_snow.mode = Weather.Mode.PRECIPITATION
    low_snow.reset(2, 0.0, 450.0, -0.15)
    low_snow.storm = 0.9
    low_snow.calendar.set_climate_phase(2.71, low_snow.climate_year)
    low_snow.snow_line_m = 1400.0
    for i in range(60):
        low_snow.advance(1.0, 0.0, 450.0, -0.15)
    var pack := low_snow.deposited_snow()
    low_snow.mode = Weather.Mode.CLEAR
    for i in range(55):
        low_snow.advance(1.0, 0.0, 450.0, -0.15)
    var persisted := low_snow.snow < 0.08 and low_snow.snowpack > pack.x * 0.90
    restored.restore(low_snow.snapshot(), 0.0, 450.0, -0.15)
    var pack_restored := restored.deposited_snow() == low_snow.deposited_snow()
    low_snow.calendar.set_climate_phase(1.0, low_snow.climate_year)
    for i in range(300):
        low_snow.advance(1.0, 0.0, 450.0, 0.65)
    var snowpack_ok := pack.x > 0.65 and pack.y < 435.0 and persisted and pack_restored and low_snow.snowpack < pack.x * 0.80
    var sector := Preview.new()
    root.add_child(sector)
    var deadline := Time.get_ticks_msec() + 90000
    while sector.event_button == null and Time.get_ticks_msec() < deadline:
        await process_frame
    for i in range(12):
        await physics_frame
    var replay_ok := false
    var paused_sky_ok := false
    var integration_ok := false
    var transition_ok := false
    if sector.registered_sector != null and sector.car != null:
        var span := sector.registered_sector.tunnels[0]
        sector.nearest_station_m = (span.x + span.y) * 0.5
        sector._advance_weather(0.1)
        integration_ok = sector.car.weather_exposure == 0.0 and sector.weather_shelter != null
        sector.nearest_station_m = span.x - 20.0
        sector._advance_weather(0.1)
        integration_ok = (integration_ok and sector.car.weather_exposure == 1.0
            and is_equal_approx(sector.car.wetness, sector.weather.wetness)
            and sector.active_pavement.get_shader_parameter("use_weather_shelter") == true)
        sector.season_options.select(3)
        sector.season_options.item_selected.emit(3)
        integration_ok = (integration_ok and sector.weather.season_index() == 3
            and sector.car.snow_line_local_m < sector._point(0.0).y
            and sector.active_pavement.get_shader_parameter("storm_snow") == sector.car.storm_snow)
        if sector.precipitation == null:
            sector.precipitation = Precipitation.new()
            sector.camera.get_parent().add_child(sector.precipitation)
        sector.set_process(false)
        sector.nearest_station_m = 0.0
        sector.weather_exposure = 1.0
        sector._set_paused(true)
        sector._select_weather(Weather.Mode.PRECIPITATION)
        var winter_particles := sector.precipitation._snow.visible and not sector.precipitation._rain.visible
        sector.weather.frost = 0.75
        sector.season_options.select(1)
        sector.season_options.item_selected.emit(1)
        var summer_particles := sector.precipitation._rain.visible and not sector.precipitation._snow.visible
        var no_flakes := sector.precipitation._snow.multimesh.visible_instance_count == 0
        var summer_material := float(sector.active_pavement.get_shader_parameter("rain_strength")) > 0.55
        transition_ok = winter_particles and summer_particles and no_flakes and summer_material and sector.car.road_frost == 0.0
        sector._select_weather(Weather.Mode.CLEAR)
        var clear_energy := sector.sector_sun.light_energy
        var fixed_time := sector.day_clock.local_seconds
        sector._select_weather(Weather.Mode.PRECIPITATION)
        paused_sky_ok = (fixed_time == sector.day_clock.local_seconds and sector.sector_sun.light_energy < clear_energy
            and is_equal_approx(sector.sector_sky.get_shader_parameter("storm"), sector.weather.storm))
        var previous_season := sector.weather.season_index()
        sector.event_button.pressed.emit()
        paused_sky_ok = paused_sky_ok and sector.weather.season_index() == (previous_season + 1) % 4
        sector._set_paused(false)
        paused_sky_ok = await _check_sky_pixels(sector) and paused_sky_ok
        replay_ok = _check_replay(sector)
        print("Sky, shadows and season event while paused: ", paused_sky_ok)
    print("Rain at 450 m and snow at 2050 m: %s · auto rain peak %.2f: %s · wet retention %.3f → %.3f: %s"
        % [elevation_ok, auto_rain, auto_ok, first_wet, lowland.wetness, wet_ok])
    print("Season rollover %s · snowline %.0f → %.0f m, max step %.2f m · state restore %s · route shelter %s"
        % [season_ok, initial_line, seasons.snow_line_m, max_line_step, restore_ok, integration_ok])
    print("Lowland snowfall at 450 m · snowpack %.2f below snow line %.0f m · persistence %s · save %s · melt %.2f"
        % [pack.x, pack.y, persisted, pack_restored, low_snow.snowpack])
    print("Paused season selector · winter snow switches to summer rain immediately: %s" % transition_ok)
    print("Atmospheric snow line · January %.0f m, March %.0f m, same month next year differs by %.0f m: %s"
        % [january_line, march_line, year_difference, calendar_ok])
    quit(0 if elevation_ok and auto_ok and wet_ok and season_ok and restore_ok and integration_ok
        and snowpack_ok and transition_ok and calendar_ok and astronomy_ok and save_ok and replay_ok and paused_sky_ok else 1)
