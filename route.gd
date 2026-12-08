extends RefCounted

const BIN := 54.0
const MAX_POTHOLES := 8

var title: String
var width: float
var shoulder: float
var dirt: bool
var points := PackedVector2Array()
var grades := PackedFloat32Array()
var distances := PackedFloat32Array()
var gates := PackedInt32Array()
var cells: Dictionary = {}
var bounds: Rect2
var length := 0.0
var radius: float
var potholes := PackedVector4Array()

func _init(surface: RefCounted, label: String, nodes: PackedVector2Array, lanes: float, gravel: bool) -> void:
    radius = surface.RADIUS
    title = label
    width = lanes
    shoulder = width * 0.5 + 18.0
    dirt = gravel
    for i in range(nodes.size()):
        var a := nodes[posmod(i - 1, nodes.size())]
        var b := nodes[i]
        var c := nodes[(i + 1) % nodes.size()]
        var d := nodes[(i + 2) % nodes.size()]
        var steps := maxi(2, ceili(b.distance_to(c) / 4.5))
        for j in range(steps):
            var p := b.cubic_interpolate(c, a, d, float(j) / steps)
            points.append(p)
            grades.append(maxf(5.5, surface.natural(surface.direction(p))))
    for k in range(12):
        var next := grades.duplicate()
        for i in range(grades.size()):
            next[i] = 0.48 * grades[i] + 0.26 * (grades[posmod(i - 1, grades.size())] + grades[(i + 1) % grades.size()])
        grades = next
    _limit_grade(0.17 if dirt else 0.125)
    bounds = Rect2(points[0], Vector2.ZERO)
    for i in range(points.size()):
        var a := points[i]
        var b := points[(i + 1) % points.size()]
        distances.append(length)
        length += a.distance_to(b)
        bounds = bounds.expand(a)
        var lo := Vector2i(((a.min(b) - Vector2.ONE * shoulder) / BIN).floor())
        var hi := Vector2i(((a.max(b) + Vector2.ONE * shoulder) / BIN).floor())
        for y in range(lo.y, hi.y + 1):
            for x in range(lo.x, hi.x + 1):
                var cell := Vector2i(x, y)
                if not cells.has(cell):
                    cells[cell] = []
                cells[cell].append(i)
    bounds = bounds.grow(shoulder)
    for i in range(8):
        var offset := length * i / 8.0
        var index := 0
        while index < distances.size() - 1 and distances[index] < offset:
            index += 1
        gates.append(index)

func _limit_grade(maximum_slope: float) -> void:
    var lower := grades.duplicate()
    var upper := grades.duplicate()
    # Envelopes in both directions keep the seam and the rest of the closed loop within grade.
    for pass_index in range(2):
        for i in range(points.size()):
            var next := (i + 1) % points.size()
            var delta := points[i].distance_to(points[next]) * maximum_slope
            lower[next] = minf(lower[next], lower[i] + delta)
            upper[next] = maxf(upper[next], upper[i] - delta)
        for i in range(points.size() - 1, -1, -1):
            var prev := posmod(i - 1, points.size())
            var delta := points[i].distance_to(points[prev]) * maximum_slope
            lower[prev] = minf(lower[prev], lower[i] + delta)
            upper[prev] = maxf(upper[prev], upper[i] - delta)
    for i in range(grades.size()):
        grades[i] = (lower[i] + upper[i]) * 0.5

func probe(p: Vector2) -> Vector3:
    var closest := _project(p)
    return Vector3(absf(closest.x), closest.y, closest.z)

func _project(p: Vector2) -> Vector4:
    if not bounds.has_point(p):
        return Vector4(INF, 0, -1, 0)
    var best := INF
    var best_height := 0.0
    var best_index := -1
    var best_t := 0.0
    var side := 1.0
    var cell := Vector2i((p / BIN).floor())
    for i: int in cells.get(cell, []):
        var next := (i + 1) % points.size()
        var delta := points[next] - points[i]
        var t := clampf((p - points[i]).dot(delta) / delta.length_squared(), 0.0, 1.0)
        var dist := p.distance_squared_to(points[i] + delta * t)
        if dist < best:
            best = dist
            best_height = lerpf(grades[i], grades[next], t)
            best_index = i
            best_t = t
            side = -1.0 if (p - points[i]).dot(Vector2(delta.y, -delta.x)) < 0.0 else 1.0
    return Vector4(sqrt(best) * side, best_height, best_index, best_t)

func set_potholes(spec: Variant) -> bool:
    if not spec is Array or spec.size() > MAX_POTHOLES:
        return false
    for row: Variant in spec:
        if not row is Array or row.size() != 4:
            return false
        for value: Variant in row:
            if not (value is float or value is int) or not is_finite(float(value)):
                return false
        var spot := Vector4(row[0], row[1], row[2], row[3])
        if spot.x <= 0.0 or spot.x >= 1.0 or spot.y < 0.0 or spot.y >= length or spot.z < 0.35 or spot.z > minf(1.7, minf(spot.x, 1.0 - spot.x) * width) or spot.w <= 0.0 or spot.w > 0.24:
            return false
        potholes.append(spot)
    return true

