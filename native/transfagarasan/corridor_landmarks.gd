extends Node3D

const Geo := preload("res://native/world/earth_geodesy.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const Traversal := preload("res://native/transfagarasan/balea_ledge_traversal.gd")
const DetailVisibility := preload("res://native/transfagarasan/balea_detail_visibility.gd")
const VidraruAccess := preload("res://native/transfagarasan/vidraru_access.gd")
const VidraruEscarpment := preload("res://native/transfagarasan/vidraru_escarpment.gd")
const VidraruAbutment := preload("res://native/transfagarasan/vidraru_abutment.gd")
const DATA := "res://assets/world/dn7c-landmarks.json"
const DAM_HEIGHT_M := 166.6
const DAM_CREST_M := 834.0
const DAM_ARCH_LENGTH_M := 307.0
const DAM_DECK_WIDTH_M := 10.0
const DAM_PLOTS := 22
const DAM_LEVELS := 16
const WATER_TILE_M := 960.0
const ROAD_RAIL_M := 0.77
const BRIDGE_RAIL_M := 0.94
const DAM_RAIL_M := 0.96
const SHORE_MASKS := {"Lacul Vidraru": "vidraru-road-mask", "Lacul Bâlea": "balea-road-mask"}
# Short spans identified in street photographs; negative side is right of the
# descending station direction in both captures.
const PHOTO_RAILS := [
    [62960.0, 63006.0, -1.0, 1],
    [120450.0, 120490.0, -1.0, 2],
]
# Cross-section of the two-wave sheet from the road face toward the post.
const W_BEAM := [
    Vector2(0.13, 0.49), Vector2(0.045, 0.51), Vector2(0.00, 0.565),
    Vector2(0.078, 0.629), Vector2(0.00, 0.698), Vector2(0.045, 0.752), Vector2(0.13, ROAD_RAIL_M),
]
const CREST_LOWER := [
    Vector2(0.0, -0.07), Vector2(0.0, 0.39), Vector2(0.34, 0.39), Vector2(0.34, -0.07),
]
const CREST_CAP := [
    Vector2(-0.027, 0.78), Vector2(-0.027, 0.905), Vector2(0.018, DAM_RAIL_M),
    Vector2(0.31, DAM_RAIL_M), Vector2(0.355, 0.905), Vector2(0.355, 0.78), Vector2(-0.027, 0.78),
]

var _concrete: ShaderMaterial
var _crest_concrete: ShaderMaterial
var _dam_concrete: ShaderMaterial
var _steel: ShaderMaterial
var _masonry: ShaderMaterial
var _water_tiles: Dictionary = {}
var _water_bounds: Dictionary = {}
var _water_levels: Dictionary = {}
var _lake_materials: Dictionary = {}
var _lake_regions: Array[Rect2] = []
var _reflection_level := INF
var _shore_material: ShaderMaterial
var _shore_height := 0.0
var _water_masks: Dictionary = {}
var _wake_level := INF
var _water_sun := Vector3.ZERO
var _vidraru_abutment: VidraruAbutment
var _vidraru_access: VidraruAccess
var _vidraru_escarpment: VidraruEscarpment
var _vidraru_wet_edge := PackedVector2Array()
var vidraru_shore_override := ""

func build(sector: RefCounted, chainage: PackedFloat32Array, point_at: Callable, photo_refinement := {},
        photo_cases: Array = []) -> void:
    var file: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
    if not file is Array:
        return
    _concrete = ShaderMaterial.new()
    _concrete.shader = preload("res://native/transfagarasan/tunnel_lining.gdshader")
    _concrete.set_shader_parameter("aggregate_map", preload("res://textures/rocky_terrain.jpg"))
    _concrete.set_shader_parameter("exterior", true)
    _concrete.set_shader_parameter("concrete_exposure", 0.78)
    _crest_concrete = _concrete.duplicate() as ShaderMaterial
    _crest_concrete.set_shader_parameter("neutral_concrete", true)
    _crest_concrete.set_shader_parameter("concrete_exposure", 0.57)
    _steel = _concrete.duplicate() as ShaderMaterial
    _steel.set_shader_parameter("galvanized_steel", true)
    var folder: String = sector.drive_asset_dir
    var metadata: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("sector.json")))
    var dam_outline: Array = []
    for landmark: Dictionary in file:
        if landmark.kind == "dam" and int(landmark.id) == 86100335:
            dam_outline = landmark.coordinates
            break
    for landmark: Dictionary in file:
        if landmark.kind != "lake":
            continue
        var points := _local_boundary(landmark.coordinates, sector)
        var water_y := float(landmark.elevation_m) - float(sector.elevation_origin_m)
        var vidraru: bool = landmark.name == "Lacul Vidraru"
        if vidraru and metadata is Dictionary and metadata.has("vidraru_crest_station_m"):
            var crest: Array = metadata.vidraru_crest_station_m
            _vidraru_wet_edge = _dam(float(crest[0]), float(crest[1]),
                DAM_CREST_M - sector.elevation_origin_m, water_y, point_at)
            if _vidraru_wet_edge.size() > 1 and _vidraru_wet_edge[0].x > _vidraru_wet_edge[-1].x:
                _vidraru_wet_edge.reverse()
            points = _join_vidraru_bank(points, landmark.coordinates, dam_outline, _vidraru_wet_edge.duplicate())
            _vidraru_abutment = VidraruAbutment.new()
            add_child(_vidraru_abutment)
            _vidraru_abutment.build(sector, _crest_concrete)
            _vidraru_escarpment = VidraruEscarpment.new()
            add_child(_vidraru_escarpment)
            _vidraru_escarpment.build(sector.elevation_origin_m)
            var access_concrete := _crest_concrete.duplicate() as ShaderMaterial
            access_concrete.set_shader_parameter("vidraru_cast_surface", true)
            access_concrete.set_shader_parameter("concrete_exposure", 0.96)
            _vidraru_access = VidraruAccess.new()
            add_child(_vidraru_access)
            _vidraru_access.build(point_at, access_concrete)
        _lake(landmark.name, points, water_y, folder)
    var rows := FileAccess.get_file_as_string(sector.centerline_csv).split("\n", false)
    var widths := PackedFloat32Array()
    var ground := PackedFloat32Array()
    var bridges := PackedByteArray()
    for i in range(1, mini(rows.size(), chainage.size() + 1)):
        var row := rows[i].split(",")
        if row.size() < 9:
            break
        widths.append(row[9].to_float() if row.size() >= 10 else 7.0)
        ground.append(row[6].to_float() - sector.elevation_origin_m)
        bridges.append(1 if row[7] == "1" and row[8].strip_edges() == "0" else 0)
    _structures(chainage, widths, ground, bridges, sector.tunnels, point_at)
    if not widths.is_empty():
        var width_at := func(at: float) -> float: return widths[clampi(chainage.bsearch(at), 0, widths.size() - 1)]
        for span: Array in PHOTO_RAILS:
            if span[0] >= chainage[0] and span[1] <= chainage[-1]:
                _rail(span[0], span[1], point_at, width_at, false, ROAD_RAIL_M, [span[2]], span[3])
        for wall: Dictionary in photo_refinement.get("retaining_walls", []):
            if wall.start_m >= chainage[0] and wall.end_m <= chainage[-1]:
                _retaining_wall(wall, point_at, width_at)
        for entry: Dictionary in photo_cases:
            if entry.has("wall"):
                _retaining_wall(entry.wall, point_at, width_at)
            if entry.has("rail"):
                var span: Dictionary = entry.rail
                _rail(span.start_m, span.end_m, point_at, width_at, false, ROAD_RAIL_M, [span.side], span.finish)
            if entry.has("chevrons"):
                _chevrons(entry.chevrons, point_at, width_at)
            if entry.has("balustrade"):
                _painted_balustrade(entry.balustrade, point_at, width_at)
            if entry.has("fence"):
                _boundary_fence(entry.fence, point_at, width_at)
    if metadata is Dictionary:
        for branch: Dictionary in metadata.get("branch_structures", []):
            _branch(branch)

