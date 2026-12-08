extends Node3D

const CELL_M := 2.5
const SAVE := "user://construction_v1.cfg"
const PART_LIMIT := 512

var planet: RefCounted
var parts: Array[Dictionary] = []
var selection := 0
var turn := 0
var enabled := false
var can_place := false
var placed: Dictionary = {}
var preview := MeshInstance3D.new()
var preview_material := StandardMaterial3D.new()
var cell := Vector2i.ZERO
var preview_dirty := true

func setup(surface: RefCounted, restore: bool = true) -> bool:
    planet = surface
    add_child(preview)
    preview.hide()
    preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    preview_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    preview_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    preview.material_override = preview_material
    var reg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://build_catalog.json"))
    if not (reg is Array) or reg.is_empty():
        return false
    var used_ids := {}
    for spec: Variant in reg:
        if not (spec is Dictionary) or not (spec.get("id") is String) or used_ids.has(spec.id) or not (spec.get("size_m") is Array) or spec.size_m.size() != 3:
            return false
        var dims := Vector3(float(spec.size_m[0]), float(spec.size_m[1]), float(spec.size_m[2]))
        var slot := int(spec.get("slot", 1))
        if not dims.is_finite() or dims.x <= 0.0 or dims.y <= 0.0 or dims.z <= 0.0 or maxf(dims.x, dims.z) > CELL_M or slot < 0 or slot > 1:
            return false
        var shape := BoxMesh.new()
        shape.size = dims
        var material := StandardMaterial3D.new()
        material.albedo_color = Color.from_string(str(spec.get("color", "")), Color.DARK_GRAY)
        material.roughness = 0.90
        parts.append({"id": spec.id, "label": str(spec.get("label", spec.id)), "slot": slot, "mesh": shape, "material": material})
        used_ids[spec.id] = true
    if restore:
        _load_layout()
    return true

func toggle() -> void:
    enabled = not enabled and not parts.is_empty()
    preview.visible = enabled
    preview_dirty = true

func hide_preview() -> void:
    preview.hide()

func select_part(i: int) -> void:
    if i >= 0 and i < parts.size():
        selection = i
        preview_dirty = true

func rotate_piece() -> void:
    turn = (turn + 1) % 4
    preview_dirty = true

func show_preview(from: Vector3, heading: Vector3) -> void:
    if not enabled:
        return
    var d: Vector3 = (from + heading * 4.2 / planet.RADIUS).normalized()
    var p: Vector2 = planet.plane(d)
    var next := Vector2i(roundi(p.x / CELL_M), roundi(p.y / CELL_M))
    if next == cell and not preview_dirty and preview.visible and d.y > 0.99:
        return
    cell = next
    preview_dirty = false
    can_place = d.y > 0.99 and _can_place(cell, selection, turn)
    preview.visible = d.y > 0.99
    if not preview.visible:
        return
    preview.mesh = parts[selection].mesh
    preview.transform = _pose(cell, selection, turn)
    preview_material.albedo_color = Color(0.35, 0.95, 0.72, 0.46) if can_place else Color(0.99, 0.32, 0.24, 0.46)

func apply(remove: bool, persist: bool = true) -> String:
    if not enabled:
        return ""
    var slot: int = parts[selection].slot
    var key := Vector3i(cell.x, cell.y, slot)
    if remove:
        if not preview.visible or not placed.has(key):
            return "Aim at a placed piece of this type"
        _remove(key)
    else:
        if not can_place or not _can_place(cell, selection, turn):
            return "Choose empty, level ground away from the road"
        _add(cell, selection, turn)
    preview_dirty = true
    if persist and not _save_layout():
        return "Layout changed. Saving failed."
    return "Piece removed" if remove else "Piece placed"

func blocks(d: Vector3, height: float) -> bool:
    if d.y < 0.99 or placed.is_empty():
        return false
    var p: Vector2 = planet.plane(d)
    var at := Vector2i((p / CELL_M).round())
    for y in range(at.y - 1, at.y + 2):
        for x in range(at.x - 1, at.x + 2):
            var key := Vector3i(x, y, 1)
            if not placed.has(key):
                continue
            var entry: Dictionary = placed[key]
            var dims: Vector3 = parts[entry.part].mesh.size
            var delta := (p - Vector2(x, y) * CELL_M).rotated(-entry.turn * PI * 0.5)
            if absf(delta.x) < dims.x * 0.5 + 0.22 and absf(delta.y) < dims.z * 0.5 + 0.22 and height < entry.top:
                return true
    return false

