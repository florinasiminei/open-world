extends SceneTree

const CHUNK_M := 480.0
const LAYERS := ["terrain", "landscape", "verges", "road", "markings"]

func _initialize() -> void:
    var args := OS.get_cmdline_user_args()
    if args.size() != 1:
        push_error("Provide the corridor resource directory as the sole user argument")
        quit(1)
        return
    quit(_bake(args[0]))

func _bake(directory: String) -> Error:
    var render := Node3D.new()
    render.name = "CorridorRender"
    render.set_meta(&"version", 1)
    for kind: String in LAYERS:
        var group := Node3D.new()
        group.name = kind
        render.add_child(group)
        group.owner = render
        var triangles := 0
        var span := CHUNK_M * (2.0 if kind == "landscape" else 1.0)
        group.set_meta(&"cell_size_m", span)
        var path := directory.path_join(kind + ".obj")
        if kind in ["landscape", "markings", "verges"] and not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
            continue
        var source := load(path) as Mesh
        if source == null:
            render.free()
            return ERR_CANT_OPEN
        for surface in range(source.get_surface_count()):
            triangles += _partition(source.surface_get_arrays(surface), span, group, render)
        print("%s: %d chunks, %d triangles" % [kind, group.get_child_count(), triangles])
    var scene := PackedScene.new()
    var result := scene.pack(render)
    if result == OK:
        result = ResourceSaver.save(scene, directory.path_join("corridor_render.scn"), ResourceSaver.FLAG_COMPRESS)
    render.free()
    return result

func _partition(arrays: Array, span: float, layer: Node3D, owner: Node3D) -> int:
    var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var buckets := {}
    for i in range(0, faces.size(), 3):
        var center := (vertices[faces[i]] + vertices[faces[i + 1]] + vertices[faces[i + 2]]) / 3.0
        var key := Vector2i(floori(center.x / span), floori(center.z / span))
        var bucket: PackedInt32Array = buckets.get(key, PackedInt32Array())
        bucket.append(faces[i])
        bucket.append(faces[i + 1])
        bucket.append(faces[i + 2])
        buckets[key] = bucket
    for key: Vector2i in buckets:
        var origin := Vector3((key.x + 0.5) * span, 0.0, (key.y + 0.5) * span)
        var chunk := MeshInstance3D.new()
        chunk.mesh = _subset(arrays, buckets[key], origin)
        chunk.position = origin
        layer.add_child(chunk)
        chunk.owner = owner
    return faces.size() / 3

func _subset(arrays: Array, faces: PackedInt32Array, origin: Vector3) -> ArrayMesh:
    var result := []
    result.resize(Mesh.ARRAY_MAX)
    var source_positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var source_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
    var source_uv: Variant = arrays[Mesh.ARRAY_TEX_UV]
    var positions := PackedVector3Array()
    var normals := PackedVector3Array()
    var uv := PackedVector2Array()
    var indices := PackedInt32Array()
    var lookup := {}
    for index in faces:
        var local: int = lookup.get(index, -1)
        if local < 0:
            local = positions.size()
            lookup[index] = local
            positions.append(source_positions[index] - origin)
            normals.append(source_normals[index])
            if source_uv != null:
                uv.append(source_uv[index])
        indices.append(local)
    result[Mesh.ARRAY_VERTEX] = positions
    result[Mesh.ARRAY_NORMAL] = normals
    if not uv.is_empty():
        result[Mesh.ARRAY_TEX_UV] = uv
    result[Mesh.ARRAY_INDEX] = indices
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, result)
    return mesh
