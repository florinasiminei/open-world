extends RefCounted

const CELL_M := 8.0

class Basin:
    var center: Vector2
    var axis: Vector2
    var radius: Vector2
    var floor_y: float
    var retained_depth: float
    var fill_start: float
    var fill_full: float

    func fill_depth(wetness: float) -> float:
        return retained_depth * smoothstep(fill_start, fill_full, wetness)

var _cells: Dictionary = {}

func build(defects: Array[Dictionary], point_at: Callable) -> void:
    _cells.clear()
    for defect in defects:
        var station: float = defect.station_m
        var before: Vector3 = point_at.call(station - 2.0)
        var after: Vector3 = point_at.call(station + 2.0)
        var base: Vector3 = point_at.call(station)
        var basin := Basin.new()
        basin.center = Vector2(defect.east_m, defect.south_m)
        basin.axis = Vector2(after.x - before.x, after.z - before.z).normalized()
        basin.radius = Vector2(defect.half_width_m, defect.half_length_m) * 1.27
        var crown := 0.075 * maxf(0.0, 1.0 - absf(defect.offset_m) / 3.5)
        var grade := absf(after.y - before.y) / 4.0
        var lip_drop := grade * basin.radius.y + 0.022 * basin.radius.x
        basin.floor_y = base.y + crown - float(defect.depth_m)
        basin.retained_depth = maxf(0.0, float(defect.depth_m) - lip_drop - 0.005)
        if defect.has("floor_local_y") and defect.has("spill_local_y"):
            basin.floor_y = float(defect.floor_local_y)
            basin.retained_depth = maxf(0.0, float(defect.spill_local_y) - basin.floor_y)
        if basin.retained_depth < 0.002:
            continue
        var catchment := 0.5 + 0.5 * sin(float(defect.shape_seed) * 2.71)
        var sag := bool(defect.get("settlement", false))
        basin.fill_start = lerpf(0.24, 0.39, catchment) - (0.075 if sag else 0.0)
        basin.fill_full = lerpf(0.69, 0.98, catchment) - (0.045 if sag else 0.0)
        var reach := Vector2.ONE * maxf(basin.radius.x, basin.radius.y)
        var first := _cell(basin.center - reach)
        var last := _cell(basin.center + reach)
        for x in range(first.x, last.x + 1):
            for z in range(first.y, last.y + 1):
                var cell := Vector2i(x, z)
                if not _cells.has(cell):
                    _cells[cell] = []
                _cells[cell].append(basin)

func depth_at(ground: Vector3, wetness: float) -> float:
    var here := Vector2(ground.x, ground.z)
    var candidates: Variant = _cells.get(_cell(here))
    if candidates == null:
        return 0.0
    var result := 0.0
    for basin: Basin in candidates:
        var offset := here - basin.center
        var ellipse := Vector2(offset.dot(basin.axis.orthogonal()), offset.dot(basin.axis)) / basin.radius
        if ellipse.length_squared() <= 1.0:
            var fill := basin.fill_depth(wetness)
            var waterline := basin.floor_y + fill
            result = maxf(result, clampf(waterline - ground.y, 0.0, fill))
    return result

func waterline_at(center: Vector2, wetness: float) -> float:
    var candidates: Variant = _cells.get(_cell(center))
    if candidates != null:
        for basin: Basin in candidates:
            if basin.center.distance_squared_to(center) < 0.0001:
                var fill := basin.fill_depth(wetness)
                if fill > 0.0:
                    return basin.floor_y + fill
    return -1000000.0

func _cell(point: Vector2) -> Vector2i:
    return Vector2i(floori(point.x / CELL_M), floori(point.y / CELL_M))
