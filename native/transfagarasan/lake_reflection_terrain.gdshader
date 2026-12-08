shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://native/transfagarasan/vidraru_cliff_photo.gdshaderinc"
#include "res://native/transfagarasan/terrain_horizon.gdshaderinc"

uniform float water_level;
uniform sampler2D land_cover_map : hint_default_black, filter_linear, repeat_disable;
uniform vec4 land_cover_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool land_cover_enabled = false;
uniform vec3 sunlight = vec3(-0.4, 0.8, 0.3);
uniform vec3 haze_color = vec3(0.30, 0.40, 0.50);
uniform float storm;
uniform float snow_line = 100000.0;
uniform float season_phase = 1.0;
varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
    world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
    if (world_position.y < water_level - 0.05) {
        discard;
    }
    float tree_cover = 0.4;
    if (land_cover_enabled) {
        vec2 uv = (world_position.xz - land_cover_bounds.xy) / land_cover_bounds.zw;
        if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
            tree_cover = texture(land_cover_map, uv).r;
        }
    }
    vec3 n = normalize(world_normal);
    float winter = smoothstep(2.15, 2.94, season_phase) * (1.0 - smoothstep(3.76, 4.0, season_phase));
    vec3 forest_floor = mix(vec3(0.028, 0.048, 0.021), vec3(0.048, 0.043, 0.033), winter);
    vec3 land = mix(vec3(0.118, 0.098, 0.062), forest_floor, tree_cover);
    land = mix(land, vec3(0.19, 0.20, 0.18), 1.0 - smoothstep(0.39, 0.70, n.y));
    vec4 cliff_photo = vidraru_cliff_sample(world_position);
    land = mix(land, vidraru_cliff_albedo(cliff_photo.rgb) * 1.04, cliff_photo.a * 0.91);
    land = mix(land, vec3(0.60, 0.66, 0.73), smoothstep(snow_line, snow_line + 110.0, world_position.y));
    float day = smoothstep(-0.08, 0.26, sunlight.y);
    float direct = smoothstep(0.035, 0.31, sunlight.y) * max(dot(n, sunlight), 0.0);
    direct *= terrain_solar_visibility(world_position.xz, sunlight);
    vec3 surface = land * (mix(0.12, 0.66, day) + direct * (1.0 - 0.61 * storm));
    float air_distance = 1.0 - exp(-length(VERTEX) * mix(0.00012, 0.00036, storm));
    ALBEDO = mix(surface, haze_color * mix(0.22, 0.43, day), air_distance * 0.66);
}
