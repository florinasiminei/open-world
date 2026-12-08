extends RefCounted

const Geo := preload("res://native/world/earth_geodesy.gd")
const DATA := "res://assets/world/"
const CONTOUR_SCALE := 100000.0
const CONTOUR_TILES_PER_DEGREE := 20.0
const GRID_STEPS := [15.0, 10.0, 5.0, 2.0, 1.0, 0.5, 0.25, 0.10, 0.05, 0.02, 0.01, 0.005, 0.002, 0.001]

var coastlines: Array[PackedVector3Array] = []
var _index: Dictionary = {}
var _cache: Dictionary = {}
var _contours: FileAccess

func load_layers() -> void:
    var package: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA + "atlas-vectors.json"))
    if package is Dictionary:
        for line: Array in package.get("coastlines", []):
            var path := PackedVector3Array()
            for i in range(0, line.size() - 1, 2):
                path.append(Geo.globe_point(line[i], line[i + 1]))
            coastlines.append(path)
    _contours = FileAccess.open(DATA + "dn7c-contours.bin", FileAccess.READ)
    if _contours == null or _contours.get_buffer(4).get_string_from_ascii() != "OVC1":
        _contours = null
        return
    for i in range(_contours.get_32()):
        var cell := Vector2i(_contours.get_32(), _contours.get_32())
        _index[cell] = Vector2i(_contours.get_32(), _contours.get_32())

func visible_contours(latitude: float, longitude: float, margins: Vector2, height_step: int) -> Array:
    var paths := []
    if _contours == null:
        return paths
    # A piece can span up to forty DEM intervals around its bucket.
    var extent := margins + Vector2(0.06, 0.07)
    var first := Vector2i(Vector2(latitude - extent.x, longitude - extent.y) * CONTOUR_TILES_PER_DEGREE)
    var last := Vector2i(Vector2(latitude + extent.x, longitude + extent.y) * CONTOUR_TILES_PER_DEGREE)
    for cell: Vector2i in _index:
        if cell.x < first.x or cell.x > last.x or cell.y < first.y or cell.y > last.y:
            continue
        if not _cache.has(cell):
            _cache[cell] = _read_tile(_index[cell])
        for row: Array in _cache[cell]:
            if int(row[0]) % height_step == 0:
                paths.append(row)
    return paths

func _read_tile(location: Vector2i) -> Array:
    var paths := []
    _contours.seek(location.x)
    for i in range(location.y):
        var elevation := _contours.get_16()
        var count := _contours.get_16()
        var path := PackedVector3Array()
        path.resize(count)
        for j in range(count):
            var lat := _contours.get_32() / CONTOUR_SCALE
            var lon := _contours.get_32() / CONTOUR_SCALE
            path[j] = Geo.globe_point(lat, lon)
        paths.append([elevation, path])
    return paths

static func graticule(latitude: float, longitude: float, margins: Vector2, globe: bool) -> Array[PackedVector3Array]:
    var spaced: float = GRID_STEPS[0]
    if not globe:
        for step: float in GRID_STEPS:
            if step >= margins.x * 0.28:
                spaced = step
    var lat_min := -90.0 if globe else maxf(-90.0, latitude - margins.x - spaced)
    var lat_max := 90.0 if globe else minf(90.0, latitude + margins.x + spaced)
    var lon_min := -180.0 if globe else longitude - margins.y - spaced
    var lon_max := 180.0 if globe else longitude + margins.y + spaced
    var paths: Array[PackedVector3Array] = []
    for band in range(ceili(lat_min / spaced), floori(lat_max / spaced) + 1):
        var path := PackedVector3Array()
        var count := maxi(2, ceili((lon_max - lon_min) / (3.0 if globe else spaced)))
        for i in range(count + 1):
            path.append(Geo.globe_point(band * spaced, lerpf(lon_min, lon_max, float(i) / count)))
        paths.append(path)
    for band in range(ceili(lon_min / spaced), floori(lon_max / spaced) + 1):
        var path := PackedVector3Array()
        var count := maxi(2, ceili((lat_max - lat_min) / (3.0 if globe else spaced)))
        for i in range(count + 1):
            path.append(Geo.globe_point(lerpf(lat_min, lat_max, float(i) / count), band * spaced))
        paths.append(path)
    return paths
