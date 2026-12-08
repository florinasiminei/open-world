extends Node3D

const ParticleShader := preload("res://weather_rain.gdshader")
const SnowVolumeShader := preload("res://native/transfagarasan/sector_snow_volume.gdshader")
const RAIN_COUNT := 930
const SNOW_COUNT := 680

var _rain: MultiMeshInstance3D
var _snow: MultiMeshInstance3D
var _snow_volume: FogVolume
var _snow_material: ShaderMaterial
var _travel := Vector3.ZERO
var _clock := 0.0

func _ready() -> void:
    _rain = _batch(RAIN_COUNT, false)
    _snow = _batch(SNOW_COUNT, true)
    if RenderingServer.get_current_rendering_method() == "forward_plus":
        _snow_material = ShaderMaterial.new()
        _snow_material.shader = SnowVolumeShader
        _snow_volume = FogVolume.new()
        _snow_volume.size = Vector3(300.0, 144.0, 300.0)
        _snow_volume.material = _snow_material
        _snow_volume.hide()
        add_child(_snow_volume)

func update(position: Vector3, wind: Vector3, rain: float, snow: float, daylight: float,
        travel: Vector3, clock: float) -> void:
    _travel = travel
    _clock = clock
    global_position = position
    _update_batch(_rain, rain, wind, daylight)
    _update_batch(_snow, snow, wind, daylight)

func update_snow_volume(enabled: bool, precipitation: float, snow_air_line: float) -> void:
    if _snow_volume == null:
        return
    _snow_volume.visible = enabled and precipitation > 0.06 and global_position.y + 60.0 > snow_air_line
    if _snow_volume.visible:
        _snow_material.set_shader_parameter("precipitation", precipitation)
        _snow_material.set_shader_parameter("snow_air_line", snow_air_line)
        _snow_material.set_shader_parameter("air_travel", _travel)
        _snow_material.set_shader_parameter("effect_clock", _clock)

func _update_batch(node: MultiMeshInstance3D, intensity: float, wind: Vector3, daylight: float) -> void:
    node.visible = intensity > 0.012
    if not node.visible:
        node.multimesh.visible_instance_count = 0
        return
    node.multimesh.visible_instance_count = maxi(1, roundi(sqrt(intensity) * node.multimesh.instance_count))
    var mat := node.material_override as ShaderMaterial
    mat.set_shader_parameter("rain_strength", sqrt(intensity))
    mat.set_shader_parameter("air_velocity", wind)
    mat.set_shader_parameter("air_travel", _travel)
    mat.set_shader_parameter("effect_daylight", daylight)
    mat.set_shader_parameter("effect_clock", _clock)

func _batch(count: int, snowflakes: bool) -> MultiMeshInstance3D:
    var instances := MultiMesh.new()
    instances.transform_format = MultiMesh.TRANSFORM_3D
    instances.mesh = QuadMesh.new()
    instances.instance_count = count
    instances.custom_aabb = AABB(Vector3(-17, -11, -21), Vector3(34, 22, 42))
    for i in range(count):
        instances.set_instance_transform(i, Transform3D.IDENTITY)
    var mat := ShaderMaterial.new()
    mat.shader = ParticleShader
    mat.set_shader_parameter("snowflakes", snowflakes)
    var node := MultiMeshInstance3D.new()
    node.multimesh = instances
    node.material_override = mat
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    node.hide()
    add_child(node)
    return node
