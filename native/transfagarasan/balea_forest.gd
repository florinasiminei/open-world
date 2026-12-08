extends Node3D

const DATA := "res://assets/world/vegetation/balea-forest/"
const SPECIES := ["norway-spruce", "european-beech", "silver-birch", "aspen", "silver-fir"]
const INSTANCE_SPECIES_RANGE := 7.0
const FIR := 4
const CANOPY := preload("res://native/transfagarasan/balea_forest_canopy.gdshader")
const IMPOSTOR := preload("res://native/transfagarasan/balea_forest_impostor.gdshader")
const CORRIDOR_IMPOSTOR := preload("res://native/transfagarasan/dn7c_canopy_impostor.gdshader")
const CORRIDOR_ARRIVAL := preload("res://native/transfagarasan/dn7c_canopy_arrival.gdshader")
const CROWN_SHADOW := preload("res://native/transfagarasan/balea_forest_shadow.gdshader")
const DetailVisibility := preload("res://native/transfagarasan/balea_detail_visibility.gd")
const TILE_M := 96
const CANOPY_TILE_M := 384
const RECORD_SIZE := 7
const HABITAT_HEADER_BYTES := 28
const LOCAL_TREE_TILE := 0
const REGIONAL_TREE_TILE := 2
const SPRUCE_DETAIL_PATH := DATA + "norway-spruce-1.glb"
const FIR_DETAIL_PATH := DATA + "silver-fir-1.glb"
# These radii include a tile's half diagonal and a streaming margin.
const LOAD_DETAIL_M := 485.0
const RELEASE_DETAIL_M := 555.0
const LOAD_FOREST_M := 4490.0
const RELEASE_FOREST_M := 4800.0
const CANOPY_FRUSTUM_MARGIN_M := 200.0
const CANOPY_ARRIVAL_S := 1.4
# Includes the last visible crown on the outer edge of a tile.
const CANOPY_ARRIVAL_LIMIT_M := 4320.0
const ROADSIDE_MESH_RANGE_M := 620.0
const LAST_MODEL_FADE_M := 396.0
const TILE_CULL_MARGIN_M := 98.0
const LAST_REFINED_FADE_M := 134.0
const REFINEMENT_PRELOAD_M := 30.0
const REGIONAL_PROMOTION_M := 480.0
const REGIONAL_RELEASE_M := 585.0
const SHADOW_PROXY_PRELOAD_M := 475.0
const NEAR_PRELOAD_M := 610.0
const HORIZON_PATH := DATA + "dn7c-tree-horizon"
const SUN_DIRECTIONS := 16

class Tile:
    var origin: Vector3
    var poses := [[], [], [], [], []]
    var variation := [[], [], [], [], []]
    var detail: Node3D
    var distant: Node3D
    var transition: Tween
    var refinement: Node3D
    var refinement_transition: Tween
    var shadow_proxy: MultiMeshInstance3D
    var detail_progress := 0.0

var anchor_m := -1.0
var _bounds := Rect2()
var _tiles: Dictionary = {}
var _tile_bounds: Dictionary = {}
var _active: Dictionary = {}
var _models: Array[Array] = []
var _low_models: Array[Array] = []
var _models_pending := true
var _models_requested := false
var _materials: Array[ShaderMaterial] = []
var _impostor_materials: Array[ShaderMaterial] = []
var _static_impostor_materials: Array[ShaderMaterial] = []
var _arrival_impostor_materials: Array[ShaderMaterial] = []
var _card: ArrayMesh
var _shadow_mesh: SphereMesh
var _shadow_material: ShaderMaterial
var _last_position := Vector2(INF, INF)
var _last_forward := Vector3.ZERO
var _next_queue_refresh_ms := 0
var _frustum: Array[Plane] = []
var _pending_detail: Array[Vector3i] = []
var _pending_distant: Array[Vector3i] = []
var _pending_refinement: Array[Vector3i] = []
var _camera_position := Vector2.ZERO
var _preload_position := Vector2.ZERO
var _canopy_preload_position := Vector2.ZERO
var _season := 1.0
var _snowline := 1000000.0
var _storm_snow := Vector2(0.0, 1000000.0)
var _elevation_origin := 0.0
var _wind := Vector2.ZERO
var _detail_scale := 1.0
var _lod_bias := 0.75
var _canopy_file: FileAccess
var _habitat_ids := PackedByteArray()
var _canopy_index: Dictionary = {}
var _canopy_active: Dictionary = {}
var _canopy_pending: Array[Vector2i] = []
var _regional_tiles: Dictionary = {}
var _regional_pending: Array[Vector2i] = []
var _horizon_bounds := Vector4.ZERO
var _horizon_angle_range := Vector2.ZERO
var _horizon_maps: Array[Texture2D] = []
var _last_sun_direction := Vector3.ZERO
var _sun_angles := Vector4(0, 0, 0, PI * 0.5)

