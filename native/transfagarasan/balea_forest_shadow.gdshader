shader_type spatial;
render_mode unshaded, cull_disabled;

#include "res://native/transfagarasan/balea_forest_lod.gdshaderinc"
#include "res://native/transfagarasan/balea_forest_season.gdshaderinc"

instance uniform float detail_progress = 0.0;
varying flat float proxy_coverage;

void vertex() {
    vec3 root = MODEL_MATRIX[3].xyz;
    float distance_m = distance(root, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
    float species = forest_species(INSTANCE_CUSTOM.y);
    float leaf = forest_leaf_retention(forest_phase(root, species, INSTANCE_CUSTOM.x), species);
    proxy_coverage = 1.0 - forest_detail_shadow(distance_m, detail_progress);
    if (proxy_coverage <= 0.0) {
        VERTEX = vec3(0.0);
    } else if (forest_evergreen(species)) {
        VERTEX.xz *= mix(0.94, 0.31, smoothstep(-0.49, 0.5, VERTEX.y));
        VERTEX.y = 0.58 + VERTEX.y * 0.84;
    } else {
        VERTEX.xz *= mix(0.26, 0.93, leaf);
        VERTEX.y = 0.70 + VERTEX.y * mix(0.42, 0.57, leaf);
    }
}

void fragment() {
    if (proxy_coverage < 1.0 && forest_lod_hash(FRAGCOORD.xy) >= proxy_coverage) {
        discard;
    }
}
