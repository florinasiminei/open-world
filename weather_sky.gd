extends RefCounted

const ShaderSource := preload("res://weather_sky.gdshader")

static func create() -> Sky:
    var noise := FastNoiseLite.new()
    noise.seed = 537491
    noise.frequency = 0.021
    noise.fractal_octaves = 5
    noise.fractal_gain = 0.53
    var cloud_texture := NoiseTexture2D.new()
    cloud_texture.width = 512
    cloud_texture.height = 512
    cloud_texture.seamless = true
    cloud_texture.generate_mipmaps = true
    cloud_texture.noise = noise
    var material := ShaderMaterial.new()
    material.shader = ShaderSource
    material.set_shader_parameter("clouds", cloud_texture)
    var sky := Sky.new()
    sky.sky_material = material
    sky.radiance_size = Sky.RADIANCE_SIZE_128
    sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
    return sky
