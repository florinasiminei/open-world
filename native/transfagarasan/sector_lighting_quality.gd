extends RefCounted

const Profile := preload("res://graphics_profile.gd")

static func apply_indirect(sector_environment: Environment, graphics: Profile, advanced: bool, native: bool, fast: bool) -> void:
    if advanced:
        RenderingServer.gi_set_use_half_resolution(true)
        RenderingServer.environment_set_sdfgi_frames_to_update_light(
            RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_4_FRAMES if native else
            (RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_16_FRAMES if fast else
                RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_8_FRAMES))
        var ssil_quality := RenderingServer.ENV_SSIL_QUALITY_MEDIUM if native else RenderingServer.ENV_SSIL_QUALITY_LOW
        RenderingServer.environment_set_ssil_quality(ssil_quality, true, 0.5,
            4 if native else (1 if fast else 2), 50.0 if native else 34.0, 300.0 if native else (90.0 if fast else 155.0))
        if graphics.weather_ambient_occlusion:
            var ssao_quality := RenderingServer.ENV_SSAO_QUALITY_LOW if fast else RenderingServer.ENV_SSAO_QUALITY_MEDIUM
            RenderingServer.environment_set_ssao_quality(ssao_quality, true, 0.5, 1 if fast else 2, 45.0, 230.0)
    sector_environment.ssil_radius = 2.30 if fast else 2.85
    sector_environment.ssil_intensity = 0.27 if fast else 0.32
    sector_environment.sdfgi_cascades = 4 if native else (1 if fast else 2)
    sector_environment.sdfgi_min_cell_size = 0.65 if native else (1.20 if fast else 0.90)
    sector_environment.sdfgi_use_occlusion = true
    sector_environment.sdfgi_read_sky_light = true
    sector_environment.sdfgi_energy = 0.54
    sector_environment.ssil_enabled = advanced and graphics.screen_bounce
    sector_environment.sdfgi_enabled = advanced and graphics.indirect_light

static func apply_shadows(sector_sun: DirectionalLight3D, graphics: Profile, native: bool, fast: bool, terrain_horizon: bool) -> void:
    RenderingServer.directional_shadow_atlas_set_size(4096, false)
    RenderingServer.directional_soft_shadow_filter_set_quality(
        RenderingServer.SHADOW_QUALITY_SOFT_HIGH if native and not terrain_horizon
        else RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
    var shadow_distance := graphics.shadow_distance_m if native else (150.0 if fast else 230.0)
    if terrain_horizon and native:
        shadow_distance = minf(shadow_distance, 260.0)
    sector_sun.directional_shadow_max_distance = graphics.shadow_override_m if graphics.shadow_override_m > 0.0 else shadow_distance
    sector_sun.shadow_enabled = graphics.sun_shadows
    # The terrain horizon supplies distant occlusion. Keep the shadow atlas
    # focused on nearby trees and objects with a single, stable projection.
    sector_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    sector_sun.directional_shadow_fade_start = 0.52
    sector_sun.shadow_bias = 0.042 if native else (0.066 if fast else 0.050)
    sector_sun.shadow_normal_bias = 0.86 if native else (1.17 if fast else 1.02)
    sector_sun.shadow_blur = 1.48 if fast else 1.68
    sector_sun.light_angular_distance = 0.0
