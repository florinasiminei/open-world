extends Node

const Terrain := preload("res://native/transfagarasan/lake_reflection_terrain.gdshader")
const TreeSource := preload("res://native/transfagarasan/balea_forest.gd")
const MirroredForest := preload("res://native/transfagarasan/balea_lake_reflection_forest.gd")
const MAX_RANGE_M := 6000.0
const VISIBLE_DISTANCE_M := 640.0
const CAPTURE_OVERSCAN := 1.42

var _landmarks: Node3D
var _chunks: Node3D
var _source_sky: Sky
var _land_cover: RefCounted
var _source_forest: TreeSource
var _forest: MirroredForest
var _viewport: SubViewport
var _camera: Camera3D
var _terrain_material: ShaderMaterial
var _streamed_proxies: Dictionary[MeshInstance3D, MeshInstance3D] = {}
var _water_level := INF
var _active := false
var _weight := 0.0
var _last_update_ms := 0
var _high_resolution := false
var update_count := 0

func is_active() -> bool:
    return _active

func capture_viewport() -> SubViewport:
    return _viewport if _active else null

var _terrain_horizon := false

func configure(lakes: Node3D, chunks: Node3D, sky: Sky, land_cover: RefCounted, forest: TreeSource,
        terrain_horizon := false) -> void:
    _terrain_horizon = terrain_horizon
    _landmarks = lakes
    _chunks = chunks
    _source_sky = sky
    _land_cover = land_cover
    _source_forest = forest

func update(source: Camera3D, enabled: bool, output_size: Vector2i, native: bool, sun: Vector3,
        haze: Color, storm: float, snow_line: float, season_phase: float) -> void:
    if not enabled or source.projection != Camera3D.PROJECTION_PERSPECTIVE:
        _stop()
        return
    var radius := VISIBLE_DISTANCE_M + (95.0 if _active else 0.0)
    var pose := source.get_camera_transform()
    var distance_m: float = _landmarks.lake_distance(pose.origin, radius)
    if not is_finite(distance_m):
        _stop()
        return
    var level: float = _landmarks.visible_lake_height(source, radius)
    if not is_finite(level):
        # Keep the mirror warm during a short pan away from the lake, but
        # continue updating its pose so the next visible frame is current.
        if not _active or pose.origin.y < _water_level - 0.1:
            _stop()
            return
        level = _water_level
    if _viewport == null:
        _create_viewport()
    for terrain in _streamed_proxies:
        var proxy := _streamed_proxies[terrain]
        if proxy.mesh != terrain.mesh:
            proxy.mesh = terrain.mesh

    var high_threshold := 250.0 if _high_resolution else 175.0
    _high_resolution = distance_m < high_threshold
    var view_width := (896 if native else 576) if _high_resolution else (576 if native else 416)
    var size := Vector2i(view_width, maxi(64, roundi(float(view_width) * output_size.y / maxi(1, output_size.x))))
    if _viewport.size != size:
        _viewport.size = size
    var mirror := Vector3(1.0, -1.0, 1.0)
    var mirrored := pose.origin * mirror + Vector3.UP * 2.0 * level
    _camera.global_transform = Transform3D(Basis(pose.basis.x * mirror,
        -pose.basis.y * mirror, pose.basis.z * mirror), mirrored)
    _camera.keep_aspect = source.keep_aspect
    _camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(source.fov * 0.5)) * CAPTURE_OVERSCAN))
    var projection := _camera.get_camera_projection() * Projection(_camera.get_camera_transform().affine_inverse())
    var haze_rgb := Vector3(haze.r, haze.g, haze.b)
    _terrain_material.set_shader_parameter("water_level", level)
    _terrain_material.set_shader_parameter("sunlight", sun)
    _terrain_material.set_shader_parameter("haze_color", haze_rgb)
    _terrain_material.set_shader_parameter("storm", storm)
    _terrain_material.set_shader_parameter("snow_line", snow_line)
    _terrain_material.set_shader_parameter("season_phase", season_phase)
    if _forest != null:
        _forest.update_view(pose, level, season_phase, sun, haze_rgb, storm, snow_line)

    # The child viewport renders before its parent. Publish the projection
    # before drawing so the water samples this frame's mirrored camera.
    var now := Time.get_ticks_msec()
    var delta := clampf((now - _last_update_ms) * 0.001, 0.0, 0.06)
    if level != _water_level:
        _weight = 0.0
    _weight = move_toward(_weight, 1.0, delta * 4.5)
    _last_update_ms = now
    var distance_weight := 1.0 - smoothstep(410.0, VISIBLE_DISTANCE_M, distance_m)
    _landmarks.set_lake_reflection(level, _viewport.get_texture(), projection, _weight * distance_weight)
    _viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
    _water_level = level
    _active = true
    update_count += 1

func _stop() -> void:
    if _active:
        _active = false
        _water_level = INF
        _weight = 0.0
        _viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
        _landmarks.clear_lake_reflection()
        for proxy in _streamed_proxies.values():
            proxy.mesh = null

func _create_viewport() -> void:
    var environment := Environment.new()
    environment.sky = _source_sky
    environment.background_mode = Environment.BG_SKY
    environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
    _viewport = SubViewport.new()
    _viewport.name = "LakeReflection"
    _viewport.own_world_3d = true
    _viewport.use_hdr_2d = true
    _viewport.msaa_3d = Viewport.MSAA_2X
    _viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
    add_child(_viewport)
    _camera = Camera3D.new()
    _camera.near = 0.10
    _camera.far = MAX_RANGE_M
    _camera.environment = environment
    _camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    _viewport.add_child(_camera)
    _camera.make_current()

    _terrain_material = ShaderMaterial.new()
    _terrain_material.shader = Terrain
    if _land_cover != null:
        _land_cover.apply(_terrain_material)
    if _source_forest != null:
        if _terrain_horizon:
            _source_forest.apply_horizon(_terrain_material)
        _forest = MirroredForest.new()
        _forest.configure(_source_forest)
        _viewport.add_child(_forest)
    var regions: Array[Rect2] = _landmarks.lake_reflection_regions(MAX_RANGE_M)
    for group in ["terrain", "landscape"]:
        for source: MeshInstance3D in _chunks.get_node(group).get_children():
            var streamed := source.has_meta(&"sector_path")
            var bounds := source.global_transform * (source.custom_aabb if streamed else source.get_aabb())
            var area := Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))
            for region in regions:
                if area.intersects(region):
                    var proxy := MeshInstance3D.new()
                    proxy.mesh = source.mesh
                    proxy.transform = source.global_transform
                    proxy.material_override = _terrain_material
                    proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                    proxy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
                    _viewport.add_child(proxy)
                    if streamed:
                        _streamed_proxies[source] = proxy
                    break
    _landmarks.add_reflection_details(_viewport, _terrain_material)
