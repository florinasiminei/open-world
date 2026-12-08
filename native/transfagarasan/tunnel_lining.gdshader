shader_type spatial;
render_mode cull_disabled;
#include "res://native/transfagarasan/sector_snow.gdshaderinc"

uniform sampler2D aggregate_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform bool exterior = false;
uniform bool neutral_concrete = false;
uniform bool masonry = false;
uniform bool dam_sections = false;
uniform bool vidraru_concrete = false;
uniform bool vidraru_upstream_selected = false;
uniform vec2 vidraru_upstream;
uniform float vidraru_water_level;
uniform float vidraru_rain;
uniform bool galvanized_steel = false;
uniform float concrete_exposure = 0.0;
uniform bool gallery_column_paint = false;
uniform bool vidraru_cast_surface = false;
uniform float snow_line_local_m = 1000000.0;
varying vec3 world_position;
varying vec3 world_normal;
varying vec2 rail_finish;

float vidraru_band(float value, float period, float width) {
    float dist = abs(fract(value / period + 0.5) - 0.5) * period;
    float aa = max(fwidth(value), 0.008);
    return 1.0 - smoothstep(width, width + aa, dist);
}

void vertex() {
    world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
    rail_finish = COLOR.rg;
}

void fragment() {
    vec3 n = normalize(world_normal);
    float joint_width = fwidth(UV.x);
    if (galvanized_steel) {
        // Zinc darkens with exposure, with chalky replacement spans and
        // corrosion confined to worn areas instead of tinting the whole beam.
        vec2 rail_uv = vec2(dot(world_position.xz, vec2(0.76, 0.65)), world_position.y);
        float exposed = smoothstep(0.30, 0.67, texture(aggregate_map, rail_uv * vec2(0.042, 0.28)).g);
        float grain = texture(aggregate_map, rail_uv * vec2(7.5, 11.0)).r;
        float coating = texture(aggregate_map, rail_uv * vec2(0.34, 1.91) + 0.73).g;
        float rust = smoothstep(0.15, 0.31, coating) * smoothstep(0.73, 0.90, exposed);
        rust *= (1.0 - smoothstep(0.16, 0.34, coating)) * (0.32 + 0.68 * grain);
        rust = max(rust, rail_finish.y * mix(0.53, 0.95, coating));
        vec3 zinc = mix(vec3(0.50, 0.515, 0.53), vec3(0.27, 0.29, 0.30), exposed);
        ALBEDO = mix(zinc * mix(0.81, 1.17, grain), vec3(0.24, 0.115, 0.067), rust * 0.70);
        ROUGHNESS = mix(0.47, 0.79, exposed * 0.8 + rust * 0.2);
        SPECULAR = 0.44;
        METALLIC = mix(0.67, 0.20, exposed * 0.68 + rust * 0.32);
        if (rail_finish.x > 0.24) {
            vec3 paint = mix(vec3(0.67, 0.65, 0.60), vec3(0.48, 0.065, 0.050),
                step(0.75, rail_finish.x));
            if (rail_finish.y > 0.5) {
                paint = mix(vec3(0.041, 0.037, 0.027), vec3(0.70, 0.48, 0.043), step(0.75, rail_finish.x));
            }
            float loss = smoothstep(0.15, 0.26, grain) * (1.0 - smoothstep(0.20, 0.31, grain));
            ALBEDO = mix(paint * mix(0.82, 1.08, coating), ALBEDO, loss * 0.6);
            ROUGHNESS = mix(0.71, ROUGHNESS, loss);
            METALLIC *= loss;
        }
    } else {
        vec3 weights = pow(abs(n), vec3(4.0));
        weights /= max(dot(weights, vec3(1.0)), 0.001);
        vec3 uvw = world_position / 2.8;
        float aggregate = texture(aggregate_map, uvw.zy).r * weights.x
            + texture(aggregate_map, uvw.xz).r * weights.y
            + texture(aggregate_map, uvw.xy).r * weights.z;
        vec2 streak_uv = world_position.xz * 0.30 + vec2(world_position.y * 0.035);
        float seepage = smoothstep(0.35, 0.62, texture(aggregate_map, streak_uv).g);
        float ceiling = smoothstep(0.18, 0.78, abs(n.y));
        vec3 concrete = mix(vec3(0.24, 0.23, 0.210), vec3(0.32, 0.309, 0.280), ceiling);
        if (exterior) {
            concrete = mix(vec3(0.38, 0.356, 0.311), vec3(0.48, 0.454, 0.407), ceiling);
        }
        if (neutral_concrete) {
            concrete = mix(vec3(0.29, 0.296, 0.29), vec3(0.42, 0.423, 0.41), ceiling);
        }
        float repairs = 0.0;
        if (concrete_exposure > 0.0) {
            vec2 wall = vec2(dot(world_position.xz, normalize(abs(n.zx) + vec2(0.01))), world_position.y);
            float runoff = texture(aggregate_map, wall * vec2(0.68, 0.044)).g;
            float weathering = smoothstep(0.38, 0.65, runoff) * (1.0 - ceiling) * concrete_exposure;
            float formwork = texture(aggregate_map, wall * vec2(0.23, 3.2) + 0.37).r;
            repairs = smoothstep(0.51, 0.69, texture(aggregate_map, wall * 0.16 + 0.93).r);
            concrete *= mix(vec3(1.0), vec3(0.62, 0.66, 0.64), weathering * 0.75);
            concrete *= mix(0.88, 1.11, mix(0.5, formwork, concrete_exposure * (1.0 - ceiling)));
            concrete = mix(concrete, vec3(0.37, 0.37, 0.355), repairs * (0.24 + 0.16 * ceiling));
            seepage = max(seepage, weathering);
        }
        if (dam_sections && UV.y >= 0.0) {
            float distance_to_joint = min(UV.x, 1.0 - UV.x);
            float joint = 1.0 - smoothstep(.001, .008 + joint_width * .5, distance_to_joint);
            float variation = fract(sin(UV.y * 19.41 + 1.72) * 157.91);
            concrete *= mix(.93, 1.06, variation) * (1.0 - .24 * joint * (1.0 - ceiling * .66));
        }
        ALBEDO = concrete * mix(0.72, 1.36, aggregate) * (1.0 - seepage * 0.20);
        if (masonry) {
            float stone = smoothstep(0.045, 0.27, aggregate);
            ALBEDO = mix(vec3(0.077, 0.082, 0.076), vec3(0.31, 0.32, 0.30), stone);
        }
        float local_height = (UV.y < 0.0 ? 1.0 - UV.y : UV.y) - 2.0;
        if (gallery_column_paint && local_height >= 0.0 && local_height < 1.47) {
            float stripe = (UV.x + local_height * 1.12) * 3.8;
            float edge = max(0.008, fwidth(stripe));
            float pattern = smoothstep(0.5 - edge, 0.5 + edge, fract(stripe));
            vec3 faded_paint = mix(vec3(0.032, 0.032, 0.028), vec3(0.56, 0.40, 0.091), pattern);
            float wear = smoothstep(0.19, 0.69, aggregate);
            ALBEDO = mix(ALBEDO, faded_paint * mix(0.58, 1.0, wear), 0.78);
        }
        ROUGHNESS = mix(0.94 - repairs * 0.06, 0.70, seepage);
        SPECULAR = 0.23;
        if (vidraru_cast_surface) {
            vec2 wall = vec2(dot(world_position.xz, vec2(0.69, 0.72)), world_position.y);
            float cast = texture(aggregate_map, wall * vec2(1.16, 5.14)).g;
            float run = texture(aggregate_map, wall * vec2(1.72, 0.031) + 0.53).r;
            float mineral = smoothstep(0.35, 0.66, texture(aggregate_map, wall * vec2(0.22, 0.13)).g);
            float joints = vidraru_band(wall.y, 0.39, 0.014) * (1.0 - ceiling);
            vec3 cement = mix(vec3(0.22, 0.232, 0.229), vec3(0.51, 0.49, 0.446), mineral);
            cement *= mix(0.74, 1.17, cast) * (1.0 - joints * 0.13);
            ALBEDO = mix(cement, cement * vec3(0.55, 0.60, 0.63), vidraru_rain * (0.38 + run * 0.55));
            ROUGHNESS = mix(0.91, 0.61, vidraru_rain);
        }
        if (vidraru_concrete && UV.y >= 0.0 && ceiling < 0.65) {
            float arc = (UV.y + UV.x) * (307.0 / 22.0);
            float height = world_position.y - vidraru_water_level;
            vec2 wall = vec2(arc, height);
            float drizzle = texture(aggregate_map, wall * vec2(0.185, 0.007)).g;
            float rivulet = texture(aggregate_map, wall * vec2(1.37, 0.023) + 0.57).r;
            float clouding = texture(aggregate_map, wall * vec2(0.052, 0.055) - 0.31).r;
            float grain = texture(aggregate_map, wall * vec2(7.7, 7.7)).r;
            float section_line = vidraru_band(arc, 307.0 / 22.0, 0.025);
            float lifts = vidraru_band(height + 0.85, 2.0, 0.018);
            float plank = vidraru_band(height + 0.02 * sin(arc * 2.2), 0.31, 0.013);
            float runoff_track = texture(aggregate_map, wall * vec2(0.8, 0.012) + vec2(0.91, 0.23)).r;
            float lime_drain = smoothstep(0.49, 0.76, runoff_track) * (1.0 - smoothstep(1.2, 19.0, abs(height - 3.0)));
            float deeper_line = max(vidraru_band(height + 30.0, 34.0, 0.055),
                vidraru_band(height + 14.0, 63.0, 0.044));
            float upstream = float(vidraru_upstream_selected) * smoothstep(0.05, 0.40, dot(n.xz, vidraru_upstream));
            float water_stain = upstream * smoothstep(0.6, 0.96, drizzle + clouding * 0.35)
                * (1.0 - smoothstep(3.0, 13.0, abs(height + 1.2)));
            float bluegrey = mix(0.32, 0.57, smoothstep(0.07, 0.71, clouding));
            vec3 cast_concrete = bluegrey * vec3(1.02, 1.0, 0.94);
            float streak = smoothstep(0.28, 0.66, mix(drizzle, rivulet, 0.44));
            cast_concrete *= mix(1.11, 0.56, streak) * mix(0.86, 1.13, grain);
            // Mineral wash runs down the formwork and through lift joints.
            float washed = smoothstep(0.38, 0.77, rivulet) * smoothstep(0.12, 0.40, clouding);
            cast_concrete = mix(cast_concrete, vec3(0.57, 0.55, 0.49), washed * 0.36);
            cast_concrete = mix(cast_concrete, vec3(0.57, 0.57, 0.53), lime_drain * 0.25);
            cast_concrete *= 1.0 - 0.27 * section_line - 0.14 * lifts - 0.29 * deeper_line - 0.060 * plank;
            float wet = max(water_stain * 0.58, vidraru_rain * (0.25 + 0.60 * streak));
            ALBEDO = cast_concrete * mix(vec3(1.0), vec3(0.59, 0.65, 0.67), wet);
            ROUGHNESS = mix(0.91, 0.58, wet);
            AO = 1.0 - 0.19 * deeper_line - 0.12 * section_line;
        }
    }
    if (exterior) {
        float snow = surface_snow(world_position.y, snow_line_local_m) * smoothstep(0.30, 0.91, n.y);
        ALBEDO = mix(ALBEDO, vec3(0.74, 0.80, 0.85), snow);
        ROUGHNESS = mix(ROUGHNESS, 0.86, snow);
        METALLIC *= 1.0 - snow;
    }
}
