extends Control

const Geo := preload("res://native/world/earth_geodesy.gd")
const Routes := preload("res://native/world/earth_routes.gd")
const VectorLayers := preload("res://native/world/atlas_vector_layers.gd")
const ATLAS_GLASS := preload("res://native/world/earth_atlas.gdshader")
const UI := preload("res://native/transfagarasan/expedition_theme.gd")
const MINT := Color("#82ffeb")
const SOFT := Color("#bccfdb")
const AMBER := Color("#ffd376")
const LINK := Color("#79bee7")
const CANVAS := Color("#070d15")
const GRID := Color(0.30, 0.51, 0.62, 0.18)
const PLAYER_ZOOM := 6200.0
const MIN_ZOOM := 0.72
const MAX_ZOOM := 52000.0
const EDGE_ZOOM := 540.0

signal close_requested
signal destination_requested(station_m: float)
signal view_requested(global_map: bool)

class RoadTrace:
    const BATCH_SEGMENTS := 128
    var vertices := PackedFloat64Array()
    var batches: Array[Vector4] = []

    func build(coordinates: PackedFloat64Array, widths: PackedFloat32Array, default_width: float) -> void:
        var count := coordinates.size() >> 1
        vertices.resize(count * 4)
        for i in range(count):
            var ecef := Geo.ecef_m(coordinates[i * 2], coordinates[i * 2 + 1])
            var offset := i * 4
            vertices[offset] = ecef[0]
            vertices[offset + 1] = ecef[1]
            vertices[offset + 2] = ecef[2]
            vertices[offset + 3] = 0.5 * (widths[i] if i < widths.size() else default_width)
        for first in range(0, count - 1, BATCH_SEGMENTS):
            var last := mini(first + BATCH_SEGMENTS, count - 1)
            var center := (point(first) + point(last)) * 0.5
            var reach := 0.0
            var half_width := 0.0
            for i in range(first, last + 1):
                reach = maxf(reach, center.distance_squared_to(point(i)))
                half_width = maxf(half_width, vertices[i * 4 + 3])
            batches.append(Vector4(center.x, center.y, center.z, sqrt(reach) + half_width * 1.5 + 2.0))

    func point(index: int) -> Vector3:
        var i := index * 4
        return Vector3(vertices[i], vertices[i + 1], vertices[i + 2])

func _draw_player(canvas: Control, mark: Vector2, heading: Vector2, marker_size: float) -> void:
    var direction := heading.normalized() if not heading.is_zero_approx() else Vector2.UP
    var side := direction.orthogonal()
    var arrow := PackedVector2Array([mark + direction * marker_size,
        mark - direction * marker_size * 0.58 + side * marker_size * 0.59,
        mark - direction * marker_size * 0.30,
        mark - direction * marker_size * 0.58 - side * marker_size * 0.59])
    var outline := arrow.duplicate()
    outline.append(arrow[0])
    canvas.draw_arc(mark, marker_size * 1.15, 0.0, TAU, 38, Color(AMBER, 0.35), 1.0, true)
    canvas.draw_polyline(outline, CANVAS, 2.2, true)
    canvas.draw_colored_polygon(arrow, AMBER)
    canvas.draw_line(mark + direction * marker_size * 1.40, mark + direction * marker_size * 2.15,
        Color(AMBER, 0.58), 1.0, true)

