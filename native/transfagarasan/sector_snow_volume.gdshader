shader_type fog;

uniform float precipitation = 0.0;
uniform float snow_air_line;
uniform vec3 air_travel;
uniform float effect_clock;

void fog() {
    float frozen_fraction = smoothstep(0.0, 477.0, WORLD_POSITION.y - snow_air_line);
    vec3 advected = WORLD_POSITION - air_travel * 0.72 + vec3(0.0, effect_clock * 0.85, 0.0);
    float bands = sin(dot(advected, vec3(0.047, 0.027, -0.058)));
    float gusts = sin(dot(advected, vec3(-0.13, 0.031, -0.096)) + bands * 0.67);
    float local_density = 0.67 + 0.21 * bands + 0.12 * gusts;
    float edge = smoothstep(0.0, 0.18, min(UVW.x, 1.0 - UVW.x))
        * smoothstep(0.0, 0.22, min(UVW.y, 1.0 - UVW.y))
        * smoothstep(0.0, 0.18, min(UVW.z, 1.0 - UVW.z));
    DENSITY = 0.050 * precipitation * precipitation * frozen_fraction * local_density * edge;
    ALBEDO = vec3(0.80, 0.86, 0.91);
}
