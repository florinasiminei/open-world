vec2 water_gradient(vec2 cell) {
    vec3 hash = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
    hash += dot(hash, hash.yzx + 33.33);
    return fract((hash.xx + hash.yz) * hash.zy) * 2.0 - 1.0;
}

// Height and analytic gradient of a smoothly interpolated random field.
vec3 water_noise(vec2 position) {
    vec2 cell = floor(position);
    vec2 f = fract(position);
    vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    vec2 du = 30.0 * f * f * (f - 1.0) * (f - 1.0);
    vec2 g00 = water_gradient(cell);
    vec2 g10 = water_gradient(cell + vec2(1.0, 0.0));
    vec2 g01 = water_gradient(cell + vec2(0.0, 1.0));
    vec2 g11 = water_gradient(cell + 1.0);
    float z00 = dot(g00, f);
    float z10 = dot(g10, f - vec2(1.0, 0.0));
    float z01 = dot(g01, f - vec2(0.0, 1.0));
    float z11 = dot(g11, f - 1.0);
    float z0 = mix(z00, z10, u.x);
    float z1 = mix(z01, z11, u.x);
    vec2 gradient = mix(mix(g00, g10, u.x), mix(g01, g11, u.x), u.y);
    gradient += du * vec2(mix(z10 - z00, z11 - z01, u.y), z1 - z0);
    return vec3(mix(z0, z1, u.y), gradient);
}

vec3 water_wave(vec2 world, vec2 direction, vec2 frequency, vec2 travel) {
    vec2 across = vec2(-direction.y, direction.x);
    vec2 domain = vec2(dot(world, direction), dot(world, across)) * frequency + travel;
    vec3 sample = water_noise(domain);
    return vec3(sample.x, sample.y * frequency.x * direction + sample.z * frequency.y * across);
}

float water_wave_visibility(float distance_m, float footprint, vec2 distance_range, float frequency) {
    return (1.0 - smoothstep(distance_range.x, distance_range.y, distance_m))
        * (1.0 - smoothstep(0.19, 0.56, footprint * frequency));
}

vec2 water_rain_ripples(vec2 p, float rain) {
    vec2 grid = p * 3.2;
    vec2 base = floor(grid - 0.5);
    vec2 slope = vec2(0.0);
    for (int i = 0; i < 4; i++) {
        vec2 cell = base + vec2(float(i % 2), float(i / 2));
        vec2 seed = water_gradient(cell + vec2(37.8, 193.1));
        float clock = TIME * (0.86 + seed.y * 0.26) + seed.x * 2.7;
        float age = fract(clock);
        vec2 drop = water_gradient(cell + floor(clock) * vec2(7.23, -13.1));
        vec2 radial = grid - (cell + 0.5 + 0.18 * drop);
        float radius = length(radial);
        float crest = radius - age * 0.57;
        float ring = sin(crest * 24.0) * (1.0 - smoothstep(0.02, 0.14, abs(crest)));
        float impact = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.24, 0.81, age));
        float active = smoothstep(-0.06, 0.08, rain * 1.65 - (drop.y * 0.5 + 0.5));
        slope += radial / max(radius, 0.06) * (ring * impact * active);
    }
    return slope;
}
