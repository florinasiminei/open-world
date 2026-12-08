extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const Terrain := preload("res://native/transfagarasan/dn7c_prepared_terrain.gd")
const Sector := preload("res://native/transfagarasan/corridor_visual_sector.gd")
const VISUAL_SECTOR_M := 1440.0

func _initialize() -> void:
    var args := OS.get_cmdline_user_args()
    var directory := args[0] if not args.is_empty() else "res://build/DN7C"
    var result := _bake(directory)
    if result != OK:
        push_error("Could not prepare DN7C terrain: " + error_string(result))
    quit(result)

func _bake(directory: String) -> Error:
    var source := directory.path_join("corridor_render.scn")
    var metadata := directory.path_join("sector.json")
    var sector: Variant = JSON.parse_string(FileAccess.get_file_as_string(metadata))
    if not sector is Dictionary or sector.get("region_id") != "dn7c":
        return ERR_INVALID_DATA
    var axis := directory.path_join(String(sector.route_csv))
    var destination := Terrain.prepared_path(source, axis, metadata)
    if destination.is_empty():
        return ERR_FILE_NOT_FOUND
    var scene := load(source) as PackedScene
    if scene == null:
        return ERR_CANT_OPEN
    var route := Preview.new()
    if not route._load_route(axis, float(sector.projected_origin_east_north_elevation[2])):
        route.free()
        return ERR_INVALID_DATA
    var layout := scene.instantiate() as Node3D
    var woodland := Terrain.apply(layout, route.elevation_origin, route._point, route.route,
        route.stations[-1], metadata, true)
    layout.set_meta(&"vidraru_woodland", woodland)
    var packed := PackedScene.new()
    var status := _write_sectors(layout, destination, route.elevation_origin)
    if status == OK:
        status = packed.pack(layout)
    if status == OK:
        var temporary := destination.get_basename() + "-%d.scn" % OS.get_process_id()
        status = ResourceSaver.save(packed, temporary, ResourceSaver.FLAG_COMPRESS)
        if status == OK:
            status = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary),
                ProjectSettings.globalize_path(destination))
    layout.free()
    route.free()
    if status == OK:
        print("Prepared DN7C terrain saved to ", destination)
    return status

func _write_sectors(layout: Node3D, destination: String, datum: float) -> Error:
    # Each publication has its own files. The layout is published after all its
    # dependencies, so a partially written bake cannot replace a playable one.
    var directory := destination.get_basename() + "_sectors_%d" % Time.get_ticks_usec() + "_%d" % OS.get_process_id()
    var status := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
    if status != OK:
        return status
    var groups: Dictionary[Vector2i, Array] = {}
    for kind in ["terrain", "road", "verges", "markings", "landscape"]:
        for part: MeshInstance3D in layout.get_node(kind).get_children():
            if kind in ["terrain", "landscape"]:
                _bake_masks(part, datum)
            if kind == "landscape":
                continue
            var sector := Vector2i(floori(part.position.x / VISUAL_SECTOR_M), floori(part.position.z / VISUAL_SECTOR_M))
            groups.get_or_add(sector, []).append(part)
    for key in groups:
        var path := directory.path_join("%d_%d.res" % [key.x, key.y])
        var asset := Sector.new()
        for part: MeshInstance3D in groups[key]:
            part.custom_aabb = part.get_aabb()
            part.set_meta(&"sector_path", path)
            part.set_meta(&"sector_index", asset.meshes.size())
            asset.meshes.append(part.mesh.duplicate() as Mesh)
            part.mesh = null
        status = ResourceSaver.save(asset, path, ResourceSaver.FLAG_COMPRESS)
        if status != OK:
            return status
        var saved_asset := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Sector
        if saved_asset == null or saved_asset.meshes.size() != asset.meshes.size() or saved_asset.meshes.has(null):
            return ERR_FILE_CORRUPT
    layout.set_meta(&"terrain_color_masks", true)
    print("Visual sectors prepared: ", groups.size())
    return OK

func _bake_masks(part: MeshInstance3D, datum: float) -> void:
    var source := part.mesh
    var output := ArrayMesh.new()
    for surface in source.get_surface_count():
        var arrays := source.surface_get_arrays(surface)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
        var mask := PackedColorArray()
        mask.resize(vertices.size())
        for i in vertices.size():
            var height := vertices[i].y + part.position.y + datum
            var slope := 1.0 - normals[i].y
            mask[i] = Color(smoothstep(480.0, 960.0, height), smoothstep(0.25, 0.62, slope),
                smoothstep(0.42, 0.75, slope), smoothstep(1220.0, 1870.0, height))
        arrays[Mesh.ARRAY_COLOR] = mask
        output.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
        output.surface_set_material(surface, source.surface_get_material(surface))
    part.mesh = output
