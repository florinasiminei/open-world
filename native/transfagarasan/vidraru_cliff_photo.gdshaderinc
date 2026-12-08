uniform sampler2D vidraru_cliff_photo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool vidraru_photo_enabled = false;
uniform float vidraru_photo_datum = 2028.0;

vec3 vidraru_cliff_albedo(vec3 photo) {
    // Compress the contrast captured in daylight before applying scene lighting.
    float luminance = dot(photo, vec3(0.2126, 0.7152, 0.0722));
    float moss = smoothstep(0.006, 0.057, photo.g - photo.r)
        * smoothstep(0.010, 0.080, photo.g - photo.b);
    vec3 neutral = vec3(0.057, 0.053, 0.046) + vec3(0.83, 0.81, 0.79) * luminance;
    return mix(neutral, vec3(0.039, 0.070, 0.026) + vec3(0.53, 0.66, 0.24) * luminance, moss * 0.78);
}

vec4 vidraru_cliff_sample(vec3 p) {
    if (!vidraru_photo_enabled) {
        return vec4(0.0);
    }
    float height = p.y + vidraru_photo_datum;
    if (p.z < 26295.0 || p.z > 26870.0 || p.x < 155.0 || p.x > 585.0 || height < 805.0 || height > 1100.0) {
        return vec4(0.0);
    }
    float southern = smoothstep(26528.0, 26594.0, p.z);
    float above_water = smoothstep(828.0, 836.0, height);
    float above_gorge = smoothstep(805.0, 832.0, height);
    float bank = mix(above_water, above_gorge, southern) * (1.0 - smoothstep(1015.0, 1100.0, height));
    float inland = smoothstep(mix(275.0, 155.0, southern), mix(319.0, 225.0, southern), p.x)
        * (1.0 - smoothstep(515.0, 585.0, p.x));
    float along = smoothstep(26295.0, 26353.0, p.z) * (1.0 - smoothstep(26807.0, 26870.0, p.z));
    float cut = 1.0 - smoothstep(14.0, 44.0, abs(p.z - 26566.0));
    float clear_road = 1.0 - cut * (1.0 - smoothstep(831.5, 843.0, height)) * 0.8;
    float coverage = bank * inland * along * clear_road;
    if (coverage <= 0.001) {
        return vec4(0.0);
    }
    // Use the photograph's steep faces. Exclude the sky, reservoir and
    // buildings by keeping the projection inside the two rock crops.
    float photo_height = height - 831.0;
    float across = p.z + 0.25 * (p.x - 431.0);
    float east_u = clamp(0.624 + (26526.0 - across) * 0.00179, 0.624, 0.936);
    vec2 north = vec2(east_u, clamp(0.725 - photo_height * 0.0029,
        mix(0.235, 0.365, smoothstep(0.731, 0.936, east_u)), 0.725));
    float west_u = clamp(0.416 - (across - 26534.0) * 0.00137, 0.114, 0.427);
    vec2 south = vec2(west_u, clamp(0.593 - photo_height * 0.00276,
        mix(0.28, 0.218, smoothstep(0.14, 0.3, west_u)), 0.593));
    vec3 rock = textureLod(vidraru_cliff_photo, north, 1.15).rgb;
    if (southern > 0.001) {
        rock = mix(rock, textureLod(vidraru_cliff_photo, south, 1.15).rgb, southern);
    }
    // Broadleaf canopy in the gullies and on the inland hillside.
    float gully = 1.0 - smoothstep(10.0, 36.0, abs(across - (26517.0 + 0.24 * photo_height)));
    gully *= smoothstep(843.0, 895.0, height);
    float wooded_bank = smoothstep(26638.0, 26741.0, p.z + (372.0 - p.x) * 0.46)
        * smoothstep(834.0, 869.0, height);
    vec2 canopy_uv = vec2(0.346, 0.130) + 0.5 * vec2(0.102, 0.056)
        * cos(6.283185 * vec2((p.z - p.x * 0.37) / 156.0, (height + p.x * 0.21) / 69.0));
    vec3 canopy = textureLod(vidraru_cliff_photo, canopy_uv, 1.9).rgb * vec3(0.75, 1.28, 0.71);
    return vec4(mix(rock, canopy, max(gully * 0.91, wooded_bank * 0.94)), coverage);
}
