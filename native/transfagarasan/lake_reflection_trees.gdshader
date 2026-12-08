shader_type spatial;
render_mode unshaded, cull_disabled, alpha_to_coverage;

#include "res://native/transfagarasan/balea_forest_season.gdshaderinc"

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D winter_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform bool has_winter_atlas = false;
uniform vec2 atlas_layout = vec2(8.0, 2.0);
uniform float water_level;
uniform vec3 sunlight;
uniform vec3 haze_color;
uniform float storm;
uniform float snow_line = 100000.0;
instance uniform float reflected_arrival = 1.0;
varying flat vec2 view_cells;
varying flat float view_mix;
varying flat float species;
varying flat float seed;
varying flat float phase;
varying flat float distance_m;
varying flat float snow;

void vertex() {
    vec3 root = MODEL_MATRIX[3].xyz;
    vec2 sight = CAMERA_POSITION_WORLD.xz - root.xz;
    distance_m = length(sight);
    vec3 facing = vec3(sight.x, 0.0, sight.y) / max(distance_m, 0.001);
    vec2 local = vec2(dot(facing, normalize(MODEL_MATRIX[0].xyz)),
        dot(facing, normalize(MODEL_MATRIX[2].xyz)));
    float angle = mod((atan(local.x, local.y) - 0.18) * 8.0 / TAU, 8.0);
    view_cells = vec2(floor(angle), mod(floor(angle) + 1.0, 8.0));
    view_mix = smoothstep(0.25, 0.75, fract(angle));
    species = forest_species(INSTANCE_CUSTOM.y);
    seed = INSTANCE_CUSTOM.x;
    phase = forest_phase(root, species, seed);
    snow = smoothstep(snow_line, snow_line + 105.0, root.y + INSTANCE_CUSTOM.z * 41.0);
    float across = (UV.x - 0.5) * 1.14;
    VERTEX = vec3(local.y * across, (0.985 - UV.y) / 0.97, -local.x * across);
    if (root.y < water_level - 0.15 || distance_m > 2680.0 || distance_m < 0.20) {
        VERTEX = vec3(0.0);
    }
}

vec4 sample_crown(sampler2D source, vec2 uv, vec2 dx, vec2 dy) {
    vec2 step_x = vec2(0.125, 0.0);
    if (view_mix < 0.001) {
        return textureGrad(source, uv + view_cells.x * step_x, dx, dy);
    }
    if (view_mix > 0.999) {
        return textureGrad(source, uv + view_cells.y * step_x, dx, dy);
    }
    vec4 a = textureGrad(source, uv + view_cells.x * step_x, dx, dy);
    vec4 b = textureGrad(source, uv + view_cells.y * step_x, dx, dy);
    float alpha = mix(a.a, b.a, view_mix);
    return vec4(mix(a.rgb * a.a, b.rgb * b.a, view_mix) / max(alpha, 0.001), alpha);
}

void fragment() {
    vec2 atlas_scale = 1.0 / atlas_layout;
    vec2 dx = dFdx(UV) * atlas_scale;
    vec2 dy = dFdy(UV) * atlas_scale;
    vec2 cell = clamp(UV, vec2(0.019), vec2(0.981));
    vec2 uv = cell * atlas_scale;
    float leaves = forest_leaf_retention(phase, species);
    vec4 leaf = vec4(0.0);
    vec4 bare = vec4(0.0);
    if (leaves > 0.001) {
        leaf = sample_crown(atlas, uv, dx, dy) * leaves;
    }
    if (leaves < 0.999 && atlas_layout.y > 1.5) {
        if (has_winter_atlas) {
            vec2 bare_scale = vec2(atlas_scale.x, 1.0);
            bare = sample_crown(winter_atlas, cell * bare_scale,
                dFdx(UV) * bare_scale, dFdy(UV) * bare_scale) * (1.0 - leaves);
        } else {
            bare = sample_crown(atlas, uv + vec2(0.0, atlas_scale.y), dx, dy) * (1.0 - leaves);
        }
    }
    float cover = leaf.a + bare.a;
    float distance_coverage = 1.0 - smoothstep(2100.0, 2680.0, distance_m);
    float opacity = cover * distance_coverage * reflected_arrival;
    if (opacity < 0.020) {
        discard;
    }
    vec3 woodland = mix(bare.rgb / max(1.0 - leaves, 0.001),
        forest_leaf_color(leaf.rgb / max(leaves, 0.001), phase, species, seed), leaf.a / cover);
    woodland = mix(woodland, vec3(0.55, 0.63, 0.70),
        snow * (leaf.a / cover) * (1.0 - smoothstep(0.34, 0.88, UV.y)) * 0.50);
    float day = smoothstep(-0.08, 0.26, sunlight.y);
    vec3 shaded = woodland * mix(0.12, 0.67, day) * (1.0 - storm * 0.30);
    float air_distance = 1.0 - exp(-distance_m * mix(0.00012, 0.00036, storm));
    ALBEDO = mix(shaded, haze_color * mix(0.22, 0.43, day), air_distance * 0.66);
    ALPHA = opacity;
    ALPHA_SCISSOR_THRESHOLD = 0.31;
    ALPHA_ANTIALIASING_EDGE = 0.12;
    ALPHA_TEXTURE_COORDINATE = UV * 384.0;
}
