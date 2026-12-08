uniform bool forest_horizon_enabled = false;
uniform sampler2D forest_horizon_0 : filter_linear, repeat_disable;
uniform sampler2D forest_horizon_1 : filter_linear, repeat_disable;
uniform sampler2D forest_horizon_2 : filter_linear, repeat_disable;
uniform sampler2D forest_horizon_3 : filter_linear, repeat_disable;
uniform vec4 forest_horizon_bounds;
uniform vec2 forest_horizon_angle_range = vec2(-0.16, 1.26);

vec4 forest_horizon_group(int group, vec2 uv) {
    if (group == 0) {
        return textureLod(forest_horizon_0, uv, 0.0);
    }
    if (group == 1) {
        return textureLod(forest_horizon_1, uv, 0.0);
    }
    if (group == 2) {
        return textureLod(forest_horizon_2, uv, 0.0);
    }
    return textureLod(forest_horizon_3, uv, 0.0);
}

float terrain_horizon_angle(vec2 point, int lo, int hi, float blend) {
    vec2 uv = (point - forest_horizon_bounds.xy) / forest_horizon_bounds.zw;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
        return -PI * 0.5;
    }
    vec4 a = forest_horizon_group(lo / 4, uv);
    vec4 b = lo / 4 == hi / 4 ? a : forest_horizon_group(hi / 4, uv);
    float horizon = mix(a[lo % 4], b[hi % 4], blend);
    return mix(forest_horizon_angle_range.x, forest_horizon_angle_range.y, horizon);
}

float terrain_solar_visibility(vec2 point, vec3 sun) {
    if (!forest_horizon_enabled || sun.y <= 0.0 || sun.y > 0.955) {
        return 1.0;
    }
    float sector = mod(atan(sun.x, sun.z) * (16.0 / TAU), 16.0);
    int lo = int(floor(sector));
    float horizon = terrain_horizon_angle(point, lo, (lo + 1) % 16, fract(sector));
    return smoothstep(horizon - 0.028, horizon + 0.035, asin(clamp(sun.y, -1.0, 1.0)));
}