func load_zone(origin: Vector2, datum: float) -> bool:
    var package: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA + "placement.json"))
    if not package is Dictionary:
        return false
    var geo: Array = package.origin_utm35n
    if origin.distance_to(Vector2(geo[0], geo[1])) > 0.05 or absf(datum - float(package.elevation_origin_m)) > 0.05:
        return false
    _elevation_origin = datum
    var bounds: Array = package.bounds
    _bounds = Rect2(bounds[0], bounds[1], bounds[2] - bounds[0], bounds[3] - bounds[1])
    anchor_m = package.anchor_m
    for tile: Array in package.tiles:
        var key := Vector3i(roundi(tile[0] / TILE_M), 0, roundi(tile[1] / TILE_M))
        var records := PackedFloat32Array(tile[2])
        if records.is_empty():
            continue
        _register_tile(key, records)
    _card = _make_card()
    _shadow_mesh = SphereMesh.new()
    _shadow_mesh.radius = 0.5
    _shadow_mesh.height = 1.0
    _shadow_mesh.radial_segments = 8
    _shadow_mesh.rings = 3
    _shadow_material = ShaderMaterial.new()
    _shadow_material.shader = CROWN_SHADOW
    _shadow_material.set_shader_parameter("elevation_origin_m", datum)
    _load_horizon(origin)
    for species: String in SPECIES:
        var texture := load(DATA + species + "-impostor.png") as Texture2D
        if texture == null:
            return false
        var mask_path := DATA + species + "-impostor-leaf-mask.png"
        var leaf_mask := load(mask_path) as Texture2D if ResourceLoader.exists(mask_path) else null
        var lighting_path := DATA + species + "-impostor-lighting.png"
        var lighting := load(lighting_path) as Texture2D if ResourceLoader.exists(lighting_path) else null
        var material := _impostor_material(IMPOSTOR, texture, leaf_mask, lighting)
        _impostor_materials.append(material)
        var still := _impostor_material(CORRIDOR_IMPOSTOR, texture, leaf_mask, lighting)
        _static_impostor_materials.append(still)
        _arrival_impostor_materials.append(_impostor_material(CORRIDOR_ARRIVAL, texture, leaf_mask, lighting))
        _models.append([])
        _low_models.append([])
    ResourceLoader.load_threaded_request(SPRUCE_DETAIL_PATH, "PackedScene")
    ResourceLoader.load_threaded_request(FIR_DETAIL_PATH, "PackedScene")
    _load_canopy(origin, datum)
    return true

func _register_tile(key: Vector3i, records: PackedFloat32Array) -> void:
    _tiles[key] = records
    var lowest := INF
    var highest := -INF
    for offset in range(0, records.size(), RECORD_SIZE):
        var elevation := records[offset + 1]
        lowest = minf(lowest, elevation)
        highest = maxf(highest, elevation + records[offset + 4])
    _tile_bounds[key] = AABB(Vector3(key.x * TILE_M, lowest, key.z * TILE_M),
        Vector3(TILE_M, highest - lowest, TILE_M)).grow(24.0)

func _load_horizon(origin: Vector2) -> void:
    if not FileAccess.file_exists(HORIZON_PATH + ".json"):
        return
    var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(HORIZON_PATH + ".json"))
    if not config is Dictionary or config.get("directions", 0) != SUN_DIRECTIONS:
        return
    var datum: Array = config.origin_utm35n
    if origin.distance_to(Vector2(datum[0], datum[1])) > 0.05:
        return
    for i in range(4):
        var path := HORIZON_PATH + "-%d.png" % i
        if not ResourceLoader.exists(path):
            _horizon_maps.clear()
            return
        _horizon_maps.append(load(path) as Texture2D)
    var bounds: Array = config.bounds_m
    _horizon_bounds = Vector4(bounds[0], bounds[1], bounds[2], bounds[3])
    var angles: Array = config.angle_range_rad
    _horizon_angle_range = Vector2(angles[0], angles[1])

func apply_horizon(material: ShaderMaterial) -> void:
    if _horizon_maps.is_empty():
        return
    for i in range(_horizon_maps.size()):
        material.set_shader_parameter("forest_horizon_%d" % i, _horizon_maps[i])
    material.set_shader_parameter("forest_horizon_bounds", _horizon_bounds)
    material.set_shader_parameter("forest_horizon_angle_range", _horizon_angle_range)
    material.set_shader_parameter("forest_horizon_enabled", true)

func set_sun(direction: Vector3) -> void:
    if _horizon_maps.is_empty() or direction.distance_squared_to(_last_sun_direction) < 0.000002:
        return
    _last_sun_direction = direction
    var azimuth := fposmod(atan2(direction.x, direction.z) * SUN_DIRECTIONS / TAU, SUN_DIRECTIONS)
    var lower := floori(azimuth)
    _sun_angles = Vector4(lower, (lower + 1) % SUN_DIRECTIONS, azimuth - lower, asin(clampf(direction.y, -1.0, 1.0)))
    for material in _materials:
        material.set_shader_parameter("forest_sun_angles", _sun_angles)

func _impostor_material(shader: Shader, texture: Texture2D, leaf_mask: Texture2D,
        lighting: Texture2D) -> ShaderMaterial:
    var material := ShaderMaterial.new()
    material.shader = shader
    apply_horizon(material)
    material.set_shader_parameter("forest_sun_angles", _sun_angles)
    material.set_shader_parameter("atlas", texture)
    var row_count := 1.0 if leaf_mask == null else 2.0
    material.set_shader_parameter("atlas_layout",
        Vector2(float(texture.get_width()) / (float(texture.get_height()) / row_count), row_count))
    material.set_shader_parameter("elevation_origin_m", _elevation_origin)
    if leaf_mask != null:
        material.set_shader_parameter("leaf_mask", leaf_mask)
        material.set_shader_parameter("has_leaf_mask", true)
    if lighting != null and lighting.get_size() == texture.get_size():
        material.set_shader_parameter("lighting_atlas", lighting)
        material.set_shader_parameter("has_lighting_atlas", true)
    _materials.append(material)
    return material

