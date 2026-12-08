shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, world_vertex_coords;

uniform float rain_strength : hint_range(0.0, 1.0) = 0.0;
uniform float effect_daylight : hint_range(0.0, 1.0) = 1.0;
uniform vec3 air_velocity = vec3(0.0);
uniform vec3 air_travel = vec3(0.0);
uniform bool snowflakes = false;
uniform float effect_clock = -1.0;
varying float distance_fade;

vec3 hash_seed(float id) {
    return fract(sin(vec3(id * 91.21, id * 313.77, id * 29.61)) * 43758.5);
}

void vertex() {
    vec3 origin = MODEL_MATRIX[3].xyz;
    vec3 east = normalize(MODEL_MATRIX[0].xyz);
    vec3 up = normalize(MODEL_MATRIX[1].xyz);
    vec3 north = normalize(-MODEL_MATRIX[2].xyz);
    vec3 p = hash_seed(float(INSTANCE_ID + 1));
    vec3 volume = vec3(32.0, 20.0, 40.0);
    vec3 anchor = vec3(dot(origin, east), dot(origin, up), dot(origin, north));
    float clock = effect_clock >= 0.0 ? effect_clock : TIME;
    float wind_scale = snowflakes ? 0.72 : 1.0;
    vec3 wind = vec3(dot(air_velocity, east) * wind_scale, snowflakes ? mix(-0.55, -1.7, p.y) : -15.0 - p.y * 10.0, dot(air_velocity, north) * wind_scale);
    vec3 travel = vec3(dot(air_travel, east) * wind_scale, wind.y * clock, dot(air_travel, north) * wind_scale);
    if (snowflakes) {
        travel.xz += vec2(sin(clock * 1.1 + p.x * 23.0), cos(clock * 0.66 + p.z * 17.0)) * 0.42;
    }
    vec3 offset = mod(p * volume + travel - anchor + volume * 0.5, volume) - volume * 0.5;
    vec3 center = origin + east * offset.x + up * offset.y + north * offset.z;
    vec3 fall = snowflakes ? up : normalize(east * wind.x + up * wind.y + north * wind.z);
    vec3 toward_camera = center - CAMERA_POSITION_WORLD;
    vec3 cross_ribbon = normalize(cross(fall, toward_camera + vec3(0.0001, 0.0002, 0.0003)));
    float distance_m = length(toward_camera);
    float width = snowflakes ? mix(0.020, 0.061, p.z) : mix(0.016, 0.038, p.z);
    float length_m = snowflakes ? width : mix(0.21, 0.58, p.x);
    VERTEX = center + cross_ribbon * (UV.x - 0.5) * width + fall * (UV.y - 0.5) * length_m;
    distance_fade = smoothstep(0.35, 1.8, distance_m) * (1.0 - smoothstep(13.0, 25.0, distance_m));
}

void fragment() {
    float head = smoothstep(0.02, 0.38, UV.y) * (1.0 - smoothstep(0.62, 0.99, UV.y));
    float side = 1.0 - smoothstep(0.09, 0.50, abs(UV.x - 0.5));
    ALBEDO = mix(vec3(0.25, 0.32, 0.45), vec3(0.71, 0.79, 0.86), effect_daylight);
    ALPHA = head * side * distance_fade * rain_strength * mix(0.42, 0.57, effect_daylight);
    if (snowflakes) {
        ALBEDO = mix(vec3(0.46, 0.56, 0.72), vec3(0.89, 0.92, 0.96), effect_daylight);
        ALPHA = (1.0 - smoothstep(0.21, 0.50, length(UV - vec2(0.5)))) * distance_fade * rain_strength;
    }
}
