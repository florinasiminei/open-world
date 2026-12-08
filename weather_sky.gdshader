shader_type sky;

uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform vec3 sunlight = vec3(-0.49, 0.57, -0.66);
uniform vec3 moon_direction = vec3(0.0);
uniform mat3 equatorial_from_world = mat3(1.0);
uniform vec3 observer_up = vec3(0.0, 1.0, 0.0);
uniform vec3 cloud_travel = vec3(0.0);
uniform float storm : hint_range(0.0, 1.0) = 0.0;
uniform float morning_mix : hint_range(0.0, 1.0) = 0.5;
uniform bool cloud_profile = false;
uniform vec3 cloud_high = vec3(0.0);
uniform vec3 cloud_middle = vec3(0.0);
uniform vec4 cloud_low = vec4(0.0);
uniform vec2 cloud_growth = vec2(0.0);
uniform float cloud_cover = 0.0;
uniform float cloud_observer_altitude_m = 0.0;
uniform bool extra_cloud_detail = true;

float cloud_opacity(float density, float thickness) {
    return 1.0 - exp(-max(density, 0.0) * thickness);
}

vec3 twilight_cloud_light(vec3 diffuse, float density, float light_path, float sun_alignment,
        float horizon_opening, float solar_height, float raised_layer, float dawn) {
    float below_horizon = mix(-0.027, -0.069, raised_layer);
    float illumination = smoothstep(below_horizon, below_horizon + 0.045, solar_height)
        * (1.0 - smoothstep(0.055, 0.22, solar_height));
    if (illumination <= 0.0) {
        return diffuse;
    }
    float transmission = exp(-2.75 * light_path);
    float silver_lining = transmission * (1.0 - smoothstep(0.24, 0.76, density));
    float toward_sun = 0.20 + 0.60 * pow(sun_alignment, 2.4) + 0.20 * pow(sun_alignment, 12.0);
    vec3 copper = mix(vec3(1.0, 0.19, 0.065), vec3(1.0, 0.34, 0.18), dawn);
    vec3 gold = mix(vec3(1.46, 0.66, 0.24), vec3(1.37, 0.81, 0.55), dawn);
    vec3 warm = mix(copper, gold, clamp(transmission * 0.49 + silver_lining * 0.61, 0.0, 1.0));
    float strength = illumination * mix(horizon_opening, 1.0, raised_layer * 0.28) * toward_sun;
    vec3 core = mix(diffuse, diffuse * vec3(0.49, 0.52, 0.70), strength * density);
    return core + warm * strength * (0.12 + transmission * 0.46 + silver_lining * 0.42);
}

float star_field(vec3 direction) {
    vec2 grid = vec2(atan(direction.x, direction.z) / TAU, asin(clamp(direction.y, -1.0, 1.0)) / PI) * vec2(448.0, 222.0);
    vec2 cell = floor(grid);
    vec3 hash = fract(sin(vec3(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)), dot(cell, vec2(419.2, 371.9)))) * 43758.5);
    vec2 offset = fract(grid) - mix(vec2(0.17), vec2(0.83), hash.xy);
    float glow = (1.0 - smoothstep(0.031, 0.13, length(offset))) * step(0.976, hash.z);
    return glow * mix(0.22, 1.7, pow(hash.x, 3.0));
}

