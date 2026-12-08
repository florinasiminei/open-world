extends Control

const EarthRoutes := preload("res://native/world/earth_routes.gd")
const Geo := preload("res://native/world/earth_geodesy.gd")
const UI := preload("res://native/transfagarasan/expedition_theme.gd")
const CARD_SIZE := Vector2(252.0, 188.0)
const MAP_BOUNDS := Vector2(252.0, 130.0)
const PLAYER_PX := Vector2(126.0, 79.0)
const METERS_PER_PIXEL := 2.5
const CELL_M := 120.0
const MAIN_COLOR := Color("#cbeadd")
const CONNECTION_COLOR := Color("#78a9c5")
const CURSOR_COLOR := Color("#edcf99")
const DIGITS := [0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F]
const SEGMENT_OFFSETS := [Vector2(3, 0), Vector2(18, 3), Vector2(18, 22), Vector2(3, 38),
    Vector2(0, 22), Vector2(0, 3), Vector2(3, 19)]

var _sector: EarthRoutes.Route
var _map: Node2D
var _road_layer: Node2D
var _driving_label: Label
var _speed_display: Node2D
var _speed := 0
var _segments := PackedVector2Array()
var _main_limit := 0
var _cells: Dictionary = {}
var _position := Vector2(INF, INF)
var _draw_position := Vector2(INF, INF)
var _road_origin := Vector2(INF, INF)
var _rotation := 0.0
var _target_rotation := 0.0
var _north := Vector2.UP
var _main_vertices := PackedVector2Array()
var _connection_vertices := PackedVector2Array()

func configure(sector: EarthRoutes.Route, centerline: PackedVector3Array) -> void:
    _sector = sector
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
    offset_left = -CARD_SIZE.x - 20.0
    offset_top = -CARD_SIZE.y - 20.0
    offset_right = -20.0
    offset_bottom = -20.0

    var window := Control.new()
    window.mouse_filter = Control.MOUSE_FILTER_IGNORE
    window.clip_contents = true
    window.size = MAP_BOUNDS
    add_child(window)
    _road_layer = Node2D.new()
    _road_layer.draw.connect(_draw_roads)
    window.add_child(_road_layer)
    _map = Node2D.new()
    _map.draw.connect(_draw_map)
    window.add_child(_map)

    _speed_display = Node2D.new()
    _speed_display.position = Vector2(103, 128)
    _speed_display.draw.connect(_draw_speed)
    add_child(_speed_display)
    var units := UI.label("km/h", 15, UI.TEXT)
    units.position = Vector2(190, 135)
    units.add_theme_color_override("font_outline_color", Color("#102024"))
    units.add_theme_constant_override("outline_size", 5)
    units.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(units)
    _driving_label = UI.label("", 14, UI.ACCENT)
    _driving_label.position = Vector2(190, 158)
    _driving_label.add_theme_color_override("font_outline_color", Color("#102024"))
    _driving_label.add_theme_constant_override("outline_size", 4)
    _driving_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(_driving_label)

    for i in range(1, centerline.size()):
        var a := centerline[i - 1]
        var b := centerline[i]
        _add_segment(Vector2(a.x, a.z), Vector2(b.x, b.z))
    _main_limit = _segments.size()
    if _sector.utm_zone != 0:
        for path in _sector.connections:
            var previous := _connection_local_point(path[0], path[1])
            for i in range(2, path.size(), 2):
                var point := _connection_local_point(path[i], path[i + 1])
                _add_segment(previous, point)
                previous = point

func update_vehicle(position: Vector3, heading: Vector3, speed_kmh: float, gear: int) -> void:
    var transmission := "R" if gear < 0 else "D%d" % gear
    _update_actor(position, heading, speed_kmh, transmission)

func update_pedestrian(position: Vector3, heading: Vector3, speed_kmh: float) -> void:
    _update_actor(position, heading, speed_kmh, "Pe jos")

func _update_actor(position: Vector3, heading: Vector3, speed_kmh: float, mode: String) -> void:
    set_pose(position, heading)
    var next_speed := maxi(0, roundi(speed_kmh))
    if next_speed != _speed:
        _speed = next_speed
        _speed_display.queue_redraw()
    _driving_label.text = mode
    var gps := _sector.local_to_geo(position)
    if gps.size() >= 2:
        var meridian := _connection_local_point(gps[0] + 0.001, gps[1]) - Vector2(position.x, position.z)
        if meridian.length_squared() > 1.0:
            var north := meridian.normalized()
            if _north.distance_squared_to(north) > 0.00000001:
                _north = north
                _map.queue_redraw()

func set_pose(position: Vector3, heading: Vector3) -> void:
    var center := Vector2(position.x, position.z)
    var direction := Vector2(heading.x, heading.z)
    if direction.length_squared() > 0.0001:
        _target_rotation = direction.angle_to(Vector2.UP)
    if not _position.is_finite() or center.distance_squared_to(_position) > 85.0 * 85.0:
        _rotation = _target_rotation
        _map.queue_redraw()
    var moved := not _draw_position.is_finite() or center.distance_squared_to(_draw_position) > 0.0025
    _position = center
    if not _road_origin.is_finite() or center.distance_squared_to(_road_origin) > 18.0 * 18.0:
        _road_origin = center
        _collect_roads()
        moved = true
    if moved:
        _road_layer.queue_redraw()

func _process(delta: float) -> void:
    if not is_visible_in_tree() or absf(angle_difference(_rotation, _target_rotation)) < 0.0002:
        return
    _rotation = lerp_angle(_rotation, _target_rotation, 1.0 - exp(-15.0 * delta))
    _road_layer.queue_redraw()
    _map.queue_redraw()

