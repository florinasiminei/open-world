shader_type spatial;
render_mode cull_disabled;
#include "res://native/transfagarasan/sector_snow.gdshaderinc"

uniform sampler2D bedrock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lichen_rock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool lichen_scan = false;
uniform float snow_line_local_m = 1000000.0;
uniform float rock_wetness = 0.0;
varying vec3 world_position;
varying vec3 world_normal;

float grain(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

float coarse_noise(vec3 p) {
    vec3 cell = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float bottom = mix(mix(grain(cell), grain(cell + vec3(1, 0, 0)), f.x),
        mix(grain(cell + vec3(0, 0, 1)), grain(cell + vec3(1, 0, 1)), f.x), f.z);
    float top = mix(mix(grain(cell + vec3(0, 1, 0)), grain(cell + vec3(1, 1, 0)), f.x),
        mix(grain(cell + vec3(0, 1, 1)), grain(cell + vec3(1, 1, 1)), f.x), f.z);
    return mix(bottom, top, f.y);
}

void vertex() {
    world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
    vec3 raw_normal = normalize(world_normal);
    vec3 n = FRONT_FACING ? raw_normal : -raw_normal;
    vec3 weights = pow(abs(n), vec3(5.0));
    weights /= dot(weights, vec3(1.0));
    vec3 local = world_position - vec3(420.0, -1170.0, 26520.0);
    float weathering = coarse_noise(local * 0.065);
    float beds = coarse_noise(local * vec3(0.135, 0.055, 0.135));
    float joints = coarse_noise(local * vec3(0.27, 0.065, 0.31) + vec3(19.2, 0.0, 5.3));
    float granular = coarse_noise(local * 0.58);
    vec3 p = (local + vec3(weathering - 0.5, 0.5 - beds, joints - 0.5) * 2.8) * 0.18;
    vec3 fine = p * 3.17 + vec3(0.37, 0.62, 0.18);
    vec3 stone = texture(bedrock, p.zy).rgb * weights.x
        + texture(bedrock, p.xz).rgb * weights.y + texture(bedrock, p.xy).rgb * weights.z;
    vec3 small = texture(bedrock, fine.zy).rgb * weights.x
        + texture(bedrock, fine.xz).rgb * weights.y + texture(bedrock, fine.xy).rgb * weights.z;
    float texture_relief = dot(mix(stone, small, 0.33), vec3(0.26, 0.63, 0.11));
    vec3 aerial_scan = vec3(texture_relief);
    if (lichen_scan) {
        vec3 crest = p * 0.72;
        aerial_scan = texture(lichen_rock, crest.zy).rgb * weights.x
            + texture(lichen_rock, crest.xz).rgb * weights.y + texture(lichen_rock, crest.xy).rgb * weights.z;
        texture_relief = mix(texture_relief, dot(aerial_scan, vec3(0.26, 0.63, 0.11)), 0.66);
    }
    float cleavage = dot(local, vec3(0.54, 0.13, -0.31)) + 3.4 * beds + 1.65 * joints;
    float crease = abs(fract(cleavage / 3.7) - 0.5);
    float seam = (1.0 - smoothstep(0.024, 0.12 + fwidth(crease), crease))
        * smoothstep(0.22, 0.69, beds);
    float wall = 1.0 - smoothstep(0.21, 0.72, abs(n.y));
    float ledge = smoothstep(0.14, 0.78, n.y);
    float moss = smoothstep(0.57, 0.80, weathering * 0.64 + joints * 0.33 + ledge * 0.40)
        * mix(0.59, 1.0, smoothstep(0.10, 0.51, texture_relief + granular * 0.25));
    vec3 mineral = mix(vec3(0.205, 0.213, 0.213), vec3(0.56, 0.535, 0.492),
        smoothstep(0.13, 0.67, texture_relief * 1.72 + beds * 0.24));
    mineral *= mix(0.65, 1.18, weathering) * (1.0 - seam * (0.25 + 0.27 * wall));
    vec3 moss_tint = mix(vec3(0.058, 0.081, 0.035), vec3(0.21, 0.246, 0.083), granular * 0.61 + beds * 0.39);
    float scan_moss = smoothstep(0.015, 0.078, aerial_scan.g - aerial_scan.b - max(0.0, aerial_scan.r - aerial_scan.g));
    moss = max(moss * 0.83, scan_moss * smoothstep(0.28, 0.65, beds) * 0.72);
    ALBEDO = mix(mineral, moss_tint, moss * 0.88);
    float relief = texture_relief * 0.37 + granular * 0.065 - seam * 0.085;
    vec3 dx = dFdx(world_position);
    vec3 dy = dFdy(world_position);
    vec3 a = cross(dy, n);
    vec3 b = cross(n, dx);
    float det = dot(dx, a);
    vec3 gradient = (a * dFdx(relief) + b * dFdy(relief)) * sign(det) / max(abs(det), 0.00001);
    float footprint = max(length(dx), length(dy));
    NORMAL = normalize(mat3(VIEW_MATRIX) * normalize(n - gradient * (1.0 - smoothstep(0.28, 1.7, footprint))));
    ROUGHNESS = mix(0.86, 0.98, moss);
    float wet = rock_wetness * mix(0.38, 0.91, joints) * mix(1.0, 0.48, moss);
    ALBEDO *= mix(vec3(1.0), vec3(0.56, 0.61, 0.64), wet);
    ROUGHNESS = mix(ROUGHNESS, 0.55, wet);
    float cover = surface_snow(world_position.y, snow_line_local_m)
        * smoothstep(0.23, 0.84, n.y + weathering * 0.16);
    ALBEDO = mix(ALBEDO, vec3(0.71, 0.76, 0.80), cover);
    ROUGHNESS = mix(ROUGHNESS, 0.87, cover);
    SPECULAR = 0.18;
}
