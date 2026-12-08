extends Node

const UI := preload("res://native/transfagarasan/expedition_theme.gd")
const ExpeditionMenu := preload("res://native/transfagarasan/expedition_menu.gd")
const ExpeditionReference := preload("res://native/transfagarasan/expedition_reference.gd")

static var _start_fresh_on_reload := false

const DATA := "res://build/Transfagarasan/"
const SCAN := "res://native/transfagarasan/materials/"
const POTHOLE := "res://build/Balea-Pothole-Study/"
const Car := preload("res://native/transfagarasan/balea_car.gd")
const SurfaceGrip := preload("res://native/transfagarasan/balea_surface_grip.gd")
const Verge := preload("res://native/transfagarasan/balea_verge.gd")
const CadDrive := preload("res://native/vehicles/vehicle4em/cad_drive_vehicle.gd")
const CarPicker := preload("res://native/transfagarasan/balea_car_picker.gd")
const EarthAtlas := preload("res://native/world/earth_atlas.gd")
const EarthRoutes := preload("res://native/world/earth_routes.gd")
const DriveMinimap := preload("res://native/world/drive_minimap.gd")
const RouteProgress := preload("res://native/transfagarasan/route_progress.gd")
const DriveSession := preload("res://native/transfagarasan/drive_session.gd")
const SectorLighting := preload("res://native/transfagarasan/sector_lighting_quality.gd")
const SectorDaylight := preload("res://native/transfagarasan/sector_daylight.gd")
const SectorWeather := preload("res://native/transfagarasan/sector_weather.gd")
const SectorPrecipitation := preload("res://native/transfagarasan/sector_precipitation.gd")
const WeatherSky := preload("res://weather_sky.gd")
const AutoHold := preload("res://native/transfagarasan/balea_auto_hold.gd")
const InputRamp := preload("res://native/transfagarasan/balea_input_ramp.gd")
const CorridorWater := preload("res://native/transfagarasan/corridor_water.gd")
const CorridorContactTiles := preload("res://native/transfagarasan/corridor_contact_tiles.gd")
const PreparedTerrain := preload("res://native/transfagarasan/dn7c_prepared_terrain.gd")
const VisualStream := preload("res://native/transfagarasan/corridor_visual_stream.gd")
const TerrainScans := preload("res://native/transfagarasan/terrain_scan_library.gd")
const ScanOutcrops := preload("res://native/transfagarasan/scan_outcrops.gd")
const Graphics := preload("res://graphics_profile.gd")
const GraphicsSettings := preload("res://native/transfagarasan/balea_graphics_settings.gd")
const CorridorLandmarks := preload("res://native/transfagarasan/corridor_landmarks.gd")
const LakeReflection := preload("res://native/transfagarasan/balea_lake_reflection.gd")
const ChaseCamera := preload("res://native/transfagarasan/balea_chase_camera.gd")
const WalkController := preload("res://native/transfagarasan/balea_on_foot.gd")
const Appearance := preload("res://character/appearance_profile.gd")
const AppearanceEditor := preload("res://character/appearance_editor.gd")
const RoadLoad := preload("res://native/transfagarasan/balea_road_load.gd")
const BaleaForest := preload("res://native/transfagarasan/balea_forest.gd")
const SeasonalGround := preload("res://native/transfagarasan/balea_seasonal_ground.gd")
const Headlights := preload("res://native/transfagarasan/balea_headlights.gd")
const WheelEffects := preload("res://native/transfagarasan/balea_wheel_effects.gd")
const DetailVisibility := preload("res://native/transfagarasan/balea_detail_visibility.gd")
const LandCover := preload("res://native/transfagarasan/dn7c_land_cover.gd")
const PLANT_SECTION_M := 108.0
const PLANT_PRELOAD_RINGS := 6
const PLANT_RETAIN_RINGS := PLANT_PRELOAD_RINGS + 1
const ATLAS_ROUTE_ID := "dn7c_full"
const STUDY_ROUTE_ID := "dn7c_balea_nord"
const WALK_EXIT_SPEED_MPS := 0.35
const WALK_EXIT_BRAKE_SPEED_MPS := 2.8
const WALK_EXIT_WAIT_S := 15.0

var road: MeshInstance3D
var camera: Camera3D
var route := PackedVector3Array()
var stations := PackedFloat32Array()
var materials: Dictionary = {}
var verge_material: ShaderMaterial
var scan_outcrops: ScanOutcrops
var roadside_plants: Node3D
var landmarks: CorridorLandmarks
var lake_reflection: LakeReflection
var balea_forest: BaleaForest
var land_cover: LandCover
var plant_sections := {}
var plant_center := -1
var pending_plant_sections: Array[int] = []
var pending_plant_bounds: Dictionary = {}
var detail_frustum: Array[Plane] = []
const SNOW_TEXTURE_DIR := "res://assets/world/terrain-scans/"
var day_clock := SectorDaylight.new()
var weather := SectorWeather.new(day_clock)
var precipitation: SectorPrecipitation
var wheel_effects: WheelEffects
var weather_shelter: Texture2D
const WEATHER_TICK := 0.10
var weather_step := 0.0
var weather_exposure := 1.0
var active_pavement: ShaderMaterial
var road_marking: ShaderMaterial
var heat_haze: MeshInstance3D
var landscape_materials: Array[ShaderMaterial] = []
var recent_road_pose := Transform3D.IDENTITY
var has_recent_road_pose := false
var graphics := Graphics.new()
var render_metrics := false
var metrics_elapsed := 0.0
var metrics_cpu_total := 0.0
var metrics_gpu_total := 0.0
var metrics_frames := PackedFloat32Array()
var metrics_last_frame_us := 0
var corridor_pavement: ShaderMaterial
var pavement_world_last := Vector2(INF, INF)
var pavement_wetness_last := -1.0
var station := 0.0
var start_station := 0.0
var interactive := false
var minimap: DriveMinimap
var sector_map: EarthAtlas
var _local_atlas: EarthAtlas
var _global_atlas: EarthAtlas
var atlas_return_to_pause := false
var hud_layer: CanvasLayer
var fps_label: Label
var fps_update_s := 0.0
var pause_overlay: ColorRect
var pause_layout: ExpeditionMenu
var hud_ui: Control
var home_menu: ExpeditionMenu
var reference_panel: ExpeditionReference
var _menu_veil: TextureRect
var _home_active := false
var _home_camera: Transform3D
var _home_camera_elapsed := 0.0
var _home_focus: Button
var _return_focus: Control
var _map_before_focus: Control
var _has_save := false
var _new_session := false
var _camera_status: Label
var resume_button: Button
var car_picker: CarPicker
var vehicle_button: Button
var appearance_button: Button
var appearance_editor: AppearanceEditor
var graphics_settings: GraphicsSettings
var settings_button: Button
var appearance_style: StyleBoxFlat
var appearance: Appearance
var walker: WalkController
var walk_toggle_requested := false
var walk_jump_requested := false
var walk_exit_wait_s := 0.0
var picker_return_to_pause := false
var world_catalog: EarthRoutes
var active_route_id := ATLAS_ROUTE_ID
var registered_sector: EarthRoutes.Route
var data_dir := DATA
var route_progress: RouteProgress
var nearest_station_m := -1.0
var progress_refresh_s := 0.0
var separate_markings := false
var tunnel_headlight: Node3D
var tire_contact_shadows: Array[MeshInstance3D] = []
var chassis_contact_shadow: MeshInstance3D
var chunks: Node3D
var contact_tiles: CorridorContactTiles
var landscape_contacts: CorridorContactTiles
var corridor_water := CorridorWater.new()
var sector_sun: DirectionalLight3D
var _last_night_fill := -1.0
var sector_sky: ShaderMaterial
var sector_latitude := 45.6
var drive_session := DriveSession.new()
var session_enabled := false
var restoring_session := false
var autosave_remaining := 30.0
var save_label: Label
var time_label: Label
var event_button: Button
var season_options: OptionButton
var elevation_origin := 0.0
var sector_environment: Environment
var _underwater_environment: Environment
var pothole_preview := false
var inspection_camera := false
var minimum_station := 0.0
var maximum_station := 0.0
var defect := Vector3.ZERO
var puddle: MeshInstance3D
var car: Car
var drive_test := false
var drive_ticks := 0
var drive_peak := 0.0
var drive_peak_gear := 1
var drive_contacts := 0
var drive_puddle := false
var drive_start := Vector3.ZERO
var drive_heading := Vector3.ZERO
var drive_steer_excursion := 0.0
var drive_steer_origin := Vector3.ZERO
var drive_along_index := 0
var drive_lane_offset := 0.0
var drive_stop_speed := INF
var drive_reverse_peak := 0.0
var auto_hold := AutoHold.new()
@export_range(0.0, 1.0, 0.01) var keyboard_throttle_start := 0.50
@export_range(0.04, 0.80, 0.01, "suffix:s") var keyboard_throttle_rise_s := 0.22
@export_range(0.0, 1.0, 0.01) var keyboard_steering_start := 0.32
@export_range(0.04, 0.80, 0.01, "suffix:s") var keyboard_steering_rise_s := 0.23
var throttle_ramp := InputRamp.new()
var steering_ramp := InputRamp.new()
var cinematic_camera := false
var camera_snap := true
var chase_camera := ChaseCamera.new()
var camera_attributes: CameraAttributesPractical
var cad_vehicle := 0
var cad_view := ChaseCamera.View.CHASE
var camera_distance_level := 1
var car_world: Node3D
var road_spawn := Transform3D.IDENTITY
var _loading_overlay: CanvasLayer
var _loading_label: Label
var corridor_scene_override := ""
var photo_refinement := {}
var apply_photo_refinement := true
var apply_slope_refinement := true
var keep_previous_photo_refinement := false
var photo_cases: Array = []
var vidraru_shore_override := ""

func _ready() -> void:
    set_process(false)
    set_physics_process(false)
    set_process_input(false)
    if DisplayServer.get_name() != "headless":
        _loading_overlay = CanvasLayer.new()
        _loading_overlay.layer = 100
        var background := ColorRect.new()
        background.color = UI.INK
        background.theme = UI.shared()
        _loading_overlay.add_child(background)
        add_child(_loading_overlay)
        background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        var center := CenterContainer.new()
        background.add_child(center)
        center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        var loading := VBoxContainer.new()
        loading.add_theme_constant_override("separation", 14)
        center.add_child(loading)
        var wordmark := UI.label("OpenGlobe", 44)
        wordmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        loading.add_child(wordmark)
        _loading_label = UI.label("Se încarcă traseul…", 17, UI.ACCENT)
        _loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        loading.add_child(_loading_label)
        await RenderingServer.frame_post_draw
    call_deferred("_render")

