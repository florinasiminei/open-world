extends "res://native/transfagarasan/sector_calendar.gd"

const Weather := preload("res://native/transfagarasan/sector_weather.gd")
var needs_headlights := false
var moonlight := 0.0
var reference_sun := Vector3.ZERO
var _last_sky_minute := -1
var _last_sky_revision := -1
var _last_reference_sun := Vector3.ZERO

func apply(latitude: float, weather: Weather, altitude_m: float, sun: DirectionalLight3D, sky: ShaderMaterial,
        environment: Environment, render_seconds: float = 0.0) -> bool:
    var storm := weather.storm
    var direction := solar_direction(latitude, render_seconds) if reference_sun == Vector3.ZERO else reference_sun
    var twilight := smoothstep(-0.20, -0.02, direction.y) * (1.0 - smoothstep(0.075, 0.34, direction.y))
    var dawn := direction.x > 0.0 if reference_sun != Vector3.ZERO else hour < solar_noon()
    var horizon_light := Color("#ffc593") if dawn else Color("#ffab72")
    var changed_headlights := needs_headlights != (direction.y < 0.10)
    needs_headlights = direction.y < 0.10
    # Move the shadow caster every rendered frame. The sky's radiance stays
    # on its own cadence so small rotations do not restart its cubemap update.
    sun.basis = Basis.looking_at(-direction, Vector3.FORWARD if absf(direction.y) > 0.995 else Vector3.UP)
    var grazing_light := smoothstep(-0.015, 0.028, direction.y) * (1.0 - smoothstep(0.085, 0.24, direction.y))
    sun.light_energy = (1.86 * smoothstep(-0.012, 0.25, direction.y) + grazing_light * 0.73) * weather.direct_transmission() * irradiance_scale
    sun.light_color = Color("#fff3df").lerp(horizon_light, twilight * 0.96)
    sun.visible = sun.light_energy > 0.003
    sun.shadow_opacity = lerpf(0.97, 0.76, storm) * smoothstep(-0.012, 0.061, direction.y)
    var minute := floori(local_seconds / 60.0)
    if minute == _last_sky_minute and _last_sky_revision == weather.revision and _last_reference_sun == reference_sun:
        return changed_headlights
    _last_sky_minute = minute
    _last_sky_revision = weather.revision
    _last_reference_sun = reference_sun
    var daylight := smoothstep(-0.16, 0.25, direction.y)
    var equatorial := equatorial_basis()
    var moon := moon_direction(equatorial)
    moonlight = (0.5 - 0.5 * moon.dot(direction)) * smoothstep(0.0, 0.45, moon.y) * weather.direct_transmission()
    sky.set_shader_parameter("equatorial_from_world", equatorial.transposed())
    sky.set_shader_parameter("moon_direction", moon)
    sky.set_shader_parameter("sunlight", direction)
    sky.set_shader_parameter("cloud_travel", weather.cloud_travel)
    sky.set_shader_parameter("storm", storm)
    sky.set_shader_parameter("cloud_profile", true)
    sky.set_shader_parameter("cloud_high", weather.cloud_high)
    sky.set_shader_parameter("cloud_middle", weather.cloud_middle)
    sky.set_shader_parameter("cloud_low", weather.cloud_low)
    sky.set_shader_parameter("cloud_growth", weather.cloud_growth)
    sky.set_shader_parameter("cloud_cover", weather.cloud_cover)
    sky.set_shader_parameter("cloud_observer_altitude_m", altitude_m)
    sky.set_shader_parameter("morning_mix", 1.0 if dawn else 0.0)
    var sky_weight := smoothstep(-0.15, 0.10, direction.y)
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY if sky_weight > 0.001 else Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_sky_contribution = sky_weight * lerpf(0.31, 0.47, storm)
    var day_fill := Color("#bccde5").lerp(Color("#c3aad0") if dawn else Color("#dfb4c3"), twilight * 0.45)
    environment.ambient_light_color = Color("#95a6da").lerp(day_fill, daylight)
    environment.ambient_light_energy = lerpf(0.19 + 0.07 * moonlight, lerpf(0.36, 0.51, storm), daylight)
    environment.tonemap_exposure = lerpf(0.94, 1.10, daylight) + twilight * 0.09
    var fog_day := Color("#bdcbd1").lerp(Color("#a7b3bd"), storm)
    var fog_twilight := Color("#d5aeb5") if dawn else Color("#d6a18b")
    environment.fog_light_color = Color("#172338").lerp(fog_day, daylight).lerp(fog_twilight, twilight * lerpf(0.54, 0.24, storm))
    return true
