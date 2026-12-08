extends Node3D
## Roadside terraces and signs inferred from the photographed approaches to the dam.

const Car := preload("res://native/transfagarasan/balea_car.gd")
const Grip := preload("res://native/transfagarasan/balea_surface_grip.gd")
const PARKING := [
    Vector4(61300.0, 61327.0, 1.0, 4.9),
    Vector4(61607.0, 61648.0, 1.0, 4.6),
]
var _pavement: ShaderMaterial
var _concrete: ShaderMaterial
var _board: ShaderMaterial
var _metal: StandardMaterial3D

func build(point_at: Callable, concrete: ShaderMaterial) -> void:
    name = "Accesul și parcările de la Vidraru"
    _concrete = concrete
    _pavement = ShaderMaterial.new()
    _pavement.shader = preload("res://native/transfagarasan/vidraru_parking.gdshader")
    _pavement.set_shader_parameter("aggregate_map", preload("res://assets/world/terrain-scans/leaf_scattered_gravel-diff.jpg"))
    _board = ShaderMaterial.new()
    _board.shader = preload("res://native/transfagarasan/vidraru_traffic_sign.gdshader")
    _metal = StandardMaterial3D.new()
    _metal.albedo_color = Color("#a3a6a4")
    _metal.roughness = 0.73
    _metal.metallic = 0.35
    for span: Vector4 in PARKING:
        _terrace(span, point_at)
    _directions(61314.0, point_at)
    _parking_sign(61302.0, point_at, 1.0, 1.0)
    _parking_sign(61647.0, point_at, 1.0, -1.0)
    _tunnel_front(61294.28, point_at)

func reserves(position: Vector3, at: float, point_at: Callable) -> bool:
    for span: Vector4 in PARKING:
        if at < span.x - 2.0 or at > span.y + 2.0:
            continue
        var center: Vector3 = point_at.call(at)
        var lateral := (position - center).dot(_side(at, point_at)) * span.z
        if lateral > 2.8 and lateral < 4.2 + span.w and absf(position.y - center.y) < 3.0:
            return true
    return false

func update_surface(snow_line: float, snowpack: Vector2, wetness: float) -> void:
    _pavement.set_shader_parameter("snow_line_local_m", snow_line)
    _pavement.set_shader_parameter("storm_snow", snowpack)
    _pavement.set_shader_parameter("wetness", wetness)
    _concrete.set_shader_parameter("vidraru_rain", wetness)
    _concrete.set_shader_parameter("snow_line_local_m", snow_line)
    _concrete.set_shader_parameter("storm_snow", snowpack)

func _terrace(span: Vector4, point_at: Callable) -> void:
    var pavement := _surface()
    var curb := _surface()
    var segments := ceili((span.y - span.x) / 1.5)
    var inner := Vector3.ZERO
    var outer := Vector3.ZERO
    var distance := 0.0
    var width := 0.0
    for i in range(segments + 1):
        var next_distance := (span.y - span.x) * float(i) / float(segments)
        var at := span.x + next_distance
        var side := _side(at, point_at) * span.z
        var center: Vector3 = point_at.call(at)
        var next_width := span.w * smoothstep(0.0, 6.5, minf(next_distance, span.y - at))
        var next_inner: Vector3 = center + side * 3.22 + Vector3.UP * 0.04
        var next_outer: Vector3 = next_inner + side * next_width - Vector3.UP * (0.014 * next_width)
        if i > 0:
            _vertex(pavement, inner, Vector2(distance, 0.0))
            _vertex(pavement, outer, Vector2(distance, width))
            _vertex(pavement, next_inner, Vector2(next_distance, 0.0))
            _vertex(pavement, next_inner, Vector2(next_distance, 0.0))
            _vertex(pavement, outer, Vector2(distance, width))
            _vertex(pavement, next_outer, Vector2(next_distance, next_width))
            if width > 0.5 and next_width > 0.5:
                _quad(curb, outer - Vector3.UP * 0.80, next_outer - Vector3.UP * 0.80,
                    outer + Vector3.UP * 0.11, next_outer + Vector3.UP * 0.11)
                _quad(curb, outer + Vector3.UP * 0.11, next_outer + Vector3.UP * 0.11,
                    outer + Vector3.UP * 0.11 + side * 0.20, next_outer + Vector3.UP * 0.11 + side * 0.20)
        inner = next_inner
        outer = next_outer
        distance = next_distance
        width = next_width
    _finish("Alveolă carosabilă cu marcaje", pavement, _pavement, Car.ROAD_LAYER)
    _finish("Bordură și soclu de sprijin", curb, _concrete)

