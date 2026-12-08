#include "res://native/transfagarasan/balea_forest_lod.gdshaderinc"
#include "res://native/transfagarasan/balea_forest_season.gdshaderinc"
#include "res://native/transfagarasan/sector_snow.gdshaderinc"
#include "res://native/transfagarasan/balea_forest_sun.gdshaderinc"

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D leaf_mask : filter_linear_mipmap, repeat_disable;
uniform sampler2D lighting_atlas : filter_linear_mipmap, repeat_disable;
uniform bool has_leaf_mask = false;
uniform bool has_lighting_atlas = false;
uniform vec2 atlas_layout = vec2(8.0, 2.0);
uniform float snow_line_local = 1000000.0;
#ifdef CORRIDOR_CANOPY_ARRIVAL
instance uniform float canopy_arrival = 1.0;
#endif
const float FAR_CANOPY_END_M = 4230.0;
#ifndef CORRIDOR_CANOPY_ONLY
instance uniform float detail_progress = 0.0;
#endif
uniform float lod_distance_scale = 1.0;

varying flat vec2 tree;
varying flat float distance_to_tree;
varying flat float view_index;
varying flat vec2 view_coverage_interval;
varying flat float phase;
varying vec3 world_position;
varying flat vec3 tree_right;
varying flat vec3 tree_back;
varying flat vec2 tree_root;