func _render() -> void:
    var args := OS.get_cmdline_user_args()
    var window := get_window()
    drive_test = "--drive-test" in args
    interactive = "--capture" not in args and not drive_test
    pothole_preview = "--pothole" in args
    if interactive and not pothole_preview:
        graphics.restore()
    else:
        graphics.mode = Graphics.Mode.NATIVE
    render_metrics = "--render-metrics" in args or OS.get_environment("OPENGLOBE_RENDER_METRICS") == "1"
    if render_metrics:
        RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
    if pothole_preview:
        active_route_id = STUDY_ROUTE_ID
    inspection_camera = "--detail" in args
    cinematic_camera = "--cinematic" in args
    get_tree().physics_interpolation = true
    for arg in args:
        if arg.begins_with("--vehicle="):
            cad_vehicle = clampi(arg.get_slice("=", 1).to_int() - 1, 0, CadDrive.CARS.size() - 1)
        elif arg.begins_with("--route="):
            active_route_id = arg.trim_prefix("--route=")
    if not _open_registered_sector():
        get_tree().quit(1)
        return
    if active_route_id == "dn7c_full" and (apply_photo_refinement or keep_previous_photo_refinement):
        var photo_fit: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/dn7c-photo-refinement.json"))
        if photo_fit is Dictionary:
            photo_refinement = photo_fit
    if active_route_id == "dn7c_full" and apply_photo_refinement:
        var cases: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/dn7c-photo-cases.json"))
        if cases is Dictionary:
            photo_cases = cases.get("cases", [])
    var corridor_file := data_dir + "corridor_render.scn" if corridor_scene_override.is_empty() else corridor_scene_override
    var sector_file := data_dir.path_join("sector.json")
    if active_route_id == ATLAS_ROUTE_ID and apply_slope_refinement and corridor_scene_override.is_empty():
        var prepared := PreparedTerrain.prepared_path(corridor_file, registered_sector.centerline_csv, sector_file)
        if not prepared.is_empty() and ResourceLoader.exists(prepared, "PackedScene"):
            corridor_file = prepared
    var corridor_requested := (not pothole_preview and ResourceLoader.exists(corridor_file)
        and ResourceLoader.load_threaded_request(corridor_file, "PackedScene") == OK)
    var worn := (interactive and not pothole_preview) or "--worn" in args
    var weather_mode: int = SectorWeather.Mode.PRECIPITATION if "--wet" in args else SectorWeather.Mode.AUTOMATIC
    var show_atlas := "--map" in args
    if not _load_route():
        push_error("Could not load centerline data for " + active_route_id)
        get_tree().quit(1)
        return
    var world := Node3D.new()
    add_child(world)
    maximum_station = stations[-1]
    var terrain: MeshInstance3D
    var study: Node3D
    var vidraru_woodland: Array[Transform3D] = []
    if pothole_preview:
        study = _load_pothole(world)
        if study == null:
            get_tree().quit(1)
            return
        terrain = study.find_child("Copernicus*", true, false) as MeshInstance3D
        road = study.find_child("Carriageway*", true, false) as MeshInstance3D
        puddle = study.find_child("Water pooled*", true, false) as MeshInstance3D
        if puddle == null:
            puddle = study.find_child("Water_pooled*", true, false) as MeshInstance3D
        if puddle != null:
            var water := ShaderMaterial.new()
            water.shader = load("res://native/transfagarasan/balea_water.gdshader")
            puddle.material_override = water
    else:
        await _load_corridor_render(world, corridor_file, corridor_requested)
        if chunks == null and corridor_scene_override.is_empty() and corridor_file.ends_with(".scn") \
                and corridor_file.get_file().begins_with("corridor_prepared_"):
            await _load_corridor_render(world, data_dir.path_join("corridor_render.scn"), false)
        if chunks == null:
            terrain = _model(world, "terrain.obj")
            road = _model(world, "road.obj")
        _load_corridor_details(world)
        if chunks != null and active_route_id == ATLAS_ROUTE_ID:
            vidraru_woodland = PreparedTerrain.apply(chunks, elevation_origin, _point, route, maximum_station,
                sector_file, apply_slope_refinement)
    if chunks == null and (terrain == null or road == null or terrain.mesh == null or road.mesh == null):
        push_error("The sector's road.obj and terrain.obj need to be imported by Godot: " + data_dir)
        get_tree().quit(1)
        return
    var land := ShaderMaterial.new()
    land.shader = load("res://native/transfagarasan/preview_terrain.gdshader")
    land.set_shader_parameter("rock_map", load("res://textures/rocky_terrain.jpg"))
    land.set_shader_parameter("soil_map", load("res://textures/forrest_ground_01.jpg"))
    land.set_shader_parameter("elevation_origin_m", elevation_origin)
    land.set_shader_parameter("dn7c_slope_refinement", active_route_id == ATLAS_ROUTE_ID and apply_slope_refinement)
    land.set_shader_parameter("terrain_color_masks", chunks != null and chunks.has_meta(&"terrain_color_masks"))
    if not pothole_preview:
        TerrainScans.configure_scree(land)
        if active_route_id == ATLAS_ROUTE_ID and apply_slope_refinement:
            TerrainScans.configure_meadow(land)
    if not photo_refinement.is_empty():
        var talus_center: Array = photo_refinement.talus_center_xz
        var talus_radius: Array = photo_refinement.talus_radius_m
        land.set_shader_parameter("photo_talus", Vector4(talus_center[0], talus_center[1], talus_radius[0], talus_radius[1]))
    var terrain_bounds := PackedVector4Array()
    var terrain_mix := PackedVector2Array()
    for entry: Dictionary in photo_cases:
        if entry.has("terrain") and terrain_bounds.size() < 4:
            var zone: Dictionary = entry.terrain
            terrain_bounds.append(Vector4(zone.center_xz[0], zone.center_xz[1], zone.radius_m[0], zone.radius_m[1]))
            terrain_mix.append(Vector2(zone.mix[0], zone.mix[1]))
    land.set_shader_parameter("photo_zone_count", terrain_bounds.size())
    terrain_bounds.resize(4)
    terrain_mix.resize(4)
    land.set_shader_parameter("photo_zone_bounds", terrain_bounds)
    land.set_shader_parameter("photo_zone_mix", terrain_mix)
    if not registered_sector.land_cover.is_empty():
        var atlas_cover := LandCover.new()
        var origin := Vector2(registered_sector.east_origin_m, registered_sector.north_origin_m)
        var epsg := (32700 if registered_sector.south else 32600) + registered_sector.utm_zone
        if atlas_cover.load_for(origin, registered_sector.land_cover, "EPSG:%d" % epsg):
            land_cover = atlas_cover
            land_cover.apply(land)
    landscape_materials.append(land)
    _apply_chunks("terrain", land, terrain)
    if not pothole_preview and (chunks != null or ResourceLoader.exists(data_dir + "landscape.obj")):
        var landscape := _model(world, "landscape.obj") if chunks == null else null
        var distance_material := land.duplicate() as ShaderMaterial
        landscape_materials.append(distance_material)
        _apply_chunks("landscape", distance_material, landscape, false)
        if chunks != null:
            var group := chunks.get_node("landscape") as Node3D
            landscape_contacts = CorridorContactTiles.new(group.get_meta(&"cell_size_m", 2.0 * CorridorContactTiles.CELL_M))
            landscape_contacts.register(group, Car.TERRAIN_LAYER, SurfaceGrip.Surface.SOIL)
        elif landscape != null and landscape.mesh != null:
            _collision_for(landscape, Car.TERRAIN_LAYER, SurfaceGrip.Surface.SOIL)
    var gravel := land.duplicate() as ShaderMaterial
    gravel.set_shader_parameter("gravel_shoulder", 0.85)
    if study != null:
        for shoulder in study.find_children("Graded*", "MeshInstance3D", true, false):
            shoulder.material_override = gravel
    elif chunks != null or ResourceLoader.exists(data_dir + "verges.obj"):
        gravel.set_shader_parameter("verge_blend", true)
        verge_material = gravel
        landscape_materials.append(gravel)
        var verges := _model(world, "verges.obj") if chunks == null else null
        if chunks == null:
            _collision_for(verges, Car.TERRAIN_LAYER, SurfaceGrip.Surface.GRAVEL)
        _apply_chunks("verges", gravel, verges, false, 850.0)
        _collision_chunks("verges", Car.TERRAIN_LAYER, SurfaceGrip.Surface.GRAVEL)
        TerrainScans.configure(land)
        TerrainScans.configure(gravel, true)
    var sky := WeatherSky.create()
    sector_sky = sky.sky_material as ShaderMaterial
    var environment := Environment.new()
    sector_environment = environment
    environment.sky = sky
    environment.background_mode = Environment.BG_SKY
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    environment.fog_enabled = true
    if pothole_preview:
        environment.fog_height = 1730.0 - elevation_origin
    else:
        environment.fog_mode = Environment.FOG_MODE_DEPTH
    environment.fog_light_color = Color("#bdcbd1")
    environment.fog_sky_affect = 0.15
    environment.fog_sun_scatter = 0.06
    environment.tonemap_mode = Environment.TONE_MAPPER_AGX
    environment.tonemap_exposure = 1.10
    environment.adjustment_enabled = true
    environment.adjustment_saturation = 1.09
    environment.adjustment_contrast = 1.025
    environment.ssao_enabled = pothole_preview
    environment.ssao_radius = 1.0
    environment.ssao_intensity = 1.32
    environment.ssao_detail = 0.34
    environment.ssao_sharpness = 0.85
    environment.glow_enabled = pothole_preview
    environment.glow_intensity = 0.26
    environment.glow_hdr_threshold = 1.36
    var ambience := WorldEnvironment.new()
    ambience.environment = environment
    world.add_child(ambience)
    var sun := DirectionalLight3D.new()
    sector_sun = sun
    sun.rotation_degrees = Vector3(-32, 34, 0)
    sun.light_color = Color("#fff1d2")
    sun.light_energy = 1.62
    sun.shadow_enabled = true
    sun.directional_shadow_max_distance = 145.0
    world.add_child(sun)
    var requested_index := args[0].to_int() if not args.is_empty() and args[0].is_valid_int() else (1486 if pothole_preview else 1435)
    var sample_index := clampi(requested_index, 1, route.size())
    start_station = clampf(stations[sample_index - 1], minimum_station, maximum_station)
    if registered_sector != null and not (not args.is_empty() and args[0].is_valid_int()):
        start_station = clampf(registered_sector.spawn_station_m, minimum_station, maximum_station)
    day_clock.grid_meridian = registered_sector.utm_zone * 6.0 - 183.0
    corridor_water.build(registered_sector.potholes, _point)
    if active_route_id == ATLAS_ROUTE_ID and not drive_test:
        landmarks = CorridorLandmarks.new()
        world.add_child(landmarks)
        landmarks.vidraru_shore_override = vidraru_shore_override
        landmarks.build(registered_sector, stations, _point, photo_refinement, photo_cases)
    session_enabled = interactive and args.is_empty()
    _new_session = _start_fresh_on_reload and get_tree().current_scene == self
    if _new_session:
        _start_fresh_on_reload = false
    var saved := drive_session.load_state() if session_enabled and not _new_session else {}
    if not saved.is_empty() and (saved.route_id != active_route_id or saved.anchor_m < minimum_station \
            or saved.anchor_m > maximum_station or saved.vehicle >= CadDrive.CARS.size()):
        saved = {}
    _has_save = not saved.is_empty()
    if _has_save:
        cad_vehicle = saved.vehicle
        start_station = saved.anchor_m
    station = start_station
    camera = Camera3D.new()
    camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    camera.far = 6000.0
    camera.fov = 70.0
    camera_attributes = CameraAttributesPractical.new()
    camera_attributes.dof_blur_amount = 0.052
    camera_attributes.dof_blur_far_distance = 19.0
    camera_attributes.dof_blur_far_transition = 32.0
    camera.attributes = camera_attributes
    world.add_child(camera)
    var stream: VisualStream
    if chunks != null and chunks.has_meta(&"terrain_color_masks"):
        camera.position = _point(start_station) if saved.is_empty() else saved.position
        stream = VisualStream.new()
        add_child(stream)
        stream.configure(chunks, camera, null)
    if (interactive and active_route_id == ATLAS_ROUTE_ID
            and RenderingServer.get_current_rendering_method() == "forward_plus"):
        _create_heat_haze()
    if not _spawn_car(world, study, terrain):
        push_error("Could not start the drive for " + active_route_id)
        get_tree().quit(1)
        return
    if stream != null:
        stream.vehicle = car
    if chunks != null and not drive_test:
        scan_outcrops = ScanOutcrops.new()
        if land_cover != null:
            scan_outcrops.alpine_at = Callable(land_cover, "alpine_at")
        world.add_child(scan_outcrops)
        roadside_plants = Node3D.new()
        world.add_child(roadside_plants)
        if active_route_id == ATLAS_ROUTE_ID:
            var forest := BaleaForest.new()
            var origin := Vector2(registered_sector.east_origin_m, registered_sector.north_origin_m)
            if forest.load_zone(origin, elevation_origin):
                balea_forest = forest
                world.add_child(balea_forest)
                forest.place_roadside_trees(forest, [], vidraru_woodland, [])
            else:
                forest.free()
    if landmarks != null:
        for material in landscape_materials:
            landmarks.apply_shoreline(material)
            if apply_slope_refinement and balea_forest != null:
                balea_forest.apply_horizon(material)
        if chunks != null and RenderingServer.get_current_rendering_method() == "forward_plus":
            lake_reflection = LakeReflection.new()
            add_child(lake_reflection)
            lake_reflection.configure(landmarks, chunks, sector_environment.sky, land_cover, balea_forest,
                apply_slope_refinement)
    if not saved.is_empty():
        restoring_session = true
        _update_contact_tiles(saved.position)
        await get_tree().physics_frame
        await get_tree().physics_frame
        _restore_drive(saved)
        restoring_session = false
        day_clock.set_hour(saved.hour)
        weather_mode = saved.get("weather_mode", SectorWeather.Mode.PRECIPITATION
            if saved.surface != 0 else SectorWeather.Mode.AUTOMATIC)
    _initialize_weather(saved, weather_mode)
    if not drive_test:
        precipitation = SectorPrecipitation.new()
        world.add_child(precipitation)
        if interactive:
            wheel_effects = WheelEffects.new()
            world.add_child(wheel_effects)
    if session_enabled:
        get_tree().auto_accept_quit = false
    _position_camera(0.0)
    camera.current = true
    if interactive or show_atlas:
        _build_hud()
        _update_mouse_capture()
    if show_atlas:
        _toggle_atlas()
    elif session_enabled and not _new_session and get_tree().current_scene == self and DisplayServer.get_name() != "headless":
        _open_home()
    _set_surface(worn)
    _apply_display_quality()
    _apply_lighting_quality()
    _apply_user_preferences()
    if _loading_overlay != null:
        _loading_overlay.queue_free()
    set_process(true)
    set_physics_process(true)
    set_process_input(true)
    if drive_test:
        get_tree().physics_frame.connect(_automated_drive)
        return
    if study != null and car != null and DisplayServer.get_name() != "headless":
        _prepare_verge(world)
    if interactive:
        print("DN7C sector ready: %.1f km, start at km %.3f, %d mapped tunnel spans." % [
            (maximum_station - minimum_station) / 1000.0, start_station / 1000.0, registered_sector.tunnels.size()])
        return
    await get_tree().create_timer(2.0).timeout
    await RenderingServer.frame_post_draw
    var name := "road-preview.png" if weather.mode == SectorWeather.Mode.PRECIPITATION else "road-dry.png"
    if worn:
        name = "road-worn.png"
    if car != null:
        name = "drive-cinematic.png" if cinematic_camera else "drive-chase.png"
    if show_atlas:
        name = "earth-atlas.png"
    var path := ProjectSettings.globalize_path((POTHOLE if pothole_preview else data_dir) + name)
    get_tree().quit(window.get_texture().get_image().save_png(path))

func _load_corridor_details(world: Node3D) -> void:
    if chunks != null or ResourceLoader.exists(data_dir + "markings.obj"):
        road_marking = ShaderMaterial.new()
        road_marking.shader = preload("res://native/transfagarasan/road_marking.gdshader")
        var lines := _model(world, "markings.obj") if chunks == null else null
        separate_markings = true
        _apply_chunks("markings", road_marking, lines, false, 1050.0)
    if not ResourceLoader.exists(data_dir + "tunnel.obj"):
        return
    var tunnel := _model(world, "tunnel.obj")
    var lining := ShaderMaterial.new()
    lining.shader = preload("res://native/transfagarasan/tunnel_lining.gdshader")
    lining.set_shader_parameter("aggregate_map", preload("res://textures/rocky_terrain.jpg"))
    lining.set_shader_parameter("concrete_exposure", 0.90)
    lining.set_shader_parameter("gallery_column_paint", true)
    tunnel.material_override = lining
    var photo_galleries: Array[Vector2] = []
    for entry: Dictionary in photo_cases:
        if not entry.has("gallery"):
            continue
        var span: Dictionary = entry.gallery
        var replacement := preload("res://native/transfagarasan/photo_gallery.gd").replace(tunnel, span, _point)
        if replacement != null:
            replacement.material_override = lining
            var shape := replacement.mesh.create_trimesh_shape()
            shape.backface_collision = true
            _collision_for(replacement, Car.BARRIER_LAYER, -1, shape)
            photo_galleries.append(Vector2(span.start_m, span.end_m))
    _collision_for(tunnel,Car.BARRIER_LAYER)
    var luminous := StandardMaterial3D.new()
    luminous.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    luminous.albedo_color = Color(1.0, 0.86, 0.67)
    luminous.emission_enabled = true
    luminous.emission = Color(1.0, 0.72, 0.44)
    luminous.emission_energy_multiplier = 1.9
    var fixture := BoxMesh.new()
    fixture.size = Vector3(0.35, 0.09, 0.82)
    fixture.material = luminous
    var package: Variant = JSON.parse_string(FileAccess.get_file_as_string(data_dir.path_join("sector.json")))
    var galleries := photo_galleries
    if package is Dictionary and package.get("mesh") is Dictionary:
        for shell: Dictionary in package.mesh.get("tunnel_spans", []):
            if shell.route_index == 0 and shell.kind == "avalanche_gallery":
                galleries.append(Vector2(shell.start_m, shell.end_m))
    for span in registered_sector.tunnels:
        if galleries.any(func(gallery: Vector2) -> bool: return span.x >= gallery.x - 0.03 and span.y <= gallery.y + 0.03):
            continue
        var length := span.y - span.x
        var count := maxi(1, ceili(maxf(0.0, length - 14.0) / 22.0))
        var lamps := MultiMesh.new()
        lamps.transform_format = MultiMesh.TRANSFORM_3D
        lamps.mesh = fixture
        lamps.instance_count = count
        for i in range(count):
            var s := lerpf(span.x, span.y, (i + 0.5) / count)
            var position := _point(s)
            var direction := (_point(s + 1.0) - _point(s - 1.0)).normalized()
            lamps.set_instance_transform(i, Transform3D(Basis.looking_at(direction), position + Vector3.UP * 5.12))
            var light := OmniLight3D.new()
            light.omni_range = 16.0
            light.omni_attenuation = 1.45
            light.light_color = Color("#ffe3bc")
            light.light_energy = 2.1
            light.light_bake_mode = Light3D.BAKE_DISABLED
            light.position = position + Vector3.UP * 4.88
            world.add_child(light)
        var fixtures := MultiMeshInstance3D.new()
        fixtures.multimesh = lamps
        fixtures.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        fixtures.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
        world.add_child(fixtures)

