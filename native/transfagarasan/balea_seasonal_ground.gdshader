shader_type spatial;
#include "res://native/transfagarasan/sector_snow.gdshaderinc"
render_mode cull_disabled, diffuse_burley;

uniform float seasonal_amount = 0.0;
uniform float snow_line_local = 1000000.0;
uniform bool flowers = false;
varying float visible_fraction;

void vertex() {
    float snow = surface_snow(MODEL_MATRIX[3].y, snow_line_local);
    float threshold = mix(0.28, 0.98, INSTANCE_CUSTOM.x);
    visible_fraction = smoothstep(threshold - 0.24, threshold, seasonal_amount) * (1.0 - snow);
    float growth = mix(0.65, 1.0, visible_fraction);
    VERTEX.xz *= growth;
    VERTEX.y *= mix(0.05, 1.0, visible_fraction);
}

void fragment() {
    if (visible_fraction < 0.07) {
        discard;
    }
    ALBEDO = COLOR.rgb * mix(0.72, 1.0, visible_fraction);
    ROUGHNESS = flowers ? 0.80 : 0.91;
    SPECULAR = 0.19;
}