void vertex() {
    vec3 observer = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
    mat4 world_to_local = inverse(MODEL_MATRIX);
    vec3 local = (world_to_local * vec4(observer, 1.0)).xyz;
    vec2 facing = local.xz / max(length(local.xz), 0.0001);
    float angle = mod((atan(facing.x, facing.y) - 0.18) * 8.0 / TAU, 8.0);
    float first = floor(angle);
    float next = mod(first + 1.0, 8.0);
    tree = INSTANCE_CUSTOM.xy;
    vec3 root = MODEL_MATRIX[3].xyz;
    distance_to_tree = distance(root, observer);
    float blend = smoothstep(0.18, 0.82, fract(angle));
    // Narrow the overlap at small projected sizes, retaining a soft change of view.
    float switch_point = 0.33 + 0.34 * tree.x;
    float narrow_blend = smoothstep(switch_point - 0.11, switch_point + 0.11, blend);
    blend = mix(blend, narrow_blend, smoothstep(460.0, 800.0, distance_to_tree));
    if (abs(mod(first, 4.0) - UV2.x) < 0.25) {
        view_index = first;
        view_coverage_interval = vec2(0.0, 1.0 - blend);
    } else if (abs(mod(next, 4.0) - UV2.x) < 0.25) {
        view_index = next;
        view_coverage_interval = vec2(1.0 - blend, 1.0);
    } else {
        view_index = first;
        view_coverage_interval = vec2(0.0);
    }
    if (view_coverage_interval.x >= view_coverage_interval.y || distance_to_tree >= FAR_CANOPY_END_M) {
        VERTEX = vec3(0.0);
    }
    NORMAL = normalize(vec3(facing.x, 0.19, facing.y));
    tree_root = root.xz;
    forest_sun_visibility = tree_sun_visibility(tree_root);
    tree_right = normalize(MODEL_MATRIX[0].xyz);
    tree_back = normalize(MODEL_MATRIX[2].xyz);
    phase = forest_phase(root, forest_species(tree.y), tree.x);
    world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    // Sample the selected atlas cell at the footprint of one tree, independent
    // of view or season dithering across adjacent pixels.
    vec2 atlas_scale = 1.0 / atlas_layout;
    vec2 atlas_dx = dFdx(UV) * atlas_scale;
    vec2 atlas_dy = dFdy(UV) * atlas_scale;
    float threshold = forest_lod_hash(FRAGCOORD.xy);
    #ifdef CORRIDOR_CANOPY_ONLY
    float near_blend = 1.0;
    #else
    float near_blend = 1.0 - (1.0 - forest_lod_mix(distance_to_tree, tree.x, lod_distance_scale)) * detail_progress;
    #endif
    float far_fade = 1.0 - smoothstep(3500.0, FAR_CANOPY_END_M, distance_to_tree);
    vec2 coverage_interval = view_coverage_interval * near_blend * far_fade;
    #ifdef CORRIDOR_CANOPY_ARRIVAL
    coverage_interval *= canopy_arrival;
    #endif
    if (threshold < coverage_interval.x || threshold >= coverage_interval.y) {
        discard;
    }
    float species = forest_species(tree.y);
    float retention = forest_leaf_retention(phase, species);
    vec2 within_cell = clamp(UV, vec2(0.019), vec2(0.981));
    vec2 cell = within_cell + vec2(view_index * atlas_layout.x / 8.0, 0.0);
    vec2 full_uv = cell * atlas_scale;
    vec2 next_row = vec2(0.0, atlas_scale.y);
    vec4 full = vec4(0.0);
    vec4 bare = vec4(0.0);
    if (retention > 0.001) {
        full = textureGrad(atlas, full_uv, atlas_dx, atlas_dy);
    }
    if (retention < 0.999) {
        bare = textureGrad(atlas, full_uv + next_row, atlas_dx, atlas_dy);
    }
    float leaf_coverage = full.a * retention;
    float wood_coverage = bare.a * (1.0 - retention);
    float cover = leaf_coverage + wood_coverage;
    if (cover < mix(0.36, 0.27, smoothstep(430.0, 2300.0, distance_to_tree))) {
        discard;
    }
    float foliage_fraction = 1.0;
    if (has_leaf_mask && leaf_coverage > 0.001) {
        vec2 mask_scale = vec2(atlas_scale.x, 1.0);
        vec2 mask_dx = atlas_dx * vec2(1.0, atlas_layout.y);
        vec2 mask_dy = atlas_dy * vec2(1.0, atlas_layout.y);
        foliage_fraction = textureGrad(leaf_mask, cell * mask_scale, mask_dx, mask_dy).r;
    }
    float leaf_mix = leaf_coverage / max(cover, 0.001);
    vec3 full_color = mix(full.rgb, forest_leaf_color(full.rgb, phase, species, tree.x), foliage_fraction);
    vec3 color = mix(bare.rgb, full_color, leaf_mix);
    float snow = surface_snow(world_position.y, snow_line_local)
        * (forest_evergreen(species) ? 0.60 : mix(0.09, 0.20, foliage_fraction * leaf_mix));
    float crown = 1.0 - smoothstep(0.05, 0.88, UV.y);
    float shelter = 1.0;
    if (has_lighting_atlas) {
        vec4 full_light = vec4(0.0);
        vec4 bare_light = vec4(0.0);
        if (leaf_coverage > 0.001) {
            full_light = textureGrad(lighting_atlas, full_uv, atlas_dx, atlas_dy);
        }
        if (wood_coverage > 0.001) {
            bare_light = textureGrad(lighting_atlas, full_uv + next_row, atlas_dx, atlas_dy);
        }
        vec4 lighting = mix(bare_light, full_light, leaf_mix);
        vec3 local_normal = lighting.rgb * 2.0 - 1.0;
        vec3 crown_normal = tree_right * local_normal.x + vec3(0.0, local_normal.y, 0.0) + tree_back * local_normal.z;
        vec3 normal_in_view = mat3(VIEW_MATRIX) * crown_normal;
        NORMAL = normalize(mix(NORMAL, normal_in_view, 0.94));
        shelter = lighting.a;
    }
    float lower_crown = mix(0.70, 1.0, crown);
    float depth_shading = mix(lower_crown, 1.0, shelter * shelter);
    ALBEDO = mix(color * mix(0.86, 1.12, tree.x) * depth_shading,
        vec3(0.69, 0.76, 0.81), snow);
    AO = mix(0.58, 1.0, shelter);
    AO_LIGHT_AFFECT = 0.67;
    forest_transmission = 0.27 * shelter * (forest_evergreen(species) ? 0.0 : 1.0)
        * foliage_fraction * leaf_mix * (1.0 - snow);
    ROUGHNESS = mix(0.86, 0.96, snow);
    SPECULAR = mix(0.31, 0.22, foliage_fraction * leaf_mix);
}
