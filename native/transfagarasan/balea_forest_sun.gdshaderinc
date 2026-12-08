#include "res://native/transfagarasan/terrain_horizon.gdshaderinc"

uniform vec4 forest_sun_angles = vec4(0.0, 0.0, 0.0, 1.57);
varying float forest_sun_visibility;
varying float forest_transmission;

float tree_sun_visibility(vec2 root) {
    if (!forest_horizon_enabled) {
        return 1.0;
    }
    int lo = int(forest_sun_angles.x);
    int hi = int(forest_sun_angles.y);
    float horizon = terrain_horizon_angle(root, lo, hi, forest_sun_angles.z);
    if (horizon < -1.0) {
        return 1.0;
    }
    return smoothstep(horizon - 0.045, horizon + 0.038, forest_sun_angles.w);
}

void light() {
    // Both representations share terrain occlusion, including beyond the
    // camera shadow map. Clamp so the two shadow contributions never pile up.
    float visibility = LIGHT_IS_DIRECTIONAL ? min(ATTENUATION, forest_sun_visibility) : ATTENUATION;
    float diffuse = dot(NORMAL, LIGHT);
    vec3 half_vector = normalize(LIGHT + VIEW);
    float flank = 0.5 + 2.0 * ROUGHNESS * pow(clamp(dot(LIGHT, half_vector), 0.0, 1.0), 2.0);
    float edge_light = 1.0 + (flank - 1.0) * pow(1.0 - clamp(diffuse, 0.0, 1.0), 5.0);
    float face_light = max(diffuse, 0.0) * edge_light;
    float through_leaves = forest_transmission * max(-diffuse, 0.0);
    DIFFUSE_LIGHT += LIGHT_COLOR * ((face_light + through_leaves) * visibility / PI);
    float specular = pow(clamp(dot(NORMAL, half_vector), 0.0, 1.0), 15.0);
    SPECULAR_LIGHT += LIGHT_COLOR * (specular * max(diffuse, 0.0) * visibility * 0.032);
}