func walk_height(d: Vector3, base: float) -> float:
    if d.y < 0.99 or placed.is_empty():
        return base
    var p: Vector2 = planet.plane(d)
    var at := Vector2i((p / CELL_M).round())
    var key := Vector3i(at.x, at.y, 0)
    return maxf(base, placed[key].top) if placed.has(key) else base

func _can_place(at: Vector2i, i: int, rotation: int) -> bool:
    var slot: int = parts[i].slot
    if placed.size() >= PART_LIMIT or placed.has(Vector3i(at.x, at.y, slot)):
        return false
    var p := Vector2(at) * CELL_M
    if p.length_squared() > pow(planet.RADIUS * 0.14, 2):
        return false
    var height: float = planet.height(planet.direction(p))
    if height < 1.0:
        return false
    for route in planet.roads:
        if route.probe(p).x < route.width * 0.5 + 4.0:
            return false
    var dims: Vector3 = parts[i].mesh.size
    for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
        var offset := (corner * Vector2(dims.x, dims.z) * 0.5).rotated(rotation * PI * 0.5)
        if absf(planet.height(planet.direction(p + offset)) - height) > 0.47:
            return false
    return true

func _pose(at: Vector2i, i: int, rotation: int) -> Transform3D:
    var d: Vector3 = planet.direction(Vector2(at) * CELL_M)
    var east := Vector3.RIGHT.slide(d).normalized()
    var basis := Basis(east, d, east.cross(d)).rotated(d, rotation * PI * 0.5)
    var height: float = planet.height(d)
    if parts[i].slot == 1 and placed.has(Vector3i(at.x, at.y, 0)):
        height = placed[Vector3i(at.x, at.y, 0)].top
    return Transform3D(basis, d * (planet.RADIUS + height + parts[i].mesh.size.y * 0.5))

func _add(at: Vector2i, i: int, rotation: int) -> void:
    var node := MeshInstance3D.new()
    var part := parts[i]
    node.mesh = part.mesh
    node.material_override = part.material
    node.transform = _pose(at, i, rotation)
    add_child(node)
    var slot: int = part.slot
    placed[Vector3i(at.x, at.y, slot)] = {"node": node, "part": i, "turn": rotation, "top": node.position.length() - planet.RADIUS + node.mesh.size.y * 0.5}
    if slot == 0:
        _refit_structure(at)

func _remove(key: Vector3i) -> void:
    placed[key].node.queue_free()
    placed.erase(key)
    if key.z == 0:
        _refit_structure(Vector2i(key.x, key.y))

func _refit_structure(at: Vector2i) -> void:
    var key := Vector3i(at.x, at.y, 1)
    if placed.has(key):
        var entry: Dictionary = placed[key]
        entry.node.transform = _pose(at, entry.part, entry.turn)
        entry.top = entry.node.position.length() - planet.RADIUS + entry.node.mesh.size.y * 0.5

func _save_layout() -> bool:
    var rows: Array = []
    for key: Vector3i in placed:
        var entry: Dictionary = placed[key]
        rows.append([Vector2i(key.x, key.y), parts[entry.part].id, entry.turn])
    var file := ConfigFile.new()
    file.set_value("layout", "parts", rows)
    return file.save(SAVE) == OK

func _load_layout() -> void:
    var file := ConfigFile.new()
    if file.load(SAVE) != OK:
        return
    var rows: Variant = file.get_value("layout", "parts", [])
    if not (rows is Array):
        return
    for row: Variant in rows:
        if not (row is Array) or row.size() != 3 or not (row[0] is Vector2i) or not (row[1] is String) or not (row[2] is int) or row[2] < 0 or row[2] > 3:
            continue
        for i in range(parts.size()):
            if parts[i].id == row[1] and _can_place(row[0], i, row[2]):
                _add(row[0], i, row[2])
                break