func _load_canopy(origin: Vector2, datum: float) -> void:
    var file := DATA + "dn7c-canopy"
    if not FileAccess.file_exists(file + ".json"):
        return
    var index: Variant = JSON.parse_string(FileAccess.get_file_as_string(file + ".json"))
    if (not index is Dictionary or index.get("version") != 1 or index.get("tile_m") != CANOPY_TILE_M
            or index.get("record_floats") != RECORD_SIZE):
        return
    var geo: Array = index.origin
    if origin.distance_to(Vector2(geo[0], geo[1])) > 0.05 or absf(datum - float(geo[2])) > 0.05:
        return
    _canopy_file = FileAccess.open(file + ".bin", FileAccess.READ)
    if _canopy_file == null or _canopy_file.get_length() != int(index.trees) * RECORD_SIZE * 4:
        _canopy_file = null
        return
    if not index.has("species"):
        var layer := FileAccess.open(file + "-habitats.bin", FileAccess.READ)
        if layer != null and layer.get_length() == int(index.trees) + HABITAT_HEADER_BYTES:
            var count := layer.get_32()
            var east := layer.get_double()
            var north := layer.get_double()
            var elevation := layer.get_double()
            if count == int(index.trees) and Vector2(east, north).distance_to(origin) < 0.05 and absf(elevation - datum) < 0.05:
                _habitat_ids = layer.get_buffer(count)
    for row: Array in index.tiles:
        var key := Vector2i(int(row[0]), int(row[1]))
        var offset := key * CANOPY_TILE_M
        var bounds := AABB(Vector3(offset.x, row[4], offset.y),
            Vector3(CANOPY_TILE_M, float(row[5]) - float(row[4]), CANOPY_TILE_M)).grow(27.0)
        _canopy_index[key] = {"start": int(row[2]), "count": int(row[3]), "bounds": bounds}

func covers(position: Vector3) -> bool:
    return _bounds.has_point(Vector2(position.x, position.z))

func update_conditions(phase: float, snow_line_local: float, wind_mps: Vector3, storm_snow: Vector2) -> void:
    _season = phase
    _snowline = snow_line_local
    _wind = Vector2(wind_mps.x, wind_mps.z)
    _storm_snow = storm_snow
    if _shadow_material != null:
        _shadow_material.set_shader_parameter("season_phase", phase)
    for material in _materials:
        material.set_shader_parameter("season_phase", phase)
        material.set_shader_parameter("snow_line_local", snow_line_local)
        material.set_shader_parameter("forest_wind_mps", _wind)
        material.set_shader_parameter("storm_snow", _storm_snow)

func set_detail_quality(distance_scale: float, bias: float) -> void:
    _detail_scale = distance_scale
    _lod_bias = bias
    for material in _materials:
        material.set_shader_parameter("lod_distance_scale", distance_scale)
    for tile: Tile in _active.values():
        if tile.detail != null:
            for batch: MultiMeshInstance3D in tile.detail.get_children():
                batch.lod_bias = bias
        if tile.refinement != null:
            for batch: MultiMeshInstance3D in tile.refinement.get_children():
                batch.lod_bias = bias
    _last_position = Vector2(INF, INF)

func update_near(position: Vector3, forward: Vector3, frustum: Array[Plane], velocity := Vector3.ZERO) -> void:
    _camera_position = Vector2(position.x, position.z)
    var ground_velocity := Vector2(velocity.x, velocity.z)
    _preload_position = _camera_position + (ground_velocity * 2.2).limit_length(110.0)
    _canopy_preload_position = _camera_position + (ground_velocity * 6.0).limit_length(235.0)
    _frustum = frustum
    var now := Time.get_ticks_msec()
    var has_moved := _camera_position.distance_squared_to(_last_position) >= 18.0 * 18.0
    if has_moved or forward.dot(_last_forward) < 0.996 or now >= _next_queue_refresh_ms:
        _last_position = _camera_position
        _last_forward = forward
        _next_queue_refresh_ms = now + 350
        _refresh_canopy_queue()
        _refresh_queue()
    _load_visible_canopy()
    if not _regional_pending.is_empty():
        var region: Vector2i = _regional_pending.pop_back()
        if _canopy_active.has(region):
            _promote_region(region)
            _next_queue_refresh_ms = now
    if not _models_requested and not _pending_detail.is_empty():
        _models_requested = true
        for species: String in SPECIES.slice(1):
            var path := DATA + species + "-1.glb"
            if path != FIR_DETAIL_PATH:
                ResourceLoader.load_threaded_request(path, "PackedScene")
    if _models_requested and _models_pending:
        _models_pending = false
        for species: String in SPECIES:
            if ResourceLoader.load_threaded_get_status(DATA + species + "-1.glb") == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
                _models_pending = true
                break
    if not _models_pending:
        for i in range(mini(3, _pending_detail.size())):
            var key: Vector3i = _pending_detail.pop_back()
            if not _tiles.has(key):
                continue
            var tile := _ensure_distant(key)
            tile.detail = _build_detail(tile)
            tile.detail.visible = _tile_distance_squared(key) <= _detail_draw_distance_squared()
            _fade_in_detail(tile, 0.82)
            if _wants_refinement(key):
                _queue_refinement(key)
    for i in range(mini(24, _pending_distant.size())):
        var key: Vector3i = _pending_distant.pop_back()
        if _tiles.has(key):
            _ensure_distant(key)
    if _models_requested and not _models_pending and not _pending_refinement.is_empty():
        var key: Vector3i = _pending_refinement.pop_back()
        var tile := _active.get(key) as Tile
        if tile != null and tile.detail != null:
            if tile.refinement == null and _wants_refinement(key):
                tile.refinement = _build_refinement(tile)
                tile.refinement.visible = _refinement_in_range(key)
                _set_refinement_progress(0.0, tile)
                tile.refinement_transition = create_tween().bind_node(tile.refinement)
                tile.refinement_transition.tween_method(_set_refinement_progress.bind(tile), 0.0, 1.0, 0.78)

