shader_type canvas_item;

uniform sampler2D topography : filter_linear, repeat_enable;
uniform vec3 globe_forward;
uniform vec3 globe_right;
uniform vec3 globe_up;

void fragment() {
    vec2 plane = UV * 2.0 - 1.0;
    float r2 = dot(plane, plane);
    float depth = sqrt(max(1.0 - r2, 0.0));
    vec3 surface = normalize(globe_right * plane.x - globe_up * plane.y + globe_forward * depth);
    vec2 geo = vec2(atan(surface.x, -surface.z) / TAU + 0.5,
                    0.5 - asin(clamp(surface.y, -1.0, 1.0)) / PI);
    vec3 ground = texture(topography, vec2(geo.x, clamp(geo.y, 0.002, 0.998))).rgb;
    vec2 grid_dist = abs(fract(geo * vec2(12.0, 6.0) + 0.5) - 0.5);
    float line = 1.0 - smoothstep(0.001, 0.008, min(grid_dist.x, grid_dist.y));
    float light = clamp(dot(vec3(plane, depth), vec3(-0.45, -0.5, 0.75)), 0.0, 1.0);
    vec3 color = ground * (0.50 + light * 0.53) + vec3(0.23, 0.55, 0.50) * line * 0.34;
    color += vec3(0.13, 0.55, 0.57) * pow(1.0 - depth, 4.0) * 0.75;
    COLOR = vec4(color, 1.0 - smoothstep(0.992, 1.0, r2));
}