func update_access_weather(snow_line: float, snowpack: Vector2, wetness: float) -> void:
    if _vidraru_access != null:
        _vidraru_access.update_surface(snow_line, snowpack, wetness)

func is_parking_surface(where: Vector3, at: float, point_at: Callable) -> bool:
    return _vidraru_access != null and _vidraru_access.reserves(where, at, point_at)

func add_reflection_details(parent: Node, material: ShaderMaterial) -> void:
    if _vidraru_escarpment != null:
        _vidraru_escarpment.add_reflection_geometry(parent, material)

func update_snow(snow_line: float, storm_snow: Vector2) -> void:
    if _vidraru_abutment != null:
        _vidraru_abutment.update_surface(snow_line, storm_snow)
    for material: ShaderMaterial in [_concrete, _crest_concrete, _dam_concrete, _steel, _masonry]:
        if material != null:
            material.set_shader_parameter("snow_line_local_m", snow_line)
            material.set_shader_parameter("storm_snow", storm_snow)

func _local_boundary(coordinates: Array, sector: RefCounted) -> PackedVector2Array:
    var points := PackedVector2Array()
    for pair: Array in coordinates:
        var utm := Geo.lat_lon_utm(pair[0], pair[1], sector.utm_zone, sector.south)
        points.append(Vector2(utm[0] - sector.east_origin_m, sector.north_origin_m - utm[1]))
    return points

func _join_vidraru_bank(outline: PackedVector2Array, coordinates: Array, dam_outline: Array,
        water_edge: PackedVector2Array) -> PackedVector2Array:
    var shared := {}
    for pair: Array in dam_outline.slice(0, 14):
        shared[Vector2(pair[0], pair[1])] = true
    var first := -1
    var end := -1
    for i in range(coordinates.size()):
        var pair: Array = coordinates[i]
        if shared.has(Vector2(pair[0], pair[1])):
            if first < 0:
                first = i
            end = i + 1
        elif first >= 0:
            break
    if first < 0 or end - first < 3 or water_edge.size() < 2:
        return outline
    if outline[first].distance_squared_to(water_edge[0]) > outline[first].distance_squared_to(water_edge[-1]):
        water_edge.reverse()
    var result := outline.slice(0, first)
    result.append_array(water_edge)
    result.append_array(outline.slice(end))
    return result

func is_submerged(position: Vector3) -> bool:
    var level := lake_height_at(position)
    return is_finite(level) and position.y < level

func lake_height_at(position: Vector3) -> float:
    var point := Vector2(position.x, position.z)
    var tile := Vector2i(floori(point.x / WATER_TILE_M), floori(point.y / WATER_TILE_M))
    for data: Array in _water_tiles.get(tile, []):
        var level: float = data[0]
        if Geometry2D.is_point_in_polygon(point, data[1]):
            if not data[2] and _water_masks.has(level) and not _shore_allows(point, _water_masks[level]):
                continue
            return level
    return INF

func _shore_allows(point: Vector2, entry: Array) -> bool:
    var image: Image = entry[0]
    var bounds: Rect2 = entry[1]
    if not bounds.has_point(point):
        return false
    var size := Vector2(image.get_size())
    var texel := (point - bounds.position) / bounds.size * size - Vector2.ONE * 0.5
    var base := Vector2i(texel.floor())
    var limit := image.get_size() - Vector2i.ONE
    var a := base.clamp(Vector2i.ZERO, limit)
    var b := (base + Vector2i.ONE).clamp(Vector2i.ZERO, limit)
    var weight := texel - texel.floor()
    var top := lerpf(image.get_pixel(a.x, a.y).r, image.get_pixel(b.x, a.y).r, weight.x)
    var bottom := lerpf(image.get_pixel(a.x, b.y).r, image.get_pixel(b.x, b.y).r, weight.x)
    return lerpf(top, bottom, weight.y) >= 0.53

