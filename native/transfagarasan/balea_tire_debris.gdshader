shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

varying flat vec4 flight;

void vertex() {
    flight = INSTANCE_CUSTOM;
    vec3 center = (VIEW_MATRIX * MODEL_MATRIX[3]).xyz;
    float size = length(MODEL_MATRIX[0].xyz);
    float spin = flight.z * TAU + flight.x * mix(0.9, 2.8, flight.y);
    vec2 axis = vec2(cos(spin), sin(spin));
    vec2 offset = mat2(axis, vec2(-axis.y, axis.x)) * VERTEX.xy;
    offset.y *= mix(0.80, 1.65, flight.y);
    POSITION = PROJECTION_MATRIX * vec4(center + vec3(offset * size, 0.0), 1.0);
    VERTEX = vec3(offset * size, 0.0);
}

void fragment() {
    vec2 uv = UV * 2.0 - 1.0;
    float grain = sin(dot(uv, vec2(14.0, 9.0)) + flight.z * 77.0) * 0.07;
    float cloud = 1.0 - smoothstep(0.15, 0.94, length(uv) + grain);
    float body = mix(cloud * cloud, cloud, flight.y);
    float life = smoothstep(0.0, 0.12, flight.x) * (1.0 - smoothstep(0.36, 1.0, flight.x));
    ALBEDO = COLOR.rgb * mix(0.38, 0.89, flight.w);
    ALPHA = COLOR.a * body * life;
}
