shader_type fog;

uniform float ground_radius = 12800.0;
uniform float rain_density : hint_range(0.0, 1.0) = 0.0;
uniform float daylight : hint_range(0.0, 1.0) = 1.0;
uniform vec3 air_travel = vec3(0.0);

void fog() {
    float h = length(WORLD_POSITION) - ground_radius;
    float layer = (1.0 - smoothstep(2.0, 32.0, h)) * smoothstep(-24.0, -6.0, h);
    vec3 moved = WORLD_POSITION - air_travel * 0.44;
    float gust = sin(dot(moved, vec3(0.072, 0.001, 0.049)) + TIME * 0.28);
    gust *= sin(dot(moved, vec3(-0.041, 0.014, 0.088)) - TIME * 0.23);
    DENSITY = layer * rain_density * (0.0065 + gust * 0.0025);
    ALBEDO = vec3(0.62, 0.70, 0.75);
    EMISSION = vec3(0.012, 0.018, 0.024) * mix(0.21, 1.0, daylight);
}
