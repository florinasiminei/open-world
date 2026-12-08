extends Node3D

const Forest := preload("res://native/transfagarasan/balea_forest.gd")
const TreeShader := preload("res://native/transfagarasan/lake_reflection_trees.gdshader")
const PRELOAD_RADIUS_M := 2980.0
const RETAIN_RADIUS_M := 3350.0
const REFRESH_DISTANCE_M := 85.0
const TILES_PER_CAPTURE := 8
const ARRIVAL_MS := 280.0

var _forest: Forest
var _card := QuadMesh.new()
var _materials: Array[ShaderMaterial]
var _tiles: Dictionary = {}
var _pending: Array[Vector3i] = []
var _arrivals: Dictionary = {}
var _last_position := Vector2(INF, INF)
var _last_level := INF
var tree_count := 0

func configure(forest: Forest) -> void:
    _forest = forest
    _materials = forest.reflection_tree_materials(TreeShader)

func update_view(pose: Transform3D, level: float, phase: float, sun: Vector3, haze: Vector3, storm: float,
        snow_line: float) -> void:
    var point := Vector2(pose.origin.x, pose.origin.z)
    if level != _last_level or point.distance_squared_to(_last_position) >= REFRESH_DISTANCE_M * REFRESH_DISTANCE_M:
        _last_position = point
        _last_level = level
        _refresh(point, Vector2(-pose.basis.z.x, -pose.basis.z.z).normalized())
    var now := Time.get_ticks_msec()
    for key: Vector3i in _arrivals.keys():
        var blend := smoothstep(0.0, ARRIVAL_MS, float(now - int(_arrivals[key])))
        var group: Node3D = _tiles[key][0]
        for batch: MultiMeshInstance3D in group.get_children():
            batch.set_instance_shader_parameter("reflected_arrival", blend)
        if blend >= 1.0:
            _arrivals.erase(key)
    for i in range(mini(TILES_PER_CAPTURE, _pending.size())):
        var key: Vector3i = _pending.pop_back()
        var tile := _forest.build_reflection_tree_tile(key, _card, _materials)
        var count := 0
        for batch: MultiMeshInstance3D in tile.get_children():
            count += batch.multimesh.instance_count
            batch.set_instance_shader_parameter("reflected_arrival", 0.0)
        tree_count += count
        _tiles[key] = [tile, count]
        _arrivals[key] = now
        add_child(tile)
    for material in _materials:
        material.set_shader_parameter("water_level", level)
        material.set_shader_parameter("season_phase", phase)
        material.set_shader_parameter("sunlight", sun)
        material.set_shader_parameter("haze_color", haze)
        material.set_shader_parameter("storm", storm)
        material.set_shader_parameter("snow_line", snow_line)

func _refresh(point: Vector2, forward: Vector2) -> void:
    for key: Vector3i in _tiles.keys():
        if _forest.reflection_tree_origin(key).distance_squared_to(point) > RETAIN_RADIUS_M * RETAIN_RADIUS_M:
            var entry: Array = _tiles[key]
            tree_count -= int(entry[1])
            (entry[0] as Node3D).hide()
            (entry[0] as Node3D).queue_free()
            _tiles.erase(key)
            _arrivals.erase(key)
    _pending.clear()
    var ahead := point + forward * 410.0
    var priority := {}
    for key in _forest.reflection_tree_keys(point, PRELOAD_RADIUS_M):
        if not _tiles.has(key):
            var width := Forest.CANOPY_TILE_M if key.y == Forest.REGIONAL_TREE_TILE else Forest.TILE_M
            var center := _forest.reflection_tree_origin(key) + Vector2.ONE * (width * 0.5)
            priority[key] = minf(center.distance_squared_to(point), center.distance_squared_to(ahead))
            _pending.append(key)
    _pending.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
        return priority[a] > priority[b])