func _fade_in_detail(tile: Tile, duration: float) -> void:
    if tile.transition != null:
        tile.transition.kill()
    _set_detail_progress(0.0, tile)
    tile.transition = create_tween().bind_node(tile.detail)
    tile.transition.tween_method(_set_detail_progress.bind(tile), 0.0, 1.0, duration).set_trans(Tween.TRANS_SINE)

func _wants_refinement(key: Vector3i, margin: float = REFINEMENT_PRELOAD_M) -> bool:
    var start := Vector2(key.x, key.z) * TILE_M
    var radius := LAST_REFINED_FADE_M * _detail_scale + margin
    return _distance_to_tile(start, TILE_M, _camera_position) <= radius * radius

func _distance_to_tile(corner: Vector2, width: float, point: Vector2) -> float:
    return point.distance_squared_to(point.clamp(corner, corner + Vector2.ONE * width))

func _load_priority(point: Vector2) -> float:
    return minf(point.distance_squared_to(_camera_position), point.distance_squared_to(_preload_position))

func _refinement_in_range(key: Vector3i) -> bool:
    # Keep a motion margin since the visibility queue need not refresh every frame.
    return _wants_refinement(key, 24.0)

func _queue_refinement(key: Vector3i) -> void:
    if not _pending_refinement.has(key):
        _pending_refinement.append(key)

func _release_refinement(tile: Tile) -> void:
    if tile.refinement_transition != null:
        tile.refinement_transition.kill()
        tile.refinement_transition = null
    _release(tile.refinement)
    tile.refinement = null
    _set_refinement_progress(0.0, tile)

func _tile_in_view(key: Vector3i) -> bool:
    return DetailVisibility.intersects(_frustum, _tile_bounds[key], 20.0)

func _tile_distance_squared(key: Vector3i) -> float:
    return (Vector2(key.x, key.z) * TILE_M + Vector2.ONE * (TILE_M * 0.5)).distance_squared_to(_camera_position)

func _detail_draw_distance_squared() -> float:
    # Include the latest per-tree fade, tile extent and movement between updates.
    var distance := LAST_MODEL_FADE_M * _detail_scale + TILE_CULL_MARGIN_M
    return distance * distance

func _refresh_queue() -> void:
    _pending_detail.clear()
    _pending_distant.clear()
    _pending_refinement.clear()
    var detail_load := lerpf(72.0, LOAD_DETAIL_M, _detail_scale) + 35.0
    var detail_release := lerpf(72.0, RELEASE_DETAIL_M, _detail_scale)
    var detail_draw_sq := _detail_draw_distance_squared()
    for key: Vector3i in _active.keys():
        var tile: Tile = _active[key]
        var distance := _tile_distance_squared(key)
        if distance > RELEASE_FOREST_M * RELEASE_FOREST_M:
            _release_refinement(tile)
            _release(tile.detail)
            _release(tile.distant)
            _active.erase(key)
        elif tile.detail != null:
            if distance > detail_release * detail_release:
                if tile.transition != null:
                    tile.transition.kill()
                _release_refinement(tile)
                _release(tile.detail)
                tile.detail = null
                _set_detail_progress(0.0, tile)
            else:
                tile.detail.visible = distance <= detail_draw_sq
                if tile.refinement != null:
                    if _wants_refinement(key, 58.0):
                        tile.refinement.visible = _refinement_in_range(key)
                    else:
                        _release_refinement(tile)
                elif _wants_refinement(key):
                    _pending_refinement.append(key)
        if distance <= SHADOW_PROXY_PRELOAD_M * SHADOW_PROXY_PRELOAD_M and tile.shadow_proxy == null:
            _ensure_shadow_proxy(tile)
    for key: Vector3i in _tiles:
        var distance := _tile_distance_squared(key)
        var center := (Vector2(key.x, key.z) + Vector2.ONE * 0.5) * TILE_M
        var priority := _load_priority(center)
        if distance > LOAD_FOREST_M * LOAD_FOREST_M:
            continue
        if priority > NEAR_PRELOAD_M * NEAR_PRELOAD_M and not _tile_in_view(key):
            continue
        var tile := _active.get(key) as Tile
        if distance <= detail_load * detail_load and (tile == null or tile.detail == null):
            _pending_detail.append(key)
        if tile == null:
            _pending_distant.append(key)
    var farther_first := func(a: Vector3i, b: Vector3i) -> bool:
        var ac := (Vector2(a.x, a.z) + Vector2.ONE * 0.5) * TILE_M
        var bc := (Vector2(b.x, b.z) + Vector2.ONE * 0.5) * TILE_M
        return _load_priority(ac) > _load_priority(bc)
    _pending_detail.sort_custom(farther_first)
    _pending_distant.sort_custom(farther_first)
    _pending_refinement.sort_custom(farther_first)

func _release(node: Node3D) -> void:
    if node != null:
        node.hide()
        node.queue_free()