func _load_pothole(parent: Node3D) -> Node3D:
    var metadata: Variant = JSON.parse_string(FileAccess.get_file_as_string(POTHOLE + "geometry-results.json"))
    if not metadata is Dictionary:
        push_error("Could not read the pothole study metadata.")
        return null
    var document := GLTFDocument.new()
    var state := GLTFState.new()
    var result := document.append_from_file(ProjectSettings.globalize_path(POTHOLE + "Balea-Preview.glb"), state)
    if result != OK:
        push_error("Could not load the pothole study GLB: %s" % error_string(result))
        return null
    var model := document.generate_scene(state) as Node3D
    if model == null:
        push_error("The pothole study GLB has no 3D root.")
        return null
    parent.add_child(model)
    var origin: Array = metadata.local_origin_source_east_north_up_m
    model.position = Vector3(origin[0], origin[2], -origin[1])
    var contact: Array = metadata.collision_reference_xyz_m
    defect = model.position + Vector3(contact[0], contact[1], contact[2])
    minimum_station = metadata.station_start_m
    maximum_station = metadata.station_end_m
    return model

func _collision_for(model: MeshInstance3D, layer: int, surface_id: int = -1,
        cached_shape: ConcavePolygonShape3D = null) -> StaticBody3D:
    var body := StaticBody3D.new()
    body.collision_layer = layer
    body.collision_mask = 0
    if surface_id>=0:
        body.set_meta(SurfaceGrip.COLLIDER_TAG,surface_id)
    var collider := CollisionShape3D.new()
    if cached_shape != null:
        collider.shape = cached_shape
    elif model.mesh != null:
        collider.shape = model.mesh.create_trimesh_shape()
    body.add_child(collider)
    model.add_child(body)
    return body

func _prepare_verge(parent: Node3D) -> void:
    await get_tree().physics_frame
    await get_tree().physics_frame
    var verge := Verge.new()
    parent.add_child(verge)
    verge.place(_point,minimum_station,maximum_station)

func _spawn_car(world: Node3D, study: Node3D, terrain: MeshInstance3D) -> bool:
    if chunks == null:
        _collision_for(road,Car.ROAD_LAYER,SurfaceGrip.Surface.ASPHALT)
        _collision_for(terrain,Car.TERRAIN_LAYER,SurfaceGrip.Surface.SOIL)
    else:
        _collision_chunks("road", Car.ROAD_LAYER, SurfaceGrip.Surface.ASPHALT)
        _collision_chunks("terrain", Car.TERRAIN_LAYER, SurfaceGrip.Surface.SOIL)
    if study != null:
        for shoulder in study.find_children("Graded*","MeshInstance3D",true,false):
            _collision_for(shoulder,Car.TERRAIN_LAYER,SurfaceGrip.Surface.GRAVEL)
        for channel in study.find_children("Concrete*","MeshInstance3D",true,false):
            _collision_for(channel,Car.TERRAIN_LAYER,SurfaceGrip.Surface.CONCRETE)
        for beam in study.find_children("Corrugated*", "MeshInstance3D", true, false):
            _collision_for(beam,Car.BARRIER_LAYER)
    road_spawn = _road_pose(start_station)
    _update_contact_tiles(road_spawn.origin)
    car_world = world
    if not _select_cad_vehicle(cad_vehicle, road_spawn):
        return false
    if puddle != null:
        var points: Dictionary = {}
        var vertices := puddle.mesh.get_faces()
        var center := Vector2(defect.x,defect.z)
        for vertex in vertices:
            var point := puddle.to_global(vertex)
            var xy := Vector2(point.x,point.z)
            if xy.distance_squared_to(center) > 0.00001:
                points[xy] = true
                car.water_level = point.y
        var boundary := points.keys()
        boundary.sort_custom(func(a: Vector2,b: Vector2) -> bool:
            return (a-center).angle() < (b-center).angle())
        car.water_polygon = PackedVector2Array(boundary)
    drive_start = car.spawn.origin
    drive_heading = -road_spawn.basis.z
    drive_along_index = clampi(stations.bsearch(start_station),0,stations.size()-2)
    drive_lane_offset = (road_spawn.origin - _point(start_station)).dot(drive_heading.cross(Vector3.UP).normalized())
    print("Drive ready [%s]: %s, 4 wheel contacts, 120 Hz." % [active_route_id,
        ProjectSettings.get_setting("physics/3d/physics_engine")])
    return true

func _road_pose(distance_m: float, heading := Vector3.ZERO) -> Transform3D:
    var forward := (_point(distance_m + 6.0) - _point(distance_m - 4.0)).normalized()
    if not pothole_preview:
        if (not heading.is_zero_approx() and forward.dot(heading) < 0.0) \
                or (heading.is_zero_approx() and distance_m > maximum_station - 80.0):
            forward = -forward
    var right := forward.cross(Vector3.UP).normalized()
    if pothole_preview and (defect - _point(distance_m + 6.0)).dot(right) < 0.0:
        right = -right
    return Transform3D(Basis.looking_at(forward), _point(distance_m) + right * (0.60 if pothole_preview else 1.45))

func list_drive_destinations() -> Array[Dictionary]:
    if registered_sector == null:
        return []
    var destinations: Array[Dictionary] = registered_sector.waypoints.duplicate()
    if balea_forest != null:
        destinations.append({"label": "Bâlea Cascadă", "station_m": balea_forest.anchor_m})
        destinations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
            return float(a.station_m) < float(b.station_m))
    return destinations

func jump_to_station(station_m: float) -> void:
    if car == null or not is_finite(station_m):
        return
    if _walking():
        _resume_driving()
    start_station = clampf(station_m, minimum_station, maximum_station)
    station = start_station
    road_spawn = _road_pose(start_station)
    _update_contact_tiles(road_spawn.origin)
    has_recent_road_pose = false
    car.spawn = road_spawn.translated(Vector3.UP * (car.profile.center_of_mass_height_m + 0.045))
    _reset_vehicle_pose()
    nearest_station_m = start_station

func _reset_vehicle_pose() -> void:
    car.reset_pending = true
    walk_exit_wait_s = 0.0
    progress_refresh_s = 0.0
    auto_hold.reset()
    throttle_ramp.reset()
    steering_ramp.reset()
    camera_snap = true
    inspection_camera = false

func _recover_nearby() -> void:
    if _walking():
        if walker.access_mode == WalkController.Access.FREE:
            _update_contact_tiles(walker.recovery_position())
            walker.recover()
        return
    if car == null or car.reset_pending:
        return
    var here := car.global_position
    var found := route_progress.project_station(here)
    var heading := -car.global_basis.z
    var target := car.spawn
    var height: float = car.profile.center_of_mass_height_m + 0.045
    if found >= 0.0:
        target = _road_pose(found, heading).translated(Vector3.UP * height)
    if has_recent_road_pose and (found < 0.0 or here.distance_squared_to(recent_road_pose.origin) \
            <= here.distance_squared_to(target.origin) + 1.0):
        target = recent_road_pose
    car.spawn = target
    _update_contact_tiles(target.origin)
    _reset_vehicle_pose()

func _remember_road_pose() -> void:
    if car.grounded_wheels != 4 or car.global_basis.y.dot(Vector3.UP) < 0.86:
        return
    for wheel in car.wheels:
        if wheel.contact == null or wheel.contact.surface_id != SurfaceGrip.Surface.ASPHALT:
            return
    var heading := (-car.global_basis.z).slide(Vector3.UP).normalized()
    recent_road_pose = Transform3D(Basis.looking_at(heading), car.global_position + Vector3.UP * 0.045)
    has_recent_road_pose = true

func _update_roadside_plants(chainage_m: float) -> void:
    if roadside_plants == null or chainage_m < 0.0:
        return
    var center := floori(chainage_m / PLANT_SECTION_M)
    if center != plant_center:
        plant_center = center
        pending_plant_sections.clear()
        pending_plant_bounds.clear()
        for key: int in plant_sections.keys():
            if absi(key - center) > PLANT_RETAIN_RINGS:
                plant_sections[key].queue_free()
                plant_sections.erase(key)
        for key in range(maxi(0, center - PLANT_PRELOAD_RINGS), center + PLANT_PRELOAD_RINGS + 1):
            var first := key * PLANT_SECTION_M
            var last := minf(maximum_station, first + PLANT_SECTION_M)
            if plant_sections.has(key) or last - first < 6.0:
                continue
            pending_plant_sections.append(key)
            var bounds := AABB(_point(first), Vector3.ZERO)
            for sample in range(1, 7):
                bounds = bounds.expand(_point(lerpf(first, last, sample / 6.0)))
            pending_plant_bounds[key] = bounds.grow(88.0)
        pending_plant_sections.sort_custom(func(a: int, b: int) -> bool:
            return absi(a - center) > absi(b - center))
    if pending_plant_sections.is_empty():
        return
    # Prefer the direction of view, then finish the surrounding sections while out of sight.
    var selected := pending_plant_sections.size() - 1
    for i in range(selected, -1, -1):
        if DetailVisibility.intersects(detail_frustum, pending_plant_bounds[pending_plant_sections[i]], 40.0):
            selected = i
            break
    var key := pending_plant_sections[selected]
    pending_plant_sections.remove_at(selected)
    pending_plant_bounds.erase(key)
    var first := key * PLANT_SECTION_M
    var patch := Verge.new()
    roadside_plants.add_child(patch)
    var forest_mask := Callable(balea_forest, "covers") if balea_forest != null else Callable()
    var water_mask := Callable(landmarks, "is_submerged") if landmarks != null else Callable()
    var cover_sample := Callable(land_cover, "at") if land_cover != null else Callable()
    var alpine_sample := Callable(land_cover, "alpine_at") if land_cover != null else Callable()
    var trees := Callable(balea_forest, "place_roadside_trees") if balea_forest != null else Callable()
    var parking := Callable(landmarks, "is_parking_surface").bind(_point) if landmarks != null else Callable()
    patch.place(_point, first, minf(maximum_station, first + PLANT_SECTION_M), 315, key, elevation_origin,
        _near_tunnel, forest_mask, water_mask, cover_sample, trees, 370.0, alpine_sample, parking)
    plant_sections[key] = patch

func _select_cad_vehicle(index: int, road_pose: Transform3D) -> bool:
    if car != null and cad_vehicle == index:
        return true
    var replacement := CadDrive.make_car(index, road_pose)
    if replacement == null:
        push_warning("Exportul CAD pentru %s nu este disponibil." % CadDrive.CARS[index].name)
        return false
    if car != null:
        replacement.wetness = car.wetness
        replacement.water_level = car.water_level
        replacement.water_polygon = car.water_polygon
        car_world.remove_child(car)
        car.queue_free()
    car = replacement
    _apply_car_weather()
    has_recent_road_pose = false
    car.corridor_water = corridor_water
    car_world.add_child(car)
    for geometry: GeometryInstance3D in car.find_children("*", "GeometryInstance3D", true, false):
        geometry.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
    _create_contact_shadows()
    car.reset_physics_interpolation()
    var headlights := Headlights.new()
    headlights.setup(car)
    tunnel_headlight = headlights
    tunnel_headlight.visible = day_clock.needs_headlights or _near_tunnel(nearest_station_m)
    car.add_child(tunnel_headlight)
    cad_vehicle = index
    drive_start = car.spawn.origin
    _reset_vehicle_pose()
    print("CAD drive ready: %s, wheelbase %.3f m, wheel radius %.3f m." %
        [car.profile.model_name, car.profile.wheelbase_m, car.wheel_set.radius_m])
    return true

func _switch_cad_vehicle(index: int) -> bool:
    if _walking():
        return false
    if cad_vehicle == index:
        return true
    var pose := car.spawn if car.reset_pending else car.global_transform
    var chainage := route_progress.project_station(pose.origin)
    var spawn_pose := road_spawn
    if chainage >= 0.0:
        chainage = clampf(chainage, minimum_station, maximum_station)
        spawn_pose = _road_pose(chainage, -pose.basis.z)
    if not _select_cad_vehicle(index, spawn_pose):
        return false
    _update_contact_tiles(spawn_pose.origin)
    nearest_station_m = chainage if chainage >= 0.0 else start_station
    return true

func _load_catalog() -> void:
    if world_catalog == null:
        world_catalog = EarthRoutes.new()
        world_catalog.load_catalog()

func _open_registered_sector() -> bool:
    _load_catalog()
    registered_sector = world_catalog.find(active_route_id)
    if registered_sector == null or registered_sector.drive_asset_dir.is_empty():
        push_error("No driveable sector registered for " + active_route_id)
        return false
    if pothole_preview and active_route_id != STUDY_ROUTE_ID:
        push_error("The Bâlea pothole study can only be loaded for " + STUDY_ROUTE_ID)
        return false
    data_dir = registered_sector.drive_asset_dir + "/"
    return true

