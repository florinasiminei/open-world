extends Node3D

const Source := preload("res://native/transfagarasan/balea_seasonal_ground.gdshader")
static var _flower_mesh: ArrayMesh
static var _litter_mesh: ArrayMesh
static var _flower_material: ShaderMaterial
static var _litter_material: ShaderMaterial
static var _spring := 0.0
static var _autumn := 0.0
static var _snow_line := 1000000.0
static var _storm_snow := Vector2(0.0, 1000000.0)

static func set_conditions(spring: float, autumn: float, snow_line: float, storm_snow: Vector2) -> void:
    _spring = spring
    _autumn = autumn
    _snow_line = snow_line
    _storm_snow = storm_snow
    if _flower_material != null:
        _apply(_flower_material, _spring)
        _apply(_litter_material, _autumn)

static func _apply(material: ShaderMaterial, amount: float) -> void:
    material.set_shader_parameter("seasonal_amount", amount)
    material.set_shader_parameter("snow_line_local", _snow_line)
    material.set_shader_parameter("storm_snow", _storm_snow)

func place(flowers: Array[Transform3D], leaves: Array[Transform3D]) -> void:
    if _flower_material == null:
        _flower_material = ShaderMaterial.new()
        _flower_material.shader = Source
        _flower_material.set_shader_parameter("flowers", true)
        _litter_material = ShaderMaterial.new()
        _litter_material.shader = Source
        _flower_mesh = _make_flowers()
        _litter_mesh = _make_litter()
        set_conditions(_spring, _autumn, _snow_line, _storm_snow)
    _batch(_flower_mesh, _flower_material, flowers)
    _batch(_litter_mesh, _litter_material, leaves)

func _batch(mesh: Mesh, material: ShaderMaterial, poses: Array[Transform3D]) -> void:
    if poses.is_empty():
        return
    var instances := MultiMesh.new()
    instances.transform_format = MultiMesh.TRANSFORM_3D
    instances.use_custom_data = true
    instances.mesh = mesh
    instances.instance_count = poses.size()
    for i in range(poses.size()):
        instances.set_instance_transform(i, poses[i])
        instances.set_instance_custom_data(i, Color(fposmod(float(i) * 0.618034, 1.0), 0.0, 0.0))
    var node := MultiMeshInstance3D.new()
    node.multimesh = instances
    node.material_override = material
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    add_child(node)

func _make_flowers() -> ArrayMesh:
    var builder := SurfaceTool.new()
    builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in range(7):
        var angle := i * 2.399963
        var base := Vector3(cos(angle), 0.0, sin(angle)) * (0.03 + i * 0.031)
        var crown := base + Vector3(0.023, 0.11 + 0.035 * (i % 3), -0.018)
        _triangle(builder, base - Vector3.RIGHT * 0.005, base + Vector3.RIGHT * 0.005, crown, Color("#47602b"))
        _triangle(builder, base - Vector3.BACK * 0.004, base + Vector3.BACK * 0.004, crown, Color("#53652e"))
        var palette := [Color("#8c76bc"), Color("#f0e2b9"), Color("#dfbe59")]
        for petal in range(5):
            var petal_angle := TAU * float(petal) / 5.0 + angle
            var outward := Vector3(cos(petal_angle), 0.0, sin(petal_angle))
            var edge := outward.cross(Vector3.UP) * 0.012
            var tip := crown + outward * 0.029 + Vector3.UP * 0.005
            _triangle(builder, crown, tip - edge, tip + edge, palette[i % palette.size()])
        _triangle(builder, crown - Vector3(0.006, -0.003, 0.005), crown + Vector3(0.007, 0.003, -0.003),
            crown + Vector3(0.0, 0.003, 0.008), Color("#dda53b"))
    builder.generate_normals()
    return builder.commit()

func _make_litter() -> ArrayMesh:
    var builder := SurfaceTool.new()
    builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    var palette := [Color("#b77534"), Color("#915126"), Color("#c29947"), Color("#784625"), Color("#a95e36")]
    for i in range(13):
        var angle := i * 2.399963
        var direction := Vector3(cos(angle), 0.0, sin(angle))
        var center := direction * (0.055 + i * 0.034) + Vector3.UP * (0.009 + 0.002 * (i % 3))
        var leaf := direction.rotated(Vector3.UP, 0.86 * i)
        var span := leaf.cross(Vector3.UP) * (0.018 + 0.004 * (i % 3))
        var tip := center + leaf * 0.041 + Vector3.UP * 0.015
        var root := center - leaf * 0.025
        _triangle(builder, root, center + span, tip, palette[i % palette.size()])
        _triangle(builder, tip, center - span, root, palette[(i + 1) % palette.size()])
    builder.generate_normals()
    return builder.commit()

func _triangle(builder: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
    builder.set_color(color)
    builder.add_vertex(a)
    builder.add_vertex(b)
    builder.add_vertex(c)
