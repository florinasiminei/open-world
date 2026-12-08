shader_type spatial;

uniform float tire_radius_m = 0.41;
instance uniform vec3 hub_in_mesh = vec3(0.0);
instance uniform vec3 axle_in_mesh = vec3(1.0, 0.0, 0.0);
instance uniform float metres_per_unit = 1.0;
varying float wheel_radius;

void vertex() {
    vec3 hub_offset = VERTEX - hub_in_mesh;
    wheel_radius = length(hub_offset - axle_in_mesh * dot(hub_offset, axle_in_mesh)) * metres_per_unit;
}

void fragment() {
    float rubber = smoothstep(0.65, 0.71, wheel_radius / max(tire_radius_m, 0.05));
    ALBEDO = mix(vec3(0.34, 0.35, 0.36), vec3(0.013, 0.014, 0.015), rubber);
    METALLIC = mix(0.52, 0.0, rubber);
    ROUGHNESS = mix(0.39, 0.94, rubber);
    SPECULAR = mix(0.33, 0.12, rubber);
}