func _load_route(file_override := "", datum_override := NAN) -> bool:
    var file := file_override
    if file.is_empty():
        file = registered_sector.centerline_csv if registered_sector != null else DATA + "dn7c.csv"
    var rows := FileAccess.get_file_as_string(file).split("\n", false)
    if rows.size() < 3 or rows[1].split(",").size() < 6:
        return false
    elevation_origin = datum_override
    if not is_finite(elevation_origin):
        elevation_origin = registered_sector.elevation_origin_m if registered_sector != null else rows[1].split(",")[5].to_float()
    for i in range(1, rows.size()):
        var row := rows[i].split(",")
        if row.size() < 6 or not (row[0].is_valid_float() and row[3].is_valid_float() \
                and row[4].is_valid_float() and row[5].is_valid_float()):
            return false
        var offset := row[0].to_float()
        if not stations.is_empty() and offset <= stations[-1]:
            return false
        stations.append(offset)
        route.append(Vector3(row[3].to_float(), row[5].to_float() - elevation_origin, -row[4].to_float()))
    if route.size() < 2:
        return false
    route_progress = RouteProgress.new(route, stations)
    return true

func _point(offset: float) -> Vector3:
    var next := clampi(stations.bsearch(offset), 1, stations.size() - 1)
    var alpha := clampf(inverse_lerp(stations[next - 1], stations[next], offset), 0.0, 1.0)
    return route[next - 1].lerp(route[next], alpha)

func _update_underwater_environment() -> void:
    if landmarks == null:
        return
    var camera_at := camera.global_position
    var level := landmarks.lake_height_at(camera_at)
    var submerged := is_finite(level) and camera_at.y < level + (0.03 if camera.environment != null else -0.07)
    if submerged and camera.environment == null:
        if _underwater_environment == null:
            _underwater_environment = sector_environment.duplicate() as Environment
            _underwater_environment.fog_enabled = true
            _underwater_environment.volumetric_fog_enabled = false
            _underwater_environment.fog_light_color = Color("#477c76")
            _underwater_environment.fog_sky_affect = 0.96
            _underwater_environment.fog_sun_scatter = 0.0
            _underwater_environment.fog_height_density = 0.0
            _underwater_environment.fog_density = 0.096
            if _underwater_environment.fog_mode == Environment.FOG_MODE_DEPTH:
                _underwater_environment.fog_depth_begin = 0.8
                _underwater_environment.fog_depth_end = 24.0
                _underwater_environment.fog_depth_curve = 0.95
                _underwater_environment.fog_density = 1.0
            _underwater_environment.ssr_enabled = false
        camera.environment = _underwater_environment
    elif not submerged and camera.environment != null:
        camera.environment = null
    if submerged:
        var murk := clampf(0.13 + weather.storm * 0.62, 0.0, 1.0)
        var depth := maxf(0.0, level - camera_at.y)
        var transmission := exp(-depth * lerpf(0.18, 0.58, murk))
        _underwater_environment.fog_light_color = Color("#183834").lerp(Color("#538981"), transmission)
        if _underwater_environment.fog_mode == Environment.FOG_MODE_DEPTH:
            _underwater_environment.fog_depth_end = lerpf(34.0, 9.0, murk)
        else:
            _underwater_environment.fog_density = lerpf(0.065, 0.22, murk)

func _position_camera(delta: float) -> void:
    if _walking() and (walker.visible or walker.access_mode == WalkController.Access.ENTERING):
        camera_attributes.dof_blur_far_enabled = false
        walker.position_camera(camera, delta)
        _update_underwater_environment()
        return
    if camera.environment != null:
        camera.environment = null
    camera_attributes.dof_blur_far_enabled = car != null and cinematic_camera and not inspection_camera
    if pothole_preview and inspection_camera:
        camera.fov = 62.0
        var direction := (_point(start_station+11.0) - _point(start_station)).normalized()
        var across := direction.cross(Vector3.UP).normalized()
        camera.position = defect - direction * 1.65 + across * 0.60 + Vector3.UP * 1.78
        camera.look_at(defect, Vector3.UP)
        return
    if car != null:
        var pose := car.spawn if car.reset_pending else (car.global_transform if camera_snap else car.get_global_transform_interpolated())
        var keyboard_yaw := PI if Input.is_physical_key_pressed(KEY_X) else _axis(KEY_Q, KEY_E) * deg_to_rad(74.0)
        chase_camera.update(camera, car, pose, delta, camera_snap, cad_view, cinematic_camera,
            camera_distance_level, keyboard_yaw)
        camera_snap = false
        return
    var start := _point(station)
    var forward := (_point(station + 8.0) - _point(station - 5.0)).normalized()
    camera.position = start + Vector3.UP * 1.65 + forward.cross(Vector3.UP).normalized() * 1.35
    var ahead := _point(station + 20.0)
    if station + 20.0 > stations[-1] or start.distance_to(ahead) < 4.0:
        ahead = start + forward * 16.0
    camera.look_at(ahead + Vector3.UP * 1.0, Vector3.UP)

func _set_surface(worn: bool) -> void:
    var scan_file := "WornAsphalt.json" if worn else "Asphalt033.json"
    if not materials.has(scan_file):
        var shader := Shader.new()
        var reference := FileAccess.get_file_as_string("res://road_surface.gdshader")
        var scan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCAN + scan_file))
        shader.code = reference.replace("UV.x", "(UV.x / road_width)").replace("UV.y", "(1.0 - UV.y)") \
            .replace("/ 2.10", "/ %.3f" % float(scan.tile_metres)) \
            .replace("vec3(.80, .56, .19)", "vec3(.71, .68, .59)")
        if separate_markings:
            shader.code = shader.code.replace("gravel ? 0.0 : max(edge_line, center_line) * worn", "0.0")
        if pothole_preview:
            shader.code = shader.code.replace("gravel ? 0.0 : max(edge_line, center_line) * worn", "0.0") \
                .replace("float damp = wetness", "dry_color += vec3(0.018, 0.015, 0.012) * grain;\n    dry_color = mix(dry_color, vec3(0.23, 0.22, 0.20), COLOR.g);\n    dry_color = mix(dry_color, dry_color * 0.21, COLOR.r);\n    float damp = wetness") \
                .replace("puddle = max(puddle,", "puddle *= 0.18;\n    puddle = max(puddle,")
        var pavement := ShaderMaterial.new()
        pavement.shader = shader
        pavement.set_meta(&"tile_metres", float(scan.tile_metres))
        pavement.set_shader_parameter("asphalt_map", load(SCAN + scan.maps.albedo_srgb))
        pavement.set_shader_parameter("asphalt_normal_map", load(SCAN + scan.maps.normal_gl_linear))
        pavement.set_shader_parameter("asphalt_roughness_map", load(SCAN + scan.maps.roughness_linear))
        pavement.set_shader_parameter("road_width", 7.0)
        pavement.set_shader_parameter("road_length", stations[-1])
        if separate_markings:
            pavement.set_shader_parameter("custom_corridor_surface", true)
            pavement.set_shader_parameter("vidraru_asphalt", active_route_id == ATLAS_ROUTE_ID)
            if not photo_refinement.is_empty():
                var span: Array = photo_refinement.road_tone_m
                pavement.set_shader_parameter("photo_road_tone_m", Vector2(span[0], span[1]))
            var road_zones := PackedVector4Array()
            for entry: Dictionary in photo_cases:
                if entry.has("road") and road_zones.size() < 4:
                    var zone: Array = entry.road
                    road_zones.append(Vector4(zone[0], zone[1], zone[2], zone[3]))
            pavement.set_shader_parameter("photo_road_count", road_zones.size())
            road_zones.resize(4)
            pavement.set_shader_parameter("photo_road_zones", road_zones)
            pavement.set_shader_parameter("distress_map", load(SCAN + "DN7C-Distress.png"))
            pavement.set_shader_parameter("road_snow", load(SNOW_TEXTURE_DIR + "asphalt_snow-diff.jpg"))
            if weather_shelter != null:
                pavement.set_shader_parameter("weather_shelter", weather_shelter)
                pavement.set_shader_parameter("use_weather_shelter", true)
        materials[scan_file] = pavement
    var surface: ShaderMaterial = materials[scan_file]
    active_pavement = surface
    if verge_material != null:
        verge_material.set_shader_parameter("road_scan", surface.get_shader_parameter("asphalt_map"))
        verge_material.set_shader_parameter("road_scan_size", surface.get_meta(&"tile_metres"))
    _apply_chunks("road", surface, road)
    if separate_markings:
        corridor_pavement = surface
        pavement_world_last = Vector2(INF, INF)
        pavement_wetness_last = -1.0
    _apply_weather()
    _update_daylight()

func _initialize_weather(saved: Dictionary, weather_mode: int) -> void:
    var starting_season: int = saved.get("season", 1)
    var saved_weather: Dictionary = saved.get("weather", {})
    weather.mode = weather_mode
    var location: Vector3 = saved.get("position", _point(start_station))
    var at := route_progress.project_station(location) if not saved.is_empty() else start_station
    var altitude := location.y + elevation_origin
    _set_weather_location(at)
    if saved_weather.is_empty():
        weather.reset(starting_season, at, altitude)
        if weather_mode == SectorWeather.Mode.PRECIPITATION and (drive_test or pothole_preview):
            weather.wetness = 0.86
    else:
        weather.restore(saved_weather, at, altitude)
        weather_step = saved.get("weather_step", 0.0)
    weather_exposure = _outside_weather(at)
    var snow := load(SNOW_TEXTURE_DIR + "snow_field_aerial-diff.jpg") as Texture2D
    for land in landscape_materials:
        land.set_shader_parameter("snow_field", snow)
    if not pothole_preview:
        weather_shelter = _make_weather_shelter()

func _make_weather_shelter() -> Texture2D:
    var image := Image.create_empty(1024, maxi(1, ceili(maximum_station / 4096.0) + 1), false, Image.FORMAT_R8)
    image.fill(Color.WHITE)
    for span in registered_sector.tunnels:
        for i in range(maxi(0, floori((span.x - 6.0) / 4.0)), ceili((span.y + 6.0) / 4.0) + 1):
            var outside := _outside_weather(i * 4.0 + 2.0)
            image.set_pixel(i % 1024, i / 1024, Color(outside, 0.0, 0.0))
    return ImageTexture.create_from_image(image)

func _outside_weather(station_m: float) -> float:
    for span in registered_sector.tunnels:
        if station_m < span.x - 6.0:
            break
        if station_m < span.y + 6.0:
            return 1.0 - smoothstep(-6.0, 4.0, minf(station_m - span.x, span.y - station_m))
    return 1.0

func _set_weather_location(at: float) -> void:
    var coords := registered_sector.coordinate_at_station(at)
    sector_latitude = coords[0]
    day_clock.latitude = coords[0]
    day_clock.longitude = coords[1]

func _advance_weather(dt: float) -> void:
    weather_step += dt
    if weather_step + 1e-9 < WEATHER_TICK:
        return
    var at := nearest_station_m if nearest_station_m >= 0.0 else start_station
    var altitude := _actor_position().y + elevation_origin
    _set_weather_location(at)
    while weather_step + 1e-9 >= WEATHER_TICK:
        weather.advance(WEATHER_TICK, at, altitude)
        weather_step = maxf(0.0, weather_step - WEATHER_TICK)
    weather_exposure = _outside_weather(at)
    _apply_weather()

func _apply_weather() -> void:
    var snow_line := 1000000.0 if pothole_preview else weather.snow_line_m
    var deposited := Vector2(0.0, 1000000.0) if pothole_preview else weather.deposited_snow()
    var snow_local := deposited - Vector2(0.0, elevation_origin)
    if active_pavement != null:
        active_pavement.set_shader_parameter("wetness", weather.wetness)
        active_pavement.set_shader_parameter("rain_strength", weather.rain)
        active_pavement.set_shader_parameter("road_frost", weather.frost)
        active_pavement.set_shader_parameter("snow_line_local_m", snow_line - elevation_origin)
        active_pavement.set_shader_parameter("storm_snow", snow_local)
    if road_marking != null:
        road_marking.set_shader_parameter("wetness", weather.wetness)
        road_marking.set_shader_parameter("storm_snow", snow_local.x)
        road_marking.set_shader_parameter("snow_line_m", snow_local.y)
    if verge_material != null:
        verge_material.set_shader_parameter("verge_wetness", weather.wetness)
    var autumn := weather.foliage()
    var spring := weather.spring_bloom()
    var leaves := weather.autumn_litter()
    var heat := weather.summer_heat() * weather_exposure
    var dry_grass := weather.summer_dryness()
    var dormant_grass := weather.plant_dormancy()
    for land in landscape_materials:
        land.set_shader_parameter("snow_line_m", snow_line)
        land.set_shader_parameter("storm_snow", deposited)
        land.set_shader_parameter("autumn_color", autumn)
        land.set_shader_parameter("spring_growth", spring)
        land.set_shader_parameter("fallen_leaves", leaves)
        land.set_shader_parameter("summer_dryness", dry_grass)
        land.set_shader_parameter("plant_dormancy", dormant_grass)
    SeasonalGround.set_conditions(spring, leaves, snow_line - elevation_origin, snow_local)
    Verge.tint_season(Vector4(spring, dry_grass, autumn, dormant_grass), snow_line - elevation_origin, snow_local)
    if balea_forest != null:
        balea_forest.update_conditions(weather.phase, snow_line - elevation_origin, weather.wind, snow_local)
    if landmarks != null:
        landmarks.update_snow(snow_line - elevation_origin, snow_local)
        landmarks.update_lake_weather(weather.wind, weather.storm, weather.rain)
        landmarks.update_access_weather(snow_line - elevation_origin, snow_local, weather.wetness)
    if heat_haze != null:
        var at := nearest_station_m if nearest_station_m >= 0.0 else start_station
        heat *= smoothstep(125400.0, 125900.0, at) * (1.0 - smoothstep(131900.0, 132400.0, at))
        heat_haze.visible = heat > 0.032 and graphics.mode != Graphics.Mode.PERFORMANCE
        if heat_haze.visible:
            var haze_material := heat_haze.material_override as ShaderMaterial
            haze_material.set_shader_parameter("heat", heat)
    var fog := weather.fog * lerpf(0.06, 1.0, weather_exposure)
    sector_environment.volumetric_fog_enabled = graphics.world_fog and graphics.mode == Graphics.Mode.NATIVE \
        and weather_exposure > 0.25 and RenderingServer.get_current_rendering_method() == "forward_plus"
    sector_environment.volumetric_fog_density = lerpf(0.0007, 0.024, fog) * weather_exposure
    sector_environment.volumetric_fog_length = 155.0
    sector_environment.volumetric_fog_anisotropy = 0.46
    for land in landscape_materials:
        land.set_shader_parameter("verge_wetness", weather.wetness)
        land.set_shader_parameter("reservoir_turbidity", clampf(0.15 + weather.storm * 0.62, 0.0, 1.0))
    if pothole_preview:
        sector_environment.fog_density = lerpf(0.00027, 0.00079, fog)
        sector_environment.fog_height_density = lerpf(0.00048, 0.00155, fog)
    else:
        sector_environment.fog_depth_begin = lerpf(180.0, 28.0, fog)
        sector_environment.fog_depth_end = lerpf(5600.0, 1150.0, fog)
        sector_environment.fog_depth_curve = lerpf(1.65, 1.20, fog)
        sector_environment.fog_density = lerpf(0.56, 0.88, fog)
    if puddle != null:
        puddle.visible = weather.wetness > 0.25
        var water := puddle.material_override as ShaderMaterial
        water.set_shader_parameter("rain_strength", weather.rain * weather_exposure)
    _update_reflection_quality()
    _apply_car_weather()
    _sync_precipitation()