func _refresh_canopy_queue() -> void:
    if _canopy_file == null:
        return
    _canopy_pending.clear()
    _regional_pending.clear()
    for key: Vector2i in _canopy_active.keys():
        var tile := _canopy_active[key] as Node3D
        var distance := _region_distance_squared(key)
        if distance > RELEASE_FOREST_M * RELEASE_FOREST_M:
            _demote_region(key)
            _release(tile)
            _canopy_active.erase(key)
        elif _regional_tiles.has(key):
            if distance > REGIONAL_RELEASE_M * REGIONAL_RELEASE_M:
                _demote_region(key)
        elif (not tile.has_meta("canopy_arriving")
                and distance < REGIONAL_PROMOTION_M * REGIONAL_PROMOTION_M):
            _regional_pending.append(key)
    var from := _camera_position.min(_canopy_preload_position) - Vector2.ONE * LOAD_FOREST_M
    var to := _camera_position.max(_canopy_preload_position) + Vector2.ONE * LOAD_FOREST_M
    var tile_min := Vector2i((from / CANOPY_TILE_M).floor())
    var tile_max := Vector2i((to / CANOPY_TILE_M).floor())
    for z in range(tile_min.y, tile_max.y + 1):
        for x in range(tile_min.x, tile_max.x + 1):
            var key := Vector2i(x, z)
            if _canopy_active.has(key) or not _canopy_index.has(key):
                continue
            var bounds: AABB = _canopy_index[key].bounds
            var distance := _canopy_load_priority(key)
            if (distance <= LOAD_FOREST_M * LOAD_FOREST_M
                    and (distance < NEAR_PRELOAD_M * NEAR_PRELOAD_M
                    or DetailVisibility.intersects(_frustum, bounds, CANOPY_FRUSTUM_MARGIN_M))):
                _canopy_pending.append(key)
    _canopy_pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
        return _canopy_load_priority(a) > _canopy_load_priority(b))
    _regional_pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
        return _region_distance_squared(a) > _region_distance_squared(b))

func _canopy_load_priority(key: Vector2i) -> float:
    return minf(_canopy_distance_squared(key, _camera_position),
        _canopy_distance_squared(key, _canopy_preload_position))

func _canopy_distance_squared(key: Vector2i, point: Vector2) -> float:
    return _distance_to_tile(Vector2(key) * CANOPY_TILE_M, CANOPY_TILE_M, point)

func _region_distance_squared(key: Vector2i) -> float:
    return _canopy_distance_squared(key, _camera_position)

func _read_regional_records(entry: Dictionary) -> PackedFloat32Array:
    var first := int(entry.start)
    var count := int(entry.count)
    _canopy_file.seek(first * RECORD_SIZE * 4)
    var size := count * RECORD_SIZE * 4
    var records := _canopy_file.get_buffer(size).to_float32_array()
    if records.size() * 4 != size:
        return PackedFloat32Array()
    if first + count <= _habitat_ids.size():
        for i in range(count):
            records[i * RECORD_SIZE + 3] = minf(_habitat_ids[first + i], SPECIES.size() - 1)
    return records

func _promote_region(key: Vector2i) -> void:
    var records := _read_regional_records(_canopy_index[key])
    if records.is_empty():
        return
    var origin := key * CANOPY_TILE_M
    var grouped := {}
    for i in range(0, records.size(), RECORD_SIZE):
        var x := records[i] + float(origin.x)
        var z := records[i + 2] + float(origin.y)
        var subkey := Vector3i(floori(x / TILE_M), 1, floori(z / TILE_M))
        var subrecords: PackedFloat32Array = grouped.get(subkey, PackedFloat32Array())
        subrecords.append_array(PackedFloat32Array([x - subkey.x * TILE_M, records[i + 1], z - subkey.z * TILE_M,
            records[i + 3], records[i + 4], records[i + 5], records[i + 6]]))
        grouped[subkey] = subrecords
    for subkey: Vector3i in grouped:
        _register_tile(subkey, grouped[subkey])
        _ensure_distant(subkey)
    _regional_tiles[key] = grouped.keys()
    _canopy_active[key].hide()

func _demote_region(key: Vector2i) -> void:
    if not _regional_tiles.has(key):
        return
    for subkey: Vector3i in _regional_tiles[key]:
        var tile := _active.get(subkey) as Tile
        if tile != null:
            _release_refinement(tile)
            _release(tile.detail)
            _release(tile.distant)
            _active.erase(subkey)
        _tiles.erase(subkey)
        _tile_bounds.erase(subkey)
    _regional_tiles.erase(key)
    _canopy_active[key].show()

func _load_visible_canopy() -> void:
    for i in range(mini(4, _canopy_pending.size())):
        var key: Vector2i = _canopy_pending.pop_back()
        var entry: Dictionary = _canopy_index[key]
        var records := _read_regional_records(entry)
        if records.is_empty():
            continue
        var origin := Vector3(key.x * CANOPY_TILE_M, 0.0, key.y * CANOPY_TILE_M)
        var distance := _region_distance_squared(key)
        var needs_fade := (distance >= REGIONAL_PROMOTION_M * REGIONAL_PROMOTION_M
            and distance < CANOPY_ARRIVAL_LIMIT_M * CANOPY_ARRIVAL_LIMIT_M)
        var tile := _make_distant_tile(origin, records, needs_fade)
        _canopy_active[key] = tile.distant
        if distance < REGIONAL_PROMOTION_M * REGIONAL_PROMOTION_M:
            _regional_pending.append(key)

func _set_detail_progress(amount: float, tile: Tile) -> void:
    tile.detail_progress = amount
    if tile.shadow_proxy != null:
        tile.shadow_proxy.set_instance_shader_parameter("detail_progress", amount)
    for batch: MultiMeshInstance3D in tile.distant.get_children():
        if batch == tile.shadow_proxy:
            continue
        var kind := batch.get_meta("species") as int
        var has_model := not _models[kind].is_empty() or not _low_models[kind].is_empty()
        var blend := tile.detail != null and has_model
        var material := _impostor_materials[kind] if blend else _static_impostor_materials[kind]
        if batch.material_override != material:
            batch.material_override = material
        if blend:
            batch.set_instance_shader_parameter("detail_progress", amount)
    if tile.detail != null:
        for batch: MultiMeshInstance3D in tile.detail.get_children():
            batch.set_instance_shader_parameter("detail_progress", amount)
    if tile.refinement != null:
        for batch: MultiMeshInstance3D in tile.refinement.get_children():
            batch.set_instance_shader_parameter("detail_progress", amount)

