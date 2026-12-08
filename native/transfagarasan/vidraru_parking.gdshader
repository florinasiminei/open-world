shader_type spatial;
render_mode cull_disabled;
#include "res://native/transfagarasan/sector_snow.gdshaderinc"

uniform sampler2D aggregate_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float snow_line_local_m = 1000000.0;
uniform float wetness = 0.0;
varying vec3 world_p;

void vertex() {
    world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    float aggregate = texture(aggregate_map, world_p.xz * 0.53).g;
    float patches = texture(aggregate_map, world_p.xz * 0.082).r;
    float repair = smoothstep(0.36, 0.47, patches);
    vec3 asphalt = vec3(0.124, 0.123, 0.119) * mix(0.74, 1.40, aggregate);
    asphalt *= mix(0.80, 1.18, repair);
    float slot = abs(fract((UV.x + UV.y * 0.33) / 2.76 + 0.5) - 0.5) * 2.76;
    float width = max(fwidth(UV.x + UV.y * 0.33), 0.008);
    float stripe = (1.0 - smoothstep(0.044, 0.044 + width, slot)) * smoothstep(0.45, 0.60, UV.y);
    stripe *= smoothstep(3.0, 5.5, UV.x) * mix(0.61, 0.92, aggregate);
    vec3 painted = mix(asphalt, vec3(0.46, 0.46, 0.43), stripe * 0.74);
    float snow = surface_snow(world_p.y, snow_line_local_m);
    ALBEDO = mix(painted * mix(vec3(1.0), vec3(0.54, 0.59, 0.63), wetness),
        vec3(0.70, 0.75, 0.81), snow * 0.91);
    ROUGHNESS = mix(mix(0.86, 0.49, wetness), 0.83, snow);
}