func _sync_precipitation() -> void:
    if precipitation != null and camera != null:
        precipitation.visible = graphics.weather_particles
        if not graphics.weather_particles:
            return
        precipitation.update(camera.global_position, weather.wind, weather.rain * weather_exposure,
            weather.snow * weather_exposure, weather.daylight, weather.cloud_travel + weather.wind * weather_step,
            weather.particle_seconds + weather_step)
        precipitation.update_snow_volume(sector_environment.volumetric_fog_enabled and camera.environment == null,
            (weather.rain + weather.snow) * weather_exposure, weather.snow_air_line_m - elevation_origin)

func _create_heat_haze() -> void:
    heat_haze = MeshInstance3D.new()
    var screen := QuadMesh.new()
    screen.size = Vector2(2.0, 2.0)
    heat_haze.mesh = screen
    var material := ShaderMaterial.new()
    material.shader = preload("res://native/transfagarasan/balea_heat_haze.gdshader")
    material.render_priority = 60
    heat_haze.material_override = material
    heat_haze.position.z = -1.0
    heat_haze.extra_cull_margin = 3.0
    heat_haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    heat_haze.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    heat_haze.hide()
    camera.add_child(heat_haze)

func _apply_car_weather() -> void:
    if car != null:
        car.wetness = weather.wetness
        car.weather_exposure = weather_exposure
        car.road_frost = weather.frost
        car.snow_line_local_m = 1000000.0 if pothole_preview else weather.snow_line_m - elevation_origin
        car.storm_snow = Vector2(0.0, 1000000.0) if pothole_preview else weather.deposited_snow(elevation_origin)
        car.ambient_temperature_c = weather.air_c
        var altitude := (car.spawn.origin.y if car.reset_pending else car.global_position.y) + elevation_origin
        car.air_density_kg_m3 = RoadLoad.air_density(altitude, weather.air_c)
        car.air_velocity_mps = weather.wind * weather_exposure

func _update_daylight() -> void:
    var altitude := (camera.global_position.y if camera != null else _point(start_station).y) + elevation_origin
    if sector_sun == null:
        return
    if day_clock.apply(sector_latitude, weather, altitude, sector_sun, sector_sky, sector_environment, weather_step):
        _update_headlights()
    _update_night_lighting(sector_sun.basis.z.y)
    for land in landscape_materials:
        land.set_shader_parameter("reservoir_sun", sector_sun.basis.z)
        land.set_shader_parameter("terrain_cloud_cover", weather.storm)
    if balea_forest != null:
        balea_forest.set_sun(sector_sun.basis.z)
    if landmarks != null:
        landmarks.update_water_sun(sector_sun.basis.z)

func _update_lake_reflection() -> void:
    if lake_reflection == null or camera == null:
        return
    var enabled := graphics.lake_twilight and not _atlas_open()
    var output_size := Vector2i(get_viewport().get_visible_rect().size)
    var was_active := lake_reflection.is_active()
    lake_reflection.update(camera, enabled, output_size, graphics.mode == Graphics.Mode.NATIVE,
        sector_sun.basis.z, sector_environment.fog_light_color, weather.storm,
        weather.snow_line_m - elevation_origin, weather.phase)
    if was_active != lake_reflection.is_active():
        _update_reflection_quality()

func _update_night_lighting(solar_height: float) -> void:
    var twilight := smoothstep(-0.16, 0.07, solar_height)
    # At night the small, camera-centered GI volume must not mask out sky
    # fill close to the car while leaving a blue band in the distance.
    sector_environment.sdfgi_energy = lerpf(0.0, 0.54, twilight)
    var ssil_day := 0.27 if graphics.mode == Graphics.Mode.PERFORMANCE else 0.32
    sector_environment.ssil_intensity = ssil_day * twilight
    var night_fill := (1.0 - twilight) * lerpf(0.115 + 0.045 * day_clock.moonlight, 0.092, weather.storm)
    if absf(night_fill - _last_night_fill) > 0.001:
        _last_night_fill = night_fill
        for material in landscape_materials:
            material.set_shader_parameter("night_landscape_fill", night_fill)
    if not pothole_preview:
        var fog := weather.fog * lerpf(0.06, 1.0, weather_exposure)
        sector_environment.fog_depth_begin = lerpf(3.0, lerpf(180.0, 28.0, fog), twilight)
        sector_environment.fog_depth_curve = lerpf(0.91, lerpf(1.65, 1.20, fog), twilight)

func _apply_display_quality() -> void:
    if not interactive or get_viewport() != get_tree().root or DisplayServer.get_name() == "headless":
        return
    var window := get_window()
    if graphics.window_mode >= 0 and window.mode != graphics.window_mode:
        window.mode = graphics.window_mode as Window.Mode
    if window.mode == Window.MODE_WINDOWED and graphics.window_resolution != Vector2i.ZERO \
            and window.size != graphics.window_resolution:
        window.size = graphics.window_resolution
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if graphics.vsync_default else DisplayServer.VSYNC_DISABLED)
    Engine.max_fps = graphics.fps_limit

func _apply_lighting_quality() -> void:
    if pothole_preview:
        return
    var advanced := RenderingServer.get_current_rendering_method() == "forward_plus"
    var native := advanced and graphics.mode == Graphics.Mode.NATIVE
    var fast := graphics.mode == Graphics.Mode.PERFORMANCE
    var viewport := get_viewport()
    var scale := graphics.render_scale()
    viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if advanced and scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
    viewport.scaling_3d_scale = scale
    viewport.fsr_sharpness = 0.36 if fast else 0.46
    viewport.anisotropic_filtering_level = Viewport.ANISOTROPY_16X if native else Viewport.ANISOTROPY_8X
    viewport.use_taa = advanced and graphics.anti_alias == Graphics.AntiAlias.TAA
    viewport.msaa_3d = graphics.msaa if native and graphics.anti_alias == Graphics.AntiAlias.AUTOMATIC \
        else Viewport.MSAA_DISABLED
    var smaa := (graphics.anti_alias == Graphics.AntiAlias.AUTOMATIC or graphics.anti_alias == Graphics.AntiAlias.SMAA)
    viewport.screen_space_aa = (Viewport.SCREEN_SPACE_AA_SMAA
        if advanced and smaa and viewport.msaa_3d == Viewport.MSAA_DISABLED else Viewport.SCREEN_SPACE_AA_DISABLED)
    viewport.positional_shadow_atlas_size = 4096 if native else (1024 if fast else 2048)
    sector_environment.ssao_enabled = advanced and graphics.weather_ambient_occlusion
    sector_environment.ssao_radius = 1.25
    sector_environment.ssao_intensity = 1.10
    sector_environment.ssao_detail = 0.73
    sector_environment.ssao_sharpness = 0.91
    SectorLighting.apply_indirect(sector_environment, graphics, advanced, native, fast)
    sector_environment.ssr_depth_tolerance = 0.16
    sector_environment.ssr_fade_in = 0.16
    sector_environment.ssr_fade_out = 1.75
    sector_environment.glow_enabled = advanced and graphics.weather_bloom
    sector_environment.glow_intensity = 0.23
    sector_environment.glow_bloom = 0.025
    sector_environment.glow_hdr_threshold = 1.31
    sector_environment.fog_enabled = graphics.world_fog
    sector_sky.set_shader_parameter("extra_cloud_detail", not fast and graphics.detailed_clouds)
    sector_environment.sky.radiance_size = Sky.RADIANCE_SIZE_64 if fast else Sky.RADIANCE_SIZE_128
    var scan_distance := 170.0 if native else (78.0 if fast else 112.0)
    for land in landscape_materials:
        land.set_shader_parameter("scan_detail_distance", scan_distance)
    SectorLighting.apply_shadows(sector_sun, graphics, native, fast,
        active_route_id == ATLAS_ROUTE_ID and apply_slope_refinement)
    if balea_forest != null:
        balea_forest.set_detail_quality(graphics.forest_distance_scale(),
            0.75 if native else (0.50 if fast else 0.60))
    _update_lake_reflection()
    if wheel_effects != null:
        wheel_effects.set_budget(1.0 if native else (0.65 if fast else 0.84), 120 if native else (60 if fast else 92))
    _apply_weather()

func _update_reflection_quality() -> void:
    var supported := (RenderingServer.get_current_rendering_method() == "forward_plus"
        and graphics.weather_reflections and graphics.reflection_mode != Graphics.Reflection.OFF)
    var threshold := 0.28 if sector_environment.ssr_enabled else 0.43
    var wet_reflections := weather.wetness * weather_exposure > threshold
    var projected_water := lake_reflection != null and graphics.lake_twilight and not _atlas_open()
    var near_water := supported and not projected_water and landmarks != null and camera != null \
        and landmarks.lake_near(camera.global_position, 295.0 if sector_environment.ssr_enabled else 240.0)
    var enabled := supported and (graphics.reflection_mode == Graphics.Reflection.ALWAYS or wet_reflections or near_water)
    if enabled != sector_environment.ssr_enabled:
        sector_environment.ssr_enabled = enabled
    if enabled:
        var steps := 20
        match graphics.mode:
            Graphics.Mode.NATIVE:
                steps = 40 if wet_reflections else 20
            Graphics.Mode.BALANCED:
                steps = 28 if wet_reflections else 16
        if sector_environment.ssr_max_steps != steps:
            sector_environment.ssr_max_steps = steps

func _update_headlights() -> void:
    if tunnel_headlight != null:
        tunnel_headlight.visible = day_clock.needs_headlights or _near_tunnel(nearest_station_m)

func _create_contact_shadows() -> void:
    for shadow in tire_contact_shadows:
        shadow.hide()
        shadow.queue_free()
    tire_contact_shadows.clear()
    if is_instance_valid(chassis_contact_shadow):
        chassis_contact_shadow.hide()
        chassis_contact_shadow.queue_free()
    var material := ShaderMaterial.new()
    material.shader = preload("res://native/transfagarasan/tire_contact_shadow.gdshader")
    var oval := PlaneMesh.new()
    oval.size = Vector2(car.profile.wheel_width_m * 1.42, car.profile.wheel_radius_m * 1.12)
    for i in range(4):
        tire_contact_shadows.append(_make_contact_shadow(oval, material))
    var footprint := PlaneMesh.new()
    footprint.size = Vector2(maxf(car.profile.front_track_m, car.profile.rear_track_m) * 1.15,
        car.profile.wheelbase_m * 1.30)
    var diffuse := material.duplicate() as ShaderMaterial
    diffuse.set_shader_parameter("broad_footprint", true)
    chassis_contact_shadow = _make_contact_shadow(footprint, diffuse)

func _make_contact_shadow(mesh: PlaneMesh, material: ShaderMaterial) -> MeshInstance3D:
    var shadow := MeshInstance3D.new()
    shadow.mesh = mesh
    shadow.material_override = material
    shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    shadow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    shadow.hide()
    car_world.add_child(shadow)
    return shadow

func _update_contact_shadows() -> void:
    var normal := Vector3.ZERO
    var support := Vector3.ZERO
    var contact_count := 0
    var night := day_clock.needs_headlights
    var render_from_physics := car.get_global_transform_interpolated() * car.global_transform.affine_inverse()
    for i in range(tire_contact_shadows.size()):
        var shadow := tire_contact_shadows[i]
        var wheel := car.wheels[i]
        if wheel.contact == null or wheel.load <= 0.0:
            shadow.hide()
            continue
        var up: Vector3 = wheel.contact.normal
        var heading: Vector3 = wheel.forward.slide(up).normalized()
        if heading.is_zero_approx():
            shadow.hide()
            continue
        var contact_load := clampf(wheel.load * 4.0 / (car.mass * 9.81), 0.0, 1.0)
        var footprint_scale := lerpf(0.72, 1.0, sqrt(contact_load))
        var basis := Basis.looking_at(heading, up).scaled_local(Vector3(footprint_scale, 1.0, footprint_scale))
        var interpolation_offset := (render_from_physics * wheel.ground_point - wheel.ground_point).slide(up)
        shadow.global_transform = Transform3D(basis, wheel.ground_point + interpolation_offset + up * 0.006)
        var shade := contact_load * (0.68 if night else 0.96)
        shadow.transparency = 1.0 - shade
        shadow.show()
        normal += up
        support += wheel.ground_point
        contact_count += 1
    if chassis_contact_shadow == null:
        return
    if contact_count < 2:
        chassis_contact_shadow.hide()
        return
    var up := normal.normalized()
    var heading := (-car.global_basis.z).slide(up).normalized()
    if up.y < 0.55 or heading.is_zero_approx():
        chassis_contact_shadow.hide()
        return
    var center := car.global_position
    var support_height := up.dot(center - support / contact_count) / up.y
    var fade := smoothstep(0.13, 0.40, support_height - car.profile.center_of_mass_height_m)
    if fade >= 1.0:
        chassis_contact_shadow.hide()
        return
    center.y -= support_height
    chassis_contact_shadow.global_transform = Transform3D(Basis.looking_at(heading, up), center + up * 0.029)
    chassis_contact_shadow.transparency = lerpf(0.61 if night else 0.17, 1.0, fade)
    chassis_contact_shadow.show()

func _restore_drive(saved: Dictionary) -> void:
    var position: Vector3 = saved.position
    var ray := PhysicsRayQueryParameters3D.create(position + Vector3.UP, position - Vector3.UP * 1.5,
        Car.ROAD_LAYER | Car.TERRAIN_LAYER)
    var space := car.get_world_3d().direct_space_state
    var ground := space.intersect_ray(ray)
    if ground.is_empty():
        var chainage := route_progress.project_station(position)
        if chainage >= 0.0:
            var height_delta := _point(chainage).y - position.y
            if height_delta > 1.0 and height_delta < 7.0:
                # Saves from an earlier terrain bake can lie below the updated deck.
                ray.collision_mask = Car.ROAD_LAYER
                ray.from = position + Vector3.UP * (height_delta + 1.0)
                ray.to = position + Vector3.UP * (height_delta - 1.0)
                ground = space.intersect_ray(ray)
    if ground.is_empty() or ground.normal.y < 0.66:
        return
    var support: Vector3 = ground.position
    var height: float = car.profile.center_of_mass_height_m + 0.045
    car.spawn = Transform3D(Basis.looking_at(saved.heading), support + Vector3.UP * height)
    car.reset_pending = true
    camera_snap = true