func _branch(branch: Dictionary) -> void:
    var stations := PackedFloat32Array()
    var points := PackedVector3Array()
    var widths := PackedFloat32Array()
    var ground := PackedFloat32Array()
    var bridges := PackedByteArray()
    var tunnels := PackedVector2Array()
    for row: Array in branch.samples:
        stations.append(row[0])
        points.append(Vector3(row[1], row[2], row[3]))
        widths.append(row[4])
        ground.append(row[5])
        bridges.append(int(row[6]))
    for span: Array in branch.tunnels:
        tunnels.append(Vector2(span[0], span[1]))
    if stations.size() < 2:
        return
    var point_at := func(at: float) -> Vector3:
        var after := clampi(stations.bsearch(at), 1, stations.size() - 1)
        var t := clampf(inverse_lerp(stations[after-1], stations[after], at), 0.0, 1.0)
        return points[after-1].lerp(points[after], t)
    _structures(stations, widths, ground, bridges, tunnels, point_at)

func _structures(chainage: PackedFloat32Array, widths: PackedFloat32Array, ground: PackedFloat32Array,
        bridges: PackedByteArray, tunnels: PackedVector2Array, point_at: Callable) -> void:
    var start := -1
    for i in range(bridges.size() + 1):
        if i < bridges.size() and bridges[i] != 0:
            if start == -1:
                start = i
        elif start >= 0:
            _viaduct(start, mini(i, bridges.size() - 1), chainage, widths, ground, point_at)
            start = -1
    for span: Vector2 in tunnels:
        for index in [-1, 1]:
            var begin := span.x if index < 0 else span.y
            var end := clampf(begin + float(index) * 13.0, chainage[0], chainage[-1])
            var a := minf(begin, end)
            var b := maxf(begin, end)
            var width := widths[clampi(chainage.bsearch(begin), 0, widths.size() - 1)]
            var width_at := func(_at: float) -> float: return width
            _rail(a, b, point_at, width_at, false)
            var portal: Vector3 = point_at.call(begin)
            var forward: Vector3 = point_at.call(begin + 1.0) - point_at.call(begin - 1.0)
            var side := forward.slide(Vector3.UP).normalized().cross(Vector3.UP)
            for sign in [-1.0, 1.0]:
                var base := portal + side * float(sign) * (width * 0.5 + 0.80)
                _box("Contrafort portal", base + Vector3.UP * 1.44, Vector3(0.54, 2.92, 0.95),
                    side, _concrete)

func _lake(label: String, outline: PackedVector2Array, height: float, folder: String) -> void:
    if outline.size() > 2 and outline[0] == outline[-1]:
        outline.resize(outline.size() - 1)
    if outline.size() < 3:
        return
    var material := ShaderMaterial.new()
    material.shader = preload("res://native/transfagarasan/corridor_lake.gdshader")
    material.set_shader_parameter("shore_aggregate", preload("res://assets/world/terrain-scans/leaf_scattered_gravel-diff.jpg"))
    _lake_materials[height] = material
    var vidraru := label == "Lacul Vidraru"
    material.set_shader_parameter("vidraru_reservoir", vidraru)
    var mask_path := folder.path_join(str(SHORE_MASKS.get(label, "")))
    if vidraru and not vidraru_shore_override.is_empty():
        mask_path = vidraru_shore_override
    var mask_file := mask_path + ".png"
    if SHORE_MASKS.has(label) and (FileAccess.file_exists(mask_file) or ResourceLoader.exists(mask_file)):
        var bounds: Variant = JSON.parse_string(FileAccess.get_file_as_string(mask_path + ".json"))
        if bounds is Dictionary:
            var image: Image
            if FileAccess.file_exists(mask_file):
                image = Image.new()
                if image.load_png_from_buffer(FileAccess.get_file_as_bytes(mask_file)) != OK:
                    push_error("Could not read " + mask_file)
                    return
            else:
                image = (load(mask_file) as Texture2D).get_image()
            if image.is_compressed():
                image.decompress()
            var extent := Rect2(bounds.min_x, bounds.min_z, bounds.span_x, bounds.span_z)
            _water_masks[height] = [image, extent]
            material.set_shader_parameter("mask_road", true)
            material.set_shader_parameter("road_mask", ImageTexture.create_from_image(image))
            material.set_shader_parameter("mask_origin", extent.position)
            material.set_shader_parameter("mask_span", extent.size)
            if vidraru:
                _shore_material = material
                _shore_height = height
            var overlap := float(bounds.get("bank_overlap_m", 0))
            if overlap > 0.0:
                # The opaque bank hides the overlap wherever the ground is dry.
                # The same raster cuts it away along low roads in the shader and physics.
                var buffered := Geometry2D.offset_polygon(outline, overlap + 2.0, Geometry2D.JOIN_ROUND)
                for candidate: PackedVector2Array in buffered:
                    if not Geometry2D.is_polygon_clockwise(candidate) and candidate.size() >= 3:
                        outline = candidate
                        break
    var edges: Array[PackedVector2Array] = [outline]
    var seam := PackedVector2Array()
    if vidraru and _vidraru_wet_edge.size() > 2:
        # Buffering the shore must not move this edge past the concrete.
        var first := _vidraru_wet_edge[0]
        var last := _vidraru_wet_edge[-1]
        var pool := PackedVector2Array([first + Vector2(-65536, 90), first + Vector2(-110, 31)])
        pool.append_array(_vidraru_wet_edge)
        pool.append_array(PackedVector2Array([last + Vector2(110, 31), last + Vector2(65536, 90),
            last + Vector2(65536, -65536), first - Vector2(65536, 65536)]))
        edges = Geometry2D.intersect_polygons(outline, pool)
        seam = _dam_bank_strip(-11.0, 0.0, 0.0)
    for edge in edges:
        if Geometry2D.is_polygon_clockwise(edge):
            continue
        _lake_tiles(label, edge, height, material, false)
        if not seam.is_empty() and _water_masks.has(height):
            for contact: PackedVector2Array in Geometry2D.intersect_polygons(edge, seam):
                _lake_tiles(label, contact, height, material, true)

