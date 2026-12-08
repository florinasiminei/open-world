shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

varying vec3 world;

void vertex() {
    world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    vec3 p = world * .47;
    float wave = sin(p.x + p.z * 1.7 + TIME * .9) * sin(p.y * 1.3 - p.z * .6 + TIME * .6);
    float detail = sin(p.x * 2.8 - p.z * 1.8 + TIME * 1.5) * .5 + wave;
    float edge = pow(1.0 - max(dot(normalize(NORMAL), normalize(VIEW)), 0.0), 3.0);
    ALBEDO = mix(vec3(.045,.31,.36),vec3(.105,.46,.49), .46 + .12 * detail + .38 * edge);
    ROUGHNESS = .35;
    SPECULAR = .54;
    EMISSION = vec3(.027,.112,.12) * edge;
}