func _save_drive(show_result: bool = false) -> void:
    if not session_enabled or car == null or car.reset_pending or car.grounded_wheels < 3:
        if show_result:
            save_label.text = "Salvarea este disponibilă când mașina este pe sol."
        return
    var pose := car.global_transform
    var heading := (-pose.basis.z).slide(Vector3.UP).normalized()
    var result := drive_session.save_drive({"route_id": active_route_id, "anchor_m": start_station,
        "position": pose.origin, "heading": heading, "vehicle": cad_vehicle, "weather_mode": weather.mode,
        "surface": 2 if weather.mode == SectorWeather.Mode.PRECIPITATION else 0,
        "weather_step": weather_step, "hour": day_clock.hour, "season": weather.season_index(), "weather": weather.snapshot()})
    if result == OK:
        autosave_remaining = 30.0
    else:
        push_warning("Could not save DN7C session: " + error_string(result))
    if show_result:
        save_label.text = "Sesiune salvată." if result == OK else "Salvarea nu a reușit."

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_CLOSE_REQUEST and session_enabled:
        _quit_drive()
    elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN and hud_layer != null:
        _update_mouse_capture()
    elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and get_viewport() == get_tree().root:
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
        if graphics.pause_on_focus_loss and pause_overlay != null and not get_tree().paused:
            _set_paused(true)

func _quit_drive() -> void:
    if not _home_active:
        _save_drive()
    get_tree().quit()

func _physics_process(delta: float) -> void:
    if car == null or get_tree().paused or restoring_session:
        return
    if walk_toggle_requested:
        walk_toggle_requested = false
        _toggle_walk()
    if walk_exit_wait_s > 0.0:
        walk_exit_wait_s = maxf(0.0, walk_exit_wait_s - delta)
        if _can_exit_vehicle():
            walk_exit_wait_s = 0.0
            _exit_vehicle()
    if not drive_test:
        if _walking():
            if walker.access_mode != WalkController.Access.FREE:
                if walker.step_access(delta):
                    _resume_driving()
            else:
                walker.step(Vector2(_axis(graphics.key("D"), graphics.key("A")), _axis(graphics.key("W"), graphics.key("S"))),
                    Input.is_physical_key_pressed(KEY_SHIFT), walk_jump_requested, delta, _axis(KEY_SPACE, KEY_CTRL))
            if _walking() and weather != null:
                walker.update_surface_exposure(weather.rain * weather_exposure, delta, weather.wind * weather_exposure,
                    weather.daylight * weather.direct_transmission() * weather_exposure)
            walk_jump_requested = false
        else:
            _update_driver_inputs(delta)
    if corridor_pavement == null or registered_sector.potholes.is_empty() or car.reset_pending:
        return
    var actor := _actor_position()
    var position := Vector2(actor.x, actor.z)
    if (position.distance_squared_to(pavement_world_last) < 24.0 * 24.0
            and absf(car.wetness - pavement_wetness_last) < 0.02):
        return
    pavement_world_last = position
    pavement_wetness_last = car.wetness
    var coords := PackedVector4Array()
    var profiles := PackedVector4Array()
    var waterlines := PackedFloat32Array()
    var settlements := PackedFloat32Array()
    const LOCAL_BASIN_LIMIT := 16
    var nearby: Array[Dictionary] = []
    for defect in registered_sector.potholes:
        var center := Vector2(defect.east_m, defect.south_m)
        if position.distance_squared_to(center) > 160.0 * 160.0:
            continue
        nearby.append(defect)
    if nearby.size() > LOCAL_BASIN_LIMIT:
        nearby.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
            return (position.distance_squared_to(Vector2(a.east_m, a.south_m))
                < position.distance_squared_to(Vector2(b.east_m, b.south_m))))
    for i in range(mini(LOCAL_BASIN_LIMIT, nearby.size())):
        var defect := nearby[i]
        var center := Vector2(defect.east_m, defect.south_m)
        coords.append(Vector4(defect.offset_m, defect.station_m, defect.half_width_m, defect.half_length_m))
        profiles.append(Vector4(center.x, center.y, defect.depth_m, defect.shape_seed))
        waterlines.append(corridor_water.waterline_at(center, car.wetness))
        settlements.append(1.0 if defect.get("settlement", false) else 0.0)
    var count := coords.size()
    coords.resize(LOCAL_BASIN_LIMIT)
    profiles.resize(LOCAL_BASIN_LIMIT)
    waterlines.resize(LOCAL_BASIN_LIMIT)
    settlements.resize(LOCAL_BASIN_LIMIT)
    corridor_pavement.set_shader_parameter("corridor_potholes", coords)
    corridor_pavement.set_shader_parameter("corridor_pothole_shape", profiles)
    corridor_pavement.set_shader_parameter("corridor_waterlines", waterlines)
    corridor_pavement.set_shader_parameter("corridor_settlements", settlements)
    corridor_pavement.set_shader_parameter("corridor_pothole_count", count)

func _build_hud() -> void:
    hud_layer = CanvasLayer.new()
    add_child(hud_layer)
    hud_ui = Control.new()
    hud_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hud_ui.theme = UI.shared()
    hud_layer.add_child(hud_ui)
    hud_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    if interactive:
        fps_label = Label.new()
        fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
        fps_label.add_theme_font_size_override("font_size", 16)
        fps_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.90))
        fps_label.add_theme_constant_override("shadow_offset_x", 1)
        fps_label.add_theme_constant_override("shadow_offset_y", 1)
        fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
        hud_ui.add_child(fps_label)
        fps_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
        fps_label.offset_left = -102.0
        fps_label.offset_right = -16.0
        fps_label.offset_top = 12.0
        fps_label.offset_bottom = 38.0
        minimap = DriveMinimap.new()
        hud_ui.add_child(minimap)
        minimap.configure(registered_sector, route)
        _update_minimap()
        process_mode = Node.PROCESS_MODE_ALWAYS
        if car_world != null:
            car_world.process_mode = Node.PROCESS_MODE_PAUSABLE
        _build_pause_overlay(registered_sector.label)
func _build_pause_overlay(route_name: String) -> void:
    pause_overlay = ColorRect.new()
    pause_overlay.color = Color(0.018, 0.025, 0.03, 0.24)
    hud_ui.add_child(pause_overlay)
    pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _menu_veil = UI.veil(0.98)
    pause_overlay.add_child(_menu_veil)
    _menu_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    appearance_style = UI.card()

    pause_layout = ExpeditionMenu.new("Pauză", route_name, false)
    pause_overlay.add_child(pause_layout)
    pause_layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    resume_button = UI.action(pause_layout.navigation, "Continuă explorarea", _set_paused.bind(false), true)
    resume_button.tooltip_text = "Esc"
    if session_enabled:
        var session := pause_layout.category("Sesiune")
        UI.action(session, "Salvează sesiunea", _save_drive.bind(true))
        save_label = UI.label("", 14, UI.GOLD)
        save_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        session.add_child(save_label)
    var navigation := pause_layout.category("Navigare")
    var world := pause_layout.category("Mediu")
    var customization := pause_layout.category("Vehicul și personaj")
    var cameras := pause_layout.category("Cameră")
    var preferences := pause_layout.category("Opțiuni")

    var quit_button := UI.action(pause_layout.navigation, "Ieși din joc", _quit_drive)
    if session_enabled:
        quit_button.tooltip_text = "Salvează ultima poziție disponibilă și închide jocul"
    if car != null:
        UI.action(navigation, "Hartă traseu", _open_atlas.bind(false))
    UI.action(navigation, "Atlas global", _open_atlas.bind(true))
    vehicle_button = UI.action(customization, "Alege mașina", _open_car_picker)
    appearance_button = UI.action(customization, "Aspectul personajului", _open_appearance_editor)

    time_label = UI.label("", 15, UI.MUTED)
    world.add_child(time_label)
    if not pothole_preview:
        var season_settings := HBoxContainer.new()
        world.add_child(season_settings)
        season_settings.add_child(UI.label("Anotimp"))
        season_options = OptionButton.new()
        season_options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        for season: String in SectorWeather.SEASON_NAMES:
            season_options.add_item(season)
        season_options.select(weather.season_index())
        season_options.item_selected.connect(_select_season)
        season_settings.add_child(season_options)
        event_button = UI.action(world, "", _select_season_event)
    var weather_settings := HBoxContainer.new()
    world.add_child(weather_settings)
    weather_settings.add_child(UI.label("Vreme"))
    var weather_options := OptionButton.new()
    weather_options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    weather_options.add_item("Automată", SectorWeather.Mode.AUTOMATIC)
    weather_options.add_item("Senin", SectorWeather.Mode.CLEAR)
    weather_options.add_item("Precipitații", SectorWeather.Mode.PRECIPITATION)
    weather_options.select(weather_options.get_item_index(weather.mode))
    weather_options.item_selected.connect(func(index: int) -> void:
        _select_weather(weather_options.get_item_id(index)))
    weather_settings.add_child(weather_options)
    UI.action(world, "Avansează 15 minute", _advance_time.bind(false))
    UI.action(world, "Următoarea fază solară", _advance_time.bind(true))

    _camera_status = UI.label("", 15, UI.MUTED)
    cameras.add_child(_camera_status)
    UI.action(cameras, "Schimbă unghiul", _change_view.bind(false))
    UI.action(cameras, "Schimbă distanța", _change_distance.bind(false))
    if pothole_preview:
        UI.action(cameras, "Vedere de inspecție", _toggle_inspection)
    settings_button = UI.action(preferences, "Setări", _open_graphics_settings)
    UI.action(preferences, "Comenzi", _open_reference.bind(true))
    UI.action(preferences, "Despre și credite", _open_reference.bind(false))

    car_picker = CarPicker.new(CadDrive.CARS, appearance_style)
    car_picker.hide()
    pause_overlay.add_child(car_picker)
    car_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    car_picker.vehicle_selected.connect(_pick_vehicle)
    car_picker.back_requested.connect(_cancel_car_picker)
    pause_overlay.hide()

func _open_home() -> void:
    if home_menu == null:
        home_menu = ExpeditionMenu.new("OpenGlobe", registered_sector.label + "   /   " + registered_sector.region, true)
        pause_overlay.add_child(home_menu)
        home_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        var rail := home_menu.navigation
        if _has_save:
            _home_focus = UI.action(rail, "Continuă explorarea", _leave_home, true)
        var start := UI.action(rail, "Explorare nouă", _start_exploration, not _has_save)
        if _has_save:
            start.tooltip_text = "Pornește de la începutul traseului. Următoarea salvare înlocuiește sesiunea curentă."
        if _home_focus == null:
            _home_focus = start
        UI.action(rail, "Explorează lumea", _open_atlas.bind(true))
        UI.action(rail, "Setări", _open_graphics_settings)
        UI.action(rail, "Comenzi", _open_reference.bind(true))
        UI.action(rail, "Despre și credite", _open_reference.bind(false))
        UI.action(rail, "Ieși din joc", _quit_drive)
    var pose := car.spawn if car != null else _road_pose(start_station)
    var side := pose.basis.x
    var forward := -pose.basis.z
    var origin := pose.origin + Vector3.UP * 5.3 - forward * 9.0 + side * 4.0
    var subject := pose.origin + forward * 32.0 + Vector3.UP * 1.8
    _home_camera = Transform3D(Basis.looking_at(subject - origin), origin)
    camera.fov = 68.0
    camera.global_transform = _home_camera
    _home_active = true
    _set_paused(true)
    _update_lake_reflection()

func _leave_home() -> void:
    _home_active = false
    camera_snap = true
    _position_camera(0.0)
    _set_paused(false)

func _start_exploration() -> void:
    if not _has_save:
        _leave_home()
        return
    _start_fresh_on_reload = true
    get_tree().paused = false
    if get_tree().reload_current_scene() != OK:
        _start_fresh_on_reload = false
        _set_paused(true)

func _hide_menu_root() -> void:
    _return_focus = get_viewport().gui_get_focus_owner()
    pause_layout.hide()
    if home_menu != null:
        home_menu.hide()

func _show_menu_root(focus: Control = null) -> void:
    pause_layout.visible = not _home_active
    if home_menu != null:
        home_menu.visible = _home_active
    var target := focus
    if not is_instance_valid(target) or not target.is_visible_in_tree() or (target is BaseButton and target.disabled):
        target = _home_focus if _home_active else resume_button
    if is_instance_valid(target):
        target.grab_focus()

func _open_reference(controls: bool) -> void:
    if reference_panel == null:
        reference_panel = ExpeditionReference.new()
        pause_overlay.add_child(reference_panel)
        reference_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        reference_panel.back_requested.connect(_close_reference)
    _hide_menu_root()
    reference_panel.open(controls, graphics.bindings)
    UI.enter(reference_panel, graphics.reduce_motion)

func _close_reference() -> void:
    reference_panel.hide()
    _show_menu_root(_return_focus)

func _apply_user_preferences() -> void:
    AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.001, graphics.master_volume)))
    AudioServer.set_bus_mute(0, graphics.master_volume <= 0.0)
    if vehicle_button != null:
        vehicle_button.tooltip_text = OS.get_keycode_string(graphics.key("B"))
    _update_minimap_visibility()

func _open_car_picker() -> void:
    if _walking():
        return
    picker_return_to_pause = get_tree().paused
    if not picker_return_to_pause:
        _set_paused(true)
    _hide_menu_root()
    car_picker.open(cad_vehicle)
    UI.enter(car_picker, graphics.reduce_motion)

func _cancel_car_picker() -> void:
    car_picker.hide()
    _set_paused(picker_return_to_pause)
    if picker_return_to_pause:
        _show_menu_root(_return_focus)

func _pick_vehicle(index: int) -> void:
    if not _switch_cad_vehicle(index):
        car_picker.show_load_error()
        return
    car_picker.hide()
    _set_paused(false)