func _set_refinement_progress(amount: float, tile: Tile) -> void:
    if tile.detail != null:
        for batch: MultiMeshInstance3D in tile.detail.get_children():
            if batch.get_meta("can_refine", false):
                batch.set_instance_shader_parameter("refinement_progress", amount)
    if tile.refinement != null:
        for batch: MultiMeshInstance3D in tile.refinement.get_children():
            batch.set_instance_shader_parameter("refinement_progress", amount)

func _ensure_distant(key: Vector3i) -> Tile:
    if _active.has(key):
        return _active[key]
    var tile := _make_distant_tile(Vector3(key.x * TILE_M, 0.0, key.z * TILE_M), _tiles[key])
    _active[key] = tile
    if _tile_distance_squared(key) <= SHADOW_PROXY_PRELOAD_M * SHADOW_PROXY_PRELOAD_M:
        _ensure_shadow_proxy(tile)
    return tile

func _ensure_shadow_proxy(tile: Tile) -> void:
    var poses := []
    var variation := []
    for kind in range(SPECIES.size()):
        poses.append_array(tile.poses[kind])
        variation.append_array(tile.variation[kind])
    var instances := _instances(_shadow_mesh, poses, variation, Transform3D.IDENTITY)
    # The shader lifts the crown above the root. Give the shadow caster its full bounds.
    instances.custom_aabb = instances.get_aabb().grow(48.0)
    var proxy := _add_batch(tile.distant, instances, false)
    proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
    proxy.material_override = _shadow_material
    proxy.visibility_range_end = 435.0
    proxy.visibility_range_end_margin = 18.0
    proxy.set_instance_shader_parameter("detail_progress", tile.detail_progress)
    tile.shadow_proxy = proxy

func reflection_tree_materials(shader: Shader) -> Array[ShaderMaterial]:
    var materials: Array[ShaderMaterial] = []
    for source in _static_impostor_materials:
        var material := ShaderMaterial.new()
        material.shader = shader
        material.set_shader_parameter("atlas", source.get_shader_parameter("atlas"))
        material.set_shader_parameter("atlas_layout", source.get_shader_parameter("atlas_layout"))
        var winter_path: String = DATA + SPECIES[materials.size()] + "-reflection-winter.png"
        if ResourceLoader.exists(winter_path):
            material.set_shader_parameter("winter_atlas", load(winter_path))
            material.set_shader_parameter("has_winter_atlas", true)
        material.set_shader_parameter("elevation_origin_m", _elevation_origin)
        materials.append(material)
    return materials

func reflection_tree_keys(position: Vector2, radius: float) -> Array[Vector3i]:
    var keys: Array[Vector3i] = []
    var corner := Vector2i(((position - Vector2.ONE * radius) / CANOPY_TILE_M).floor())
    var last := Vector2i(((position + Vector2.ONE * radius) / CANOPY_TILE_M).floor())
    for z in range(corner.y, last.y + 1):
        for x in range(corner.x, last.x + 1):
            var key := Vector2i(x, z)
            if _canopy_index.has(key) and _canopy_distance_squared(key, position) <= radius * radius:
                keys.append(Vector3i(x, REGIONAL_TREE_TILE, z))
    if _bounds.grow(radius).has_point(position):
        for key: Vector3i in _tiles:
            if key.y == LOCAL_TREE_TILE and _distance_to_tile(Vector2(key.x, key.z) * TILE_M, TILE_M, position) <= radius * radius:
                keys.append(key)
    return keys

func reflection_tree_origin(key: Vector3i) -> Vector2:
    return Vector2(key.x, key.z) * (CANOPY_TILE_M if key.y == REGIONAL_TREE_TILE else TILE_M)

func build_reflection_tree_tile(key: Vector3i, mesh: Mesh, materials: Array[ShaderMaterial]) -> Node3D:
    var origin_2d := reflection_tree_origin(key)
    var origin := Vector3(origin_2d.x, 0.0, origin_2d.y)
    var records: PackedFloat32Array
    if key.y == REGIONAL_TREE_TILE:
        records = _read_regional_records(_canopy_index[Vector2i(key.x, key.z)])
    else:
        records = _tiles[key]
    var tile := _tree_placement(origin, records)
    var group := Node3D.new()
    group.position = origin
    for kind in range(SPECIES.size()):
        if not tile.poses[kind].is_empty():
            var instances := _instances(mesh, tile.poses[kind], tile.variation[kind], Transform3D.IDENTITY)
            # The quad turns toward the reflected eye in the vertex shader.
            instances.custom_aabb = instances.get_aabb().grow(44.0)
            _add_batch(group, instances, false).material_override = materials[kind]
    return group

func _tree_placement(origin: Vector3, records: PackedFloat32Array) -> Tile:
    var tile := Tile.new()
    tile.origin = origin
    for i in range(0, records.size(), RECORD_SIZE):
        var kind := int(records[i + 3])
        var height := records[i + 4]
        var spread := records[i + 5]
        var timing := records[i + 6]
        var yaw := TAU * fposmod(timing * 8.719 + (origin.x + records[i]) * 0.031, 1.0)
        var root_pose := Vector3(records[i], records[i + 1], records[i + 2])
        var scale := Vector3(height * spread, height, height * spread)
        tile.poses[kind].append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(scale), root_pose))
        tile.variation[kind].append(Color(timing, float(kind) / INSTANCE_SPECIES_RANGE, height / 64.0, 1.0))
    return tile

