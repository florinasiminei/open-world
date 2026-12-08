shader_type spatial;
render_mode cull_disabled;

#include "water_transmission.gdshaderinc"
#include "water_waves.gdshaderinc"

uniform bool mask_road = false;
uniform sampler2D road_mask : filter_linear, repeat_disable;
uniform vec2 mask_origin;
uniform vec2 mask_span = vec2(1.0);
uniform sampler2D shore_aggregate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D reflection_view : hint_default_black, filter_linear, repeat_disable;
uniform bool reflection_ready = false;
uniform float reflection_weight = 0.0;
uniform mat4 reflection_projection;
uniform vec2 lake_wind = vec2(0.0);
uniform float lake_storm = 0.0;
uniform float rain_strength = 0.0;
uniform vec3 lake_sun = vec3(0.35, 0.8, 0.44);
uniform vec4 swimmer = vec4(0.0);
uniform bool ocean = false;
uniform bool vidraru_reservoir = false;
uniform vec2 boat_position;
uniform vec2 boat_velocity;
varying vec3 world_position;
varying vec2 wave_origin;

const vec2 SWELL = vec2(0.57, 0.82);
const vec2 CROSS_SWELL = vec2(0.99, 0.12);

vec3 broad_waves(vec2 p) {
    return water_wave(p, SWELL, vec2(0.115, 0.071), vec2(13.8 - TIME * 0.082, 7.3))
        + 0.63 * water_wave(p, CROSS_SWELL, vec2(0.068, 0.052), vec2(4.2 - TIME * 0.047, 19.7));
}

void vertex() {
    world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    wave_origin = world_position.xz;
    if (ocean) {
        float distance_to_shore = 26.0;
        if (mask_road) {
            distance_to_shore *= textureLod(road_mask, (world_position.xz - mask_origin) / mask_span, 0.0).g;
        }
        float swell = smoothstep(0.8, 19.0, distance_to_shore) * mix(0.6, 1.8, lake_storm);
        vec3 displacement = vec3(0.0, broad_waves(wave_origin).x * swell, 0.0);
        world_position += displacement;
        VERTEX += inverse(mat3(MODEL_MATRIX)) * displacement;
    }
}

float wave_filter(float footprint, float frequency) {
    return 1.0 - smoothstep(0.35, 1.85, footprint * frequency);
}

vec4 project_water_reflection(sampler2D capture, mat4 projection, vec3 bend, float filter_radius, float bend_limit) {
    vec4 clip = projection * vec4(world_position, 1.0);
    vec2 uv = clip.xy / max(clip.w, 0.001) * vec2(0.5, -0.5) + 0.5;
    vec4 shifted = clip + projection * vec4(bend * max(1.0, clip.w) * 0.72, 0.0);
    vec2 distorted = shifted.xy / max(shifted.w, 0.001) * vec2(0.5, -0.5) + 0.5;
    vec2 offset = distorted - uv;
    uv += offset * inversesqrt(1.0 + dot(offset, offset) / (bend_limit * bend_limit));
    vec2 edge = min(uv, 1.0 - uv);
    float coverage = smoothstep(0.015, 0.17, min(edge.x, edge.y)) * step(0.001, clip.w);
    if (coverage <= 0.0) {
        return vec4(0.0);
    }
    vec2 spread = filter_radius / vec2(textureSize(capture, 0));
    // Prefilter subpixel silhouettes and reduce the phase change between
    // captures. Bilinear taps overlap to approximate a small Gaussian.
    vec3 color = 0.25 * (texture(capture, uv + spread * vec2(-0.74, -0.53)).rgb
        + texture(capture, uv + spread * vec2(0.53, -0.74)).rgb
        + texture(capture, uv + spread * vec2(0.74, 0.53)).rgb
        + texture(capture, uv + spread * vec2(-0.53, 0.74)).rgb);
    return vec4(color * coverage, coverage);
}