class Globe:
    extends Control
    var draw_marker: Callable
    var vectors := VectorLayers.new()
    var catalog: Routes
    var selected: Routes.Route
    var player := PackedFloat64Array()
    var course := PackedFloat64Array()
    var live_markers: Array[Dictionary] = []
    var latitude := 28.0
    var longitude := 12.0
    var zoom := 1.0
    var right := Vector3.ZERO
    var up := Vector3.UP
    var toward := Vector3.RIGHT
    var radius_px := 200.0
    var trace := PackedVector3Array()
    var detail_trace := PackedVector3Array()
    var link_traces: Array[PackedVector3Array] = []
    var road_trace: RoadTrace
    var link_roads: Array[RoadTrace] = []
    var route_lines := PackedVector2Array()
    var link_lines := PackedVector2Array()
    var route_edges: Array[PackedVector2Array] = []
    var link_edges: Array[PackedVector2Array] = []
    var projection_origin := PackedFloat64Array()
    var projection_east := PackedFloat64Array()
    var projection_north := PackedFloat64Array()
    var grid_lines := PackedVector2Array()
    var coast_lines := PackedVector2Array()
    var major_contours := PackedVector2Array()
    var global_grid: Array[PackedVector3Array] = []
    var water_traces: Array[PackedVector3Array] = []
    var water_lines := PackedVector2Array()
    var markers: Array[Dictionary] = []

    func _ready() -> void:
        vectors.load_layers()
        global_grid = VectorLayers.graticule(0.0, 0.0, Vector2.ZERO, true)
        var waters: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/dn7c-landmarks.json"))
        if waters is Array:
            for entry: Dictionary in waters:
                if entry.kind == "lake":
                    var trace := PackedVector3Array()
                    for pair: Array in entry.coordinates:
                        trace.append(Geo.globe_point(pair[0], pair[1]))
                    if not trace.is_empty():
                        trace.append(trace[0])
                        water_traces.append(trace)
        resized.connect(_update_projection)
        _update_projection()

    func center_on(coordinates: PackedFloat64Array, view_zoom: float) -> void:
        if coordinates.size() >= 2:
            latitude = clampf(coordinates[0], -89.9, 89.9)
            longitude = coordinates[1]
            set_zoom(view_zoom)

    func select_route(route: Routes.Route) -> void:
        selected = route
        trace.clear()
        detail_trace.clear()
        link_traces.clear()
        road_trace = null
        link_roads.clear()
        markers.clear()
        if route != null:
            trace = _sample_route(route, 420)
            for path in route.connections:
                var link := PackedVector3Array()
                for i in range(0, path.size(), 2):
                    link.append(Geo.globe_point(path[i], path[i + 1]))
                link_traces.append(link)
            var destinations := live_markers if not live_markers.is_empty() else route.waypoints
            for item in destinations:
                var location := route.coordinate_at_station(float(item.station_m))
                markers.append({"label": item.label, "point": Geo.globe_point(location[0], location[1])})

    func _sample_route(route: Routes.Route, limit: int) -> PackedVector3Array:
        var points := PackedVector3Array()
        var stride := maxi(1, ceili(float(route.count()) / float(limit)))
        for i in range(0, route.count() - 1, stride):
            var coordinate := route.coordinate_at(i)
            points.append(Geo.globe_point(coordinate[0], coordinate[1]))
        var last := route.coordinate_at(route.count() - 1)
        points.append(Geo.globe_point(last[0], last[1]))
        return points

    func set_zoom(value: float) -> void:
        zoom = clampf(value, MIN_ZOOM, MAX_ZOOM)
        _update_projection()

    func nudge_zoom(steps: int) -> void:
        set_zoom(zoom * pow(1.47, steps))

    func _update_projection() -> void:
        var lon := deg_to_rad(longitude)
        projection_origin = Geo.ecef_m(latitude, longitude)
        var geodetic := deg_to_rad(latitude)
        var radial_lat := atan2(sin(geodetic) * Geo.POLAR_RATIO * Geo.POLAR_RATIO, cos(geodetic))
        toward = Vector3(cos(radial_lat) * cos(lon), sin(radial_lat), cos(radial_lat) * sin(lon))
        right = Vector3(-sin(lon), 0.0, cos(lon))
        up = right.cross(toward)
        projection_east = PackedFloat64Array([-sin(lon), cos(lon), 0.0])
        projection_north = PackedFloat64Array([-sin(radial_lat) * cos(lon), -sin(radial_lat) * sin(lon), cos(radial_lat)])
        radius_px = maxf(1.0, minf(size.x, size.y) * 0.435 * zoom)
        _update_vector_layers()
        _update_paths()

    func _update_vector_layers() -> void:
        var margins := Vector2(size.y, size.x) * (0.54 * rad_to_deg(1.0 / radius_px))
        margins.y = minf(180.0, margins.y / maxf(0.035, cos(deg_to_rad(latitude))))
        grid_lines.clear()
        coast_lines.clear()
        major_contours.clear()
        water_lines.clear()
        if zoom < 90.0:
            var grid := global_grid if zoom < 3.0 else VectorLayers.graticule(latitude, longitude, margins, false)
            for path in grid:
                _append_visible(path, grid_lines)
        if zoom < 230.0:
            for path in vectors.coastlines:
                _append_visible(path, coast_lines)
        if zoom >= 90.0 and zoom < PLAYER_ZOOM:
            for row: Array in vectors.visible_contours(latitude, longitude, margins, 250):
                if int(row[0]) % 250 == 0:
                    _append_visible(row[1], major_contours)
        if zoom >= 90.0:
            for path in water_traces:
                _append_visible(path, water_lines)

    func _update_paths() -> void:
        route_lines.clear()
        link_lines.clear()
        route_edges.clear()
        link_edges.clear()
        if selected != null and zoom >= EDGE_ZOOM:
            if road_trace == null:
                road_trace = RoadTrace.new()
                road_trace.build(selected.coordinates, selected.widths_m, 7.0)
                for path in selected.connections:
                    var link := RoadTrace.new()
                    link.build(path, PackedFloat32Array(), 5.5)
                    link_roads.append(link)
            _append_edges(road_trace, route_edges, 2.6)
            for link in link_roads:
                _append_edges(link, link_edges, 1.65)
        else:
            if zoom >= 60.0 and detail_trace.is_empty() and selected != null:
                detail_trace = _sample_route(selected, 20000)
            _append_visible(detail_trace if zoom >= 60.0 else trace, route_lines)
            if zoom >= 25.0:
                for path in link_traces:
                    _append_visible(path, link_lines)
        queue_redraw()

    func _screen_ecef(x: float, y: float, z: float) -> Vector2:
        x -= projection_origin[0]
        y -= projection_origin[1]
        z -= projection_origin[2]
        var pixels_per_m := radius_px / Geo.SEMI_MAJOR_M
        return size * 0.5 + Vector2(x * projection_east[0] + y * projection_east[1],
            -(x * projection_north[0] + y * projection_north[1] + z * projection_north[2])) * pixels_per_m

    func _road_pixel(path: RoadTrace, index: int) -> Vector2:
        var at := index * 4
        return _screen_ecef(path.vertices[at], path.vertices[at + 1], path.vertices[at + 2])

    func _append_edges(path: RoadTrace, edges: Array[PackedVector2Array], minimum_half_px: float) -> void:
        var last_index := (path.vertices.size() >> 2) - 1
        var pixels_per_m := radius_px / Geo.SEMI_MAJOR_M
        var view := Rect2(Vector2.ZERO, size)
        for batch in range(path.batches.size()):
            var bound := path.batches[batch]
            var center := Vector3(bound.x, bound.y, bound.z)
            if not _on_front(center):
                continue
            var pixel := _screen_ecef(center.x, center.y, center.z)
            if not view.grow(bound.w * pixels_per_m + 24.0).has_point(pixel):
                continue
            var first := batch * RoadTrace.BATCH_SEGMENTS
            var last := mini(first + RoadTrace.BATCH_SEGMENTS, last_index)
            var left := PackedVector2Array()
            var right_edge := PackedVector2Array()
            var current := _road_pixel(path, first)
            var previous := _road_pixel(path, maxi(0, first - 1))
            for i in range(first, last + 1):
                var following := _road_pixel(path, mini(i + 1, last_index))
                var before := (current - previous).normalized()
                var after := (following - current).normalized()
                if before.is_zero_approx():
                    before = after
                if after.is_zero_approx():
                    after = before
                var tangent := (before + after).normalized()
                var normal := tangent.orthogonal() if not tangent.is_zero_approx() else after.orthogonal()
                var apparent_half := minimum_half_px
                var turn := absf(before.cross(after))
                if turn > 0.025:
                    var corner_radius := previous.distance_to(following) / (2.0 * turn)
                    apparent_half = minf(apparent_half, maxf(1.2, corner_radius * 0.72))
                var half_width := maxf(apparent_half, path.vertices[i * 4 + 3] * pixels_per_m)
                var offset := normal * (half_width / maxf(0.68, normal.dot(after.orthogonal())))
                left.append(current + offset)
                right_edge.append(current - offset)
                previous = current
                current = following
            edges.append(left)
            edges.append(right_edge)

    func _append_visible(points: PackedVector3Array, lines: PackedVector2Array) -> void:
        if points.size() < 2:
            return
        var previous := Vector2.ZERO
        var previous_front := false
        for point in points:
            var front := _on_front(point)
            var pixel := _screen(point) if front else Vector2.ZERO
            if front and previous_front and minf(pixel.x, previous.x) <= size.x \
                    and maxf(pixel.x, previous.x) >= 0.0 and minf(pixel.y, previous.y) <= size.y \
                    and maxf(pixel.y, previous.y) >= 0.0:
                lines.append(previous)
                lines.append(pixel)
            previous = pixel
            previous_front = front

    func _gui_input(event: InputEvent) -> void:
        if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            var degrees_per_pixel := rad_to_deg(1.0 / radius_px)
            var longitude_scale := maxf(0.035, cos(deg_to_rad(latitude)))
            latitude = clampf(latitude + event.relative.y * degrees_per_pixel, -89.9, 89.9)
            longitude = wrapf(longitude - event.relative.x * degrees_per_pixel / longitude_scale, -180.0, 180.0)
            _update_projection()
            accept_event()
        elif event is InputEventMouseButton and event.pressed:
            if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
                var next := clampf(zoom * (1.47 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.47),
                    MIN_ZOOM, MAX_ZOOM)
                if minf(next, zoom) >= 8.0:
                    var anchor: Vector2 = event.position - size * 0.5
                    var degrees := rad_to_deg((1.0 - zoom / next) / radius_px)
                    latitude = clampf(latitude - anchor.y * degrees, -89.9, 89.9)
                    longitude = wrapf(longitude + anchor.x * degrees / maxf(0.035, cos(deg_to_rad(latitude))), -180.0, 180.0)
                set_zoom(next)
                accept_event()

    func _on_front(point: Vector3) -> bool:
        var normal := Vector3(point.x, point.y / (Geo.POLAR_RATIO * Geo.POLAR_RATIO), point.z)
        return normal.dot(toward) > 0.0

    func _screen(point: Vector3) -> Vector2:
        return size * 0.5 + Vector2(point.dot(right), -point.dot(up)) * radius_px

    func _screen_geo(coordinate: PackedFloat64Array) -> Vector2:
        var ecef := Geo.ecef_m(coordinate[0], coordinate[1])
        return _screen_ecef(ecef[0], ecef[1], ecef[2])

    func _draw() -> void:
        if catalog == null:
            return
        if zoom < 3.0:
            var phi := deg_to_rad(latitude)
            var vertical := sqrt(pow(cos(phi) * Geo.POLAR_RATIO, 2.0) + pow(sin(phi), 2.0))
            draw_set_transform(size * 0.5, 0.0, Vector2(1.0, vertical))
            draw_circle(Vector2.ZERO, radius_px, Color(0.10, 0.23, 0.29, 0.21), true, -1.0, true)
            draw_arc(Vector2.ZERO, radius_px, 0.0, TAU, 128, Color(MINT, 0.42), 1.35, true)
            draw_set_transform(Vector2.ZERO)
        if not grid_lines.is_empty():
            draw_multiline(grid_lines, GRID, 0.7, true)
        if not major_contours.is_empty():
            draw_multiline(major_contours, Color(SOFT, 0.24), 0.72, true)
        if not coast_lines.is_empty():
            draw_multiline(coast_lines, Color(CANVAS, 0.48), 3.2, true)
            draw_multiline(coast_lines, Color(MINT, 0.65), 1.05, true)
        if not water_lines.is_empty():
            draw_multiline(water_lines, Color(LINK, 0.54), 0.90, true)
        if not link_lines.is_empty():
            draw_multiline(link_lines, Color(LINK, 0.66), 0.85, true)
        if not route_lines.is_empty():
            draw_multiline(route_lines, MINT, 1.20 if zoom >= 25.0 else 0.95, true)
        _draw_edges(link_edges, Color(LINK, 0.72), 0.75)
        _draw_edges(route_edges, MINT, 1.0)
        for route in catalog.entries:
            if not route.show_in_atlas and route != selected:
                continue
            var coords := route.center()
            var point := Geo.globe_point(coords[0], coords[1])
            if _on_front(point):
                draw_circle(_screen(point), 3.0, MINT if route == selected else SOFT, true, -1.0, true)
        if zoom >= 250.0:
            var bounds := Rect2(Vector2(15.0, 15.0), size - Vector2(30.0, 30.0))
            var labels: Array[Rect2] = []
            var font := ThemeDB.fallback_font
            for item in markers:
                var location: Vector3 = item.point
                if not _on_front(location):
                    continue
                var dot := _screen(location)
                if bounds.has_point(dot):
                    draw_circle(dot, 3.0, CANVAS, true, -1.0, true)
                    draw_arc(dot, 3.8, 0.0, TAU, 16, MINT, 1.15, true)
                    var width := font.get_string_size(item.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
                    var anchor := dot + Vector2(10.0, -7.0)
                    if anchor.x + width > bounds.end.x:
                        anchor.x = dot.x - width - 10.0
                    var label_box := Rect2(anchor - Vector2(4.0, 14.0), Vector2(width + 8.0, 19.0))
                    var overlaps := not bounds.encloses(label_box)
                    for shown in labels:
                        if shown.intersects(label_box):
                            overlaps = true
                            break
                    if not overlaps:
                        labels.append(label_box)
                        draw_string_outline(font, anchor, item.label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, 4, CANVAS)
                        draw_string(font, anchor, item.label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, SOFT)
        if player.size() >= 2:
            var point := Geo.globe_point(player[0], player[1])
            if _on_front(point):
                var mark := _screen_geo(player)
                var heading := Vector2.UP
                if course.size() >= 2:
                    heading = _screen_geo(course) - mark
                draw_marker.call(self, mark, heading, 12.0)
        if zoom >= 25.0:
            var metres_per_pixel := Geo.SEMI_MAJOR_M / radius_px
            var scale_m := pow(10.0, floor(log(110.0 * metres_per_pixel) / log(10.0)))
            if scale_m * 5.0 <= 110.0 * metres_per_pixel:
                scale_m *= 5.0
            elif scale_m * 2.0 <= 110.0 * metres_per_pixel:
                scale_m *= 2.0
            var start := Vector2(18.0, size.y - 20.0)
            var end := start + Vector2(scale_m / metres_per_pixel, 0.0)
            var text := "%.0f km" % (scale_m / 1000.0) if scale_m >= 1000.0 else "%.0f m" % scale_m
            draw_line(start, end, SOFT, 1.5, true)
            draw_line(start - Vector2(0, 3), start + Vector2(0, 3), SOFT, 1.5, true)
            draw_line(end - Vector2(0, 3), end + Vector2(0, 3), SOFT, 1.5, true)
            draw_string(ThemeDB.fallback_font, start - Vector2(0, 8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SOFT)
        var north := Vector2(size.x - 26.0, 30.0)
        draw_line(north, north + Vector2(0.0, 13.0), SOFT, 1.15, true)
        draw_string(ThemeDB.fallback_font, north + Vector2(-4.0, -4.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, SOFT)
        draw_rect(Rect2(Vector2.ONE, size - Vector2(2.0, 2.0)), Color(MINT, 0.19), false, 1.0)

    func _draw_edges(edges: Array[PackedVector2Array], color: Color, width: float) -> void:
        for line in edges:
            draw_polyline(line, color, width, true)

class RouteInset:
    extends Control
    signal destination_requested(station_m: float)
    signal destination_selected(station_m: float)
    var navigable := false
    var waypoint_labels: Array[Dictionary] = []
    var route: Routes.Route
    var chainage := PackedFloat64Array()
    var zoom := 1.0
    var pan := Vector2.ZERO
    var center_target := PackedFloat64Array()
    var press_at := Vector2.ZERO
    var was_dragged := false
    var double_click := false
    var selection := -1.0
    var draw_marker: Callable
    var shape := PackedVector2Array()
    var links: Array[PackedVector2Array] = []
    var player := PackedFloat64Array()
    var course := PackedFloat64Array()
    var anchor := PackedFloat64Array()
    var longitude_scale := 1.0
    var extent := Rect2()
    var pixels := PackedVector2Array()
    var link_pixels: Array[PackedVector2Array] = []
    var scale_factor := 1.0
    var offset := Vector2.ZERO
    var terrain_lines := PackedVector2Array()
    var detail_lines := PackedVector2Array()
    var shorelines: Array[PackedVector2Array] = []

    func _ready() -> void:
        resized.connect(_update_pixels)
        if navigable:
            _load_context.call_deferred()

    func _load_context() -> void:
        if route == null or route.id != "dn7c_full":
            return
        var layers := VectorLayers.new()
        layers.load_layers()
        var margin := Vector2(extent.size.y, extent.size.x / longitude_scale) * 0.65
        for row: Array in layers.visible_contours(anchor[0], anchor[1], margin, 100):
            var path: PackedVector3Array = row[1]
            var previous := Vector2.ZERO
            for i in path.size():
                var vertex := path[i]
                var longitude := rad_to_deg(atan2(vertex.z, vertex.x))
                var latitude := rad_to_deg(atan2(vertex.y / (Geo.POLAR_RATIO * Geo.POLAR_RATIO),
                    Vector2(vertex.x, vertex.z).length()))
                var point := Vector2((longitude - anchor[1]) * longitude_scale, anchor[0] - latitude)
                if i > 0:
                    if int(row[0]) % 200 == 0:
                        terrain_lines.append(previous)
                        terrain_lines.append(point)
                    else:
                        detail_lines.append(previous)
                        detail_lines.append(point)
                previous = point
        var lakes: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/dn7c-landmarks.json"))
        if lakes is Array:
            for entry: Dictionary in lakes:
                if entry.kind == "lake":
                    var shore := PackedVector2Array()
                    for pair: Array in entry.coordinates:
                        shore.append(_local(PackedFloat64Array(pair)))
                    if Geometry2D.triangulate_polygon(shore).size() > 0:
                        shorelines.append(shore)
        queue_redraw()

    func select_route(next_route: Routes.Route) -> void:
        route = next_route
        shape.clear()
        links.clear()
        chainage.clear()
        if route != null:
            anchor = route.center()
            longitude_scale = maxf(0.015, cos(deg_to_rad(anchor[0])))
            var stride := maxi(1, ceili(route.count() / 3600.0))
            for i in range(0, route.count() - 1, stride):
                shape.append(_local(route.coordinate_at(i)))
                chainage.append(route.stations[i])
            shape.append(_local(route.coordinate_at(route.count() - 1)))
            chainage.append(route.stations[-1])
            extent = Rect2(shape[0], Vector2.ZERO)
            for point in shape:
                extent = extent.expand(point)
            for path in route.connections:
                var link := PackedVector2Array()
                for i in range(0, path.size(), 2):
                    var point := Vector2(wrapf(path[i + 1] - anchor[1], -180.0, 180.0) * longitude_scale, anchor[0] - path[i])
                    link.append(point)
                    extent = extent.expand(point)
                links.append(link)
        _update_pixels()

    func _local(point: PackedFloat64Array) -> Vector2:
        return Vector2(wrapf(point[1] - anchor[1], -180.0, 180.0) * longitude_scale, anchor[0] - point[0])

    func _update_pixels() -> void:
        pixels.clear()
        link_pixels.clear()
        var padded_size := (size - Vector2(32.0, 30.0)).max(Vector2.ONE)
        scale_factor = minf(padded_size.x / maxf(extent.size.x, 0.000001),
            padded_size.y / maxf(extent.size.y, 0.000001)) * zoom
        var center := _local(center_target) if center_target.size() >= 2 else extent.get_center()
        offset = size * 0.5 - center * scale_factor + pan
        for point in shape:
            pixels.append(offset + point * scale_factor)
        for path in links:
            var computed := PackedVector2Array()
            for point in path:
                computed.append(offset + point * scale_factor)
            link_pixels.append(computed)
        queue_redraw()

    func _gui_input(event: InputEvent) -> void:
        if not navigable:
            return
        if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            if was_dragged or event.position.distance_to(press_at) > 5.0:
                was_dragged = true
                pan += event.relative
                _update_pixels()
            accept_event()
        elif event is InputEventMouseButton:
            if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
                nudge_zoom(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1, event.position)
                accept_event()
            elif event.button_index == MOUSE_BUTTON_LEFT:
                if event.pressed:
                    press_at = event.position
                    was_dragged = false
                    double_click = event.double_click
                elif not was_dragged and event.position.distance_to(press_at) <= 5.0:
                    var station := _station_at(event.position)
                    if station >= 0.0:
                        destination_selected.emit(station)
                        if double_click:
                            destination_requested.emit(station)
                accept_event()

    func nudge_zoom(step: int, anchor_pixel := Vector2.INF) -> void:
        var target := anchor_pixel if anchor_pixel.is_finite() else size * 0.5
        var previous := zoom
        zoom = clampf(zoom * pow(1.42, step), 1.0, 100.0)
        pan = Vector2.ZERO if zoom == 1.0 else pan + (target - offset) * (1.0 - zoom / previous)
        _update_pixels()

    func fit_route() -> void:
        zoom = 1.0
        pan = Vector2.ZERO
        center_target.clear()
        _update_pixels()

    func center_on(coordinates: PackedFloat64Array, next_zoom: float) -> void:
        if route == null or coordinates.size() < 2:
            return
        zoom = next_zoom
        center_target = coordinates.duplicate()
        pan = Vector2.ZERO
        _update_pixels()

    func _station_at(point: Vector2) -> float:
        var best := INF
        var station := -1.0
        for i in range(1, pixels.size()):
            var a := pixels[i - 1]
            var edge := pixels[i] - a
            var fraction := clampf((point - a).dot(edge) / maxf(edge.length_squared(), 0.000001), 0.0, 1.0)
            var distance := point.distance_squared_to(a + edge * fraction)
            if distance < best:
                best = distance
                station = lerpf(chainage[i - 1], chainage[i], fraction)
        return station

    func _draw() -> void:
        draw_rect(Rect2(Vector2.ZERO, size), Color("#152226") if navigable else Color(CANVAS, 0.23))
        if pixels.size() < 2 or size.x < 13.0 or size.y < 13.0:
            return
        if navigable:
            draw_set_transform(offset, 0.0, Vector2.ONE * scale_factor)
            if not terrain_lines.is_empty():
                draw_multiline(terrain_lines, Color("#354746"), -1.0)
            if zoom > 2.0 and not detail_lines.is_empty():
                draw_multiline(detail_lines, Color("#263638"), -1.0)
            for shore in shorelines:
                draw_colored_polygon(shore, Color("#244859"))
            draw_set_transform(Vector2.ZERO)
            _draw_scale()
        for path in link_pixels:
            draw_polyline(path, Color(LINK, 0.65), 0.75, true)
        draw_polyline(pixels, MINT, 2.4 if navigable else 1.05, true)
        draw_circle(pixels[0], 3.0, MINT, true, -1.0, true)
        if navigable:
            var labels: Array[Rect2] = []
            for entry in waypoint_labels:
                var mark := offset + _local(route.coordinate_at_station(float(entry.station_m))) * scale_factor
                if Rect2(Vector2(5, 5), size - Vector2(10, 10)).has_point(mark):
                    draw_circle(mark, 3.4, AMBER, true, -1.0, true)
                    var width := ThemeDB.fallback_font.get_string_size(entry.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
                    var origin := mark + Vector2(7.0 if mark.x + width + 10.0 < size.x else -width - 7.0, -5.0)
                    var area := Rect2(origin - Vector2(3.0, 12.0), Vector2(width + 6.0, 17.0))
                    if labels.any(func(existing: Rect2) -> bool: return existing.intersects(area)):
                        continue
                    draw_string(ThemeDB.fallback_font, origin, entry.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SOFT)
                    labels.append(area)
        if player.size() >= 2:
            var mark := offset + _local(player) * scale_factor
            if Rect2(Vector2(6, 6), size - Vector2(12, 12)).has_point(mark):
                var heading := _local(course) - _local(player) if course.size() >= 2 else Vector2.UP
                draw_marker.call(self, mark, heading, 7.0)
        if navigable and selection >= 0.0:
            var pin := offset + _local(route.coordinate_at_station(selection)) * scale_factor
            draw_circle(pin, 7.0, Color(CANVAS, 0.95), true, -1.0, true)
            draw_arc(pin, 7.0, 0.0, TAU, 22, AMBER, 2.0, true)
        draw_rect(Rect2(Vector2.ZERO, size), Color(MINT, 0.15), false, 1.0)
        draw_string(ThemeDB.fallback_font, Vector2(size.x - 26.0, 27.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, SOFT)

    func _draw_scale() -> void:
        var pixels_per_km := scale_factor / (Geo.SEMI_MAJOR_M * PI / 180000.0)
        var length_km := pow(10.0, floor(log(95.0 / pixels_per_km) / log(10.0)))
        if length_km * 5.0 * pixels_per_km <= 95.0:
            length_km *= 5.0
        elif length_km * 2.0 * pixels_per_km <= 95.0:
            length_km *= 2.0
        var start := Vector2(17, size.y - 17)
        var end := start + Vector2(length_km * pixels_per_km, 0)
        draw_line(start, end, SOFT, 1.0, true)
        draw_line(start - Vector2(0, 3), start + Vector2(0, 3), SOFT, 1.0)
        draw_line(end - Vector2(0, 3), end + Vector2(0, 3), SOFT, 1.0)
        var caption := "%.0f km" % length_km if length_km >= 1.0 else "%.0f m" % (length_km * 1000)
        draw_string(ThemeDB.fallback_font, start - Vector2(0, 8), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SOFT)

var catalog: Routes
var live_route: Routes.Route
var live_waypoints: Array[Dictionary] = []
var globe: Globe
var inset: RouteInset
var selector: OptionButton
var position_label: Label
var route_label: Label
var coords := PackedFloat64Array()
var course := PackedFloat64Array()
var speed_kmh := 0.0
var selected: Routes.Route
var choices: Array[Routes.Route] = []
var teleport_map := false
var can_switch_view := false
var close_hint := "Esc"
var _search: LineEdit
var _results: ItemList
var _results_data: Array = []
var _destination_label: Label
var _go: Button
var _close: Button

func _ready() -> void:
    theme = UI.shared()
    mouse_filter = Control.MOUSE_FILTER_STOP
    var background := ColorRect.new()
    var veil := ShaderMaterial.new()
    veil.shader = ATLAS_GLASS
    background.material = veil
    background.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(background)
    background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    var margin := MarginContainer.new()
    for edge in ["left", "right", "top", "bottom"]:
        margin.add_theme_constant_override("margin_" + edge, 20)
    add_child(margin)
    margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 13)
    margin.add_child(column)
    var header := HBoxContainer.new()
    header.add_theme_constant_override("separation", 8)
    column.add_child(header)
    var title := UI.label("Hartă traseu" if teleport_map else "Atlas global", 30)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    header.add_child(title)
    if can_switch_view:
        UI.action(header, "Atlas global" if teleport_map else "Hartă traseu",
            func() -> void: view_requested.emit(teleport_map))
    _close = UI.action(header, "Înapoi   " + close_hint, func() -> void: close_requested.emit())

    var content := BoxContainer.new()
    content.add_theme_constant_override("separation", 16)
    content.size_flags_vertical = Control.SIZE_EXPAND_FILL
    column.add_child(content)
    resized.connect(func() -> void: _fit_atlas(content))
    var map_frame := PanelContainer.new()
    map_frame.add_theme_stylebox_override("panel", UI.box(Color(CANVAS, 0.88), 8, 2, UI.LINE))
    map_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    map_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
    map_frame.custom_minimum_size.y = 165
    content.add_child(map_frame)
    if teleport_map:
        inset = _create_inset(true)
        map_frame.add_child(inset)
        selected = live_route
        inset.select_route(live_route)
        inset.destination_selected.connect(_select_destination)
        inset.destination_requested.connect(func(station: float) -> void: destination_requested.emit(station))
    else:
        globe = Globe.new()
        globe.catalog = catalog
        globe.draw_marker = _draw_player
        globe.clip_contents = true
        map_frame.add_child(globe)

    var sidebar := PanelContainer.new()
    sidebar.custom_minimum_size.x = 275
    sidebar.size_flags_vertical = Control.SIZE_EXPAND_FILL
    sidebar.add_theme_stylebox_override("panel", UI.card(13))
    content.add_child(sidebar)
    var scroller := ScrollContainer.new()
    scroller.follow_focus = true
    scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    sidebar.add_child(scroller)
    var side := VBoxContainer.new()
    side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    side.add_theme_constant_override("separation", 9)
    scroller.add_child(side)
    side.add_child(UI.label("Repere pe traseu" if teleport_map else "Caută în atlas", 18, UI.ACCENT))
    _search = LineEdit.new()
    _search.placeholder_text = "Nume sau km" if teleport_map else "Traseu, regiune sau lat, lon"
    _search.tooltip_text = "Ctrl + F"
    _search.text_changed.connect(_filter)
    _search.text_submitted.connect(_submit_search)
    side.add_child(_search)
    _results = ItemList.new()
    _results.custom_minimum_size.y = 94
    _results.item_selected.connect(_choose_result)
    _results.item_activated.connect(_choose_result)
    side.add_child(_results)

    if teleport_map:
        _destination_label = _label("Selectează un reper sau un punct pe traseu.", 15, UI.MUTED)
        side.add_child(_destination_label)
        _go = UI.action(side, "Teleportează", func() -> void: destination_requested.emit(inset.selection), true)
        _go.disabled = true
    else:
        selector = OptionButton.new()
        selector.fit_to_longest_item = false
        for route in catalog.entries:
            if route.show_in_atlas or route == live_route:
                choices.append(route)
                selector.add_item(route.label)
        selector.item_selected.connect(_select)
        side.add_child(selector)
        route_label = _label("", 15, UI.MUTED)
        side.add_child(route_label)
        inset = _create_inset(false)
        inset.custom_minimum_size.y = 92
        side.add_child(inset)

    var recenter := UI.action(side, "Centrează pe mine", focus_player)
    recenter.disabled = live_route == null
    var zoom_controls := HBoxContainer.new()
    zoom_controls.add_theme_constant_override("separation", 6)
    side.add_child(zoom_controls)
    for step in [-1, 1]:
        var adjust := UI.action(zoom_controls, "−" if step < 0 else "+", _nudge_map.bind(step))
        adjust.alignment = HORIZONTAL_ALIGNMENT_CENTER
        adjust.custom_minimum_size.x = 38.0
        adjust.tooltip_text = "Depărtează" if step < 0 else "Apropie"
    var fit := UI.action(zoom_controls, "Traseu complet" if teleport_map else "Glob întreg", _fit_view)
    fit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    position_label = _label("", 14, UI.MUTED)
    side.add_child(position_label)

    var footer := HBoxContainer.new()
    var help := _label("Trage pentru deplasare  ·  Rotiță pentru zoom" +
        ("  ·  Dublu click pentru teleportare" if teleport_map else "  ·  Traseu și legături rutiere"), 13, SOFT)
    help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    footer.add_child(help)
    var credits := LinkButton.new()
    credits.text = "© OpenStreetMap"
    credits.uri = "https://www.openstreetmap.org/copyright"
    credits.add_theme_font_size_override("font_size", 13)
    footer.add_child(credits)
    column.add_child(footer)
    _fit_atlas(content)
    if not teleport_map and not choices.is_empty():
        var index := maxi(0, choices.find(live_route))
        selector.select(index)
        _select(index)
    _filter("")

func _fit_atlas(content: BoxContainer) -> void:
    content.vertical = size.x < 735
    if content.get_child_count() == 2:
        var side := content.get_child(1) as PanelContainer
        side.custom_minimum_size.y = 176.0 if content.vertical else 0.0

func _create_inset(navigable: bool) -> RouteInset:
    var view := RouteInset.new()
    view.navigable = navigable
    view.clip_contents = true
    view.waypoint_labels = live_waypoints
    view.draw_marker = _draw_player
    return view

func _fit_view() -> void:
    if teleport_map:
        inset.fit_route()
    else:
        globe.set_zoom(1.0)

func _nudge_map(step: int) -> void:
    if teleport_map:
        inset.nudge_zoom(step)
    else:
        globe.nudge_zoom(step)

func _filter(query: String) -> void:
    _results.clear()
    _results_data.clear()
    var term := query.strip_edges().to_lower()
    if teleport_map:
        for entry in live_waypoints:
            if term.is_empty() or term in str(entry.label).to_lower():
                _results.add_item("%s   ·   km %.1f" % [entry.label, float(entry.station_m) / 1000.0])
                _results_data.append(entry.station_m)
        var distance := term.trim_prefix("km").strip_edges().replace(",", ".")
        if distance.is_valid_float() and float(distance) >= 0.0 and float(distance) * 1000.0 <= live_route.length_m:
            _results.add_item("Kilometrul %.2f" % float(distance))
            _results_data.append(float(distance) * 1000.0)
    else:
        for index in choices.size():
            var route := choices[index]
            if term.is_empty() or term in (route.label + " " + route.region + " " + route.id).to_lower():
                _results.add_item(route.label)
                _results_data.append(index)
        var parts := term.split(",")
        if parts.size() == 2 and parts[0].strip_edges().is_valid_float() and parts[1].strip_edges().is_valid_float():
            var point := PackedFloat64Array([parts[0].to_float(), parts[1].to_float()])
            if absf(point[0]) <= 90 and absf(point[1]) <= 180:
                _results.add_item(Geo.format_lat_lon(point))
                _results_data.append(point)
    if _results_data.is_empty():
        _results.set_item_disabled(_results.add_item("Niciun rezultat"), true)

func _submit_search(_query: String) -> void:
    if not _results_data.is_empty():
        _results.select(0)
        _choose_result(0)

func _choose_result(index: int) -> void:
    var target: Variant = _results_data[index]
    if teleport_map:
        _select_destination(float(target))
        inset.center_on(live_route.coordinate_at_station(float(target)), maxf(2.0, inset.zoom))
    elif target is PackedFloat64Array:
        globe.center_on(target, 80.0)
        route_label.text = Geo.format_lat_lon(target)
    else:
        selector.select(int(target))
        _select(int(target))

func _select_destination(station_m: float) -> void:
    inset.selection = station_m
    inset.queue_redraw()
    var caption := "Punct pe DN7C"
    for entry in live_waypoints:
        if absf(float(entry.station_m) - station_m) < 80.0:
            caption = entry.label
            break
    _destination_label.text = "%s\nkm %.2f  ·  %s" % [caption, station_m / 1000.0,
        Geo.format_lat_lon(live_route.coordinate_at_station(station_m))]
    _go.disabled = false

func focus_search() -> void:
    _search.grab_focus()

func focus_default() -> void:
    _close.grab_focus()

func set_close_hint(hint: String) -> void:
    close_hint = hint
    _close.text = "Înapoi   " + hint

func _label(value: String, font_size: int, tint: Color = Color("#e9f1f5")) -> Label:
    var label := Label.new()
    label.text = value
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.add_theme_font_size_override("font_size", font_size)
    label.add_theme_color_override("font_color", tint)
    label.add_theme_color_override("font_shadow_color", Color(CANVAS, 0.85))
    label.add_theme_constant_override("shadow_offset_x", 1)
    label.add_theme_constant_override("shadow_offset_y", 1)
    return label

func _select(index: int, player_view: bool = false) -> void:
    selected = choices[index]
    globe.live_markers.clear()
    if selected == live_route:
        globe.live_markers.assign(live_waypoints)
    globe.select_route(selected)
    globe.center_on(coords if player_view else selected.center(), PLAYER_ZOOM if player_view else 1.0)
    inset.select_route(selected)
    route_label.text = "%s\n%s  ·  %.2f km" % [selected.region,
        "Circuit" if selected.closed else "Drum", selected.length_m / 1000.0]
    if selected.connection_distance_m > 0.0:
        route_label.text += "  +  %.1f km legături" % (selected.connection_distance_m / 1000.0)
    _update_player()

func set_player(coordinates: PackedFloat64Array, direction_point: PackedFloat64Array, velocity_kmh: float) -> void:
    coords = coordinates
    course = direction_point
    speed_kmh = velocity_kmh
    _update_player()

func _update_player() -> void:
    if inset == null:
        return
    if teleport_map:
        inset.player = coords
        inset.course = course
        inset.queue_redraw()
        if coords.size() >= 3:
            position_label.text = "Poziția ta\n%s\nAltitudine %.0f m  ·  %.0f km/h" % [
                Geo.format_lat_lon(coords), coords[2], speed_kmh]
        return
    globe.player = coords
    globe.course = course
    globe.queue_redraw()
    inset.player = coords if selected == live_route else PackedFloat64Array()
    inset.course = course if selected == live_route else PackedFloat64Array()
    inset.queue_redraw()
    if coords.size() >= 3:
        var heading_label := ""
        if course.size() >= 2:
            var east := wrapf(course[1] - coords[1], -180.0, 180.0) * cos(deg_to_rad(coords[0]))
            var north := course[0] - coords[0]
            var degrees := posmod(roundi(rad_to_deg(atan2(east, north))), 360)
            heading_label = "\nDirecție %03d°   ·   %.0f km/h" % [degrees, speed_kmh]
        position_label.text = "Poziția ta\n%s\nAltitudine %.0f m%s" % [Geo.format_lat_lon(coords), coords[2], heading_label]
    else:
        position_label.text = ""

func focus_player() -> void:
    if teleport_map:
        inset.center_on(coords, maxf(4.0, inset.zoom))
        return
    if coords.size() < 2:
        return
    var index := choices.find(live_route)
    if index >= 0 and live_route != selected:
        selector.select(index)
        _select(index, true)
    else:
        globe.center_on(coords, PLAYER_ZOOM)
