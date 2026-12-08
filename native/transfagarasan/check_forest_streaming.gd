extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const Forest := preload("res://native/transfagarasan/balea_forest.gd")
const ROAD_START_M := 114900.0
const TRAVEL_MPS := 40.0

class RoadProbe extends Preview:
    func _ready() -> void:
        set_process(false)
        set_physics_process(false)

func _initialize() -> void:
    call_deferred("_check")

func _check() -> void:
    var camera := Camera3D.new()
    camera.far = 6000.0
    root.add_child(camera)
    camera.make_current()
    var road_ok := _check_roadside(camera)
    var forest_ok := await _check_regional_canopy(camera)
    quit(0 if road_ok and forest_ok else 1)

func _check_roadside(camera: Camera3D) -> bool:
    var preview := RoadProbe.new()
    root.add_child(preview)
    preview.active_route_id = Preview.ATLAS_ROUTE_ID
    if not preview._open_registered_sector() or not preview._load_route():
        preview.free()
        push_error("Could not load the DN7C centerline.")
        return false
    preview.maximum_station = preview.stations[-1]
    preview.roadside_plants = Node3D.new()
    preview.add_child(preview.roadside_plants)
    var late_sections := 0
    for step in range(120):
        var station := ROAD_START_M + float(step) * 4.0
        camera.position = preview._point(station) + Vector3.UP * 3.0
        camera.look_at(preview._point(station + 35.0) + Vector3.UP * 3.0, Vector3.UP)
        preview.detail_frustum = camera.get_frustum()
        preview._update_roadside_plants(station)
        if step >= 15:
            var ahead := floori((station + 480.0) / Preview.PLANT_SECTION_M)
            if not preview.plant_sections.has(ahead):
                late_sections += 1
    print("Straight DN7C, samples without a prepared section at +480 m: ", late_sections, "/105")
    preview.free()
    return late_sections == 0

func _check_regional_canopy(camera: Camera3D) -> bool:
    var forest := Forest.new()
    var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Forest.DATA + "dn7c-canopy.json"))
    var origin: Array = manifest.origin
    if not forest.load_zone(Vector2(origin[0], origin[1]), origin[2]):
        forest.free()
        push_error("Could not load the DN7C forest.")
        return false
    root.add_child(forest)
    # Use one real regional tile, first outside shader range and then in view.
    var row: Array = manifest.tiles[manifest.tiles.size() >> 1]
    var key := Vector2i(int(row[0]), int(row[1]))
    var bounds: AABB = forest._canopy_index[key].bounds
    var center := bounds.get_center()
    camera.position = center - Vector3.RIGHT * 4560.0
    camera.look_at(center, Vector3.UP)
    forest.update_near(camera.position, Vector3.RIGHT, camera.get_frustum(), Vector3.RIGHT * TRAVEL_MPS)
    var scheduled := forest._canopy_pending.has(key) or forest._canopy_active.has(key)
    camera.position = center - Vector3.RIGHT * 2000.0
    forest.update_near(camera.position, Vector3.RIGHT, camera.get_frustum(), Vector3.RIGHT * TRAVEL_MPS)
    if not forest._canopy_active.has(key):
        forest._canopy_pending.assign([key])
        forest._load_visible_canopy()
    var tile := forest._canopy_active[key] as Node3D
    var batch := tile.get_child(0) as MultiMeshInstance3D
    var initial: Variant = batch.get_instance_shader_parameter("canopy_arrival")
    # Exercise the roadside shader in Vulkan as well as the atlas shader.
    var trees: Array[Transform3D] = [Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 18.0), camera.position + Vector3.RIGHT * 40.0)]
    var empty: Array[Transform3D] = []
    forest.place_roadside_trees(forest, trees, empty, empty)
    await create_timer(0.33).timeout
    var midway: Variant = batch.get_instance_shader_parameter("canopy_arrival")
    await create_timer(1.3).timeout
    var settled: bool = (batch.material_override.shader == Forest.CORRIDOR_IMPOSTOR
        and not tile.has_meta("canopy_arriving"))
    print("Regional tile scheduled before visibility: ", scheduled)
    print("Late tile coverage, initial / midway: ", initial, " / ", midway, "; atlas settled: ", settled)
    forest.free()
    return scheduled and initial is float and is_zero_approx(initial) and midway is float and midway > 0.0 \
        and midway < 1.0 and settled
