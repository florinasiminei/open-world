extends RefCounted

const Geo := preload("res://native/world/earth_geodesy.gd")
const DEFAULT_CATALOG := "res://assets/world/earth_routes.json"

class Route:
    var id: String
    var label: String
    var region: String
    var closed: bool
    var length_m: float
    var centerline_csv: String
    var land_cover: Dictionary = {}
    var drive_asset_dir: String
    var spawn_station_m: float
    var show_in_atlas := true
    var waypoints: Array[Dictionary] = []
    var tunnels := PackedVector2Array()
    var potholes: Array[Dictionary] = []
    var connections: Array[PackedFloat64Array] = []
    var connection_distance_m := 0.0
    var coordinates := PackedFloat64Array()
    var stations := PackedFloat64Array()
    var widths_m := PackedFloat32Array()
    var utm_zone := 0
    var south := false
    var east_origin_m: float
    var north_origin_m: float
    var elevation_origin_m: float

    func coordinate_at(index: int) -> PackedFloat64Array:
        return PackedFloat64Array([coordinates[index * 2], coordinates[index * 2 + 1]])

    func center() -> PackedFloat64Array:
        return coordinate_at(count() / 2)

    func count() -> int:
        return coordinates.size() / 2

    func coordinate_at_station(distance_m: float) -> PackedFloat64Array:
        var after := clampi(stations.bsearch(distance_m), 1, stations.size() - 1)
        var before := after - 1
        var amount := clampf(inverse_lerp(stations[before], stations[after], distance_m), 0.0, 1.0)
        var a := coordinate_at(before)
        var b := coordinate_at(after)
        return PackedFloat64Array([lerpf(a[0], b[0], amount),
            wrapf(a[1] + wrapf(b[1] - a[1], -180.0, 180.0) * amount, -180.0, 180.0)])

    func local_to_geo(local_position: Vector3) -> PackedFloat64Array:
        if utm_zone == 0:
            return PackedFloat64Array()
        var sample := Geo.utm_lat_lon(east_origin_m + float(local_position.x),
            north_origin_m - float(local_position.z), utm_zone, south)
        sample.append(elevation_origin_m + float(local_position.y))
        return sample

var entries: Array[Route] = []

func load_catalog(path: String = DEFAULT_CATALOG) -> void:
    entries.clear()
    var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
    if not catalog is Dictionary or catalog.get("version") != 1 or not catalog.get("routes") is Array:
        push_warning("Could not load Earth route catalog: " + path)
        return
    var ids := {}
    for data: Variant in catalog.routes:
        if not data is Dictionary:
            continue
        var route := _read_route(data)
        if route == null or ids.has(route.id):
            push_warning("Skipped invalid or duplicate Earth route: " + str(data.get("id", "")))
            continue
        ids[route.id] = true
        entries.append(route)

func find(id: String) -> Route:
    for route in entries:
        if route.id == id:
            return route
    return null