func _dam_bank_strip(inner_m: float, outer_m: float, extension_m: float) -> PackedVector2Array:
    var edge := _vidraru_wet_edge.duplicate()
    var first_direction := (edge[1] - edge[0]).normalized()
    var last_direction := (edge[-1] - edge[-2]).normalized()
    edge[0] -= first_direction * extension_m
    edge[-1] += last_direction * extension_m
    var inner := PackedVector2Array()
    var outer := PackedVector2Array()
    for i in range(edge.size()):
        var direction := (edge[mini(i + 1, edge.size() - 1)] - edge[maxi(0, i - 1)]).normalized()
        var downstream := Vector2(-direction.y, direction.x)
        inner.append(edge[i] + downstream * inner_m)
        outer.append(edge[i] + downstream * outer_m)
    outer.reverse()
    inner.append_array(outer)
    return inner

func _lake_tiles(label: String, outline: PackedVector2Array, height: float, material: ShaderMaterial, sealed: bool) -> void:
    var bounds := Rect2(outline[0], Vector2.ZERO)
    for p in outline:
        bounds = bounds.expand(p)
    _lake_regions.append(bounds)
    for z in range(floori(bounds.position.y / WATER_TILE_M), ceili(bounds.end.y / WATER_TILE_M)):
        for x in range(floori(bounds.position.x / WATER_TILE_M), ceili(bounds.end.x / WATER_TILE_M)):
            var origin := Vector2(x, z) * WATER_TILE_M
            var rect := PackedVector2Array([origin, origin + Vector2(WATER_TILE_M, 0.0),
                origin + Vector2.ONE * WATER_TILE_M, origin + Vector2(0.0, WATER_TILE_M)])
            for polygon: PackedVector2Array in Geometry2D.intersect_polygons(outline, rect):
                var indices := Geometry2D.triangulate_polygon(polygon)
                if indices.is_empty():
                    continue
                var cell := Vector2i(x, z)
                if not _water_tiles.has(cell):
                    _water_tiles[cell] = []
                _water_tiles[cell].append([height, polygon, sealed])
                var surface := _surface()
                for i: int in indices:
                    var p := polygon[i] - origin
                    surface.set_normal(Vector3.UP)
                    surface.set_uv(Vector2(1.0 if sealed else 0.0, 0.0))
                    surface.add_vertex(Vector3(p.x, 0.0, p.y))
                var water := _mesh(label, surface.commit(), material)
                water.position = Vector3(origin.x, height, origin.y)
                var room := water.mesh.get_aabb()
                var box := AABB(room.position + water.position - Vector3.UP, room.size + Vector3.UP * 2.0)
                _water_bounds[cell] = box.merge(_water_bounds[cell]) if _water_bounds.has(cell) else box
                _water_levels[cell] = height
                water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                water.gi_mode = GeometryInstance3D.GI_MODE_DISABLED

func update_lake_weather(wind: Vector3, storm: float, rain: float = 0.0) -> void:
    for material: ShaderMaterial in _lake_materials.values():
        material.set_shader_parameter("lake_wind", Vector2(wind.x, wind.z))
        material.set_shader_parameter("lake_storm", storm)
        material.set_shader_parameter("rain_strength", rain)
    if _dam_concrete != null:
        _dam_concrete.set_shader_parameter("vidraru_rain", storm)
    if _vidraru_abutment != null:
        _vidraru_abutment.update_surface(0.0, Vector2.ZERO, storm)

func audit_vidraru_contact() -> Dictionary:
    var wet_upstream := 0
    var wet_downstream := 0
    var samples := 0
    for i in range(2, _vidraru_wet_edge.size() - 2):
        var point := _vidraru_wet_edge[i]
        var direction := (_vidraru_wet_edge[i + 1] - _vidraru_wet_edge[i - 1]).normalized()
        var downstream := Vector2(-direction.y, direction.x)
        var upstream_probe := point - downstream * 0.36
        var downstream_probe := point + downstream * 0.85
        wet_upstream += int(is_finite(lake_height_at(Vector3(upstream_probe.x, 0.0, upstream_probe.y))))
        wet_downstream += int(is_finite(lake_height_at(Vector3(downstream_probe.x, 0.0, downstream_probe.y))))
        samples += 1
    return {"samples": samples, "wet_upstream": wet_upstream, "wet_downstream": wet_downstream,
        "edge_first": str(_vidraru_wet_edge[0]), "edge_mid": str(_vidraru_wet_edge[_vidraru_wet_edge.size() / 2]),
        "edge_last": str(_vidraru_wet_edge[-1])}

func update_swimmer(position: Vector3, strength: float) -> void:
    var level := lake_height_at(position) if strength > 0.0 else INF
    if level != _wake_level and _lake_materials.has(_wake_level):
        _lake_materials[_wake_level].set_shader_parameter("swimmer", Vector4.ZERO)
    _wake_level = level
    if _lake_materials.has(level):
        _lake_materials[level].set_shader_parameter("swimmer", Vector4(position.x, position.y, position.z, strength))

func update_water_sun(direction: Vector3) -> void:
    if _water_sun.dot(direction) > 0.999995:
        return
    _water_sun = direction
    for material: ShaderMaterial in _lake_materials.values():
        material.set_shader_parameter("lake_sun", direction)

func apply_shoreline(material: ShaderMaterial) -> void:
    if _vidraru_abutment != null:
        _vidraru_abutment.apply_landscape(material)
    if _vidraru_escarpment != null:
        _vidraru_escarpment.apply_cliff_photo(material)
    if _shore_material == null:
        return
    material.set_shader_parameter("reservoir_shore", true)
    material.set_shader_parameter("reservoir_level", _shore_height)
    material.set_shader_parameter("reservoir_mask", _shore_material.get_shader_parameter("road_mask"))
    material.set_shader_parameter("reservoir_origin", _shore_material.get_shader_parameter("mask_origin"))
    material.set_shader_parameter("reservoir_span", _shore_material.get_shader_parameter("mask_span"))

func lake_reflection_regions(radius: float) -> Array[Rect2]:
    var regions: Array[Rect2] = []
    for region in _lake_regions:
        regions.append(region.grow(radius))
    return regions

func set_lake_reflection(level: float, source: Texture2D, projection: Projection, weight: float) -> void:
    if _reflection_level != level:
        clear_lake_reflection()
        _reflection_level = level
        var target := _lake_materials[level] as ShaderMaterial
        target.set_shader_parameter("reflection_ready", true)
        target.set_shader_parameter("reflection_view", source)
    var material := _lake_materials[level] as ShaderMaterial
    material.set_shader_parameter("reflection_projection", projection)
    material.set_shader_parameter("reflection_weight", weight)

