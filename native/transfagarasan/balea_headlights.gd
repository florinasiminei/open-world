extends Node3D

const Car := preload("res://native/transfagarasan/balea_car.gd")
static var _beam_pattern: ImageTexture

func setup(vehicle: Car) -> void:
    var modern := RenderingServer.get_current_rendering_method() == "forward_plus"
    if modern and _beam_pattern == null:
        _beam_pattern = _build_pattern()
    var front_z: float = -vehicle.profile.wheelbase_m * 0.5 - 0.62
    for child in vehicle.get_children():
        var collision := child as CollisionShape3D
        if collision != null and collision.shape is BoxShape3D:
            var hull := collision.shape as BoxShape3D
            front_z = minf(front_z, collision.position.z - hull.size.z * 0.5 - 0.24)
            break
    var spacing: float = vehicle.profile.front_track_m * 0.34
    var height: float = clampf(0.71 - vehicle.profile.center_of_mass_height_m, -0.035, 0.22)
    for side in [-1.0, 1.0]:
        var lamp := SpotLight3D.new()
        lamp.light_color = Color("#fff1da")
        lamp.light_energy = 11.6 if modern else 6.2
        lamp.light_bake_mode = Light3D.BAKE_DISABLED
        lamp.light_specular = 0.56
        lamp.light_volumetric_fog_energy = 0.24
        lamp.spot_range = 126.0
        lamp.spot_attenuation = 0.84
        lamp.spot_angle = 33.0
        lamp.spot_angle_attenuation = 1.10
        lamp.shadow_enabled = modern
        lamp.shadow_bias = 0.035
        lamp.shadow_normal_bias = 0.56
        lamp.shadow_blur = 1.15
        if modern:
            lamp.light_projector = _beam_pattern
        lamp.position = Vector3(float(side) * spacing, height, front_z)
        lamp.rotation_degrees = Vector3(-1.65, -float(side) * 2.4, 0.0)
        add_child(lamp)

func _build_pattern() -> ImageTexture:
    const SIZE := 96
    var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
    for y in range(SIZE):
        for x in range(SIZE):
            var u := (float(x) + 0.5) * 2.0 / SIZE - 1.0
            var v := (float(y) + 0.5) * 2.0 / SIZE - 1.0
            # The right-hand shoulder gets a wider and slightly higher beam.
            var shoulder := smoothstep(-0.02, 0.66, u)
            var cutoff := smoothstep(-0.08 - shoulder * 0.15, 0.025 - shoulder * 0.15, v)
            var spread := 1.0 - smoothstep(0.40, 0.99, absf(u))
            var hotspot := exp(-6.5 * (u * u + (v - 0.13) * (v - 0.13) * 3.2))
            var falloff := 1.0 - smoothstep(0.58, 0.98, v)
            var value := cutoff * spread * falloff * (0.25 + 0.62 * hotspot + 0.13 * shoulder)
            image.set_pixel(x, y, Color(value, value, value, 1.0))
    return ImageTexture.create_from_image(image)