func _read_route(data: Dictionary) -> Route:
    var route := Route.new()
    route.id = str(data.get("id", ""))
    route.label = str(data.get("name", ""))
    route.region = str(data.get("region", ""))
    route.centerline_csv = str(data.get("centerline_csv", ""))
    route.drive_asset_dir = str(data.get("drive_asset_dir", "")).trim_suffix("/")
    route.show_in_atlas = data.get("show_in_atlas", true) == true
    var kind := str(data.get("kind", ""))
    route.closed = kind == "circuit"
    if route.id.is_empty() or route.label.is_empty() or kind not in ["road", "circuit"]:
        return null
    var csv := FileAccess.open(route.centerline_csv, FileAccess.READ)
    if csv == null:
        return null
    var header := csv.get_csv_line()
    if header.slice(0, 3) != PackedStringArray(["station_m", "latitude", "longitude"]):
        return null
    if not route.drive_asset_dir.is_empty() and (
            not data.has("sector_metadata") or header.slice(3, 6) != PackedStringArray(["east_m", "north_m", "elevation_m"])):
        return null
    var last_station := -1.0
    var width_index := header.find("width_m")
    while csv.get_position() < csv.get_length():
        var cols := csv.get_csv_line()
        if cols.size() < 3 or not (cols[0].is_valid_float() and cols[1].is_valid_float() and cols[2].is_valid_float()):
            return null
        var station := cols[0].to_float()
        var lat := cols[1].to_float()
        var lon := cols[2].to_float()
        if not is_finite(station) or not is_finite(lat) or not is_finite(lon) or station <= last_station \
                or station < 0.0 or absf(lat) > 90.0 or absf(lon) > 180.0:
            return null
        route.coordinates.append(lat)
        route.coordinates.append(lon)
        route.stations.append(station)
        if width_index >= 0:
            var width_m := cols[width_index].to_float() if cols.size() > width_index else 0.0
            route.widths_m.append(width_m if is_finite(width_m) and width_m > 0.0 else 7.0)
        last_station = station
    route.length_m = last_station
    if route.count() < (4 if route.closed else 2) or route.length_m <= 0.0:
        return null
    var start: Variant = data.get("spawn_station_m", 0.0)
    if route.closed:
        var first := route.coordinate_at(0)
        var last := route.coordinate_at(route.count() - 1)
        if absf(first[0] - last[0]) > 0.00001 or absf(wrapf(first[1] - last[1], -180.0, 180.0)) > 0.00001:
            return null
    if data.has("sector_metadata"):
        var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(data.sector_metadata)))
        var zone := int(data.get("utm_zone", 0))
        var hemi := str(data.get("hemisphere", ""))
        if not meta is Dictionary or zone < 1 or zone > 60 or hemi not in ["N", "S"]:
            return null
        var cover: Variant = data.get("land_cover", meta.get("land_cover", {}))
        if cover is Dictionary:
            route.land_cover = cover
        var origin: Variant = meta.get("projected_origin_east_north_elevation", meta.get("utm_origin_east_north_elevation"))
        if not origin is Array or origin.size() != 3:
            return null
        for value: Variant in origin:
            if not (value is float or value is int) or not is_finite(float(value)):
                return null
        route.utm_zone = zone
        route.south = hemi == "S"
        route.east_origin_m = origin[0]
        route.north_origin_m = origin[1]
        route.elevation_origin_m = origin[2]
        start = data.get("spawn_station_m", meta.get("spawn_station_m", 0.0))
        for place: Variant in meta.get("waypoints", []):
            if place is Dictionary and place.get("label") is String and _valid_station(place.get("station_m"), route.length_m):
                route.waypoints.append(place)
        for span: Variant in meta.get("tunnel_spans_station_m", []):
            if span is Array and span.size() == 2 and _valid_station(span[0], route.length_m) \
                    and _valid_station(span[1], route.length_m) and span[1] > span[0]:
                route.tunnels.append(Vector2(span[0], span[1]))
        for defect: Variant in meta.get("potholes", []):
            if defect is Dictionary and _valid_pothole(defect, route.length_m):
                route.potholes.append(defect)
        for link: Variant in meta.get("links_m", []):
            if (link is int or link is float) and is_finite(float(link)) and link > 0.0:
                route.connection_distance_m += link
        for path: Variant in meta.get("link_shapes_lon_lat", []):
            if not path is Array:
                continue
            var coordinates := PackedFloat64Array()
            for point: Variant in path:
                if point is Array and point.size() == 2 and (point[0] is int or point[0] is float) \
                        and (point[1] is int or point[1] is float) and absf(point[0]) <= 180.0 and absf(point[1]) <= 90.0:
                    coordinates.append(point[1])
                    coordinates.append(point[0])
            if coordinates.size() >= 4:
                route.connections.append(coordinates)
    if not _valid_station(start, route.length_m):
        return null
    route.spawn_station_m = start
    return route

func _valid_station(value: Variant, length_m: float) -> bool:
    return (value is float or value is int) and is_finite(float(value)) and value >= 0.0 and value <= length_m

func _valid_pothole(defect: Dictionary, length_m: float) -> bool:
    for key in ["station_m", "offset_m", "half_width_m", "half_length_m", "east_m", "south_m", "depth_m", "shape_seed"]:
        var value: Variant = defect.get(key)
        if not (value is float or value is int) or not is_finite(float(value)):
            return false
    return _valid_station(defect.station_m, length_m) and defect.half_width_m > 0.0 \
        and defect.half_length_m > 0.0 and defect.depth_m > 0.0