func _make_distant_tile(origin: Vector3, records: PackedFloat32Array, fade_in := false) -> Tile:
    var tile := _tree_placement(origin, records)
    tile.distant = Node3D.new()
    tile.distant.position = tile.origin
    for kind in range(SPECIES.size()):
        if not tile.poses[kind].is_empty():
            var instances := _instances(_card, tile.poses[kind], tile.variation[kind], Transform3D.IDENTITY)
            var bounds := instances.get_aabb().grow(36.0)
            instances.custom_aabb = bounds
            var card := _add_batch(tile.distant, instances, false)
            card.material_override = _arrival_impostor_materials[kind] if fade_in else _static_impostor_materials[kind]
            card.set_meta("species", kind)
    if fade_in:
        var group := tile.distant
        var batches := group.get_children()
        var set_coverage := func(value: float) -> void:
            for batch: MultiMeshInstance3D in batches:
                batch.set_instance_shader_parameter("canopy_arrival", value)
        set_coverage.call(0.0)
        group.set_meta("canopy_arriving", true)
        add_child(group)
        var arrival := group.create_tween()
        arrival.tween_method(set_coverage, 0.0, 1.0, CANOPY_ARRIVAL_S).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
        arrival.tween_callback(_settle_canopy.bind(group, batches))
    else:
        add_child(tile.distant)
    return tile

func _settle_canopy(group: Node3D, batches: Array[Node]) -> void:
    for batch: MultiMeshInstance3D in batches:
        batch.set_instance_shader_parameter("canopy_arrival", null)
        batch.material_override = _static_impostor_materials[int(batch.get_meta("species"))]
    group.remove_meta("canopy_arriving")

func _build_detail(tile: Tile) -> Node3D:
    var group := Node3D.new()
    group.position = tile.origin
    for kind in range(SPECIES.size()):
        if tile.poses[kind].is_empty():
            continue
        var low := _model(kind, true)
        var detailed := _model(kind)
        var can_refine := not low.is_empty() and not detailed.is_empty()
        var parts := detailed if low.is_empty() else low
        for part: Dictionary in parts:
            var base := _tree_batch(group, part, tile.poses[kind], tile.variation[kind],
                GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
            if can_refine:
                base.set_meta("can_refine", true)
                base.set_instance_shader_parameter("mesh_lod", 2)
                base.set_instance_shader_parameter("refinement_progress", 0.0)
            var shadow := _add_batch(group, base.multimesh, false)
            shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
            shadow.set_instance_shader_parameter("stable_shadow_caster", true)
            shadow.set_instance_shader_parameter("has_shadow_proxy", true)
            shadow.set_instance_shader_parameter("root_in_mesh", part.local.affine_inverse().origin)
            shadow.lod_bias = _lod_bias
            # Keep the whole tile in range until its nearest crowns use proxies.
            shadow.visibility_range_end = 70.0 + TILE_M * 0.72
            shadow.visibility_range_end_margin = 18.0
    add_child(group)
    return group

func _build_refinement(tile: Tile) -> Node3D:
    var group := Node3D.new()
    group.position = tile.origin
    for kind in range(SPECIES.size()):
        if tile.poses[kind].is_empty() or _low_models[kind].is_empty():
            continue
        for part: Dictionary in _model(kind):
            var batch := _tree_batch(group, part, tile.poses[kind], tile.variation[kind],
                GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
            batch.set_instance_shader_parameter("mesh_lod", 1)
            batch.set_instance_shader_parameter("detail_progress", tile.detail_progress)
    add_child(group)
    return group

func place_roadside_trees(parent: Node3D, conifers: Array[Transform3D], deciduous: Array[Transform3D],
        dwarf_pines: Array[Transform3D]) -> void:
    var firs: Array[Transform3D] = []
    var spruce: Array[Transform3D] = []
    var fir_ready := not _models[FIR].is_empty() or ResourceLoader.load_threaded_get_status(FIR_DETAIL_PATH) == ResourceLoader.THREAD_LOAD_LOADED
    for pose in conifers:
        var altitude := _elevation_origin + pose.origin.y
        var fir_band := smoothstep(560.0, 900.0, altitude) * (1.0 - smoothstep(1350.0, 1710.0, altitude))
        var grove := 0.53 + 0.19 * sin(pose.origin.x * 0.005 - pose.origin.z * 0.004)
        var seed := fposmod(pose.origin.x * 0.079 + pose.origin.z * 0.047, 1.0)
        if fir_ready and seed < fir_band * grove:
            firs.append(pose)
        else:
            spruce.append(pose)
    var groups := [spruce, deciduous, dwarf_pines, firs]
    for group in range(groups.size()):
        var poses: Array[Transform3D] = groups[group]
        if poses.is_empty():
            continue
        var kind := [0, 1, 0, FIR][group] as int
        var variation: Array[Color] = []
        for pose in poses:
            var seed := fposmod(pose.origin.x * 0.079 + pose.origin.z * 0.047, 1.0)
            variation.append(Color(seed, kind / INSTANCE_SPECIES_RANGE, pose.basis.y.length() / 64.0, 1.0))
        var low := _model(kind) if kind == FIR else _model(kind, true)
        var high := []
        if group == 0 and (not _models[0].is_empty()
                or ResourceLoader.load_threaded_get_status(SPRUCE_DETAIL_PATH) == ResourceLoader.THREAD_LOAD_LOADED):
            high = _model(kind)
        if high.is_empty():
            var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if group == 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
            _roadside_batches(parent, low, poses, variation, mode, 0, ROADSIDE_MESH_RANGE_M)
        else:
            _roadside_batches(parent, high, poses, variation, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 1, 218.0)
            _roadside_batches(parent, low, poses, variation, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 2, ROADSIDE_MESH_RANGE_M)
            _roadside_batches(parent, low, poses, variation, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, 0, 465.0)

func _roadside_batches(parent: Node3D, model: Array, poses: Array[Transform3D], variation: Array[Color],
        shadows: GeometryInstance3D.ShadowCastingSetting, mesh_lod: int, draw_distance: float) -> void:
    var shadow_only := shadows == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
    for part: Dictionary in model:
        var batch := _tree_batch(parent, part, poses, variation, shadows)
        if shadow_only:
            batch.set_instance_shader_parameter("stable_shadow_caster", true)
        batch.set_instance_shader_parameter("detail_progress", 1.0)
        batch.set_instance_shader_parameter("has_distant_card", false)
        if mesh_lod != 0:
            batch.set_instance_shader_parameter("mesh_lod", mesh_lod)
        # The batch uses its AABB center, while the shader fades each root at 350–447 m.
        batch.visibility_range_end = draw_distance
        batch.visibility_range_end_margin = 55.0 if shadow_only else 25.0

func _tree_batch(parent: Node3D, part: Dictionary, poses: Array, variation: Array,
        shadow_mode: GeometryInstance3D.ShadowCastingSetting) -> MultiMeshInstance3D:
    var instances := _instances(part.mesh, poses, variation, part.local)
    var batch := _add_batch(parent, instances, false)
    batch.cast_shadow = shadow_mode
    batch.set_instance_shader_parameter("root_in_mesh", part.local.affine_inverse().origin)
    batch.lod_bias = _lod_bias
    return batch

func _model(kind: int, low: bool = false) -> Array:
    if kind == FIR and low:
        # The staged fir mesh supplies imported geometry LODs.
        return []
    var cache := _low_models if low else _models
    if not cache[kind].is_empty():
        return cache[kind]
    var path: String = DATA + SPECIES[kind] + ("-2.glb" if low else "-1.glb")
    var packed := (load(path) if low else ResourceLoader.load_threaded_get(path)) as PackedScene
    if packed == null:
        return []
    var model := packed.instantiate() as Node3D
    if model == null:
        return []
    var parts := []
    var bounds := AABB()
    for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
        var local := node.transform
        var parent := node.get_parent_node_3d()
        while parent != null and parent != model:
            local = parent.transform * local
            parent = parent.get_parent_node_3d()
        var geometry := node.mesh.duplicate() as ArrayMesh
        if geometry == null:
            continue
        var box := local * node.get_aabb()
        bounds = box if parts.is_empty() else bounds.merge(box)
        var label := String(node.name).to_lower()
        var is_foliage := label.contains("leaves") or label.contains("needles")
        for surface in range(geometry.get_surface_count()):
            var original := node.get_active_material(surface) as StandardMaterial3D
            var textured_foliage := original != null and original.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
            geometry.surface_set_material(surface, _canopy_material(original,
                textured_foliage if kind == FIR else is_foliage))
        parts.append({"mesh": geometry, "local": local})
    model.free()
    var size := maxf(bounds.size.y, 0.1)
    var foot := Vector3(0.0, bounds.position.y, 0.0)
    var normalized := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE / size), -foot / size)
    for part: Dictionary in parts:
        part.local = normalized * part.local
    cache[kind] = parts
    return parts