func clear_lake_reflection() -> void:
    if _lake_materials.has(_reflection_level):
        (_lake_materials[_reflection_level] as ShaderMaterial).set_shader_parameter("reflection_ready", false)
    _reflection_level = INF

func visible_lake_height(camera: Camera3D, radius: float) -> float:
    var position := camera.global_position
    var point := Vector2(position.x, position.z)
    var from := Vector2i(((point - Vector2.ONE * radius) / WATER_TILE_M).floor())
    var to := Vector2i(((point + Vector2.ONE * radius) / WATER_TILE_M).floor())
    var frustum := camera.get_frustum()
    var closest := radius * radius
    var height := INF
    for z in range(from.y, to.y + 1):
        for x in range(from.x, to.x + 1):
            var cell := Vector2i(x, z)
            if not _water_bounds.has(cell):
                continue
            var box: AABB = _water_bounds[cell]
            var distance := position.distance_squared_to(position.clamp(box.position, box.end))
            var level: float = _water_levels[cell]
            if distance <= closest and position.y > level + 0.12 and DetailVisibility.intersects(frustum, box, 24.0):
                closest = distance
                height = level
    return height

func lake_near(position: Vector3, radius: float) -> bool:
    return is_finite(lake_distance(position, radius))

func lake_distance(position: Vector3, radius: float) -> float:
    var point := Vector2(position.x, position.z)
    var from := Vector2i(((point - Vector2.ONE * radius) / WATER_TILE_M).floor())
    var to := Vector2i(((point + Vector2.ONE * radius) / WATER_TILE_M).floor())
    var closest := INF
    for z in range(from.y, to.y + 1):
        for x in range(from.x, to.x + 1):
            var cell := Vector2i(x, z)
            if _water_bounds.has(cell):
                var box: AABB = _water_bounds[cell]
                closest = minf(closest, position.distance_squared_to(position.clamp(box.position, box.end)))
    return sqrt(closest) if closest <= radius * radius else INF

func _dam(first: float, last: float, crest_y: float, water_y: float, point_at: Callable) -> PackedVector2Array:
    var surface := _surface()
    var embed := maxf(0.0, (DAM_ARCH_LENGTH_M - (last - first)) * 0.5)
    var arch_start := first - embed
    var arch_end := last + embed
    var arc_a: Vector3 = point_at.call(first)
    var arc_b: Vector3 = point_at.call(last)
    var samples := DAM_PLOTS * 4
    var wet_edge := PackedVector2Array()
    var profile := _dam_profile(arch_start, 0.0, crest_y, arc_a, point_at)
    var previous_at := arch_start
    var previous_edge := _water_section(profile, water_y)
    if arch_start == first:
        wet_edge.append(previous_edge)
    for i in range(samples):
        var t := float(i + 1) / samples
        var next := lerpf(arch_start, arch_end, t)
        var b := _dam_profile(next, t, crest_y, arc_a.lerp(arc_b, t), point_at)
        var plot := floorf(float(i) * 0.25)
        var u0 := float(i % 4) * 0.25
        var u1 := u0 + 0.25
        for j in range(profile.size()):
            var k := (j + 1) % profile.size()
            _dam_quad(surface, profile[j], b[j], profile[k], b[k], plot, u0, u1)
        var edge := _water_section(b, water_y)
        if previous_at < first and next >= first:
            wet_edge.append(previous_edge.lerp(edge, inverse_lerp(previous_at, next, first)))
        if next > first and next < last:
            wet_edge.append(edge)
        if previous_at < last and next >= last:
            wet_edge.append(previous_edge.lerp(edge, inverse_lerp(previous_at, next, last)))
        profile = b
        previous_at = next
        previous_edge = edge
    for t: float in [0.0, 1.0]:
        var face := _dam_profile(lerpf(arch_start, arch_end, t), t, crest_y, arc_a.lerp(arc_b, t), point_at)
        for i in range(DAM_LEVELS):
            var j := face.size() - 1 - i
            surface.set_uv(Vector2(0.0, -1.0))
            _quad(surface, face[i], face[j], face[i + 1], face[j - 1])
    _dam_concrete = _crest_concrete.duplicate() as ShaderMaterial
    _dam_concrete.set_shader_parameter("dam_sections", true)
    _dam_concrete.set_shader_parameter("concrete_exposure", 0.92)
    _dam_concrete.set_shader_parameter("vidraru_concrete", true)
    _dam_concrete.set_shader_parameter("vidraru_water_level", water_y)
    var across := Vector2(arc_b.x - arc_a.x, arc_b.z - arc_a.z).normalized()
    if across.x < 0.0:
        across = -across
    _dam_concrete.set_shader_parameter("vidraru_upstream", Vector2(across.y, -across.x))
    _dam_concrete.set_shader_parameter("vidraru_upstream_selected", true)
    _finish("Barajul Vidraru", surface, _dam_concrete)
    var deck := _surface()
    var walkway := _surface()
    var deck_section := [Vector2(3.47, 0.012), Vector2(3.62, 0.12), Vector2(5.0, 0.12),
        Vector2(5.0, -0.44), Vector2(2.80, -0.68)]
    for sign: float in [-1.0, 1.0]:
        for i in range(samples):
            var at := lerpf(first, last, float(i) / samples)
            var next := lerpf(first, last, float(i + 1) / samples)
            var a: Vector3 = point_at.call(at)
            var b: Vector3 = point_at.call(next)
            var sa := _side(at, point_at) * sign
            var sb := _side(next, point_at) * sign
            _profile_strip(deck, a, b, sa, sb, deck_section, 1.0)
            _quad(walkway, a+sa*3.47, b+sb*3.47, a+sa*4.68+Vector3.UP*0.12, b+sb*4.68+Vector3.UP*0.12)
    _finish("Trotuare și console Vidraru", deck, _crest_concrete)
    _attach_collision(walkway, Car.TERRAIN_LAYER)
    var width := func(_at: float) -> float: return DAM_DECK_WIDTH_M - 0.64
    _rail(first, last, point_at, width, true)
    return wet_edge

