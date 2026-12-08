extends RefCounted

const CELL_M := 48.0
const SEARCH_RADIUS_M := 60.0

var points: PackedVector3Array
var stations: PackedFloat32Array
var cells: Dictionary = {}

func _init(centerline: PackedVector3Array, chainage: PackedFloat32Array) -> void:
    points = centerline
    stations = chainage
    for i in range(points.size() - 1):
        var a := _cell(points[i])
        var b := _cell(points[i + 1])
        for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
            for z in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
                var key := Vector2i(x, z)
                if not cells.has(key):
                    cells[key] = []
                cells[key].append(i)

func project_station(position: Vector3) -> float:
    var center := _cell(position)
    var best := SEARCH_RADIUS_M * SEARCH_RADIUS_M
    var result := -1.0
    var span := ceili(SEARCH_RADIUS_M / CELL_M)
    for x in range(center.x - span, center.x + span + 1):
        for z in range(center.y - span, center.y + span + 1):
            for i: int in cells.get(Vector2i(x, z), []):
                var a := points[i]
                var segment := points[i + 1] - a
                var denominator := segment.length_squared()
                if denominator <= 0.00001:
                    continue
                var fraction := clampf((position - a).dot(segment) / denominator, 0.0, 1.0)
                var separation := position.distance_squared_to(a + fraction * segment)
                if separation < best:
                    best = separation
                    result = lerpf(stations[i], stations[i + 1], fraction)
    return result

func _cell(position: Vector3) -> Vector2i:
    return Vector2i(floori(position.x / CELL_M), floori(position.z / CELL_M))