func _tunnel_front(at: float, point_at: Callable) -> void:
    var side := _side(at, point_at)
    var outward := Vector3.UP.cross(side)
    var base: Vector3 = point_at.call(at) + outward * 0.20
    var profile := _surface()
    var radius := 4.28
    var spring := 2.24
    var outer := 6.08
    var top := 7.24
    for i in range(20):
        var a := PI * float(i) / 20.0
        var b := PI * float(i + 1) / 20.0
        var left := base + side * (cos(a) * radius)
        var right := base + side * (cos(b) * radius)
        _quad(profile, left + Vector3.UP * (spring + sin(a) * radius * 0.79),
            right + Vector3.UP * (spring + sin(b) * radius * 0.79),
            left + Vector3.UP * top, right + Vector3.UP * top)
    for sign: float in [-1.0, 1.0]:
        var inner := base + side * (sign * radius)
        var edge := base + side * (sign * outer)
        _quad(profile, inner - Vector3.UP * 0.35, edge - Vector3.UP * 0.35,
            inner + Vector3.UP * top, edge + Vector3.UP * top)
        _quad(profile, edge - Vector3.UP * 0.35, edge + Vector3.UP * top,
            edge - Vector3.UP * 0.35 - outward * 0.76, edge + Vector3.UP * top - outward * 0.76)
    _finish("Portalul de beton dinspre coronament", profile, _concrete, Car.BARRIER_LAYER)

func _directions(at: float, point_at: Callable) -> void:
    var marker := _sign_root(at, point_at, -1.0, 1.0)
    marker.name = "Indicatoare Bâlea Lac și Cumpăna"
    for side: float in [-1.0, 1.0]:
        _post(marker, Vector3(side * 0.62, 1.46, 0.0), 2.92)
    _arrow(marker, Vector3(0, 2.64, 0.06), 3.30, 0.56, Color("#194d9b"))
    _arrow(marker, Vector3(0, 1.98, 0.06), 2.56, 0.51, Color("#194d9b"))
    _label(marker, "Bâlea Lac  55", Vector3(0.12, 2.64, 0.096), 0.0040)
    _label(marker, "Cumpăna  35", Vector3(-0.02, 1.98, 0.096), 0.0039)
    _plate(marker, Vector3(-1.28, 2.64, 0.093), 0.42, 0.37, Color("#a62926"))
    _label(marker, "7C", Vector3(-1.28, 2.64, 0.105), 0.0030)

func _parking_sign(at: float, point_at: Callable, side: float, facing: float) -> void:
    var marker := _sign_root(at, point_at, side, facing)
    marker.name = "Indicator de parcare"
    _post(marker, Vector3(0.0, 1.22, 0.0), 2.44)
    _plate(marker, Vector3(0, 2.12, 0.05), 0.60, 0.60, Color("#e8ebee"))
    _plate(marker, Vector3(0, 2.12, 0.059), 0.556, 0.556, Color("#194d9b"))
    _label(marker, "P", Vector3(0, 2.12, 0.067), 0.0065)

