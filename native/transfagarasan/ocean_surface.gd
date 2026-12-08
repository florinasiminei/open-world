extends MeshInstance3D

const Water := preload("res://native/transfagarasan/corridor_lake.gdshader")
const Shore := preload("res://assets/world/terrain-scans/leaf_scattered_gravel-diff.jpg")

@export var extent_m := Vector2(192, 192)
@export var shoreline: Texture2D
@export var shoreline_bounds := Rect2()

func _ready() -> void:
    var grid := PlaneMesh.new()
    grid.size = extent_m
    grid.subdivide_width = clampi(ceili(extent_m.x / 0.8), 0, 255)
    grid.subdivide_depth = clampi(ceili(extent_m.y / 0.8), 0, 255)
    mesh = grid
    extra_cull_margin = 1.0
    cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var material := ShaderMaterial.new()
    material.shader = Water
    material.set_shader_parameter("ocean", true)
    material.set_shader_parameter("shore_aggregate", Shore)
    if shoreline != null and shoreline_bounds.has_area():
        material.set_shader_parameter("mask_road", true)
        material.set_shader_parameter("road_mask", shoreline)
        material.set_shader_parameter("mask_origin", shoreline_bounds.position)
        material.set_shader_parameter("mask_span", shoreline_bounds.size)
    material_override = material

func set_conditions(wind_mps: Vector3, storm: float, sun: Vector3) -> void:
    var material := material_override as ShaderMaterial
    material.set_shader_parameter("lake_wind", Vector2(wind_mps.x, wind_mps.z))
    material.set_shader_parameter("lake_storm", clampf(storm, 0.0, 1.0))
    material.set_shader_parameter("lake_sun", sun.normalized())

func set_boat_wake(at: Vector3, velocity_mps: Vector3) -> void:
    var material := material_override as ShaderMaterial
    material.set_shader_parameter("boat_position", Vector2(at.x, at.z))
    material.set_shader_parameter("boat_velocity", Vector2(velocity_mps.x, velocity_mps.z))
