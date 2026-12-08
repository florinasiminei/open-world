extends Node3D

const WeatherSky := preload("res://weather_sky.gd")
const SUNLIGHT := Vector3(-0.49, 0.57, -0.66)
const SUN_AFTERNOON_TANGENT := Vector3(-0.74, -0.58, 0.10)
const REFERENCE_HOUR := 15.0
const TRADE_WIND := Vector3(0.68, 0.08, -0.73)
const DRY_FOG := Color("#aabecb")
const WET_FOG := Color("#8f9ea8")
const NIGHT_FOG := Color("#354265")
const DROP_COUNT := 1500
const SPRAY_COUNT := 174

var environment: Environment
var sky_material: ShaderMaterial
var mist_material: ShaderMaterial
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var rain: MultiMeshInstance3D
var rain_material: ShaderMaterial
var spray: MultiMeshInstance3D
var spray_material: ShaderMaterial
var settings: Resource
var forward_plus := false
var fast_mode := false
var elapsed := 0.2
var cached_storm := -1.0
var fog_storm := -1.0
var fog_sun_height := -2.0
var cached_solar_step := -1.0
var cached_sky_step := -1.0
var solar_direction := SUNLIGHT.normalized()
var mist_radius := -1.0
var cached_up := Vector3.UP
var requested_ssr := false
var spray_level := 0.0
var hour := REFERENCE_HOUR
var wind_speed_mps := 1.8
var wind_clock := 0.0
var wind_travel := Vector3.ZERO
var cloud_elapsed := 0.0
var wind_vector := Vector3(1.2, 0.0, -1.3)

func setup(_world: Node3D, graphics: Resource) -> void:
    settings = graphics
    forward_plus = RenderingServer.get_current_rendering_method() == "forward_plus"
    environment = Environment.new()
    environment.background_mode = Environment.BG_SKY
    environment.sky = _create_sky()
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color = Color("#c4d2e8")
    environment.ambient_light_energy = 0.58
    environment.ambient_light_sky_contribution = 0.24
    environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    environment.fog_enabled = true
    environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
    environment.fog_light_color = DRY_FOG
    environment.fog_density = 0.00043
    environment.fog_sky_affect = 0.08
    environment.fog_light_energy = 0.87
    if forward_plus:
        environment.tonemap_mode = Environment.TONE_MAPPER_AGX
        environment.tonemap_exposure = 1.07
        environment.fog_aerial_perspective = 0.17
        environment.ssr_max_steps = 36
        environment.ssr_fade_in = 0.12
        environment.ssr_fade_out = 1.2
        environment.ssr_depth_tolerance = 0.28
        environment.ssao_radius = 1.45
        environment.ssao_intensity = 0.78
        environment.ssao_power = 1.17
        environment.ssao_detail = 0.44
        environment.volumetric_fog_density = 0.0
        environment.volumetric_fog_length = 106.0
        environment.volumetric_fog_detail_spread = 1.28
        environment.volumetric_fog_temporal_reprojection_amount = 0.78
        environment.volumetric_fog_sky_affect = 0.55
        environment.volumetric_fog_ambient_inject = 0.12
        environment.volumetric_fog_gi_inject = 0.0
        environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
        environment.glow_intensity = 0.30
        environment.glow_bloom = 0.05
        environment.glow_hdr_threshold = 1.1
        environment.glow_hdr_scale = 1.0
    var world_env := WorldEnvironment.new()
    world_env.environment = environment
    add_child(world_env)
    _create_lights()
    if forward_plus and _option(&"weather_volumetric_fog"):
        _create_mist()
    if _option(&"weather_particles"):
        _create_rain()
        _create_spray()
    set_fast_mode(false)

func set_fast_mode(fast: bool) -> void:
    fast_mode = fast
    if not forward_plus:
        return
    environment.ssr_enabled = requested_ssr and not fast and _option(&"weather_reflections")
    environment.ssao_enabled = not fast and _option(&"weather_ambient_occlusion")
    environment.glow_enabled = not fast and _option(&"weather_bloom")
    if fast:
        environment.volumetric_fog_enabled = false
    elapsed = 0.2

func set_hour(new_hour: float) -> void:
    if is_finite(new_hour):
        hour = wrapf(new_hour, 0.0, 24.0)

func daylight_at(position: Vector3) -> float:
    return smoothstep(-0.10, 0.20, _direction_at_hour(hour).dot(_radial_up(position)))

func wind_direction_at(position: Vector3) -> Vector3:
    var up := _radial_up(position)
    var tangent := TRADE_WIND.slide(up)
    if tangent.length_squared() < 0.001:
        tangent = Vector3.UP.slide(up)
    return tangent.normalized()