func _water_section(profile: PackedVector3Array, height: float) -> Vector2:
    var level := 1
    while level < DAM_LEVELS and profile[level].y > height:
        level += 1
    var next := profile.size() - 1 - level
    var before := profile[level - 1]
    var fraction := clampf(inverse_lerp(before.y, profile[level].y, height), 0.0, 1.0)
    var upstream := before.lerp(profile[level], fraction)
    var downstream := profile[next + 1].lerp(profile[next], fraction)
    # Leave only a narrow overlap inside the concrete, even in the outer plots.
    var seam := upstream.lerp(downstream, 0.035)
    return Vector2(seam.x, seam.z)

func _dam_quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
        section: float, u0: float, u1: float) -> void:
    var vertices := [a, b, c, b, d, c]
    var across := [u0, u1, u0, u1, u1, u0]
    for i in range(vertices.size()):
        surface.set_uv(Vector2(across[i], section))
        surface.add_vertex(vertices[i])

func _dam_profile(at: float, t: float, crest_y: float, chord: Vector3, point_at: Callable) -> PackedVector3Array:
    var p: Vector3 = point_at.call(at)
    var side := _side(at, point_at)
    var height := DAM_HEIGHT_M * maxf(0.10, pow(maxf(0.0, sin(PI * t)), 0.68))
    var approach_cut := maxf(0.0, crest_y - p.y + 0.09)
    var points := PackedVector3Array()
    for sign in [-1.0, 1.0]:
        for level in range(DAM_LEVELS + 1):
            var depth := float(level if sign < 0.0 else DAM_LEVELS - level) / DAM_LEVELS
            var center := p.lerp(chord, 0.46 * depth * depth)
            center += side * (7.5 * depth * sin(PI * depth * 0.8))
            center.y = crest_y - 0.11 - height * depth - approach_cut * pow(1.0 - depth, 2.0)
            points.append(center + side * float(sign) * (3.0 + 9.5 * pow(depth, 1.30)))
    return points

func _viaduct(first: int, last: int, chainage: PackedFloat32Array, widths: PackedFloat32Array,
        ground: PackedFloat32Array, point_at: Callable) -> void:
    var start := chainage[first]
    var end := chainage[last]
    var length := end - start
    if length < 2.0:
        return
    var alpine := start >= 116300.0 and end <= 122750.0
    var clearance := 0.0
    if alpine:
        for i in range(first, last + 1):
            var center: Vector3 = point_at.call(chainage[i])
            clearance = maxf(clearance, center.y - ground[i])
    # GLO-30 can include a bridge deck in the height sample. A short low
    # crossing still gets its mapped deck and rail, with a shallower fascia.
    var depth := 0.52 if alpine and clearance < 1.45 else 1.08
    var width_at := func(at: float) -> float:
        var j := clampi(chainage.bsearch(at), 1, chainage.size() - 1)
        return lerpf(widths[j-1], widths[j], inverse_lerp(chainage[j-1], chainage[j], at))
    var body := _surface()
    var curb := [Vector2(0.0, 0.008), Vector2(0.055, 0.12), Vector2(0.32, 0.12), Vector2(0.32, -0.07)]
    for i in range(first, last):
        var a: Vector3 = point_at.call(chainage[i])
        var b: Vector3 = point_at.call(chainage[i+1])
        var da := _side(chainage[i], point_at)
        var db := _side(chainage[i+1], point_at)
        var sa := da * (widths[i] * 0.5 + 0.32)
        var sb := db * (widths[i+1] * 0.5 + 0.32)
        for sign: float in [-1.0, 1.0]:
            var x := a + sa * sign
            var y := b + sb * sign
            _quad(body, x - Vector3.UP * 0.07, y - Vector3.UP * 0.07,
                x - Vector3.UP * depth, y - Vector3.UP * depth)
            _profile_strip(body, a+da*sign*widths[i]*0.5, b+db*sign*widths[i+1]*0.5,
                da * sign, db * sign, curb, 1.0)
        _quad(body, a-sa-Vector3.UP*depth, b-sb-Vector3.UP*depth,
            a+sa-Vector3.UP*depth, b+sb-Vector3.UP*depth)
    _finish("Tablier DN7C", body, _concrete)
    var spans := ceili(length / 24.0)
    for n in range(1, spans):
        var at := start + length * n / spans
        var p: Vector3 = point_at.call(at)
        var j := clampi(chainage.bsearch(at), first, last)
        if alpine and p.y - ground[j] < depth + 0.55:
            continue
        var floor_y := ground[j] - 1.0 if alpine else minf(ground[j] - 1.0, p.y - 4.2)
        var height := p.y - depth - 0.04 - floor_y
        var side := _side(at, point_at)
        _box("Pilă de beton", Vector3(p.x, floor_y + height * 0.5, p.z),
            Vector3(2.10, height, 1.75), side, _concrete)
        _box("Capitel", p - Vector3.UP * (depth + 0.25), Vector3(widths[j] * 0.82, 0.63, 2.15), side, _concrete)
    for at: float in [start, end]:
        var foot: Vector3 = point_at.call(at)
        var foot_index := first if at == start else last
        var abutment_depth := clampf(foot.y - ground[foot_index] + 0.75, depth + 0.55, 5.0) if alpine else 3.2
        _box("Culee", foot - Vector3.UP * (0.08 + abutment_depth * 0.5),
            Vector3(width_at.call(at) + 0.55, abutment_depth, 1.45),
            _side(at, point_at), _concrete)
    _rail(start, end, point_at, width_at, false, BRIDGE_RAIL_M)

