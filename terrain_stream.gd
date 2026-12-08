extends Node3D

const Baker := preload("res://terrain_baker.gd")
const MAX_LEVEL := Baker.MAX_LEVEL
const CACHE_MARGIN := 100

class BakeJob extends RefCounted:
    var tile: Vector4i
    var data: Dictionary = {}
    var id := -1

var planet: RefCounted
var baker: RefCounted
var job: BakeJob
var material := ShaderMaterial.new()
var vegetation: RefCounted
var cache: Dictionary = {}
var visible_tiles: Dictionary = {}
var wanted: Dictionary = {}
var splits: Dictionary = {}
var queue: Array[Vector4i] = []
var center_hint := Vector3.ZERO
var elapsed := 0.0
var built_tiles := 0
var stream_peak_us := 0
var plan_peak_us := 0

func setup(surface: RefCounted, start: Vector3) -> void:
    planet = surface
    material.shader = preload("res://terrain_surface.gdshader")
    material.set_shader_parameter("soil_map", load("res://textures/forrest_ground_01.jpg"))
    material.set_shader_parameter("rock_map", load("res://textures/rocky_terrain.jpg"))
    vegetation = preload("res://vegetation.gd").new(planet)
    var worker_surface: RefCounted = preload("res://planet.gd").new()
    worker_surface.roads.assign(planet.roads)
    baker = Baker.new(worker_surface)
    for face in range(6):
        var root := Vector4i(face, 0, 0, 0)
        _commit(root, baker.bake(root))
    _update_plan(start)
    # Resolve the launch area before accepting driving input.
    while not queue.is_empty():
        var tile: Vector4i = queue.pop_front()
        _commit(tile, baker.bake(tile))
    _present()

func follow(d: Vector3, dt: float) -> void:
    elapsed += dt
    if elapsed > 0.16 and center_hint.distance_squared_to(d) > 0.000002:
        elapsed = 0.0
        var started := Time.get_ticks_usec()
        _update_plan(d)
        plan_peak_us = maxi(plan_peak_us, Time.get_ticks_usec() - started)
    if job != null and WorkerThreadPool.is_task_completed(job.id):
        WorkerThreadPool.wait_for_task_completion(job.id)
        if wanted.has(job.tile) and not job.data.is_empty():
            var started := Time.get_ticks_usec()
            _commit(job.tile, job.data)
            _present()
            stream_peak_us = maxi(stream_peak_us, Time.get_ticks_usec() - started)
        job = null
    if job == null and not queue.is_empty():
        job = BakeJob.new()
        job.tile = queue.pop_front()
        job.id = WorkerThreadPool.add_task(_bake.bind(job), false, "OpenGlobe terrain tile")

func _bake(next: BakeJob) -> void:
    next.data = baker.bake(next.tile)

func _exit_tree() -> void:
    if job != null:
        WorkerThreadPool.wait_for_task_completion(job.id)
        job = null

func _children(tile: Vector4i) -> Array[Vector4i]:
    var child := Vector4i(tile.x, tile.y + 1, tile.z * 2, tile.w * 2)
    return [child, child + Vector4i(0, 0, 1, 0), child + Vector4i(0, 0, 0, 1), child + Vector4i(0, 0, 1, 1)]


func _tile_center(tile: Vector4i) -> Vector3:
    return baker.center(tile)

func _update_plan(d: Vector3) -> void:
    center_hint = d
    wanted.clear()
    splits.clear()
    queue.clear()
    for face in range(6):
        _select(Vector4i(face, 0, 0, 0), d)
    queue.sort_custom(func(a: Vector4i, b: Vector4i) -> bool:
        if a.y != b.y:
            return a.y < b.y
        return _tile_center(a).dot(d) > _tile_center(b).dot(d))
    if cache.size() > wanted.size() + CACHE_MARGIN:
        for tile: Vector4i in cache.keys():
            if not wanted.has(tile) and not visible_tiles.has(tile):
                cache[tile].queue_free()
                cache.erase(tile)
    _present()

func _select(tile: Vector4i, d: Vector3) -> void:
    wanted[tile] = true
    if not cache.has(tile) and (job == null or job.tile != tile):
        queue.append(tile)
    if tile.y >= MAX_LEVEL:
        return
    var span: float = planet.RADIUS * 2.0 / (1 << tile.y)
    var threshold := span * (1.42 if tile.y < 4 else 1.78)
    if _tile_center(tile).distance_squared_to(d) * planet.RADIUS * planet.RADIUS > threshold * threshold:
        return
    splits[tile] = true
    for child in _children(tile):
        _select(child, d)

func _present() -> void:
    var next: Dictionary = {}
    for face in range(6):
        _visible(Vector4i(face, 0, 0, 0), next)
    for tile in visible_tiles:
        if not next.has(tile):
            cache[tile].hide()
    for tile in next:
        if not visible_tiles.has(tile):
            cache[tile].show()
    visible_tiles = next

func _visible(tile: Vector4i, next: Dictionary) -> void:
    if splits.has(tile):
        var children := _children(tile)
        if children.all(func(child: Vector4i) -> bool: return cache.has(child)):
            for child in children:
                _visible(child, next)
            return
    next[tile] = true

func _commit(tile: Vector4i, data: Dictionary) -> void:
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data.arrays)
    var node := MeshInstance3D.new()
    node.mesh = mesh
    node.material_override = material
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    node.position = data.anchor
    node.hide()
    add_child(node)
    if not data.foliage.is_empty():
        vegetation.place(node, data.foliage)
    cache[tile] = node
    built_tiles += 1
