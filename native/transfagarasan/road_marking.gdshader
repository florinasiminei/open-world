shader_type spatial;
render_mode cull_back;

uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float storm_snow : hint_range(0.0, 1.0) = 0.0;
uniform float snow_line_m = 1000000.0;
varying vec3 world_position;

float paint_hash(vec2 cell) {
    vec3 n = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
    n += dot(n, n.yzx + 33.33);
    return fract((n.x + n.y) * n.z);
}

float paint_noise(vec2 position) {
    vec2 cell = floor(position);
    vec2 u = fract(position);
    u = u * u * (3.0 - 2.0 * u);
    return mix(mix(paint_hash(cell), paint_hash(cell + vec2(1, 0)), u.x),
        mix(paint_hash(cell + vec2(0, 1)), paint_hash(cell + 1.0), u.x), u.y);
}

void vertex() {
    world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    vec4 view_position = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
    vec3 view_normal = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
    float incidence = abs(dot(view_normal, normalize(-view_position.xyz)));
    // Keep XY on the surveyed ribbon. Bias its test by a few millimetres
    // along the road normal, expressed as an offset along the viewing ray.
    // Project the offset with the same matrix on OpenGL and Vulkan.
    float bias = clamp(0.0075 / max(0.028, incidence), 0.009, 0.20);
    vec4 biased = PROJECTION_MATRIX * vec4(view_position.xyz + normalize(-view_position.xyz) * bias, 1.0);
    vec4 clip = PROJECTION_MATRIX * view_position;
    if (biased.w > 0.001 && clip.w > 0.001) {
        clip.z = biased.z * clip.w / biased.w;
    }
    POSITION = clip;
}

void fragment() {
    vec2 p = world_position.xz;
    float footprint = max(length(dFdx(p)), length(dFdy(p)));
    float age = paint_noise(p / 34.0 + vec2(18.9, 29.5));
    float repair = smoothstep(0.74, 0.92, paint_noise(p / 58.0 + vec2(7.7, 53.1)));
    float remaining = mix(mix(0.06, 0.86, smoothstep(0.20, 0.79, age)), 1.0, repair);
    float abrasion = paint_noise(p * 2.8 + vec2(30.7, 5.2));
    float edge_softness = mix(0.045, 0.41, smoothstep(0.025, 0.36, footprint));
    float coverage = smoothstep(-edge_softness, edge_softness, remaining - abrasion * 0.77);
    float coarse_chips = paint_noise(p * 11.8 + vec2(13.3, 5.8));
    float micro = 1.0 - smoothstep(0.012, 0.082, footprint);
    float faint = smoothstep(0.17, 0.66, remaining);
    float missing = (1.0 - coarse_chips) * micro * (1.0 - repair);
    if (coverage < 0.06 || (micro > 0.78 && missing > 0.67 + 0.28 * faint)) {
        discard;
    }

    vec3 residue = vec3(0.113, 0.107, 0.092);
    vec3 fresh = vec3(0.65, 0.63, 0.575);
    float pigment = mix(0.10, 0.98, faint) * coverage * (1.0 - missing * 0.47);
    pigment *= 0.91 + 0.18 * coarse_chips * micro;
    float snow = smoothstep(snow_line_m - 22.0, snow_line_m + 35.0, world_position.y) * storm_snow;
    ALBEDO = mix(residue, fresh, pigment) * mix(1.0, 0.69, wetness);
    ALBEDO = mix(ALBEDO, vec3(0.70, 0.75, 0.80), snow * 0.84);
    ROUGHNESS = mix(mix(0.94, 0.69, pigment), 0.34 + 0.15 * (1.0 - pigment), wetness);
    SPECULAR = mix(0.19, 0.40, pigment);
}