func _rail(first: float, last: float, point_at: Callable, width_at: Callable, dam: bool,
        height: float = ROAD_RAIL_M, sides: Array = [-1.0, 1.0], finish := 0) -> void:
    if last - first < 0.05:
        return
    var beam := _surface()
    var collision := _surface()
    var upper_support := _surface()
    var grille := _surface() if dam else null
    var count := maxi(1, ceili((last - first) / (2.7 if dam or height == ROAD_RAIL_M else 2.0)))
    var upper := DAM_RAIL_M if dam else height
    var height_scale := 1.0 if dam else height / ROAD_RAIL_M
    for sign: float in sides:
        for i in range(count):
            var at := lerpf(first, last, float(i) / count)
            var next := lerpf(first, last, float(i + 1) / count)
            var side := _side(at, point_at) * sign
            var side_next := _side(next, point_at) * sign
            var a: Vector3 = point_at.call(at)
            var b: Vector3 = point_at.call(next)
            a += side * (float(width_at.call(at)) * 0.5 + (0.0 if dam else 0.04))
            b += side_next * (float(width_at.call(next)) * 0.5 + (0.0 if dam else 0.04))
            var paint := (1.0 if i % 2 == 0 else 0.5) if finish == 2 else 0.0
            if finish == 1:
                paint = 1.0 if i % 2 == 0 else 0.5
            beam.set_color(Color(paint, 1.0 if finish == 1 else 0.0, 0.0))
            if dam:
                _profile_strip(beam, a, b, side, side_next, CREST_LOWER, height_scale)
                _profile_strip(beam, a, b, side, side_next, CREST_CAP, height_scale)
                _crest_panel(grille, a + side * 0.13, b + side_next * 0.13, next - at)
            else:
                _profile_strip(beam, a, b, side, side_next, W_BEAM, height_scale)
            _quad(collision, a, b, a + Vector3.UP * upper, b + Vector3.UP * upper)
            var top_a := a + Vector3.UP * upper
            var top_b := b + Vector3.UP * upper
            var cap_width := 0.30 if dam else 0.17
            _quad(upper_support, top_a, top_b, top_a + side * cap_width, top_b + side_next * cap_width)
            if not dam:
                beam.set_color(Color.BLACK)
                _rail_post(beam, a, side, upper - 0.025)
                if i == count - 1:
                    _rail_post(beam, b, side_next, upper - 0.025)
    _finish("Parapet de beton" if dam else "Lisă W și stâlpi zincați", beam, _crest_concrete if dam else _steel)
    if dam:
        var mesh := ShaderMaterial.new()
        mesh.shader = preload("res://native/transfagarasan/vidraru_crest_grille.gdshader")
        _finish("Grile zincate ale parapetului", grille, mesh)
    _attach_collision(collision, Car.BARRIER_LAYER)
    _attach_collision(upper_support, Traversal.SUPPORT_LAYER)

func _crest_panel(surface: SurfaceTool, a: Vector3, b: Vector3, length: float) -> void:
    var start := a + Vector3.UP * 0.385
    var end := b + Vector3.UP * 0.385
    var height := 0.40
    var vertices := [start, end, start + Vector3.UP * height,
        end, end + Vector3.UP * height, start + Vector3.UP * height]
    var uvs := [Vector2.ZERO, Vector2(length, 0), Vector2(0, height),
        Vector2(length, 0), Vector2(length, height), Vector2(0, height)]
    for i in range(vertices.size()):
        surface.set_color(Color(0.0, length / 3.0, 0.0))
        surface.set_uv(uvs[i])
        surface.add_vertex(vertices[i])

func _rail_post(surface: SurfaceTool, at: Vector3, side: Vector3, height: float) -> void:
    var half_run := side.cross(Vector3.UP) * 0.06
    var inner := at + side * 0.11
    var outer := at + side * 0.21
    var a := inner - half_run
    var b := inner + half_run
    var c := outer + half_run
    var d := outer - half_run
    var up := Vector3.UP * height
    _quad(surface, a, b, a+up, b+up)
    _quad(surface, b, c, b+up, c+up)
    _quad(surface, c, d, c+up, d+up)
    _quad(surface, d, a, d+up, a+up)
    _quad(surface, a+up, b+up, d+up, c+up)

func _profile_strip(surface: SurfaceTool, a: Vector3, b: Vector3, sa: Vector3, sb: Vector3,
        profile: Array, height_scale: float) -> void:
    for j in range(profile.size() - 1):
        var low: Vector2 = profile[j]
        var high: Vector2 = profile[j + 1]
        var dy_low := Vector3.UP * (low.y * height_scale)
        var dy_high := Vector3.UP * (high.y * height_scale)
        _quad(surface, a+sa*low.x+dy_low, b+sb*low.x+dy_low, a+sa*high.x+dy_high, b+sb*high.x+dy_high)

func _attach_collision(surface: SurfaceTool, layer: int) -> void:
    var shape := surface.commit().create_trimesh_shape()
    shape.backface_collision = true
    var body := StaticBody3D.new()
    body.collision_layer = layer
    body.collision_mask = 0
    var collider := CollisionShape3D.new()
    collider.shape = shape
    body.add_child(collider)
    add_child(body)

func _side(at: float, point_at: Callable) -> Vector3:
    var direction: Vector3 = point_at.call(at + 1.0) - point_at.call(at - 1.0)
    return direction.slide(Vector3.UP).normalized().cross(Vector3.UP)

func _retaining_wall(wall: Dictionary, point_at: Callable, width_at: Callable) -> void:
    if _masonry == null:
        _masonry = _crest_concrete.duplicate() as ShaderMaterial
        _masonry.set_shader_parameter("masonry", true)
        _masonry.set_shader_parameter("aggregate_map", preload("res://assets/world/terrain-scans/rock_face-diff.jpg"))
    var surface := _surface()
    var collision := _surface()
    var start := float(wall.start_m)
    var length := float(wall.end_m) - start
    var segments := ceili(length / 1.75)
    var previous := PackedVector3Array()
    for index in range(segments + 1):
        var offset := length * index / segments
        var at := start + offset
        var side := _side(at, point_at) * float(wall.side)
        var foot: Vector3 = point_at.call(at) + side * (float(width_at.call(at)) * 0.5 + float(wall.get("setback_m", 0.66)))
        var height := float(wall.height_m) * smoothstep(0.0, float(wall.get("taper", 9.0)), minf(offset, length - offset))
        var crest := foot + side * 0.27 + Vector3.UP * height
        var profile := PackedVector3Array([foot - Vector3.UP * 0.36, crest, crest + side * 0.63 - Vector3.UP * 0.10])
        if not previous.is_empty():
            _quad(surface, previous[0], profile[0], previous[1], profile[1])
            _quad(surface, previous[1], profile[1], previous[2], profile[2])
            _quad(collision, previous[0], profile[0], previous[1], profile[1])
        previous = profile
    _finish("Zid de sprijin din piatră", surface, _masonry)
    _attach_collision(collision, Car.BARRIER_LAYER)