func _sign_root(at: float, point_at: Callable, side: float, facing: float) -> Node3D:
    var node := Node3D.new()
    add_child(node)
    var cross_road := _side(at, point_at)
    var center: Vector3 = point_at.call(at)
    node.position = center + cross_road * side * 4.33
    node.basis = Basis.looking_at(-Vector3.UP.cross(cross_road) * facing)
    return node

func _post(parent: Node3D, at: Vector3, height: float) -> void:
    var mesh := MeshInstance3D.new()
    var post := BoxMesh.new()
    post.size = Vector3(0.076, height, 0.062)
    mesh.mesh = post
    mesh.material_override = _metal
    mesh.position = at
    parent.add_child(mesh)

func _arrow(parent: Node3D, at: Vector3, width: float, height: float, color: Color) -> void:
    _arrow_face(parent, at, width, height, Color("#e6ebe7"))
    _arrow_face(parent, at + Vector3.BACK * 0.007, width - 0.09, height - 0.052, color)

func _arrow_face(parent: Node3D, at: Vector3, width: float, height: float, color: Color) -> void:
    var face := _surface()
    face.set_color(color.srgb_to_linear())
    var x := width * 0.5
    var y := height * 0.5
    var neck := x - height * 0.48
    _quad(face, Vector3(-x, -y, 0), Vector3(neck, -y, 0), Vector3(-x, y, 0), Vector3(neck, y, 0))
    for p: Vector3 in [Vector3(neck,-y,0), Vector3(x,0,0), Vector3(neck,y,0)]:
        face.add_vertex(p)
    var mesh := MeshInstance3D.new()
    mesh.mesh = face.commit()
    mesh.material_override = _board
    mesh.position = at
    parent.add_child(mesh)

func _plate(parent: Node3D, at: Vector3, width: float, height: float, color: Color) -> void:
    var face := PlaneMesh.new()
    face.orientation = PlaneMesh.FACE_Z
    face.size = Vector2(width, height)
    var material := _board.duplicate() as ShaderMaterial
    material.set_shader_parameter("use_panel_color", true)
    material.set_shader_parameter("panel_color", color)
    var mesh := MeshInstance3D.new()
    mesh.mesh = face
    mesh.material_override = material
    mesh.position = at
    parent.add_child(mesh)

func _label(parent: Node3D, caption: String, at: Vector3, pixel: float) -> void:
    var label := Label3D.new()
    label.name = caption
    label.text = caption
    label.position = at
    label.pixel_size = pixel
    label.font_size = 82
    label.outline_size = 0
    label.shaded = false
    label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    label.double_sided = false
    label.modulate = Color("#edf0ed")
    parent.add_child(label)

func _side(at: float, point_at: Callable) -> Vector3:
    var tangent: Vector3 = point_at.call(at + 1.0) - point_at.call(at - 1.0)
    return tangent.slide(Vector3.UP).normalized().cross(Vector3.UP)

func _surface() -> SurfaceTool:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    return surface

func _vertex(surface: SurfaceTool, point: Vector3, uv: Vector2) -> void:
    surface.set_uv(uv)
    surface.add_vertex(point)

func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
    for point: Vector3 in [a, b, c, b, d, c]:
        surface.add_vertex(point)

func _finish(label: String, surface: SurfaceTool, material: Material, layer := 0) -> void:
    surface.generate_normals()
    var visual := MeshInstance3D.new()
    visual.name = label
    visual.mesh = surface.commit()
    visual.material_override = material
    visual.visibility_range_end = 1600.0
    add_child(visual)
    if layer == 0:
        return
    var body := StaticBody3D.new()
    body.collision_layer = layer
    body.collision_mask = 0
    if layer == Car.ROAD_LAYER:
        body.set_meta(Grip.COLLIDER_TAG, Grip.Surface.ASPHALT)
    var shape := visual.mesh.create_trimesh_shape()
    shape.backface_collision = true
    var collision := CollisionShape3D.new()
    collision.shape = shape
    body.add_child(collision)
    visual.add_child(body)