func _appearance_profile() -> Appearance:
    if appearance == null:
        if ResourceLoader.exists(Appearance.SAVE_PATH):
            appearance = load(Appearance.SAVE_PATH) as Appearance
        if appearance == null:
            var defaults := load(Appearance.DEFAULT_PATH) as Appearance
            appearance = defaults.duplicate() as Appearance if defaults != null else Appearance.new()
    return appearance

func _open_appearance_editor() -> void:
    if appearance_editor == null:
        appearance_editor = AppearanceEditor.new(appearance_style)
        pause_overlay.add_child(appearance_editor)
        appearance_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        appearance_editor.back_requested.connect(_close_appearance_editor)
        appearance_editor.applied.connect(_apply_appearance_profile)
    _hide_menu_root()
    appearance_editor.open(_appearance_profile())
    UI.enter(appearance_editor, graphics.reduce_motion)

func _apply_appearance_profile(profile: Appearance) -> void:
    appearance = profile
    if walker != null:
        walker.apply_appearance(profile)
    _close_appearance_editor()

func _close_appearance_editor() -> void:
    appearance_editor.hide()
    _show_menu_root(_return_focus)

func _open_graphics_settings() -> void:
    if graphics_settings == null:
        graphics_settings = GraphicsSettings.new(appearance_style)
        pause_overlay.add_child(graphics_settings)
        graphics_settings.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        graphics_settings.back_requested.connect(_close_graphics_settings)
        graphics_settings.applied.connect(_apply_graphics_settings)
    _hide_menu_root()
    graphics_settings.open(graphics)
    UI.enter(graphics_settings, graphics.reduce_motion)

func _apply_graphics_settings(profile: Graphics) -> void:
    graphics = profile
    _apply_display_quality()
    _apply_lighting_quality()
    _update_daylight()
    _apply_user_preferences()
    _close_graphics_settings()

func _close_graphics_settings() -> void:
    graphics_settings.hide()
    _show_menu_root(_return_focus)

func _walking() -> bool:
    return walker != null and walker.active

func _actor_position() -> Vector3:
    if _walking():
        return walker.global_position
    if car != null:
        return car.spawn.origin if car.reset_pending else car.global_position
    return _point(station)

func _toggle_walk() -> void:
    if _walking():
        if walker.access_mode == WalkController.Access.FREE:
            walker.begin_enter(car)
        return
    if walk_exit_wait_s > 0.0:
        walk_exit_wait_s = 0.0
        return
    if _can_exit_vehicle():
        _exit_vehicle()
    elif not car.reset_pending and car.global_basis.y.y >= 0.68:
        walk_exit_wait_s = WALK_EXIT_WAIT_S

func _exit_vehicle() -> void:
    if walker == null:
        walker = WalkController.new()
        if landmarks != null:
            walker.lake_height_at = landmarks.lake_height_at
        car_world.add_child(walker)
    if not walker.begin(car, _appearance_profile()):
        return
    car.pedal = 0.0
    car.steering_input = 0.0
    car.brake = 1.0
    car.handbrake = false
    car.linear_velocity = Vector3.ZERO
    car.angular_velocity = Vector3.ZERO
    car.freeze = true
    if wheel_effects != null:
        wheel_effects.reset_contacts()
    progress_refresh_s = 0.0

func _can_exit_vehicle() -> bool:
    if (car == null or car.reset_pending or car.global_basis.y.y < 0.68
            or car.linear_velocity.length_squared() > WALK_EXIT_SPEED_MPS ** 2
            or car.angular_velocity.length_squared() > 0.25):
        return false
    if car.grounded_wheels >= 2:
        return true
    # A car resting on a rut or its underbody may have fewer wheel contacts.
    var center := car.global_position
    var support := PhysicsRayQueryParameters3D.create(center,
        center - Vector3.UP * (car.profile.center_of_mass_height_m + 0.22),
        Car.ROAD_LAYER | Car.TERRAIN_LAYER)
    return not car.get_world_3d().direct_space_state.intersect_ray(support).is_empty()

func _resume_driving() -> void:
    walker.end()
    car.freeze = false
    car.sleeping = false
    auto_hold.reset()
    throttle_ramp.reset()
    steering_ramp.reset()
    chase_camera.reset_orbit()
    walk_jump_requested = false
    walk_exit_wait_s = 0.0
    inspection_camera = false
    camera_snap = true
    progress_refresh_s = 0.0

func _jump_from_pause(station_m: float) -> void:
    if _atlas_open():
        sector_map.hide()
    jump_to_station(station_m)
    _home_active = false
    _set_paused(false)

func _set_paused(paused: bool) -> void:
    get_tree().paused = paused
    pause_overlay.visible = paused
    _update_minimap_visibility()
    if paused:
        walk_toggle_requested = false
        walk_jump_requested = false
        vehicle_button.disabled = _walking()
        _update_calendar_label()
        _update_camera_label()
        if save_label != null:
            save_label.text = ""
        _show_menu_root()
        UI.enter(pause_overlay, graphics.reduce_motion)
    else:
        var focus := get_viewport().gui_get_focus_owner()
        if focus != null:
            focus.release_focus()
    _update_mouse_capture()

func _select_season(index: int) -> void:
    var at := nearest_station_m if nearest_station_m >= 0.0 else start_station
    var altitude := _point(at).y + elevation_origin
    _set_weather_location(at)
    weather.reset(index, at, altitude)
    _apply_paused_weather()

func _select_season_event() -> void:
    var at := nearest_station_m if nearest_station_m >= 0.0 else start_station
    _set_weather_location(at)
    day_clock.next_season_event()
    weather.reset_at_date(at, _point(at).y + elevation_origin)
    _apply_paused_weather()

func _select_weather(mode: int) -> void:
    var at := nearest_station_m if nearest_station_m >= 0.0 else start_station
    _set_weather_location(at)
    weather.set_mode(mode, at, _point(at).y + elevation_origin)
    _apply_paused_weather()

func _apply_paused_weather() -> void:
    _apply_weather()
    _update_daylight()
    _update_calendar_label()
    _save_drive()

func _update_calendar_label() -> void:
    time_label.text = "%s  %s EET  ·  %.0f °C" % [day_clock.date_text(), day_clock.clock_text(), weather.air_c]
    if season_options != null:
        season_options.select(weather.season_index())
        event_button.text = "Salt la %s" % day_clock.EVENTS[(weather.season_index() + 1) % 4].to_lower()

func _update_mouse_capture() -> void:
    if not interactive or DisplayServer.get_name() == "headless" or get_viewport() != get_tree().root:
        return
    var driving := car != null and not get_tree().paused and not _atlas_open() and get_window().has_focus()
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if driving else Input.MOUSE_MODE_VISIBLE

func _input(event: InputEvent) -> void:
    if hud_layer == null:
        return
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not get_tree().paused:
        var movement: Vector2 = event.screen_relative * graphics.camera_sensitivity
        if graphics.invert_camera_y:
            movement.y = -movement.y
        if _walking():
            walker.orbit(movement)
            return
        chase_camera.orbit(movement)
        return
    if event is InputEventMouseButton and event.pressed and car != null and not get_tree().paused:
        match event.button_index:
            MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
                var step := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
                if _walking():
                    walker.zoom(step * 0.4)
                else:
                    camera_distance_level = clampi(camera_distance_level + step, 0,
                        ChaseCamera.DISTANCE_SCALES.size() - 1)
                get_viewport().set_input_as_handled()
        return
    if not event is InputEventKey or not event.pressed or event.echo:
        return
    if appearance_editor != null and appearance_editor.visible:
        if event.physical_keycode == KEY_ESCAPE:
            get_viewport().set_input_as_handled()
            _close_appearance_editor()
        return
    if graphics_settings != null and graphics_settings.visible:
        if graphics_settings.capture_key(event):
            get_viewport().set_input_as_handled()
            return
        if event.physical_keycode == KEY_ESCAPE:
            get_viewport().set_input_as_handled()
            _close_graphics_settings()
        return
    if reference_panel != null and reference_panel.visible:
        if event.physical_keycode == KEY_ESCAPE:
            get_viewport().set_input_as_handled()
            _close_reference()
        return
    var gameplay_key := _game_key(event)
    var atlas_key: bool = gameplay_key == KEY_M or (graphics.key("M") == KEY_M and event.keycode == KEY_M)
    if _atlas_open():
        if event.ctrl_pressed and event.physical_keycode == KEY_F:
            get_viewport().set_input_as_handled()
            sector_map.focus_search()
            return
        if get_viewport().gui_get_focus_owner() is LineEdit and event.physical_keycode != KEY_ESCAPE:
            return
    if car_picker != null and car_picker.visible:
        if event.physical_keycode >= KEY_F1 and event.physical_keycode <= KEY_F4:
            get_viewport().set_input_as_handled()
            _pick_vehicle(event.physical_keycode - KEY_F1)
            return
        if event.physical_keycode == KEY_ESCAPE or gameplay_key == KEY_B:
            get_viewport().set_input_as_handled()
            _cancel_car_picker()
            return
        if atlas_key:
            _cancel_car_picker()
    if atlas_key:
        get_viewport().set_input_as_handled()
        _toggle_atlas()
    elif event.physical_keycode == KEY_ESCAPE and pause_overlay != null:
        get_viewport().set_input_as_handled()
        if _atlas_open():
            _toggle_atlas()
        elif _home_active:
            _leave_home()
        else:
            _set_paused(not get_tree().paused)
    elif gameplay_key == KEY_B and car_picker != null and not _atlas_open() and not _home_active and not _walking():
        get_viewport().set_input_as_handled()
        _open_car_picker()
    elif not get_tree().paused:
        _viewer_input(event)

func _atlas_open() -> bool:
    return sector_map != null and sector_map.visible

func _toggle_atlas() -> void:
    if _atlas_open():
        sector_map.hide()
        if interactive:
            get_tree().paused = atlas_return_to_pause
            pause_overlay.visible = atlas_return_to_pause
            if atlas_return_to_pause:
                _show_menu_root(_map_before_focus)
        _update_minimap_visibility()
        _update_mouse_capture()
        return
    _open_atlas(_home_active)

func _open_atlas(global_map: bool) -> void:
    var was_open := _atlas_open()
    _load_catalog()
    var live := world_catalog.find(active_route_id)
    var allow_local := interactive and car != null and live != null
    var local := allow_local and not global_map
    if sector_map != null and sector_map.teleport_map != local:
        sector_map.hide()
    sector_map = _local_atlas if local else _global_atlas
    if sector_map == null:
        sector_map = EarthAtlas.new()
        sector_map.catalog = world_catalog
        sector_map.live_route = live
        sector_map.live_waypoints = list_drive_destinations()
        sector_map.teleport_map = local
        sector_map.can_switch_view = allow_local
        sector_map.close_hint = "Esc / " + OS.get_keycode_string(graphics.key("M"))
        sector_map.destination_requested.connect(_jump_from_pause)
        sector_map.close_requested.connect(_toggle_atlas)
        sector_map.view_requested.connect(_open_atlas)
        sector_map.hide()
        hud_ui.add_child(sector_map)
        sector_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        sector_map.visibility_changed.connect(_update_minimap_visibility)
        if local:
            _local_atlas = sector_map
        else:
            _global_atlas = sector_map
    sector_map.set_close_hint("Esc / " + OS.get_keycode_string(graphics.key("M")))
    if interactive:
        if not was_open:
            atlas_return_to_pause = pause_overlay.visible
            _map_before_focus = get_viewport().gui_get_focus_owner()
        pause_overlay.hide()
        get_tree().paused = true
        walk_toggle_requested = false
        walk_jump_requested = false
    sector_map.show()
    sector_map.focus_default()
    _update_atlas_position()
    if not was_open and not global_map:
        sector_map.focus_player.call_deferred()
    UI.enter(sector_map, graphics.reduce_motion)
    _update_minimap_visibility()
    _update_mouse_capture()

func _update_minimap_visibility() -> void:
    var show_hud := not get_tree().paused and not _atlas_open()
    if minimap != null:
        minimap.visible = graphics.show_minimap and show_hud
        _update_minimap()
    if fps_label != null:
        fps_label.visible = show_hud and graphics.show_fps

func _update_atlas_position() -> void:
    var route_entry := sector_map.live_route
    if route_entry == null:
        return
    var local := _point(station)
    var direction := (_point(station + 3.0) - _point(station - 3.0)).slide(Vector3.UP).normalized()
    var speed_kmh := 0.0
    if _walking():
        local = walker.global_position
        direction = walker.heading
        speed_kmh = walker.get_real_velocity().slide(Vector3.UP).length() * 3.6
    elif car != null:
        var pose := car.spawn if car.reset_pending else car.global_transform
        local = pose.origin
        local.y -= car.profile.center_of_mass_height_m
        var velocity := car.linear_velocity.slide(Vector3.UP) if not car.reset_pending else Vector3.ZERO
        speed_kmh = velocity.length() * 3.6
        direction = velocity.normalized() if speed_kmh >= 2.2 else (-pose.basis.z).slide(Vector3.UP).normalized()
    sector_map.set_player(route_entry.local_to_geo(local), route_entry.local_to_geo(local + direction * 75.0), speed_kmh)

func _game_key(event: InputEventKey) -> Key:
    for action: String in Graphics.BINDABLE:
        if event.physical_keycode == graphics.key(action):
            return Graphics.BINDABLE[action]
    return KEY_NONE if event.physical_keycode in Graphics.BINDABLE.values() else event.physical_keycode

func _viewer_input(event: InputEventKey) -> void:
    if _atlas_open():
        return
    var key := _game_key(event)
    match key:
        KEY_F:
            if car != null:
                walk_toggle_requested = true
        KEY_SPACE:
            if _walking():
                walk_jump_requested = true
        KEY_F1, KEY_F2, KEY_F3, KEY_F4:
            if car != null:
                _switch_cad_vehicle(key - KEY_F1)
        KEY_Y:
            if not pothole_preview:
                weather.next_season()
        KEY_T:
            _advance_time(event.shift_pressed)
        KEY_R:
            _recover_nearby()
        KEY_V:
            _change_view(event.shift_pressed)
        KEY_C:
            _change_distance(event.shift_pressed)
        KEY_P:
            _toggle_inspection()
    if car == null:
        _position_camera(0.0)
    _update_minimap()

func _advance_time(jump_phase: bool) -> void:
    if jump_phase:
        day_clock.next_solar_phase(sector_latitude)
    else:
        day_clock.set_hour(day_clock.hour + 0.25)
    var at := nearest_station_m if nearest_station_m >= 0.0 else start_station
    weather.set_mode(weather.mode, at, _actor_position().y + elevation_origin)
    _apply_weather()
    _update_daylight()
    if time_label != null:
        _update_calendar_label()