func _row_length(index: int, t: float) -> float:
    var next := distances[index + 1] if index + 1 < distances.size() else length
    return lerpf(distances[index], next, t)

func coordinate(distance: float, across: float) -> Vector2:
    var offset := fposmod(distance, length)
    var point := maxi(0, distances.bsearch(offset, false) - 1)
    var a := points[point]
    var b := points[(point + 1) % points.size()]
    var axis := (b - a).normalized()
    var progress := (offset - distances[point]) / (_row_length(point, 1.0) - distances[point])
    return a.lerp(b, progress) + Vector2(axis.y, -axis.x) * ((across - 0.5) * width)

func _bowl(spot: Vector4, u: float, distance: float) -> float:
    var delta := absf(spot.y - distance)
    var along := minf(delta, length - delta)
    if along >= spot.z:
        return 0.0
    return 1.0 - smoothstep(0.13, 1.0, Vector2((spot.x - u) * width, along).length() / spot.z)

func _drop(u: float, distance: float) -> float:
    var drop := 0.0
    for spot in potholes:
        drop = maxf(drop, spot.w * _bowl(spot, u, distance))
    return drop

func contact(p: Vector2, wetness: float) -> Vector4:
    var closest := _project(p)
    if absf(closest.x) >= width * 0.5:
        return Vector4(INF, 0, 0, wetness * 0.62)
    var distance := _row_length(int(closest.z), closest.w)
    var u := closest.x / width + 0.5
    var water := 0.0
    var drop := 0.0
    for spot in potholes:
        var bowl := _bowl(spot, u, distance)
        drop = maxf(drop, spot.w * bowl)
        water = maxf(water, bowl)
    var film := wetness * (0.50 if dirt else 0.69)
    return Vector4(absf(closest.x), closest.y + 0.09 - drop, drop, clampf(film + water * wetness * 0.54, 0.0, 1.0))

func _direction(p: Vector2) -> Vector3:
    var xy := p / radius
    return Vector3(xy.x, sqrt(maxf(0.0, 1.0 - xy.length_squared())), -xy.y)

func heading(i: int) -> Vector3:
    var d := _direction(points[i])
    return (_direction(points[(i + 1) % points.size()]) - _direction(points[posmod(i - 1, points.size())])).slide(d).normalized()

func point3(i: int, offset: float = 0.0, raise: float = 0.0) -> Vector3:
    var d := _direction(points[i])
    var side := heading(i).cross(d)
    return (d + side * offset / radius).normalized() * (radius + grades[i] + raise)

func mesh() -> ArrayMesh:
    var vertices := PackedVector3Array()
    var normals := PackedVector3Array()
    var uv := PackedVector2Array()
    var indices := PackedInt32Array()
    const CROSS := 28
    var rows := PackedVector2Array()
    for i in range(points.size() + 1):
        var point := i % points.size()
        rows.append(Vector2(point, 0.0))
        if i >= points.size():
            continue
        var a := distances[i]
        var b := _row_length(i, 1.0)
        for spot in potholes:
            var delta := absf(spot.y - (a + b) * 0.5)
            if minf(delta, length - delta) <= spot.z + (b - a) * 0.5:
                var sections := ceili((b - a) / 0.21)
                for j in range(1, sections):
                    rows.append(Vector2(i, float(j) / sections))
                break
    for i in range(rows.size()):
        var point := int(rows[i].x)
        var next := (point + 1) % points.size()
        var fraction := rows[i].y
        var offset := length if i == rows.size() - 1 else _row_length(point, fraction)
        var center := point3(point, 0.0, 0.09)
        var axis := heading(point).cross(center.normalized())
        var center_radius := center.length()
        var target := point3(next, 0.0, 0.09) if fraction > 0.0 else center
        var target_axis := heading(next).cross(target.normalized()) if fraction > 0.0 else axis
        var target_radius := target.length()
        for j in range(CROSS + 1):
            var across := float(j) / CROSS
            var lateral := (across - 0.5) * width
            var p := (center + axis * lateral * (center_radius / radius)).normalized() * center_radius
            if fraction > 0.0:
                var ahead := (target + target_axis * lateral * (target_radius / radius)).normalized() * target_radius
                p = p.lerp(ahead, fraction)
            var normal := p.normalized()
            vertices.append(p - normal * _drop(across, offset))
            normals.append(normal)
            uv.append(Vector2(across, offset))
            if i < rows.size() - 1 and j < CROSS:
                var k := i * (CROSS + 1) + j
                indices.append_array([k, k + CROSS + 1, k + 1, k + 1, k + CROSS + 1, k + CROSS + 2])
    var stride := CROSS + 1
    for i in range(rows.size()):
        for j in range(stride):
            var across := vertices[i * stride + mini(j + 1, CROSS)] - vertices[i * stride + maxi(j - 1, 0)]
            var along := vertices[mini(i + 1, rows.size() - 1) * stride + j] - vertices[maxi(i - 1, 0) * stride + j]
            var normal := across.cross(along).normalized()
            if normal.length_squared() > 0.0:
                normals[i * stride + j] = normal
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = vertices
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_TEX_UV] = uv
    arrays[Mesh.ARRAY_INDEX] = indices
    var result := ArrayMesh.new()
    result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
    return result
