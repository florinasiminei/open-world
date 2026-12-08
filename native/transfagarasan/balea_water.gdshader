shader_type spatial;
render_mode cull_disabled;

#include "water_transmission.gdshaderinc"
#include "water_waves.gdshaderinc"

uniform float rain_strength = 0.0;
varying vec2 world_xz;

void vertex() {
    world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
    vec2 p = world_xz;
    vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
    float distance_m = distance(CAMERA_POSITION_WORLD, world);
    float footprint = max(length(dFdx(p)), length(dFdy(p)));
    float broad = water_wave_visibility(distance_m, footprint, vec2(12.0, 60.0), 2.8);
    float fine = water_wave_visibility(distance_m, footprint, vec2(2.0, 15.0), 7.5);
    vec2 slope = vec2(0.0);
    if (broad > 0.0) {
        slope -= water_wave(p, vec2(0.60, 0.80), vec2(2.8, 1.9), vec2(11.3 - TIME * 0.25, 8.2)).yz
            * (0.006 * broad);
    }
    if (fine > 0.0) {
        slope -= water_wave(p, vec2(0.92, -0.39), vec2(7.5, 5.2), vec2(4.1 - TIME * 0.19, 17.8)).yz
            * (0.002 * fine);
    }
    float rain = smoothstep(0.006, 0.80, rain_strength);
    float drops = water_wave_visibility(distance_m, footprint, vec2(5.0, 21.0), 9.0);
    if (rain > 0.0 && drops > 0.0) {
        slope += water_rain_ripples(p, rain) * drops * mix(0.016, 0.095, rain);
    }
    ALBEDO = vec3(0.080, 0.067, 0.049);
    ROUGHNESS = 0.078 + 0.025 * (1.0 - fine) + rain * mix(0.055, 0.105, 1.0 - drops);
    SPECULAR = 0.32;
    vec3 ripple = vec3(slope.x, 0.0, slope.y);
    NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(ripple, 0.0)).xyz);
    vec4 bottom = water_bottom(scene_depth, scene_color, SCREEN_UV, VERTEX, NORMAL, VIEW_MATRIX[1].xyz,
        PROJECTION_MATRIX, INV_PROJECTION_MATRIX, vec3(2.6, 1.9, 1.5));
    float fresnel = 0.02 + 0.98 * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
    EMISSION = bottom.rgb * (1.0 - fresnel);
    ALBEDO *= (1.0 - bottom.a) * (1.0 - fresnel);
}