func _change_view(reverse: bool) -> void:
    if car != null and not _walking():
        cad_view = posmod(cad_view + (-1 if reverse else 1), ChaseCamera.View.size())
        inspection_camera = false
        chase_camera.reset_orbit()
        _preview_camera_change()

func _change_distance(reverse: bool) -> void:
    if _walking():
        walker.zoom(-0.4 if reverse else 0.4)
    else:
        camera_distance_level = posmod(camera_distance_level + (-1 if reverse else 1), ChaseCamera.DISTANCE_SCALES.size())
    _preview_camera_change()

func _toggle_inspection() -> void:
    if pothole_preview:
        inspection_camera = not inspection_camera
        camera_snap = true
        _preview_camera_change()

func _preview_camera_change() -> void:
    if get_tree().paused and not _home_active:
        camera_snap = true
        _position_camera(0.0)
        _update_lake_reflection()
        _update_camera_label()

func _update_camera_label() -> void:
    if _camera_status == null:
        return
    if inspection_camera:
        _camera_status.text = "Vedere de inspecție"
    elif _walking():
        _camera_status.text = "Cameră pe jos"
    else:
        var view := ["Urmărire", "Față laterală", "Spate lateral", "Capotă"]
        var distance := ["Aproape", "Medie", "Departe"]
        _camera_status.text = "%s  ·  Distanță %s" % [view[cad_view], distance[camera_distance_level].to_lower()]

func _update_minimap() -> void:
    if minimap == null or not minimap.visible:
        return
    if _walking():
        minimap.update_pedestrian(walker.global_position, walker.heading,
            walker.get_real_velocity().slide(Vector3.UP).length() * 3.6)
        return
    if car != null:
        var pose := _minimap_pose()
        var speed_kmh := Vector2(car.linear_velocity.x, car.linear_velocity.z).length() * 3.6
        minimap.update_vehicle(pose.origin, -pose.basis.z, speed_kmh, car.powertrain.gear)
        return
    var here := _point(station)
    minimap.update_vehicle(here, _point(station + 3.0) - here, 0.0, 0)

func _minimap_pose() -> Transform3D:
    if _walking():
        return Transform3D(Basis.looking_at(walker.heading), walker.get_global_transform_interpolated().origin)
    return car.spawn if car.reset_pending else car.get_global_transform_interpolated()

func _update_driver_inputs(dt: float) -> void:
    var locked := car.left_door_open or inspection_camera
    var velocity := car.linear_velocity
    var forward_speed := velocity.dot(-car.global_basis.z)
    var ground_speed := Vector2(velocity.x, velocity.z).length()
    auto_hold.update(_axis(graphics.key("W"), graphics.key("S")), forward_speed, ground_speed, car.grounded_wheels >= 2, locked, dt)
    if auto_hold.pedal * forward_speed < -0.65:
        throttle_ramp.reset()
        car.pedal = auto_hold.pedal
    else:
        car.pedal = throttle_ramp.update(auto_hold.pedal, keyboard_throttle_start, keyboard_throttle_rise_s, dt)
    car.brake = auto_hold.brake
    if walk_exit_wait_s > 0.0 and car.grounded_wheels >= 2 and ground_speed < WALK_EXIT_BRAKE_SPEED_MPS:
        throttle_ramp.reset()
        car.pedal = 0.0
        car.brake = maxf(car.brake, 0.40)
    var steering := 0.0 if locked else _axis(graphics.key("D"), graphics.key("A"))
    car.steering_input = steering_ramp.update(steering, keyboard_steering_start, keyboard_steering_rise_s, dt)
    car.handbrake = not locked and Input.is_physical_key_pressed(KEY_SPACE)

func _process(delta: float) -> void:
    if fps_label != null:
        fps_label.visible = graphics.show_fps and not get_tree().paused and not restoring_session
        if fps_label.visible:
            fps_update_s -= delta
            if fps_update_s <= 0.0:
                fps_label.text = "%d FPS" % Engine.get_frames_per_second()
                fps_update_s = 0.25
    if get_tree().paused or restoring_session:
        if _home_active and not graphics.reduce_motion and not _atlas_open():
            _home_camera_elapsed += delta
            var sweep := sin(_home_camera_elapsed * 0.14)
            camera.global_transform = _home_camera.translated(_home_camera.basis.x * sweep * 1.5)
            camera.rotate_y(sweep * 0.024)
            _update_lake_reflection()
        metrics_last_frame_us = 0
        return
    if render_metrics and car != null:
        _log_render_metrics()
    if interactive and not _atlas_open():
        _advance_weather(delta)
        _update_daylight()
    if session_enabled and graphics.autosave:
        autosave_remaining -= delta
        if autosave_remaining <= 0.0:
            autosave_remaining = 5.0
            _save_drive()
    if car != null and not drive_test:
        var walking := _walking()
        _update_contact_tiles(_actor_position())
        if not car.reset_pending:
            _position_camera(delta)
            if landmarks != null:
                var swimming := walking and walker.is_swimming()
                var strength := walker.swim_wake() if swimming else 0.0
                landmarks.update_swimmer(walker.get_global_transform_interpolated().origin if swimming else Vector3.ZERO, strength)
            _update_lake_reflection()
            _update_contact_shadows()
            if wheel_effects != null:
                wheel_effects.update(null if walking else car, weather.wind * weather_exposure, weather.daylight, delta)
            _sync_precipitation()
        elif wheel_effects != null:
            wheel_effects.reset_contacts()
        if minimap != null and minimap.visible:
            var pose := _minimap_pose()
            minimap.set_pose(pose.origin, -pose.basis.z)
        progress_refresh_s -= delta
        if progress_refresh_s <= 0.0 and not car.reset_pending:
            nearest_station_m = route_progress.project_station(_actor_position())
            if not walking:
                _remember_road_pose()
            detail_frustum = camera.get_frustum()
            if balea_forest != null:
                var travel := walker.velocity if walking else car.linear_velocity
                balea_forest.update_near(camera.global_position, -camera.global_basis.z, detail_frustum, travel)
            _update_headlights()
            if scan_outcrops != null:
                scan_outcrops.update_near(nearest_station_m, _point, maximum_station, _near_tunnel, detail_frustum)
            _update_minimap()
            progress_refresh_s = 0.10
        if not car.reset_pending:
            _update_roadside_plants(nearest_station_m)
        return
    if interactive and minimap != null and not _atlas_open():
        var direction := float(Input.is_physical_key_pressed(graphics.key("W")) or Input.is_physical_key_pressed(KEY_UP)) \
            - float(Input.is_physical_key_pressed(graphics.key("S")) or Input.is_physical_key_pressed(KEY_DOWN))
        if direction != 0.0:
            var speed := 52.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 21.0
            inspection_camera = false
            station = clampf(station + direction * speed * delta, minimum_station, maximum_station)
            _position_camera(0.0)
            _update_minimap()

func _log_render_metrics() -> void:
    var now := Time.get_ticks_usec()
    var elapsed_us := now - metrics_last_frame_us if metrics_last_frame_us != 0 else 0
    metrics_last_frame_us = now
    var view := get_viewport()
    var rid := view.get_viewport_rid()
    var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(rid)
    if gpu_ms <= 0.0 or elapsed_us <= 0:
        return
    metrics_elapsed += float(elapsed_us) * 0.000001
    metrics_gpu_total += gpu_ms
    metrics_cpu_total += RenderingServer.viewport_get_measured_render_time_cpu(rid)
    metrics_frames.append(float(elapsed_us) * 0.001)
    if metrics_elapsed < 3.0:
        return
    var output_size := get_window().size
    var samples := metrics_frames.size()
    metrics_frames.sort()
    var frame_p95 := metrics_frames[ceili(samples * 0.95) - 1]
    var primitive_count := Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
    var solar_shadows := sector_sun.visible and sector_sun.shadow_enabled and sector_sun.shadow_opacity > 0.001
    print(("Render: km=%.3f time=%s solar_shadows=%s mode=%d scale=%.2f window=%dx%d cpu_render=%.2f ms "
        + "gpu=%.2f ms frame=%.2f ms p95=%.2f ms draws=%d primitives=%d visible_primitives=%d shadow_primitives=%d SSR=%s/%d") %
        [maxf(0.0, nearest_station_m) * 0.001, day_clock.clock_text(), solar_shadows,
        graphics.mode, view.scaling_3d_scale, int(output_size.x), int(output_size.y),
        metrics_cpu_total / samples, metrics_gpu_total / samples, 1000.0 * metrics_elapsed / samples, frame_p95,
        RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
        RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
        view.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, primitive_count),
        view.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, primitive_count),
        sector_environment.ssr_enabled, sector_environment.ssr_max_steps])
    metrics_elapsed = 0.0
    metrics_cpu_total = 0.0
    metrics_gpu_total = 0.0
    metrics_frames.clear()

func _axis(positive: Key, negative: Key) -> float:
    return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))

func _near_tunnel(distance_m: float) -> bool:
    if distance_m < 0.0:
        return false
    for span in registered_sector.tunnels:
        if distance_m >= span.x - 15.0 and distance_m <= span.y + 10.0:
            return true
    return false

func _automated_drive() -> void:
    drive_ticks += 1
    var speed := Vector2(car.linear_velocity.x,car.linear_velocity.z).length()
    drive_peak = maxf(drive_peak,speed)
    drive_peak_gear = maxi(drive_peak_gear,car.powertrain.gear)
    drive_contacts = maxi(drive_contacts,car.grounded_wheels)
    for wheel in car.wheels:
        drive_puddle = drive_puddle or wheel.wet_contact
    if drive_ticks < 100:
        car.brake = 1.0
    elif drive_ticks < 740:
        car.brake = 0.0
        car.pedal = 1.0
        while drive_along_index+1<route.size() and car.global_position.distance_squared_to(route[drive_along_index+1]) < car.global_position.distance_squared_to(route[drive_along_index]):
            drive_along_index += 1
        var target_station := stations[drive_along_index] + 8.0
        var tangent := (_point(target_station+3.0)-_point(target_station-3.0)).normalized()
        var target := _point(target_station)+tangent.cross(Vector3.UP).normalized()*drive_lane_offset
        var local := car.to_local(target)
        car.steering_input = clampf(atan2(local.x,-local.z)*2.1,-.38,.38)
    elif drive_ticks < 790:
        if drive_ticks == 740:
            drive_steer_origin = car.global_transform.basis.z
        car.steering_input = -0.28
        car.pedal = 0.0
        car.brake = 0.35
        drive_steer_excursion = maxf(drive_steer_excursion,
            car.global_transform.basis.z.angle_to(drive_steer_origin))
    elif drive_ticks < 1350:
        car.steering_input = 0.0
        car.pedal = 0.0
        car.brake = 1.0
    elif drive_ticks < 1620:
        if drive_ticks == 1350:
            drive_stop_speed = speed
        car.brake = 0.0
        car.pedal = -0.75
        if car.powertrain.gear < 0:
            drive_reverse_peak = maxf(drive_reverse_peak,car.linear_velocity.dot(car.global_transform.basis.z))
    else:
        car.pedal = 0.0
        car.brake = 1.0
    if drive_ticks == 1850:
        var traveled := (car.global_position-drive_start).dot(drive_heading)
        print("Drive test: %.1f m, peak %.1f km/h, gear %d, contacts %d/4, puddle %s, steering %.3f, stopped %.2f km/h, reverse %.1f km/h." % [
            traveled,drive_peak*3.6,drive_peak_gear,drive_contacts,drive_puddle,
            drive_steer_excursion,drive_stop_speed*3.6,drive_reverse_peak*3.6])
        get_tree().quit(0 if traveled>10.0 and drive_peak>6.0 and drive_peak_gear>=2 and
            drive_contacts==4 and (car.wetness==0.0 or drive_puddle) and
            drive_steer_excursion>0.035 and drive_stop_speed<0.22 and drive_reverse_peak>1.0 and speed<0.22 else 1)

func _model(parent: Node3D, file: String) -> MeshInstance3D:
    var model := MeshInstance3D.new()
    model.mesh = load(data_dir + file)
    parent.add_child(model)
    return model

func _load_corridor_render(parent: Node3D, file: String, requested: bool) -> void:
    var pack: PackedScene
    if requested:
        if _loading_label != null:
            var progress := []
            while ResourceLoader.load_threaded_get_status(file, progress) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
                _loading_label.text = "Se încarcă terenul… %d%%" % roundi(100.0 * float(progress[0]))
                await get_tree().process_frame
            _loading_label.text = "Se pregătește traseul…"
        pack = ResourceLoader.load_threaded_get(file) as PackedScene
    elif ResourceLoader.exists(file):
        pack = load(file) as PackedScene
    if pack == null:
        return
    var layout := pack.instantiate() as Node3D
    if layout == null:
        return
    if layout.get_meta(&"version", 0) != 1:
        layout.free()
        return
    for kind in ["terrain", "landscape", "verges", "road", "markings"]:
        if not layout.has_node(kind):
            layout.free()
            return
    if layout.has_meta(&"terrain_color_masks") and not VisualStream.files_present(layout):
        layout.free()
        return
    chunks = layout
    contact_tiles = CorridorContactTiles.new(layout.get_node("terrain").get_meta(&"cell_size_m", CorridorContactTiles.CELL_M))
    parent.add_child(chunks)

func _apply_chunks(kind: String, material: Material, source: MeshInstance3D, shadows: bool = true,
        limit_m: float = 0.0) -> void:
    # These layers add pixels but contribute little to the probe cache.
    var receives_only := kind == "markings" or kind == "landscape"
    if chunks == null:
        if source != null:
            source.material_override = material
            if receives_only:
                source.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
            if not shadows:
                source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        return
    for part: MeshInstance3D in chunks.get_node(kind).get_children():
        part.material_override = material
        if receives_only:
            part.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
        if not shadows:
            part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        part.visibility_range_end = limit_m
        part.visibility_range_end_margin = 70.0 if limit_m > 0.0 else 0.0

func _collision_chunks(kind: String, layer: int, surface: int) -> void:
    if contact_tiles != null:
        contact_tiles.register(chunks.get_node(kind), layer, surface)

func _update_contact_tiles(position: Vector3) -> void:
    var velocity := Vector3.ZERO
    if car != null and not car.freeze and car.global_position.distance_squared_to(position) < 16.0:
        velocity = car.linear_velocity
    if contact_tiles != null:
        contact_tiles.update(position, _collision_for, velocity)
    if landscape_contacts != null:
        landscape_contacts.update(position, _collision_for, velocity)