void sky() {
    vec3 d = normalize(EYEDIR);
    float elevation = dot(d, observer_up);
    float solar_height = dot(sunlight, observer_up);
    float daylight = smoothstep(-0.20, 0.16, solar_height);
    float twilight = smoothstep(-0.27, -0.045, solar_height) * (1.0 - smoothstep(0.055, 0.34, solar_height));
    float sun_alignment = dot(d, sunlight);
    float sun_angle = max(sun_alignment, 0.0);
    vec3 horizon = mix(vec3(0.47, 0.65, 0.81), vec3(0.32, 0.40, 0.46), storm);
    vec3 zenith = mix(vec3(0.036, 0.17, 0.42), vec3(0.16, 0.22, 0.30), storm);
    vec3 day = mix(horizon, zenith, sqrt(max(0.0, elevation)));
    day = mix(day, vec3(0.27, 0.32, 0.34), smoothstep(0.0, 0.55, -elevation));
    vec3 night = mix(vec3(0.020, 0.027, 0.055), vec3(0.004, 0.008, 0.025), smoothstep(-0.02, 0.66, elevation));
    vec3 color = mix(night, day, daylight);
    float sunset_band = 1.0 - smoothstep(0.025, 0.43, abs(elevation));
    vec3 warm_air = mix(vec3(1.48, 0.27, 0.058), vec3(1.26, 0.45, 0.22), morning_mix);
    float haze = twilight * sunset_band * mix(0.04, 0.87, pow(sun_angle, 3.8)) * (1.0 - 0.59 * storm);
    color += warm_air * haze;
    float gold_scatter = twilight * exp(-abs(elevation + 0.004) * 8.3) * pow(sun_angle, 9.0);
    color += vec3(1.14, 0.65, 0.18) * gold_scatter * (1.0 - 0.62 * storm);
    // Warm aerial scattering extends above a terrain-obscured solar disc.
    float upper_glow = smoothstep(0.015, 0.085, elevation) * (1.0 - smoothstep(0.22, 0.48, elevation));
    float warm_scatter = twilight * upper_glow * pow(sun_angle, 3.2) * (1.0 - 0.85 * storm);
    vec3 aerosol = mix(vec3(1.11, 0.31, 0.064), vec3(0.86, 0.35, 0.20), morning_mix);
    color = mix(color, color * vec3(1.0, 0.83, 0.64), warm_scatter * 0.68);
    color += aerosol * warm_scatter * 0.58;
    color += vec3(0.077, 0.13, 0.29) * twilight * smoothstep(0.08, 0.36, elevation)
        * (1.0 - 0.45 * pow(sun_angle, 3.0)) * (1.0 - storm * 0.65);
    color += vec3(0.19, 0.055, 0.22) * twilight * smoothstep(0.0, 0.15, elevation)
        * (1.0 - smoothstep(0.27, 0.66, elevation)) * (1.0 - pow(sun_angle, 5.0)) * (1.0 - 0.5 * storm);
    vec3 solar_color = mix(vec3(1.0, 0.22, 0.042), vec3(1.0, 0.91, 0.77), smoothstep(0.0, 0.39, solar_height));
    float sun_above_horizon = smoothstep(-0.012, 0.005, solar_height);
    color += solar_color * pow(sun_angle, 34.0) * (1.02 - storm * 0.66) * sun_above_horizon;
    float feather = clamp(fwidth(sun_alignment), 0.000002, 0.00003);
    float disc = smoothstep(0.9999895 - feather, 0.9999895 + feather, sun_alignment);
    color += solar_color * 15.0 * disc * sun_above_horizon * smoothstep(-0.012, 0.005, elevation) * (1.0 - storm * 0.82);

    vec3 moon = length(moon_direction) > 0.5 ? moon_direction : -sunlight;
    float moon_angle = max(dot(d, moon), 0.0);
    float moon_phase = 0.5 - 0.5 * dot(sunlight, moon);
    float moon_above = smoothstep(-0.005, 0.015, dot(moon, observer_up));
    float lunar_visibility = (1.0 - daylight) * moon_above * moon_phase;
    color += vec3(0.065, 0.098, 0.17) * pow(moon_angle, 55.0) * lunar_visibility;
    if (moon_angle > 0.99997 && elevation > 0.0) {
        vec3 offset = (d - moon * moon_angle) / 0.00452;
        float radius_sq = dot(offset, offset);
        vec3 normal = offset - moon * sqrt(max(0.0, 1.0 - radius_sq));
        float lit = smoothstep(-0.02, 0.12, dot(normal, sunlight));
        float edge = 1.0 - smoothstep(0.86, 1.12, radius_sq);
        color += vec3(0.73, 0.81, 1.0) * lit * edge * moon_above * (1.0 - 0.76 * daylight);
    }
    if (solar_height < -0.06 && elevation > 0.08 && !AT_CUBEMAP_PASS) {
        float darkness = 1.0 - smoothstep(-0.15, -0.06, solar_height);
        color += vec3(0.75, 0.82, 1.0) * star_field(normalize(equatorial_from_world * d)) * darkness * smoothstep(0.08, 0.35, elevation);
    }

    if (elevation > 0.0) {
        vec3 east = normalize(cross(abs(observer_up.x) < 0.95 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0), observer_up));
        vec3 north = cross(observer_up, east);
        vec2 plane = vec2(dot(d, east), dot(d, north)) / max(0.105, elevation + 0.16);
        vec2 drift = vec2(dot(cloud_travel, east), dot(cloud_travel, north)) * 0.00026;
        float horizon_fade = smoothstep(0.005, 0.15, elevation);
        vec2 compass = vec2(dot(d, east), dot(d, north));
        vec2 sun_plane = vec2(dot(sunlight, east), dot(sunlight, north));
        sun_plane /= max(length(sun_plane), 0.001);
        float horizon_moisture = texture(clouds, sun_plane * 0.23 + vec2(0.45, 0.26) - drift * 0.18).r;
        // A broken cloud bank can catch orange light when the solar horizon has a gap.
        float horizon_opening = mix(0.18, 1.0, 1.0 - smoothstep(0.37, 0.78, horizon_moisture));
        horizon_opening *= 1.0 - smoothstep(0.66, 0.99, storm) * 0.69;
        vec2 front_uv = compass * 0.23 + vec2(0.45, 0.26) - drift * 0.18;
        float front_a = texture(clouds, front_uv).r;
        float front_b = texture(clouds, front_uv * 1.57 + vec2(0.35, 0.18)).r;
        float active_cover = cloud_profile ? cloud_cover : storm;
        float growth = 0.066 * sin(cloud_growth.x + front_a * 8.4)
            + 0.032 * sin(cloud_growth.y - front_b * 11.0);
        float air_mass = mix(front_a, front_b, 0.27) + growth;
        float limit = mix(0.72, 0.34, active_cover);
        float front = smoothstep(limit - 0.08, limit + 0.10, air_mass);
        float local_storm = clamp(storm * mix(0.15, 1.15, front) + front * 0.22, 0.0, 1.0);

        // The bands use separate drift and projected height above the observer.
        vec3 upper = cloud_profile ? cloud_high : vec3(0.47 * (1.0 - storm), 0.16, storm * 0.46);
        vec3 middle = cloud_profile ? cloud_middle : vec3(0.32, storm * 0.66, storm * storm * 0.73);
        vec4 lower = cloud_profile ? cloud_low : vec4(storm * 0.47, 0.22 * storm, 0.65 * (1.0 - storm), storm * storm);
        upper *= mix(0.30, 1.0, front);
        middle *= mix(0.14, 1.0, front);
        lower *= mix(0.05, 1.0, front);
        float relative_high = max(0.58, (8200.0 - cloud_observer_altitude_m) / 8200.0);
        float relative_middle = max(0.31, (4100.0 - cloud_observer_altitude_m) / 4100.0);
        float relative_low = max(0.25, (1850.0 - cloud_observer_altitude_m) / 1850.0);
        float low_fade = mix(horizon_fade, smoothstep(0.008, 0.08, elevation), 1.0 - relative_low);
        vec2 upper_plane = vec2(0.8 * plane.x + 0.6 * plane.y, -0.6 * plane.x + 0.8 * plane.y);
        vec2 angular_uv = vec2(dot(compass, vec2(1.78, -0.65)),
            log(1.0 + elevation * 7.0) * 2.6 + compass.y * 0.34);
        float horizon_layer = (1.0 - smoothstep(0.13, 0.52, elevation)) * 0.78;
        vec2 upper_uv = mix(upper_plane * relative_high, angular_uv, horizon_layer)
            + vec2(0.52, 0.17) - drift * vec2(-0.26, 0.39);
        // Cirrus filaments, cirrocumulus ripples and the thin cirrostratus veil.
        float filaments = texture(clouds, upper_uv * vec2(0.07, 0.48)).r;
        float cirrus = smoothstep(0.42, 0.76, filaments) * upper.x * mix(0.24, 1.0, front_b);
        float cirrocumulus = 0.0;
        if (upper.y > 0.02) {
            float grains = texture(clouds, upper_uv * vec2(0.92, 1.39) + vec2(0.71, 0.31)).r;
            float silk = 0.5 + 0.5 * sin(upper_uv.y * 24.0 + front_a * 4.5);
            cirrocumulus = smoothstep(0.49, 0.77, grains * 0.80 + 0.20 * silk) * upper.y * front_b;
        }
        float cirrostratus = smoothstep(0.29, 0.78, front_a) * upper.z;
        float veil = cloud_opacity(cirrus * 0.46 + cirrocumulus * 0.61 + cirrostratus * 0.34, 1.0) * horizon_fade;
        vec3 icy = mix(vec3(0.67, 0.75, 0.91), vec3(1.26, 0.45, 0.27), twilight * (0.34 + 0.43 * sun_angle));
        color = mix(color, mix(vec3(0.018, 0.025, 0.05), icy, daylight), veil);
        float halo_offset = (sun_angle - 0.92718) / 0.0105;
        float halo = exp(-halo_offset * halo_offset);
        color += icy * (0.105 * halo * cirrostratus * horizon_fade * daylight * sun_above_horizon);

        // Altocumulus patches sit over diffuse altostratus and nimbostratus.
        if (dot(middle, vec3(1.0)) > 0.025) {
            vec2 middle_uv = plane * relative_middle * 0.33 + vec2(0.37, 0.83) - drift * vec2(0.51, 0.62);
            // Far sheets span azimuth as well as depth. The angular projection
            // softens the radial streaks of plane projection near the horizon.
            vec2 sheet_uv = angular_uv * vec2(0.21, 0.30);
            sheet_uv += vec2(0.37, 0.83) - drift * vec2(0.51, 0.62);
            middle_uv = mix(middle_uv, sheet_uv, horizon_layer);
            float deck = texture(clouds, middle_uv * 0.63).r;
            float patches = texture(clouds, middle_uv * 1.80 + vec2(0.30, 0.14)).r;
            float altocumulus = smoothstep(0.44, 0.71, patches * 0.77 + deck * 0.23) * middle.x * front_b;
            float altostratus = smoothstep(0.29, 0.71, deck * 0.74 + front_a * 0.26) * middle.y;
            float nimbostratus = smoothstep(0.21, 0.64, deck * 0.58 + front_a * 0.42) * middle.z;
            vec3 deck_light = mix(vec3(0.48, 0.56, 0.69), vec3(0.82, 0.86, 0.91), pow(sun_angle, 5.0) * 0.65);
            deck_light = twilight_cloud_light(mix(vec3(0.024, 0.032, 0.054), deck_light, daylight),
                deck, deck * 0.72, sun_angle, horizon_opening, solar_height, 0.75, morning_mix);
            float warmed_base = twilight * pow(sun_angle, 3.2) * mix(0.25, 1.0, horizon_opening)
                * (1.0 - smoothstep(0.20, 0.72, storm)) * (0.32 + 0.68 * (1.0 - deck));
            deck_light += mix(vec3(1.33, 0.23, 0.057), vec3(1.14, 0.37, 0.19), morning_mix) * warmed_base;
            color = mix(color, deck_light,
                cloud_opacity(altostratus, 1.28) * horizon_fade);
            color = mix(color, mix(vec3(0.013, 0.019, 0.031), vec3(0.25, 0.29, 0.34), daylight),
                cloud_opacity(nimbostratus, 3.80) * horizon_fade);
            vec3 patches_light = mix(vec3(0.54, 0.62, 0.73), vec3(0.95, 0.96, 0.97), smoothstep(0.36, 0.76, patches));
            patches_light = twilight_cloud_light(mix(vec3(0.018, 0.023, 0.043), patches_light, daylight),
                patches, patches * deck, sun_angle, horizon_opening, solar_height, 0.68, morning_mix);
            color = mix(color, patches_light,
                cloud_opacity(altocumulus, 1.75) * horizon_fade);
        }

        // Cumulus and towering cumulonimbus share a footprint, with a higher,
        // stretched anvil only for the convective storm.
        vec2 bank_uv = plane * mix(relative_low, relative_middle, lower.w) * 0.092 + vec2(0.18, 0.67) - drift * 0.37;
        float bank = texture(clouds, bank_uv).r;
        float massive = smoothstep(0.43, 0.69, bank);
        float tower = smoothstep(0.42, 0.70, bank * 0.79 + front_a * 0.21) * lower.w;
        vec2 uv = plane * relative_low * mix(0.29, 0.14, massive) + vec2(0.27, 0.13) - drift;
        float base = texture(clouds, uv).r;
        float erosion = texture(clouds, uv * 2.32 + vec2(0.12, 0.45)).r;
        float lifecycle = 0.055 * sin(cloud_growth.x + bank * 16.0)
            + 0.033 * sin(cloud_growth.y + front_b * 9.0);
        float cutoff = mix(0.73, 0.37, active_cover * 0.78 + tower * 0.22)
            - massive * 0.059 - lifecycle;
        float coverage = base * 0.78 + bank * 0.14 + erosion * 0.08;
        if (!AT_CUBEMAP_PASS && extra_cloud_detail) {
            float billows = texture(clouds, uv * 5.7 + vec2(0.66, 0.24)).r;
            coverage += (billows - 0.5) * 0.105 * (1.0 - smoothstep(0.10, 0.27, abs(coverage - cutoff)));
        }
        float center = smoothstep(cutoff - 0.075, cutoff + 0.18, coverage);
        float optical_depth = center;
        float volume_mip = max(0.0, log2(max(0.0001, max(length(dFdx(uv)), length(dFdy(uv)))
            * float(textureSize(clouds, 0).x))));
        if (!AT_CUBEMAP_PASS && extra_cloud_detail && coverage > cutoff - 0.22) {
            // Integrate density across the convective layer. Lengthen the ray's
            // path through the layer at lower viewing angles.
            vec2 path = plane * mix(0.095, 0.18, tower);
            float density_sum = 0.0;
            for (int step_index = 0; step_index < 5; step_index++) {
                float height = (float(step_index) + 0.5) * 0.20;
                vec2 sample_uv = uv + path * (height - 0.5)
                    + vec2(0.044, -0.025) * (height * height - 0.25);
                float volume_noise = textureLod(clouds, sample_uv, volume_mip).r;
                float wall = (1.0 - smoothstep(0.55, 1.0, height)) * smoothstep(0.0, 0.24, height);
                density_sum += wall * smoothstep(cutoff - 0.07, cutoff + 0.20,
                    volume_noise * 0.81 + bank * 0.19);
            }
            float layer = density_sum * mix(0.34, 0.29, smoothstep(0.10, 0.65, elevation));
            optical_depth = mix(center, clamp(layer, 0.0, 1.0),
                smoothstep(cutoff - 0.22, cutoff - 0.09, coverage) * 0.68);
        }
        float opacity = cloud_opacity(optical_depth * (lower.z + 1.05 * tower),
            mix(1.45, 3.9, max(local_storm, massive))) * low_fade * mix(0.22, 1.0, max(front, massive * 0.80));
        float thickness = smoothstep(0.10, 0.89, optical_depth);
        float toward_sun = texture(clouds, uv + sun_plane * 0.032).r;
        float edge_light = smoothstep(-0.30, 0.26, base - toward_sun);
        float scatter = clamp((1.0 - thickness) * 0.40 + edge_light * 0.46 + pow(sun_angle, 10.0) * 0.22, 0.0, 1.0);
        vec3 cloud_lit = mix(vec3(1.08, 1.10, 1.12), vec3(0.52, 0.59, 0.67), local_storm);
        vec3 cloud_dark = mix(vec3(0.42, 0.51, 0.65), vec3(0.12, 0.17, 0.23), local_storm);
        vec3 day_cloud = mix(cloud_dark, cloud_lit, scatter);
        day_cloud = mix(day_cloud, horizon * 1.14, (1.0 - thickness) * (0.35 - elevation * 0.23));
        vec3 night_cloud = mix(vec3(0.012, 0.017, 0.031), vec3(0.055, 0.073, 0.12), lunar_visibility * pow(moon_angle, 4.0));
        float light_path = smoothstep(cutoff - 0.11, cutoff + 0.22, toward_sun * 0.78 + bank * 0.22);
        if (!AT_CUBEMAP_PASS && extra_cloud_detail && twilight > 0.04) {
            float beyond_edge = texture(clouds, uv + sun_plane * 0.081).r;
            light_path = mix(light_path, smoothstep(cutoff - 0.09, cutoff + 0.20, beyond_edge), 0.36);
        }
        if (lower.w > 0.025) {
            vec2 anvil_uv = upper_plane * relative_middle * vec2(0.078, 0.23) + vec2(0.18, 0.67) - drift * 0.46;
            float top = texture(clouds, anvil_uv).r;
            float anvil = smoothstep(0.43, 0.72, top * 0.74 + bank * 0.26) * lower.w;
            color = mix(color, mix(night_cloud, icy * 0.81, daylight),
                cloud_opacity(anvil, 2.85) * smoothstep(0.045, 0.34, elevation));
        }
        vec3 cloud_radiance = twilight_cloud_light(mix(night_cloud, day_cloud, daylight),
            thickness, light_path, sun_angle, horizon_opening, solar_height, tower, morning_mix);
        color = mix(color, cloud_radiance, opacity * (0.89 + storm * 0.11));

        if (lower.x + lower.y > 0.025) {
            // Stratocumulus forms broken bands. Stratus is a softer low sheet.
            vec2 low_uv = plane * relative_low * vec2(0.20, 0.46) + vec2(0.08, 0.34) - drift * 0.88;
            float rolls = texture(clouds, low_uv).r;
            float stratocumulus = smoothstep(0.43, 0.71, rolls * 0.72 + bank * 0.28) * lower.x;
            float stratus = smoothstep(0.24, 0.72, bank * 0.58 + front_a * 0.42) * lower.y;
            vec3 low_lit = mix(vec3(0.45, 0.49, 0.55), vec3(0.81, 0.85, 0.89), smoothstep(0.36, 0.79, rolls));
            low_lit = twilight_cloud_light(mix(night_cloud, low_lit, daylight),
                rolls, rolls * 0.8, sun_angle, horizon_opening, solar_height, 0.15, morning_mix);
            color = mix(color, low_lit,
                cloud_opacity(stratocumulus, 2.36) * low_fade);
            color = mix(color, mix(night_cloud, horizon * 1.08, daylight),
                cloud_opacity(stratus, 1.64) * smoothstep(0.004, 0.12, elevation));
        }
    }

    COLOR = color;
}