func _connection_local_point(latitude: float, longitude: float) -> Vector2:
    var utm := Geo.lat_lon_utm(latitude, longitude, _sector.utm_zone, _sector.south)
    return Vector2(utm[0] - _sector.east_origin_m, _sector.north_origin_m - utm[1])

func _cell(point: Vector2) -> Vector2i:
    return Vector2i(floori(point.x / CELL_M), floori(point.y / CELL_M))

func _add_segment(a: Vector2, b: Vector2) -> void:
    var index := _segments.size()
    _segments.append(a)
    _segments.append(b)
    var first := _cell(a.min(b))
    var last := _cell(a.max(b))
    for x in range(first.x, last.x + 1):
        for y in range(first.y, last.y + 1):
            var cell := Vector2i(x, y)
            if not _cells.has(cell):
                _cells[cell] = []
            _cells[cell].append(index)

func _collect_roads() -> void:
    _main_vertices.clear()
    _connection_vertices.clear()
    var half := MAP_BOUNDS * 0.5
    var extent := Vector2.ONE * (half.length() * METERS_PER_PIXEL * 2.3 + 24.0)
    var first := _cell(_road_origin - extent)
    var last := _cell(_road_origin + extent)
    var visited := {}
    for x in range(first.x, last.x + 1):
        for y in range(first.y, last.y + 1):
            for index: int in _cells.get(Vector2i(x, y), []):
                if visited.has(index):
                    continue
                visited[index] = true
                var a := (_segments[index] - _road_origin) / METERS_PER_PIXEL
                var b := (_segments[index + 1] - _road_origin) / METERS_PER_PIXEL
                if index < _main_limit:
                    _main_vertices.append(a)
                    _main_vertices.append(b)
                else:
                    _connection_vertices.append(a)
                    _connection_vertices.append(b)

func _project_roads(vertices: PackedVector2Array) -> Array[PackedVector2Array]:
    var foreground := PackedVector2Array()
    var distance := PackedVector2Array()
    var shift := (_road_origin - _position) / METERS_PER_PIXEL
    for i in range(0, vertices.size(), 2):
        var a := (vertices[i] + shift).rotated(_rotation)
        var b := (vertices[i + 1] + shift).rotated(_rotation)
        if maxf(a.y, b.y) < -245.0 or minf(a.y, b.y) > 90.0:
            continue
        var bucket := foreground if (a.y + b.y) > -126.0 else distance
        bucket.append(_project(a))
        bucket.append(_project(b))
    return [foreground, distance]

func _project(point: Vector2) -> Vector2:
    var scale := 1.0 / (1.0 - clampf(point.y, -260.0, 120.0) * 0.0036)
    return PLAYER_PX + Vector2(point.x, point.y * 0.62) * scale

func _draw_roads() -> void:
    if not _position.is_finite():
        return
    _draw_position = _position
    var shade := Color("#0c171c")
    var layers := [_project_roads(_connection_vertices), _project_roads(_main_vertices)]
    for i in range(layers.size()):
        var tint := MAIN_COLOR if i == 1 else CONNECTION_COLOR
        var lines: Array = layers[i]
        if not lines[1].is_empty():
            _road_layer.draw_multiline(lines[1], Color(shade, 0.58), 3.2, true)
            _road_layer.draw_multiline(lines[1], Color(tint, 0.60), 1.35, true)
        if not lines[0].is_empty():
            _road_layer.draw_multiline(lines[0], Color(shade, 0.90), 5.2, true)
            _road_layer.draw_multiline(lines[0], tint, 2.8 if i == 1 else 2.15, true)

func _draw_map() -> void:
    var shade := Color("#101b20")
    if _position.is_finite():
        var arrow := PackedVector2Array([PLAYER_PX + Vector2(0, -11), PLAYER_PX + Vector2(6.6, 6),
            PLAYER_PX + Vector2(0, 3.5), PLAYER_PX + Vector2(-6.6, 6)])
        var outline := arrow.duplicate()
        outline.append(arrow[0])
        _map.draw_polyline(outline, shade, 4.0, true)
        _map.draw_colored_polygon(arrow, CURSOR_COLOR)
    var north := _north.rotated(_rotation)
    var label := PLAYER_PX + north * Vector2(99, 35) + Vector2(-4, 4)
    var font := ThemeDB.fallback_font
    _map.draw_string_outline(font, label, "N", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, 4, shade)
    _map.draw_string(font, label, "N", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, UI.TEXT)

func _draw_speed() -> void:
    var value := str(mini(_speed, 999))
    var start := (3 - value.length()) * 27.0
    var shade := Color(0.015, 0.045, 0.052, 0.76)
    for i in value.length():
        var mask: int = DIGITS[value.substr(i, 1).to_int()]
        for segment in range(7):
            if (mask & (1 << segment)) == 0:
                continue
            var vertical := segment in [1, 2, 4, 5]
            var base: Vector2 = SEGMENT_OFFSETS[segment] + Vector2(start + i * 27, 0.0)
            var direction := Vector2.DOWN if vertical else Vector2.RIGHT
            var cross := direction.orthogonal()
            var length := 16.0 if vertical else 15.0
            var end := base + direction * length
            var shape := PackedVector2Array([base, base + direction * 2.1 + cross * 2.1,
                end - direction * 2.1 + cross * 2.1, end,
                end - direction * 2.1 - cross * 2.1, base + direction * 2.1 - cross * 2.1])
            _speed_display.draw_line(base, end, shade, 7.0, true)
            _speed_display.draw_colored_polygon(shape, UI.TEXT)
