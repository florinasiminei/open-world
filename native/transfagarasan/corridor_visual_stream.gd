extends Node

const Sector := preload("res://native/transfagarasan/corridor_visual_sector.gd")
const MAX_PENDING := 4
const REFRESH_M := 65.0
const PRELOAD_M := 520.0
const RETAIN_M := 850.0
const LAYERS := ["terrain", "road", "verges", "markings"]

var camera: Camera3D
var vehicle: RigidBody3D
var _parts: Dictionary[String, Array] = {}
var _areas: Dictionary[String, Rect2] = {}
var _loaded: Dictionary[String, Resource] = {}
var _pending: Dictionary[String, bool] = {}
var _queue: Array[String] = []
var _last := Vector2(INF, INF)
var _center := Vector2.ZERO
var _radius := 6000.0

func configure(layout: Node3D, view: Camera3D, actor: RigidBody3D) -> void:
    camera = view
    vehicle = actor
    for kind in LAYERS:
        for part: MeshInstance3D in layout.get_node(kind).get_children():
            if not part.has_meta(&"sector_path"):
                continue
            var path: String = part.get_meta(&"sector_path")
            var bounds := part.transform * part.custom_aabb
            var area := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)
            _parts.get_or_add(path, []).append(part)
            _areas[path] = _areas[path].merge(area) if _areas.has(path) else area
    _process(0.0)

static func files_present(layout: Node3D) -> bool:
    var checked: Dictionary[String, bool] = {}
    for kind in LAYERS:
        for part in layout.get_node(kind).get_children():
            if not part.has_meta(&"sector_path"):
                continue
            var path: String = part.get_meta(&"sector_path")
            if not checked.has(path):
                if not ResourceLoader.exists(path):
                    return false
                checked[path] = true
    return not checked.is_empty()

static func mesh_for(part: MeshInstance3D) -> Mesh:
    if part.mesh != null or not part.has_meta(&"sector_path"):
        return part.mesh
    var file: String = part.get_meta(&"sector_path")
    var asset := ResourceLoader.load(file) as Sector
    return asset.meshes[int(part.get_meta(&"sector_index"))] if asset != null else null

func _process(_delta: float) -> void:
    _radius = camera.far
    var position := camera.global_position
    _center = Vector2(position.x, position.z)
    if _center.distance_squared_to(_last) >= REFRESH_M * REFRESH_M:
        var jumped := _center.distance_squared_to(_last) > PRELOAD_M * PRELOAD_M
        _last = _center
        _refresh(jumped)
    var attached := 0
    for path in _pending.keys():
        var status := ResourceLoader.load_threaded_get_status(path)
        if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
            continue
        _pending.erase(path)
        if status == ResourceLoader.THREAD_LOAD_LOADED:
            var asset := ResourceLoader.load_threaded_get(path) as Sector
            if _distance(path, _center) <= _radius + RETAIN_M:
                _attach(path, asset)
                attached += 1
                if attached == 2:
                    break
    while _pending.size() < MAX_PENDING and not _queue.is_empty():
        var path: String = _queue.pop_back()
        if not _loaded.has(path) and not _pending.has(path):
            if ResourceLoader.load_threaded_request(path) == OK:
                _pending[path] = true

func _exit_tree() -> void:
    for path in _pending:
        ResourceLoader.load_threaded_get(path)

func _refresh(jumped: bool) -> void:
    for path in _loaded.keys():
        if _distance(path, _center) > _radius + RETAIN_M:
            for part: MeshInstance3D in _parts[path]:
                part.mesh = null
            _loaded.erase(path)
    _queue.clear()
    var speed := vehicle.linear_velocity if is_instance_valid(vehicle) else Vector3.ZERO
    var ahead := _center + (Vector2(speed.x, speed.z) * 5.0).limit_length(PRELOAD_M * 0.6)
    for path in _areas:
        if _loaded.has(path) or _distance(path, ahead) > _radius + PRELOAD_M:
            continue
        if jumped and _distance(path, _center) <= _radius:
            var asset: Sector
            if _pending.has(path):
                asset = ResourceLoader.load_threaded_get(path) as Sector
                _pending.erase(path)
            else:
                asset = ResourceLoader.load(path) as Sector
            _attach(path, asset)
        elif not _pending.has(path):
            _queue.append(path)
    _queue.sort_custom(func(a: String, b: String) -> bool:
        return _distance(a, ahead) > _distance(b, ahead))

func _distance(path: String, point: Vector2) -> float:
    var area := _areas[path]
    return point.distance_to(point.clamp(area.position, area.end))

func _attach(path: String, asset: Sector) -> void:
    if asset == null:
        return
    _loaded[path] = asset
    for part: MeshInstance3D in _parts[path]:
        part.mesh = asset.meshes[int(part.get_meta(&"sector_index"))]
