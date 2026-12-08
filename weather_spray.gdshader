shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, world_vertex_coords;

uniform float spray_level : hint_range(0.0, 1.0) = 0.0;
uniform float effect_daylight : hint_range(0.0, 1.0) = 1.0;
uniform float road_speed = 0.0;
uniform vec3 air_velocity = vec3(0.0);
varying float particle_opacity;
varying float random_seed;

void vertex() {
    float index = float(INSTANCE_ID + 1);
    vec3 hash = fract(sin(vec3(index * 9.91, index * 71.19, index * 31.52)) * 43758.5);
    float lifetime = mix(0.24, 0.55, hash.y);
    float age = fract(TIME / lifetime + hash.z);
    float seconds = age * lifetime;
    float tire = float(INSTANCE_ID % 2) * 2.0 - 1.0;
    vec3 right = normalize(MODEL_MATRIX[0].xyz);
    vec3 up = normalize(MODEL_MATRIX[1].xyz);
    vec3 back = normalize(MODEL_MATRIX[2].xyz);
    vec3 side = right * tire * (0.92 + mix(-0.15, 2.0, hash.x) * seconds);
    vec3 height = up * (0.17 + seconds * mix(0.8, 3.8, hash.z));
    vec3 trailing = back * (1.36 + seconds * (road_speed * mix(0.59, 0.98, hash.y) + 1.4));
    vec3 origin = MODEL_MATRIX[3].xyz + side + height + trailing + air_velocity * seconds * 0.38;
    float size = (0.14 + 0.89 * age) * mix(0.56, 1.30, hash.x);
    vec2 quad = UV - 0.5;
    VERTEX = origin + INV_VIEW_MATRIX[0].xyz * quad.x * size + INV_VIEW_MATRIX[1].xyz * quad.y * size * 0.72;
    particle_opacity = smoothstep(0.0, 0.12, age) * (1.0 - smoothstep(0.26, 1.0, age));
    random_seed = hash.y;
}

void fragment() {
    float r = length((UV - 0.5) * 2.0);
    float opacity = 1.0 - smoothstep(0.12, 1.0, r);
    float grain = 0.83 + 0.17 * sin(UV.x * 23.0 + random_seed * 6.0) * sin(UV.y * 19.0);
    ALBEDO = mix(vec3(0.23, 0.28, 0.36), vec3(0.69, 0.74, 0.77), effect_daylight);
    ALPHA = spray_level * particle_opacity * opacity * grain * mix(0.15, 0.21, effect_daylight);
}