func _chevrons(data: Dictionary, point_at: Callable, width_at: Callable) -> void:
    var paint := StandardMaterial3D.new()
    paint.vertex_color_use_as_albedo = true
    paint.cull_mode = BaseMaterial3D.CULL_DISABLED
    var boards := _surface()
    for station: float in data.stations_m:
        var right := _side(station, point_at)
        var downroad := right.cross(Vector3.UP)
        var base: Vector3 = point_at.call(station) + right * float(data.side) * (float(width_at.call(station)) * 0.5 + 0.68)
        _box("Stâlp indicator", base + Vector3.UP * 0.68, Vector3(0.055, 1.65, 0.055), right, _steel)
        var center := base + Vector3.UP * 1.61 - downroad * 0.035
        boards.set_color(Color(0.92, 0.92, 0.86))
        _quad(boards, center - right * 0.37 - Vector3.UP * 0.33, center + right * 0.37 - Vector3.UP * 0.33,
            center - right * 0.37 + Vector3.UP * 0.33, center + right * 0.37 + Vector3.UP * 0.33)
        center -= downroad * 0.008
        boards.set_color(Color(0.76, 0.035, 0.020))
        for outline: Array in [[Vector2(0.27, 0.27), Vector2(0.08, 0.27), Vector2(-0.19, 0.0), Vector2(0.01, 0.0)],
                [Vector2(-0.19, 0.0), Vector2(0.01, 0.0), Vector2(0.08, -0.27), Vector2(0.27, -0.27)]]:
            var corners := PackedVector3Array()
            for corner: Vector2 in outline:
                corners.append(center - right * corner.x + Vector3.UP * corner.y)
            _quad(boards, corners[0], corners[1], corners[2], corners[3])
    _finish("Panouri direcționale", boards, paint)

func _painted_balustrade(span: Dictionary, point_at: Callable, width_at: Callable) -> void:
    var material := StandardMaterial3D.new()
    material.vertex_color_use_as_albedo = true
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    material.roughness = 0.83
    var surface := _surface()
    var collision := _surface()
    var start := float(span.start_m)
    var stop := float(span.end_m)
    var count := ceili((stop - start) / 1.8)
    for i in range(count):
        var at := lerpf(start, stop, float(i) / count)
        var next := lerpf(start, stop, float(i + 1) / count)
        var right := _side(at, point_at) * float(span.side)
        var right_next := _side(next, point_at) * float(span.side)
        var a: Vector3 = point_at.call(at) + right * (float(width_at.call(at)) * 0.5 + 0.20)
        var b: Vector3 = point_at.call(next) + right_next * (float(width_at.call(next)) * 0.5 + 0.20)
        surface.set_color(Color(0.55, 0.54, 0.5))
        _profile_strip(surface, a, b, right, right_next, [Vector2(0, -0.15), Vector2(0, 0.19),
            Vector2(0.28, 0.19), Vector2(0.28, -0.15)], 1.0)
        for j in range(1, 8):
            var post := a.lerp(b, j / 8.0)
            _rail_post(surface, post, right, 0.83)
        surface.set_color(Color(0.49, 0.046, 0.032) if i % 2 == 0 else Color(0.69, 0.68, 0.61))
        _profile_strip(surface, a, b, right, right_next, [Vector2(0.02, 0.68), Vector2(0.02, 0.90),
            Vector2(0.25, 0.90), Vector2(0.25, 0.68)], 1.0)
        _quad(collision, a, b, a + Vector3.UP * 0.9, b + Vector3.UP * 0.9)
    _finish("Parapet deschis roșu-alb", surface, material)
    _attach_collision(collision, Car.BARRIER_LAYER)

func _boundary_fence(span: Dictionary, point_at: Callable, width_at: Callable) -> void:
    var mesh := _surface()
    var material := StandardMaterial3D.new()
    material.albedo_color = Color("#70604d")
    material.roughness = 0.79
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    var start := float(span.start_m)
    var stop := float(span.end_m)
    var count := ceili((stop - start) / 2.45)
    var previous := Vector3.ZERO
    for i in range(count + 1):
        var station := lerpf(start, stop, float(i) / count)
        var right := _side(station, point_at) * float(span.side)
        var foot: Vector3 = point_at.call(station) + right * (float(width_at.call(station)) * 0.5 + float(span.setback_m))
        var post := right.cross(Vector3.UP) * 0.022
        _quad(mesh, foot - post - Vector3.UP * 0.34, foot + post - Vector3.UP * 0.34,
            foot - post + Vector3.UP * 1.14, foot + post + Vector3.UP * 1.14)
        if i > 0:
            for height: float in [0.27, 0.49, 0.72, 0.94]:
                var line := Vector3.UP * height
                _quad(mesh, previous + line, foot + line, previous + line + Vector3.UP * 0.012, foot + line + Vector3.UP * 0.012)
        previous = foot
    _finish("Gard metalic de hotar", mesh, material)

func _surface() -> SurfaceTool:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    return surface

func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
    for p: Vector3 in [a, b, c, b, d, c]:
        surface.add_vertex(p)

func _finish(label: String, surface: SurfaceTool, material: Material) -> void:
    surface.generate_normals()
    _mesh(label, surface.commit(), material)

func _box(label: String, at: Vector3, size: Vector3, side: Vector3, material: Material) -> void:
    var box := BoxMesh.new()
    box.size = size
    var node := _mesh(label, box, material)
    node.position = at
    node.basis = Basis(side, Vector3.UP, side.cross(Vector3.UP))

func _mesh(label: String, geometry: Mesh, material: Material) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.name = label
    node.set_meta("structure_label", label)
    node.mesh = geometry
    node.material_override = material
    add_child(node)
    return node