func update(camera: Camera3D, delta: float, sim_wetness: float, rain_strength: float) -> void:
    if camera == null or environment == null:
        return
    var position := camera.global_position
    var up := _radial_up(position)
    var rain_amount := clampf(rain_strength, 0.0, 1.0)
    var wind_delta := maxf(delta, 0.0)
    wind_clock = fposmod(wind_clock + wind_delta, TAU * 64.0)
    var gust := sin(wind_clock * 0.625) * 0.71 + sin(wind_clock * 1.484375) * 0.29
    wind_speed_mps = lerpf(1.8, 14.5, rain_amount) + gust * lerpf(0.30, 2.8, rain_amount)
    wind_vector = wind_direction_at(position) * wind_speed_mps
    wind_travel += wind_vector * wind_delta
    cloud_elapsed += wind_delta
    if rain != null:
        rain.visible = rain_amount > 0.025
        if rain.visible:
            var x := (Vector3.RIGHT if absf(up.x) < 0.91 else Vector3.FORWARD).slide(up).normalized()
            rain.global_transform = Transform3D(Basis(x, up, x.cross(up)), position)
            rain_material.set_shader_parameter("air_velocity", wind_vector)
            rain_material.set_shader_parameter("air_travel", wind_travel)
            var drops := roundi(rain_amount * (720 if fast_mode else DROP_COUNT))
            if rain.multimesh.visible_instance_count != drops:
                rain.multimesh.visible_instance_count = drops
    elapsed += delta
    if elapsed < 0.13:
        return
    elapsed = 0.0
    if rain_material != null:
        rain_material.set_shader_parameter("rain_strength", rain_amount)
    var ground_wetness := clampf(sim_wetness, 0.0, 1.0)
    var storm := clampf(rain_amount * 0.82 + ground_wetness * 0.24, 0.0, 1.0)
    _update_solar()
    var sun_height := solar_direction.dot(up)
    var sky_step := roundf(storm * 10.0) * 0.10
    if absf(cached_storm - sky_step) > 0.001:
        cached_storm = sky_step
        sky_material.set_shader_parameter("storm", sky_step)
    if cached_up.dot(up) < 0.9988:
        cached_up = up
        sky_material.set_shader_parameter("observer_up", up)
    # Sky uniforms invalidate the reflection cubemap.
    if cloud_elapsed > 5.0:
        cloud_elapsed = 0.0
        sky_material.set_shader_parameter("cloud_travel", wind_travel)
    if absf(fog_storm - storm) > 0.008 or absf(fog_sun_height - sun_height) > 0.008:
        fog_storm = storm
        fog_sun_height = sun_height
        var daylight := smoothstep(-0.10, 0.20, sun_height)
        var twilight := 1.0 - smoothstep(0.04, 0.32, sun_height)
        var sunset_color := Color("#fdb58d")
        environment.fog_density = lerpf(0.00040, 0.00188, pow(storm, 1.2))
        environment.fog_light_color = NIGHT_FOG.lerp(DRY_FOG.lerp(WET_FOG, storm).lerp(sunset_color, twilight * 0.15), daylight)
        environment.fog_light_energy = lerpf(0.27, 0.87, daylight)
        environment.fog_sky_affect = lerpf(0.05, 0.24, storm)
        environment.ambient_light_color = Color("#849abd").lerp(Color("#c4d2e8"), daylight)
        environment.ambient_light_energy = lerpf(lerpf(0.26, 0.14, storm), lerpf(0.58, 0.73, storm), daylight)
        sun.light_color = Color("#fff1da").lerp(sunset_color, twilight)
        sun.light_energy = lerpf(1.65, 0.62, storm) * smoothstep(-0.06, 0.19, sun_height)
        sun.visible = sun_height > -0.06
        fill.light_energy = lerpf(lerpf(0.24, 0.085, storm), lerpf(0.22, 0.15, storm), daylight)
        if rain_material != null:
            rain_material.set_shader_parameter("effect_daylight", daylight)
            spray_material.set_shader_parameter("effect_daylight", daylight)
        if mist_material != null:
            mist_material.set_shader_parameter("rain_density", storm)
            mist_material.set_shader_parameter("daylight", daylight)
    if forward_plus:
        requested_ssr = ground_wetness > 0.11 if requested_ssr else ground_wetness > 0.19
        var ssr_active := requested_ssr and not fast_mode and _option(&"weather_reflections")
        if environment.ssr_enabled != ssr_active:
            environment.ssr_enabled = ssr_active
        var low_haze := not fast_mode and mist_material != null and storm > 0.23
        if environment.volumetric_fog_enabled != low_haze:
            environment.volumetric_fog_enabled = low_haze
        if low_haze:
            mist_material.set_shader_parameter("air_travel", wind_travel)
            var target_radius := position.length() - 3.5
            if absf(target_radius - mist_radius) > 0.5:
                mist_radius = target_radius
                mist_material.set_shader_parameter("ground_radius", mist_radius)

