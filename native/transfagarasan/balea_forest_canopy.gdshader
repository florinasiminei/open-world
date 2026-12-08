shader_type spatial;
render_mode cull_disabled, diffuse_burley, world_vertex_coords;

#include "res://native/transfagarasan/balea_forest_lod.gdshaderinc"
#include "res://native/transfagarasan/balea_forest_wind.gdshaderinc"
#include "res://native/transfagarasan/balea_forest_season.gdshaderinc"
#include "res://native/transfagarasan/sector_snow.gdshaderinc"
#include "res://native/transfagarasan/balea_forest_sun.gdshaderinc"

uniform sampler2D leaf_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leaf_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tree_uv_transform = vec4(1.0, 1.0, 0.0, 0.0);
uniform bool textured = false;
uniform bool has_normal_map = false;
uniform float texture_cutoff = 0.43;
uniform bool is_foliage = true;
uniform vec4 base_tint : source_color = vec4(1.0);
instance uniform vec3 root_in_mesh = vec3(0.0);
instance uniform float detail_progress = 0.0;
instance uniform bool has_distant_card = true;
// 1 is the detailed mesh, 2 is the simplified mesh, 0 draws the base or shadow mesh.
instance uniform int mesh_lod = 0;
instance uniform float refinement_progress = 1.0;
instance uniform bool stable_shadow_caster = false;
instance uniform bool has_shadow_proxy = false;
uniform float lod_distance_scale = 1.0;
const float ROADSIDE_TREE_END_M = 447.0;

uniform float snow_line_local = 1000000.0;
varying vec3 world_position;
varying vec3 world_normal;
varying flat vec2 tree;
varying flat float distance_to_tree;
varying flat float high_mesh_coverage;
varying flat float phase;
varying flat vec2 tree_root;

void vertex() {
    tree = INSTANCE_CUSTOM.xy;
    vec3 root = (MODEL_MATRIX * vec4(root_in_mesh, 1.0)).xyz;
    tree_root = root.xz;
    phase = forest_phase(root, forest_species(tree.y), tree.x);
    distance_to_tree = distance(root, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
    float height_m = INSTANCE_CUSTOM.z * 64.0;
    if (is_foliage && tree.y > 0.15 && distance_to_tree < 420.0 && height_m > 0.1 && !stable_shadow_caster) {
        float reach = clamp((VERTEX.y - root.y) / height_m, 0.0, 1.0);
        VERTEX.xz += broadleaf_sway(root, height_m, tree.x, reach, distance_to_tree)
            * smoothstep(0.33, 0.72, reach);
    }
    high_mesh_coverage = 0.0;
    if (mesh_lod != 0) {
        high_mesh_coverage = forest_mesh_refinement(distance_to_tree, tree.x, lod_distance_scale)
            * refinement_progress;
        if ((mesh_lod == 1 && high_mesh_coverage <= 0.0)
                || (mesh_lod == 2 && high_mesh_coverage >= 1.0)) {
            VERTEX = root;
        }
    }
    if (!has_distant_card && !stable_shadow_caster && distance_to_tree >= ROADSIDE_TREE_END_M) {
        VERTEX = root;
    }
    world_position = VERTEX;
    world_normal = NORMAL;
}

void fragment() {
    if (has_shadow_proxy) {
        float detail_shadow = forest_detail_shadow(distance_to_tree, detail_progress);
        if (detail_shadow <= 0.0 || forest_lod_hash(FRAGCOORD.xy) < 1.0 - detail_shadow) {
            discard;
        }
    }
    if (!stable_shadow_caster) {
        float distant_coverage = has_distant_card
            ? 1.0 - (1.0 - forest_lod_mix(distance_to_tree, tree.x, lod_distance_scale)) * detail_progress
            : smoothstep(350.0, ROADSIDE_TREE_END_M, distance_to_tree);
        float threshold = forest_lod_hash(FRAGCOORD.xy);
        float mesh_boundary = distant_coverage + (1.0 - distant_coverage) * high_mesh_coverage;
        if (threshold < distant_coverage
                || (mesh_lod == 1 && threshold >= mesh_boundary)
                || (mesh_lod == 2 && threshold < mesh_boundary)) {
            discard;
        }
    }
    float species = forest_species(tree.y);
    bool conifer = forest_evergreen(species);
    vec4 leaf = vec4(1.0);
    if (textured) {
        leaf = texture(leaf_texture, UV * tree_uv_transform.xy + tree_uv_transform.zw);
        float distance_softening = stable_shadow_caster ? 0.0 : 0.10 * smoothstep(82.0, 340.0, distance_to_tree);
        if (is_foliage && leaf.a < max(0.24, texture_cutoff - distance_softening)) {
            discard;
        }
    }
    if (is_foliage && !conifer) {
        // Stable speckle in crown-local UVs, no shimmer from changing camera angles.
        vec2 patch = floor(UV * 27.0) + tree.x * 91.0;
        float foliage_noise = fract(sin(dot(patch, vec2(27.27, 73.11))) * 4177.27);
        if (foliage_noise >= forest_leaf_retention(phase, species)) {
            discard;
        }
    }

    vec3 diffuse_leaf = is_foliage ? forest_leaf_color(leaf.rgb, phase, species, tree.x) : leaf.rgb * base_tint.rgb;
    float upward = smoothstep(0.14, 0.88, abs(normalize(world_normal).y));
    float snow = surface_snow(world_position.y, snow_line_local) * upward;
    snow *= is_foliage ? (conifer ? 0.76 : 0.27) : 0.21;
    ALBEDO = mix(diffuse_leaf * mix(0.86, 1.12, tree.x), vec3(0.73, 0.80, 0.85), snow);
    forest_transmission = is_foliage && !conifer ? 0.27 * (1.0 - snow) : 0.0;
    forest_sun_visibility = tree_sun_visibility(tree_root);
    ROUGHNESS = mix(0.86, 0.96, snow);
    SPECULAR = is_foliage ? 0.22 : 0.31;
    if (has_normal_map) {
        NORMAL_MAP = texture(leaf_normal, UV * tree_uv_transform.xy + tree_uv_transform.zw).rgb;
        NORMAL_MAP_DEPTH = 0.65;
    }
}
