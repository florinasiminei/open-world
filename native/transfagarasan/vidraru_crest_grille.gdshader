shader_type spatial;
render_mode cull_disabled;

float bars(float coordinate, float pitch, float thickness) {
    float distance_to_bar = abs(fract(coordinate / pitch + 0.5) - 0.5) * pitch;
    return 1.0 - smoothstep(thickness, thickness + max(fwidth(coordinate), 0.001), distance_to_bar);
}

void fragment() {
    float width = COLOR.g * 3.0;
    float frame = 1.0 - smoothstep(0.020, 0.032, min(min(UV.x, width - UV.x), min(UV.y, 0.40 - UV.y)));
    float grid = max(bars(UV.x, 0.077, 0.0065), bars(UV.y, 0.068, 0.0055));
    ALPHA = max(frame, grid);
    ALPHA_SCISSOR_THRESHOLD = 0.55;
    ALBEDO = vec3(0.44, 0.465, 0.47) * mix(0.76, 1.0, frame);
    ROUGHNESS = 0.61;
    METALLIC = 0.43;
}