func update_tire_spray(car_position: Vector3, forward: Vector3, speed: float, standing_water: float, delta: float) -> void:
    if spray == null:
        return
    var target := smoothstep(0.01, 0.32, standing_water) * smoothstep(3.0, 21.0, speed)
    spray_level = lerpf(spray_level, target, 1.0 - exp(-delta * 9.0))
    spray.visible = spray_level > 0.012 and car_position.length_squared() > 0.25
    if not spray.visible:
        return
    var up := car_position.normalized()
    var heading := forward.slide(up).normalized()
    var side := heading.cross(up)
    spray.global_transform = Transform3D(Basis(side, up, -heading), car_position)
    spray_material.set_shader_parameter("spray_level", spray_level)
    spray_material.set_shader_parameter("road_speed", speed)
    spray_material.set_shader_parameter("air_velocity", wind_direction_at(car_position) * wind_speed_mps)
    var count := 74 if fast_mode else SPRAY_COUNT
    if spray.multimesh.visible_instance_count != count:
        spray.multimesh.visible_instance_count = count

func _radial_up(position: Vector3) -> Vector3:
    return position.normalized() if position.length_squared() > 0.25 else Vector3.UP

func _direction_at_hour(time_of_day: float) -> Vector3:
    var start := SUNLIGHT.normalized()
    var tangent := SUN_AFTERNOON_TANGENT.slide(start).normalized()
    var angle := (time_of_day - REFERENCE_HOUR) * TAU / 24.0
    return start * cos(angle) + tangent * sin(angle)

func _update_solar() -> void:
    # Three-minute steps for the direct lights, twelve-minute steps for skylight.
    var light_step := roundf(hour * 20.0) * 0.05
    if absf(light_step - cached_solar_step) > 0.001:
        cached_solar_step = light_step
        solar_direction = _direction_at_hour(light_step)
        var axis := Vector3.FORWARD if absf(solar_direction.dot(Vector3.UP)) > 0.97 else Vector3.UP
        sun.look_at_from_position(solar_direction * 150.0, Vector3.ZERO, axis)
        fill.look_at_from_position(-solar_direction * 125.0, Vector3.ZERO, axis)
    var sky_step := roundf(hour * 5.0) * 0.20
    if absf(sky_step - cached_sky_step) > 0.001:
        cached_sky_step = sky_step
        sky_material.set_shader_parameter("sunlight", _direction_at_hour(sky_step))

func _option(key: StringName) -> bool:
    var value: Variant = settings.get(key)
    return true if value == null else bool(value)

func _create_sky() -> Sky:
    var sky := WeatherSky.create()
    sky_material = sky.sky_material as ShaderMaterial
    sky_material.set_shader_parameter("sunlight", SUNLIGHT.normalized())
    return sky

func _create_lights() -> void:
    sun = DirectionalLight3D.new()
    sun.light_color = Color("#fff1da")
    sun.light_energy = 1.65
    sun.shadow_enabled = settings.sun_shadows
    sun.shadow_bias = 0.16
    sun.shadow_normal_bias = 2.15
    sun.directional_shadow_max_distance = settings.shadow_distance_m
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
    sun.light_volumetric_fog_energy = 0.63
    add_child(sun)
    sun.look_at_from_position(SUNLIGHT * 150.0, Vector3.ZERO)
    fill = DirectionalLight3D.new()
    fill.light_color = Color("#a6c8ed")
    fill.light_energy = 0.22
    fill.light_volumetric_fog_energy = 0.10
    add_child(fill)
    fill.look_at_from_position(-SUNLIGHT * 125.0, Vector3.ZERO)

func _create_mist() -> void:
    mist_material = ShaderMaterial.new()
    mist_material.shader = preload("res://weather_mist.gdshader")
    var mist := FogVolume.new()
    mist.shape = RenderingServer.FOG_VOLUME_SHAPE_WORLD
    mist.material = mist_material
    add_child(mist)

func _create_rain() -> void:
    rain_material = ShaderMaterial.new()
    rain_material.shader = preload("res://weather_rain.gdshader")
    rain = _make_billboards(DROP_COUNT, AABB(Vector3(-17, -11, -21), Vector3(34, 22, 42)), rain_material)

func _create_spray() -> void:
    spray_material = ShaderMaterial.new()
    spray_material.shader = preload("res://weather_spray.gdshader")
    spray = _make_billboards(SPRAY_COUNT, AABB(Vector3(-3.0, -0.5, 0.0), Vector3(6, 4, 43)), spray_material)

func _make_billboards(count: int, bounds: AABB, material: ShaderMaterial) -> MultiMeshInstance3D:
    var quad := QuadMesh.new()
    quad.size = Vector2.ONE
    var instances := MultiMesh.new()
    instances.transform_format = MultiMesh.TRANSFORM_3D
    instances.mesh = quad
    instances.instance_count = count
    instances.visible_instance_count = 0
    instances.custom_aabb = bounds
    for i in range(count):
        instances.set_instance_transform(i, Transform3D.IDENTITY)
    var node := MultiMeshInstance3D.new()
    node.multimesh = instances
    node.material_override = material
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    node.hide()
    add_child(node)
    return node
