shader_type canvas_item;
render_mode unshaded;

void fragment() {
    vec2 centered = UV * 2.0 - 1.0;
    float vignette = smoothstep(0.25, 1.35, dot(centered * vec2(0.84, 0.78), centered * vec2(0.84, 0.78)));
    float top = 1.0 - smoothstep(0.0, 0.18, UV.y);
    float bottom = smoothstep(0.86, 1.0, UV.y);
    float alpha = 0.48 + 0.13 * vignette + 0.065 * max(top, bottom);
    vec3 tint = mix(vec3(0.026, 0.058, 0.081), vec3(0.016, 0.027, 0.048), vignette);
    COLOR = vec4(tint, alpha);
}
