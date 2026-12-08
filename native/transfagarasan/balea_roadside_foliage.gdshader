shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
#include "res://native/transfagarasan/sector_snow.gdshaderinc"

uniform vec4 season_mix = vec4(0.0);
uniform float snow_line_local = 1000000.0;
instance uniform bool fine_ground_plant = false;
varying float snow_cover;
varying float moisture_patch;

void vertex() {
    vec3 root = MODEL_MATRIX[3].xyz;
    float habitat = sin(root.x * 0.073 + root.z * 0.051) * 0.5 + 0.5;
    moisture_patch = smoothstep(0.10, 0.87, habitat);
    snow_cover = surface_snow(root.y + habitat * 27.0, snow_line_local);
    VERTEX.y *= 1.0 - 0.62 * snow_cover - 0.18 * season_mix.w;
    if (fine_ground_plant) {
        // Blend tiny blades into the textured ground as their projected width shrinks.
        float distance_per_scale = distance(root, MAIN_CAM_INV_VIEW_MATRIX[3].xyz) /
            max(length(MODEL_MATRIX[1].xyz), 0.60);
        VERTEX.y *= 1.0 - smoothstep(26.0, 82.0, distance_per_scale);
    }
}

void fragment() {
    vec3 leaves = COLOR.rgb;
    float shade = mix(0.53, 1.0, clamp(dot(leaves, vec3(0.26, 0.62, 0.12)) * 1.6, 0.0, 1.0));
    vec3 young = leaves * vec3(0.80, 1.48, 0.76);
    vec3 hay = vec3(0.43, 0.32, 0.13) * shade;
    vec3 autumn = mix(vec3(0.31, 0.146, 0.036), vec3(0.48, 0.31, 0.12), moisture_patch) * shade;
    vec3 dormant = vec3(0.22, 0.18, 0.12) * shade;
    leaves = mix(leaves, young, season_mix.x * 0.87);
    leaves = mix(leaves, hay, season_mix.y * moisture_patch * 0.88);
    leaves = mix(leaves, autumn, season_mix.z * 0.88);
    leaves = mix(leaves, dormant, season_mix.w * 0.93);
    ALBEDO = mix(leaves, vec3(0.58, 0.65, 0.70), snow_cover * 0.74);
    ROUGHNESS = 0.91;
}
