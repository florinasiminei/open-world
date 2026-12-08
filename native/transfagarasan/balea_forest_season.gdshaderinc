uniform float season_phase = 1.0;
uniform float elevation_origin_m = 0.0;

float forest_species(float encoded) {
    return round(encoded * 7.0);
}

bool forest_evergreen(float species) {
    return species == 0.0 || species == 4.0;
}

float forest_phase(vec3 root, float species, float seed) {
    float individual = season_phase + (seed - 0.5) * 0.14;
    if (forest_evergreen(species)) {
        return mod(individual, 4.0);
    }
    float grove = sin(dot(root.xz, vec2(0.009, -0.006))) * 0.070
        + sin(dot(root.xz, vec2(0.002, 0.011))) * 0.043;
    float elevation = clamp((root.y + elevation_origin_m - 950.0) / 1100.0, -0.42, 0.80);
    float autumn_window = smoothstep(1.15, 1.65, season_phase)
        * (1.0 - smoothstep(2.85, 3.32, season_phase));
    float species_shift = species < 1.5 ? -0.03 : (species < 2.5 ? 0.12 : 0.06);
    return mod(individual + autumn_window * (grove + elevation * 0.24 + species_shift), 4.0);
}

float forest_leaf_retention(float phase, float species) {
    if (forest_evergreen(species)) {
        return 1.0;
    }
    float last_leaf = species < 1.5 ? 2.94 : (species < 2.5 ? 2.75 : 2.83);
    return smoothstep(0.06, 0.44, phase) * (1.0 - smoothstep(last_leaf - 0.37, last_leaf, phase));
}

vec3 forest_leaf_color(vec3 sample_color, float phase, float species, float seed) {
    float spring = 1.0 - smoothstep(0.14, 0.89, phase);
    if (forest_evergreen(species)) {
        vec3 needles = species > 3.5 ? vec3(0.048, 0.095, 0.065) : vec3(0.070, 0.124, 0.061);
        return mix(needles, sample_color, 0.77)
            * mix(vec3(0.93, 1.0, 1.03), vec3(1.13, 1.21, 0.97), spring * 0.58);
    }
    vec3 summer = species < 1.5 ? vec3(0.084, 0.154, 0.049) : vec3(0.112, 0.179, 0.060);
    vec3 green = mix(summer, sample_color, 0.78) * mix(vec3(1.0), vec3(1.24, 1.22, 0.86), spring * 0.66);
    float yellowing = smoothstep(1.58, 2.18, phase);
    float drying = smoothstep(2.10, 2.83, phase);
    vec3 early = mix(vec3(0.34, 0.245, 0.058), vec3(0.46, 0.346, 0.096), seed);
    vec3 late;
    if (species < 1.5) {
        late = mix(vec3(0.175, 0.080, 0.028), vec3(0.320, 0.180, 0.055), seed);
    } else if (species < 2.5) {
        late = mix(vec3(0.305, 0.209, 0.054), vec3(0.430, 0.321, 0.109), seed);
    } else {
        late = mix(vec3(0.360, 0.226, 0.059), vec3(0.286, 0.117, 0.045), smoothstep(0.70, 1.0, seed));
    }
    float luminance = dot(sample_color, vec3(0.2126, 0.7152, 0.0722));
    float detail = mix(0.49, 1.18, smoothstep(0.019, 0.30, luminance));
    return mix(green, mix(early, late, drying) * detail, yellowing);
}
