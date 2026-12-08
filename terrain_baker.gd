extends RefCounted

const AXES := [Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
const CELLS := 20
const MAX_LEVEL := 7

var planet: RefCounted
var vegetation: RefCounted

func _init(surface: RefCounted) -> void:
    planet = surface
    vegetation = preload("res://vegetation.gd").new(planet, false)

func _axes(face: int) -> Basis:
    var axis: Vector3 = AXES[face]
    var a := (Vector3.RIGHT if absf(axis.y) > 0.5 else Vector3.UP).cross(axis).normalized()
    return Basis(a, axis.cross(a), axis)

func center(tile: Vector4i) -> Vector3:
    var step := 2.0 / (1 << tile.y)
    return (_axes(tile.x) * Vector3((tile.z + 0.5) * step - 1.0, (tile.w + 0.5) * step - 1.0, 1.0)).normalized()

func bake(tile: Vector4i) -> Dictionary:
    var frame := _axes(tile.x)
    var span := 2.0 / (1 << tile.y)
    var offset := Vector2(tile.z, tile.w) * span - Vector2.ONE
    var step := span / CELLS
    var mid := center(tile)
    var anchor: Vector3 = mid * planet.RADIUS
    var vertices := PackedVector3Array()
    var normals := PackedVector3Array()
    var colors := PackedColorArray()
    var indices := PackedInt32Array()
    var side := CELLS + 1
    for y in range(side):
        for x in range(side):
            var d := (frame * Vector3(offset.x + x * step, offset.y + y * step, 1.0)).normalized()
            vertices.append(d * (planet.RADIUS + planet.height(d)) - anchor)
            if x < CELLS and y < CELLS:
                var i := y * side + x
                indices.append_array([i, i + side, i + 1, i + 1, i + side, i + side + 1])
    for y in range(side):
        for x in range(side):
            var point := vertices[y * side + x] + anchor
            var d := point.normalized()
            var dx := vertices[y * side + mini(x + 1, CELLS)] - vertices[y * side + maxi(x - 1, 0)]
            var dy := vertices[mini(y + 1, CELLS) * side + x] - vertices[maxi(y - 1, 0) * side + x]
            var normal := dx.cross(dy).normalized()
            normals.append(normal)
            colors.append(planet.height_color(d, point.length() - planet.RADIUS, normal))
    var edges: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
    for i in range(side):
        edges[0].append(i)
        edges[1].append(i * side + CELLS)
        edges[2].append(CELLS * side + CELLS - i)
        edges[3].append((CELLS - i) * side)
    var skirt: float = minf(300.0, step * planet.RADIUS * 4.4)
    for edge in edges:
        var base := vertices.size()
        for i in range(side):
            var index := edge[i]
            vertices.append(vertices[index] - (vertices[index] + anchor).normalized() * skirt)
            normals.append(normals[index])
            colors.append(colors[index])
            if i < CELLS:
                indices.append_array([index, edge[i + 1], base + i, edge[i + 1], base + i + 1, base + i])
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = vertices
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_COLOR] = colors
    arrays[Mesh.ARRAY_INDEX] = indices

    var foliage: Array = []
    if tile.y == MAX_LEVEL:
        foliage = vegetation.sample(tile, frame, offset, span, anchor)
    return {"arrays": arrays, "anchor": anchor, "foliage": foliage}
