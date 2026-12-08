shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled;

uniform float mark_clock = 0.0;
varying flat vec4 stamp;

void vertex() {
    stamp = INSTANCE_CUSTOM;
}

void fragment() {
    float age = (mark_clock - stamp.x) / max(stamp.y, 0.001);
    if (age >= 1.0) {
        discard;
    }
    float x = abs(UV.x - 0.5);
    float edge = 1.0 - smoothstep(0.33, 0.50, x + sin((UV.y + stamp.w) * 29.0) * 0.032);
    float ends = smoothstep(0.0, 0.074, UV.y) * (1.0 - smoothstep(0.93, 1.0, UV.y));
    float ribs = 0.5 + 0.5 * sin((UV.y - x * 0.47) * 27.0 + stamp.w * TAU);
    float imprint = mix(0.84 + 0.12 * ribs, 0.58 + 0.40 * ribs, stamp.z);
    float distance_fade = 1.0 - smoothstep(34.0, 100.0, length(VERTEX));
    ALBEDO = COLOR.rgb;
    ROUGHNESS = 0.92;
    SPECULAR = 0.08;
    ALPHA = COLOR.a * edge * ends * imprint * distance_fade * (1.0 - smoothstep(0.28, 1.0, age));
}
