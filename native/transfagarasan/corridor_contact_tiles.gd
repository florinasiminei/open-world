extends RefCounted

const VisualStream := preload("res://native/transfagarasan/corridor_visual_stream.gd")

const CELL_M := 480.0
const ACTIVE_RINGS := 2
const IMMEDIATE_RINGS := 1
const CONTACT_BUDGET_US := 750
const HANDOFF_MARGIN_M := 55.0
const SHAPE_CACHE_LIMIT := 160
const PRELOAD_INTERVAL_MS := 48

var _cells: Dictionary = {}
var _active: Dictionary = {}
var _shapes: Dictionary = {}
var _center := Vector2i(0x7fffffff, 0x7fffffff)
var _preload: Array[MeshInstance3D] = []
var _pending: Array[Vector2i] = []
var _next_preload_ms := 0
var _cell_size: float

func _init(cell_size_m: float = CELL_M) -> void:
    _cell_size = cell_size_m

func register(group: Node3D, layer: int, surface: int) -> void:
    for part: MeshInstance3D in group.get_children():
        var cell := _cell(part.position)
        if not _cells.has(cell):
            _cells[cell] = []
        _cells[cell].append([part, layer, surface])

func update(position: Vector3, build_contact: Callable, velocity := Vector3.ZERO) -> void:
    var center := _cell(position)
    var xy := Vector2(position.x, position.z)
    if center == _center or Rect2(Vector2(_center) * _cell_size, Vector2.ONE * _cell_size).grow(HANDOFF_MARGIN_M).has_point(xy):
        if _pending.is_empty():
            _warm_next()
        else:
            _build_pending(build_contact)
        return
    _center = center
    _pending.clear()
    # Keep the actor and all immediate neighbours traversable even after a teleport.
    for x in range(center.x - ACTIVE_RINGS, center.x + ACTIVE_RINGS + 1):
        for z in range(center.y - ACTIVE_RINGS, center.y + ACTIVE_RINGS + 1):
            var cell := Vector2i(x, z)
            if not _cells.has(cell):
                continue
            if not _active.has(cell):
                _active[cell] = []
            if maxi(absi(x - center.x), absi(z - center.y)) <= IMMEDIATE_RINGS:
                while _active[cell].size() < _cells[cell].size():
                    _attach_next(cell, build_contact)
            elif _active[cell].size() < _cells[cell].size():
                _pending.append(cell)
    for cell: Vector2i in _active.keys():
        var relative := (cell - center).abs()
        if maxi(relative.x, relative.y) <= ACTIVE_RINGS:
            continue
        for body: StaticBody3D in _active[cell]:
            body.get_parent().remove_child(body)
            body.queue_free()
        _active.erase(cell)
    _pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
        var da := xy.distance_squared_to((Vector2(a) + Vector2(0.5, 0.5)) * _cell_size)
        var db := xy.distance_squared_to((Vector2(b) + Vector2(0.5, 0.5)) * _cell_size)
        return da > db)
    var travel := Vector2(velocity.x, velocity.z).limit_length(_cell_size * 0.6)
    _queue_preload(xy + travel)

func _attach_next(cell: Vector2i, build_contact: Callable) -> void:
    var bodies: Array = _active[cell]
    var entry: Array = _cells[cell][bodies.size()]
    var part: MeshInstance3D = entry[0]
    bodies.append(build_contact.call(part, entry[1], entry[2], _shape_for(part)))

func _build_pending(build_contact: Callable) -> void:
    var deadline := Time.get_ticks_usec() + CONTACT_BUDGET_US
    while not _pending.is_empty():
        var cell: Vector2i = _pending.back()
        _attach_next(cell, build_contact)
        if _active[cell].size() == _cells[cell].size():
            _pending.pop_back()
        if Time.get_ticks_usec() >= deadline:
            break

func active_cells() -> int:
    return _active.size() - _pending.size()

func _queue_preload(position: Vector2) -> void:
    _preload.clear()
    var ring := ACTIVE_RINGS + 1
    for x in range(-ring, ring + 1):
        for z in range(-ring, ring + 1):
            if maxi(absi(x), absi(z)) != ring:
                continue
            for entry: Array in _cells.get(_center + Vector2i(x, z), []):
                var part: MeshInstance3D = entry[0]
                if not _shapes.has(part.get_instance_id()):
                    _preload.append(part)
    _preload.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D) -> bool:
        var da := position.distance_squared_to(Vector2(a.position.x, a.position.z))
        var db := position.distance_squared_to(Vector2(b.position.x, b.position.z))
        return da > db)
    _next_preload_ms = Time.get_ticks_msec() + PRELOAD_INTERVAL_MS

func _warm_next() -> void:
    if _preload.is_empty() or Time.get_ticks_msec() < _next_preload_ms:
        return
    _next_preload_ms = Time.get_ticks_msec() + PRELOAD_INTERVAL_MS
    _shape_for(_preload.pop_back())

func _shape_for(part: MeshInstance3D) -> ConcavePolygonShape3D:
    var key := part.get_instance_id()
    var shape: ConcavePolygonShape3D = _shapes.get(key)
    if shape != null:
        _shapes.erase(key)
    else:
        var mesh := VisualStream.mesh_for(part)
        if mesh == null:
            return null
        shape = mesh.create_trimesh_shape()
        if _shapes.size() == SHAPE_CACHE_LIMIT:
            _shapes.erase(_shapes.keys()[0])
    _shapes[key] = shape
    return shape

func _cell(position: Vector3) -> Vector2i:
    return Vector2i(floori(position.x / _cell_size), floori(position.z / _cell_size))