void fragment() {
    vec2 p = wave_origin;
    vec2 dx = dFdx(p);
    vec2 dy = dFdy(p);
    float footprint = max(length(dx), length(dy));
    float distance_m = distance(CAMERA_POSITION_WORLD, world_position);
    float shore_distance = 26.0;
    if (mask_road) {
        vec2 coast = texture(road_mask, (world_position.xz - mask_origin) / mask_span).rg;
        if ((coast.r < 0.53) == (UV.x < 0.5)) {
            discard;
        }
        shore_distance *= coast.g;
    }
    float offshore = smoothstep(0.8, 19.0, shore_distance);
    float wind_speed = length(lake_wind);
    float exposure = mix(0.36, 1.0, offshore);
    float gust_field = water_wave(p, SWELL, vec2(0.050, 0.024),
        vec2(9.4 - TIME * 0.009, 27.1 + TIME * 0.006)).x;
    float gust = smoothstep(-0.15, 0.29, gust_field + 0.14 * smoothstep(2.0, 8.0, wind_speed));
    float chop_amount = smoothstep(0.35, 7.5, wind_speed) * exposure * mix(0.04, 1.0, gust);
    float cross_wind = 0.48 + 0.22 * dot(lake_wind / max(wind_speed, 0.2), CROSS_SWELL);
    vec3 broad = broad_waves(p);
    // Drop each band before its crests fit inside a single pixel. Keep the
    // broad waves in the distance and fold unresolved detail into roughness.
    float macro = water_wave_visibility(distance_m, footprint, vec2(360.0, 1450.0), 0.115);
    float medium = water_wave_visibility(distance_m, footprint, vec2(26.0, 145.0), 0.48);
    float fine = water_wave_visibility(distance_m, footprint, vec2(7.0, 38.0), 2.2);
    float shelter = mix(0.27, 1.0, offshore);
    float broad_height = mix(0.032, 0.45, chop_amount) * shelter;
    if (ocean) {
        broad_height = offshore * mix(0.6, 1.8, lake_storm);
    }
    vec2 slope = -broad.yz * broad_height * macro;
    if (medium > 0.0) {
        vec2 chop = water_wave(p, SWELL, vec2(0.48, 0.22), vec2(2.4 - TIME * 0.18, 17.2)).yz;
        chop += cross_wind * water_wave(p, CROSS_SWELL, vec2(0.34, 0.29), vec2(23.9 - TIME * 0.13, 4.5)).yz;
        slope -= chop * medium * mix(0.009, 0.24, chop_amount);
    }
    if (fine > 0.0) {
        vec2 ripples = water_wave(p, SWELL, vec2(2.2, 0.94), vec2(5.1 - TIME * 0.42, 7.4)).yz;
        ripples += cross_wind * water_wave(p, CROSS_SWELL, vec2(1.5, 1.08), vec2(19.2 - TIME * 0.29, 13.8)).yz;
        float grouping = smoothstep(-0.42, 0.37, broad.x);
        slope -= ripples * fine * mix(0.003, 0.055, chop_amount) * mix(0.45, 1.0, grouping);
    }
    float rain = smoothstep(0.006, 0.80, rain_strength);
    float drops = water_wave_visibility(distance_m, footprint, vec2(5.0, 21.0), 9.0);
    if (rain > 0.0 && drops > 0.0) {
        slope += water_rain_ripples(p, rain) * drops * mix(0.016, 0.095, rain);
    }
    float foam = 0.0;
    if (ocean && shore_distance < 8.0) {
        float breaker = water_wave(p, SWELL, vec2(0.62, 0.31), vec2(1.4 - TIME * 0.25, 11.6)).x;
        foam = smoothstep(0.07, 0.38, breaker + broad.x * 0.4) * smoothstep(0.35, 1.25, shore_distance)
            * (1.0 - smoothstep(2.4, 8.0, shore_distance)) * medium;
    }
    float boat_speed = length(boat_velocity);
    if (boat_speed > 0.25 && footprint < 1.0) {
        vec2 ahead = boat_velocity / boat_speed;
        vec2 sideways = vec2(-ahead.y, ahead.x);
        vec2 delta = p - boat_position;
        float aft = -dot(ahead, delta);
        float lateral = dot(sideways, delta);
        if (aft > 0.0 && aft < 34.0) {
            float envelope = (1.0 - smoothstep(10.0, 34.0, aft)) * smoothstep(0.25, 2.0, aft);
            float arm = abs(lateral) - aft * 0.35;
            float wake = exp(-arm * arm / (1.1 + 0.11 * aft)) * envelope * smoothstep(0.25, 4.0, boat_speed);
            slope += sideways * sign(lateral) * sin(arm * 5.2) * wake * 0.15 * wave_filter(footprint, 5.2);
            foam = max(foam, wake * 0.72);
        }
    }
    if (swimmer.w > 0.0 && footprint < 0.72) {
        vec2 delta = p - swimmer.xz;
        float distance_m = length(delta);
        if (distance_m < 6.0) {
            float wake = cos(distance_m * 13.0 - TIME * 8.0) * wave_filter(footprint, 13.0);
            slope += delta / max(0.12, distance_m) * wake * swimmer.w * 0.029
                * exp(-distance_m * 0.68) * (1.0 - smoothstep(3.0, 6.0, distance_m));
        }
    }
    vec3 n = normalize(vec3(slope.x, 1.0, slope.y));
    bool above_water = CAMERA_POSITION_WORLD.y >= world_position.y;
    NORMAL = normalize(mat3(VIEW_MATRIX) * (above_water ? n : -n));
    vec3 deep_water = vidraru_reservoir ? vec3(0.012, 0.036, 0.029) : vec3(0.011, 0.030, 0.036);
    vec3 shore_color = vec3(0.060, 0.074, 0.054);
    float bottom_visibility = exp(-shore_distance * 0.29);
    if (bottom_visibility > 0.045 && footprint < 2.4) {
        vec3 sediment = textureGrad(shore_aggregate, p / 1.8, dx / 1.8, dy / 1.8).rgb;
        float detail = (1.0 - smoothstep(0.85, 2.4, footprint)) * smoothstep(0.045, 0.14, bottom_visibility);
        shore_color = mix(shore_color, sediment * vec3(0.26, 0.32, 0.26), detail * 0.72);
    }
    ALBEDO = mix(mix(deep_water, shore_color, bottom_visibility), vec3(0.68, 0.74, 0.75), foam * 0.68);
    float unresolved = ((1.0 - fine) * 0.055 + (1.0 - medium) * 0.035) * chop_amount;
    float rough_water = mix(0.049, 0.21, chop_amount) + unresolved + rain * mix(0.055, 0.105, 1.0 - drops);
    ROUGHNESS = mix(rough_water, 0.72, foam);
    SPECULAR = 0.36;
    if (!above_water) {
        // Looking from water into air produces a finite cone of transmitted
        // daylight. Beyond it, internal reflection stays dark and green.
        vec3 underwater_view = normalize(world_position - CAMERA_POSITION_WORLD);
        float incidence = max(dot(underwater_view, n), 0.0);
        float transmission = smoothstep(0.66, 0.74, incidence);
        vec3 through_surface = refract(underwater_view, -n, 1.333);
        float day = smoothstep(-0.15, 0.18, lake_sun.y);
        float glare = pow(max(dot(through_surface, lake_sun), 0.0), 22.0) * (1.0 - 0.65 * lake_storm);
        vec3 daylight = mix(vec3(0.10, 0.27, 0.29), vec3(0.075, 0.29, 0.40),
            clamp(through_surface.y, 0.0, 1.0));
        ALBEDO *= vec3(0.68, 0.93, 0.89);
        EMISSION = vec3(0.009, 0.032, 0.035) + (daylight + vec3(0.52, 0.40, 0.22) * glare)
            * transmission * mix(0.075, 0.72, day);
        SPECULAR = 0.12;
    } else {
        vec3 sight = normalize(CAMERA_POSITION_WORLD - world_position);
        float fresnel = 0.0204 + 0.9796 * pow(1.0 - clamp(dot(sight, n), 0.0, 1.0), 5.0);
        vec3 reflected_ray = reflect(-sight, n);
        vec3 bend = reflected_ray - reflect(-sight, vec3(0.0, 1.0, 0.0));
        float distance_fade = smoothstep(26.0, 180.0, distance_m);
        float grazing = 1.0 - smoothstep(0.025, 0.18, sight.y);
        // A grazing ray covers a long patch of water. Average its reflection
        // instead of stretching narrow fragments of the reflected silhouette.
        bend *= (1.0 - 0.55 * distance_fade) * (1.0 - 0.50 * grazing);
        float bend_limit = mix(0.029, 0.010, max(distance_fade, grazing));
        float filter_radius = mix(0.85, 3.4, smoothstep(0.06, 0.28, ROUGHNESS)) + 1.3 * grazing;
        vec4 capture = vec4(0.0);
        float capture_weight = reflection_weight * (1.0 - smoothstep(380.0, 1000.0, distance_m));
        if (reflection_ready && capture_weight > 0.0) {
            capture = project_water_reflection(reflection_view, reflection_projection, bend, filter_radius, bend_limit)
                * capture_weight;
        }
        float day = smoothstep(-0.13, 0.25, lake_sun.y);
        float sunset = smoothstep(-0.12, -0.025, lake_sun.y) * (1.0 - smoothstep(0.09, 0.26, lake_sun.y));
        float toward_sun = pow(max(dot(reflected_ray, lake_sun), 0.0), 8.0);
        vec3 horizon = mix(vec3(0.009, 0.016, 0.025), vec3(0.27, 0.36, 0.45), day)
            + vec3(0.36, 0.13, 0.043) * sunset * toward_sun;
        vec3 sky = mix(horizon, horizon * vec3(0.75, 0.88, 1.06), smoothstep(0.04, 0.68, reflected_ray.y));
        vec3 radiance = capture.rgb + sky * (1.0 - capture.a);
        float reflected = fresnel * mix(0.71, 1.0, offshore) * (1.0 - lake_storm * 0.36) * (1.0 - foam * 0.88);
        vec4 bottom = water_bottom(scene_depth, scene_color, SCREEN_UV, VERTEX, NORMAL, VIEW_MATRIX[1].xyz,
            PROJECTION_MATRIX, INV_PROJECTION_MATRIX, vec3(0.78, 0.34, 0.48));
        float clear_surface = (1.0 - reflected) * (1.0 - foam);
        EMISSION = radiance * reflected + bottom.rgb * clear_surface;
        ALBEDO *= (1.0 - reflected) * (1.0 - bottom.a * (1.0 - foam));
        SPECULAR = mix(0.32, 0.10, capture.a);
    }
}