func _canopy_material(original: StandardMaterial3D, is_foliage: bool) -> ShaderMaterial:
    var material := ShaderMaterial.new()
    material.shader = CANOPY
    apply_horizon(material)
    material.set_shader_parameter("forest_sun_angles", _sun_angles)
    material.set_shader_parameter("is_foliage", is_foliage)
    if original != null:
        material.set_shader_parameter("base_tint", original.albedo_color)
        material.set_shader_parameter("tree_uv_transform",
            Vector4(original.uv1_scale.x, original.uv1_scale.y, original.uv1_offset.x, original.uv1_offset.y))
        if original.albedo_texture != null:
            material.set_shader_parameter("textured", true)
            material.set_shader_parameter("leaf_texture", original.albedo_texture)
            material.set_shader_parameter("texture_cutoff", original.alpha_scissor_threshold)
        if original.normal_enabled and original.normal_texture != null:
            material.set_shader_parameter("has_normal_map", true)
            material.set_shader_parameter("leaf_normal", original.normal_texture)
    material.set_shader_parameter("season_phase", _season)
    material.set_shader_parameter("snow_line_local", _snowline)
    material.set_shader_parameter("elevation_origin_m", _elevation_origin)
    material.set_shader_parameter("forest_wind_mps", _wind)
    material.set_shader_parameter("storm_snow", _storm_snow)
    material.set_shader_parameter("lod_distance_scale", _detail_scale)
    _materials.append(material)
    return material

func _instances(mesh: Mesh, poses: Array, variation: Array, local: Transform3D) -> MultiMesh:
    var instances := MultiMesh.new()
    instances.transform_format = MultiMesh.TRANSFORM_3D
    instances.use_custom_data = true
    instances.mesh = mesh
    instances.instance_count = poses.size()
    for i in range(poses.size()):
        var pose: Transform3D = poses[i]
        instances.set_instance_transform(i, pose * local)
        instances.set_instance_custom_data(i, variation[i])
    return instances

func _add_batch(group: Node3D, instances: MultiMesh, shadows: bool) -> MultiMeshInstance3D:
    var node := MultiMeshInstance3D.new()
    node.multimesh = instances
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    group.add_child(node)
    return node

func _make_card() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    const U := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]
    for plane in range(4):
        var angle := 0.18 + float(plane) * TAU / 8.0
        var normal := Vector3(sin(angle), 0.0, cos(angle))
        var across := Vector3(normal.z, 0.0, -normal.x)
        for i: int in [0, 1, 2, 1, 3, 2]:
            var uv: Vector2 = U[i]
            tool.set_uv(uv)
            tool.set_uv2(Vector2(float(plane), 0.0))
            tool.set_normal(normal)
            tool.add_vertex(across * ((uv.x - 0.5) * 1.14) + Vector3.UP * ((0.985 - uv.y) / 0.97))
    return tool.commit()

