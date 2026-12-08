extends RefCounted

const PANORAMA := "res://character/player/studio_small_03_1k.hdr"
static var _sky: Sky

static func create_environment() -> Environment:
    if _sky == null:
        var panorama := PanoramaSkyMaterial.new()
        var texture := load(PANORAMA) as Texture2D if ResourceLoader.exists(PANORAMA) else null
        if texture == null:
            var image := Image.load_from_file(ProjectSettings.globalize_path(PANORAMA))
            if image != null and not image.is_empty():
                texture = ImageTexture.create_from_image(image)
        if texture != null:
            panorama.panorama = texture
            panorama.energy_multiplier = 0.62
            _sky = Sky.new()
            _sky.radiance_size = Sky.RADIANCE_SIZE_128
            _sky.sky_material = panorama
    var environment := Environment.new()
    environment.sky = _sky
    environment.background_mode = Environment.BG_COLOR
    environment.background_color = Color("#28323b")
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY if _sky else Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color = Color("#dfebf7")
    environment.ambient_light_energy = 0.46
    environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    environment.tonemap_mode = Environment.TONE_MAPPER_AGX
    if RenderingServer.get_current_rendering_method() == "forward_plus":
        environment.ssao_enabled = true
        environment.ssao_radius = 0.23
        environment.ssao_intensity = 0.85
    return environment
