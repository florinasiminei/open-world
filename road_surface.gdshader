shader_type spatial;
#include "res://native/transfagarasan/sector_snow.gdshaderinc"
render_mode cull_back, specular_schlick_ggx;

uniform sampler2D asphalt_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D asphalt_normal_map : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D asphalt_roughness_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 photo_road_tone_m = vec2(-100.0);
uniform int photo_road_count;
uniform vec4 photo_road_zones[4];
uniform bool vidraru_asphalt = false;
uniform sampler2D distress_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform bool custom_corridor_surface = false;
uniform sampler2D road_snow : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float snow_line_local_m = 1000000.0;
uniform int corridor_pothole_count = 0;
// Across offset, station, transverse radius, longitudinal radius in metres.
uniform vec4 corridor_potholes[16];
// Local east, local south, depth in metres, shape phase in radians.
uniform vec4 corridor_pothole_shape[16];
uniform float corridor_waterlines[16];
uniform float corridor_settlements[16];
uniform bool gravel = false;
uniform float road_width = 10.0;
uniform float road_length = 1.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float rain_strength : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D weather_shelter : filter_nearest, repeat_disable;
uniform bool use_weather_shelter = false;
uniform float road_frost = 0.0;
uniform int pothole_count = 0;
// Across U, distance from the start in meters, radius in meters, depth in meters.
uniform vec4 pothole_spots[8];

varying vec3 world_p;

void vertex() {
    world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float road_hash(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1039, .0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float road_noise(vec2 position) {
    vec2 cell = floor(position);
    vec2 local = fract(position);
    vec2 factor = local * local * (3.0 - 2.0 * local);
    return mix(
        mix(road_hash(cell), road_hash(cell + vec2(1.0, 0.0)), factor.x),
        mix(road_hash(cell + vec2(0.0, 1.0)), road_hash(cell + vec2(1.0)), factor.x),
        factor.y
    );
}

float paint_band(float offset, float half_width, float aa) {
    return 1.0 - smoothstep(half_width - aa * .45, half_width + aa * .55, abs(offset));
}

vec2 rain_ripple(vec2 position, float pixel_size) {
    vec2 tiled = position * 3.8;
    vec2 cell = floor(tiled);
    float seed = road_hash(cell + 17.0);
    vec2 center = .28 + .44 * vec2(seed, road_hash(cell + 531.0));
    vec2 from_center = fract(tiled) - center;
    float radius = length(from_center);
    float age = fract(TIME * (1.4 + seed * .8) + seed * 13.7);
    float wave = radius - age * .28;
    float envelope = (1.0 - smoothstep(.025, .09, abs(wave))) *
        smoothstep(.0, .13, age) * (1.0 - smoothstep(.42, 1.0, age));
    float resolved = 1.0 - smoothstep(.028, .075, pixel_size);
    return from_center / max(radius, .001) * sin(wave * 61.0) * envelope * resolved;
}

float repair_probability(float zone) {
    float draw = mod(zone * zone * 37.0 + zone * 73.0 + 19.0, 101.0);
    float level = floor(draw * 6.0 / 101.0);
    return level < 1.0 ? 0.0 : 0.027 * pow(level, 1.45);
}

vec4 asphalt_patch(vec2 p, vec2 cell_size, float density, float salt, float wear, float pixel_size) {
    if (density < 0.0001) {
        return vec4(0.0);
    }
    vec2 grid = p / cell_size;
    vec2 id = floor(grid);
    float choice = road_hash(id + salt);
    if (choice > density) {
        return vec4(0.0);
    }
    float age = road_hash(id + salt + 173.0);
    float shape = road_hash(id + salt + 83.0);
    float width = mix(.13, .43, road_hash(id + salt + 9.0));
    float half_length = mix(.14, .44, road_hash(id + salt + 27.0));
    vec2 q = fract(grid) - vec2(.5);
    float tilt = (road_hash(id + salt + 63.0) - .5) * .55;
    q = mat2(vec2(cos(tilt), sin(tilt)), vec2(-sin(tilt), cos(tilt))) * q;
    vec2 uv = abs(q / vec2(width, half_length));
    float border = mix(max(uv.x, uv.y), sqrt(dot(uv, uv)), smoothstep(.18, .83, shape));
    border += (wear - .5) * mix(.05, .24, age);
    float aa = clamp(pixel_size * 0.75 / min(cell_size.x * width, cell_size.y * half_length), .018, .42);
    float visible = 1.0 - smoothstep(.26, .85, pixel_size);
    float fill = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, border);
    float seam = (1.0 - smoothstep(.02, .10 + aa, abs(border - 1.0))) * visible;
    float fill_height = mix(-.014, .009, road_hash(id + salt + 49.0));
    float relief = visible * fill_height * (1.0 - smoothstep(.79, 1.02, border));
    return vec4(fill, seam, age * fill, relief);
}

void fragment() {
    vec2 position = vec2((UV.x - .5) * road_width, UV.y);
    // Both sides of the corridor seam sample the scan in the same metre grid.
    vec2 material_position = custom_corridor_surface ? world_p.xz : position;
    vec2 tile = material_position / 2.10;
    vec2 uv_dx = dFdx(material_position);
    vec2 uv_dy = dFdy(material_position);
    vec3 pos_dx = dFdx(VERTEX);
    vec3 pos_dy = dFdy(VERTEX);
    float pixel_size = max(length(uv_dx), length(uv_dy));
    float paint_aa = max(.004, fwidth(position.x));
    float grain = road_noise(position * vec2(5.3, 5.9));
    float weathering = road_noise(position * vec2(.37, .13));
    float outside = 1.0;
    if (use_weather_shelter) {
        int last = textureSize(weather_shelter, 0).y * 1024 - 1;
        float sample_at = clamp(position.y * 0.25 - 0.5, 0.0, float(last));
        int index = int(sample_at);
        int next = min(index + 1, last);
        outside = mix(texelFetch(weather_shelter, ivec2(index % 1024, index / 1024), 0).r,
            texelFetch(weather_shelter, ivec2(next % 1024, next / 1024), 0).r, fract(sample_at));
    }
    float exposure = mix(0.20, 1.0, outside);
    float road_distance = max(.001, road_length);
    float depth = 0.0;
    float scar = 0.0;
    float bowl = 0.0;
    float exposed_edge = 0.0;
    float edge_aggregate = 0.0;
    float retained_water = 0.0;
    float water_depth_m = 0.0;
    float water_silt = 0.0;
    vec3 distress = vec3(0.0);
    if (custom_corridor_surface) {
        vec2 irregular_uv = (position + vec2(weathering * .105, 1.4)) / 9.0;
        distress = texture(distress_map, irregular_uv).rgb;
        distress *= .63 + .37 * road_noise(position * vec2(.11, .047));
        for (int i = 0; i < corridor_pothole_count; i++) {
            vec4 spot = corridor_potholes[i];
            vec4 shape = corridor_pothole_shape[i];
            vec2 from_spot = (position - spot.xy) / spot.zw;
            float catchment_radius = max(spot.z, spot.w) * 1.42;
            if (max(abs(from_spot.x), abs(from_spot.y)) > 1.33
                    || distance(world_p.xz, shape.xy) > catchment_radius + 0.26) {
                continue;
            }
            float phase = shape.w;
            float sag = corridor_settlements[i];
            int pattern = int(phase * (2.0 / PI));
            vec2 outline_uv = from_spot;
            if (sag < 0.5 && pattern == 2) {
                outline_uv.x += -0.19 * outline_uv.y + 0.12 * sin(outline_uv.y * PI);
            }
            float theta = atan(outline_uv.y, outline_uv.x + .000001);
            float spread = .66 + .52 * (.5 + .5 * sin(phase * 2.37));
            float edge = 1.0 + spread * (.066 * cos(2.0 * theta + phase) + .048 * sin(3.0 * theta - .81 * phase)
                + .021 * cos(5.0 * theta + 2.03 * phase));
            if (sag < 0.5 && pattern == 3) {
                edge += 0.077 * cos(4.0 * theta - phase) + 0.035 * sin(7.0 * theta + phase);
            }
            float radius_ratio = length(outline_uv) / edge;
            float flat_floor = vec4(0.13, 0.43, 0.25, 0.32)[pattern];
            float depression = mix(1.0 - smoothstep(flat_floor, 1.0, radius_ratio),
                1.0 - smoothstep(.03, 1.12, radius_ratio), sag);
            if (length(from_spot) < 1.27) {
                float local_depth = max(0.0, corridor_waterlines[i] - world_p.y);
                retained_water = max(retained_water, smoothstep(0.0, .0028, local_depth));
                if (local_depth > water_depth_m) {
                    water_depth_m = local_depth;
                    water_silt = mix(.18, .86, .5 + .5 * sin(shape.w * 2.71)) * mix(.72, 1.0, sag);
                }
            }
            float chips = road_noise(position * vec2(29.0, 37.0));
            float rim_distance = abs(radius_ratio - .97 + (chips - .5) * .028);
            float rim = (1.0 - smoothstep(.016, .10, rim_distance)) * (1.0 - sag);
            depth = max(depth, shape.z * depression);
            bowl = max(bowl, depression);
            scar = max(scar, rim * (.48 + chips * .52));
            exposed_edge = max(exposed_edge, rim * (.72 + chips * .28));
            float crumbled = (1.0 - smoothstep(.06, .20, rim_distance)) * smoothstep(.60, .85, chips) * (1.0 - sag);
            edge_aggregate = max(edge_aggregate, crumbled);
        }
    }
    for (int i = 0; i < 8; i++) {
        if (i >= pothole_count) {
            break;
        }
        vec4 spot = pothole_spots[i];
        float meters_forward = UV.y - spot.y;
        meters_forward -= round(meters_forward / road_distance) * road_distance;
        float from_center = length(vec2((UV.x - spot.x) * road_width, meters_forward));
        if (spot.z > .001 && from_center < spot.z * 1.10) {
            float radius_ratio = from_center / spot.z;
            float depression = 1.0 - smoothstep(.13, 1.0, radius_ratio);
            float chipped_edge = (1.0 - smoothstep(.037, .145, abs(radius_ratio - .91 + (grain - .5) * .24)));
            depth = max(depth, depression * max(.0, spot.w));
            scar = max(scar, chipped_edge * (.39 + grain * .61));
            bowl = max(bowl, depression);
        }
    }

    vec3 aggregate = texture(asphalt_map, tile).rgb;
    float aggregate_detail = 1.0 - smoothstep(.032, .20, pixel_size);
    vec2 texture_normal = vec2(0.0);
    vec2 scan_dx = dFdx(tile);
    vec2 scan_dy = dFdy(tile);
    if (aggregate_detail > .002) {
        texture_normal = (textureGrad(asphalt_normal_map, tile, scan_dx, scan_dy).rg * 2.0 - 1.0)
            * aggregate_detail;
    }
    float material_roughness = texture(asphalt_roughness_map, tile).r;
    float wheel_path = exp(-abs(abs(position.x) - road_width * .24) * 5.1);
    float edge_grime = smoothstep(.34, .49, abs(UV.x - .5));
    vec3 pavement = aggregate * mix(.79, .98, weathering) * (1.0 - wheel_path * .12);
    float shoulder_dust = edge_grime * mix(.27, .61, weathering);
    pavement = mix(pavement, pavement * vec3(.96, .91, .81), shoulder_dust);
    float repairs = 0.0;
    float repair_height = 0.0;
    float repair_age = 0.0;
    if (custom_corridor_surface) {
        float stretch = position.y / 720.0;
        float segment = floor(stretch);
        float transition = smoothstep(.91, 1.0, fract(stretch));
        float chance = mix(repair_probability(segment), repair_probability(segment + 1.0), transition) * outside;
        float aging = smoothstep(.0, .24, chance);
        distress *= aging;
        pavement *= mix(.92, 1.05, aging);
        vec4 small = asphalt_patch(position, vec2(.96, 2.64), chance, 39.0, grain, pixel_size);
        vec4 large = asphalt_patch(position + vec2(.51, 2.6), vec2(2.16, 8.6), chance * .64, 194.0, grain, pixel_size);
        vec4 patch = mix(large, small, small.x);
        repairs = max(small.x, large.x);
        repair_age = patch.z / max(.001, repairs);
        repair_height = small.w + large.w * (1.0 - small.x);
        pavement *= 1.0 - max(small.y, large.y) * mix(.14, .39, grain);
    }
    pavement = mix(pavement, pavement * mix(.62, 1.17, repair_age) * mix(.88, 1.10, grain), repairs * .88);
    pavement = mix(pavement, pavement * mix(.81, 1.13, grain), distress.g * .65);
    pavement *= 1.0 - distress.r * .66;
    pavement = mix(pavement, pavement * 1.40, distress.b * .58);
    pavement = mix(pavement, aggregate * vec3(.38, .36, .34), exposed_edge * .83);
    pavement = mix(pavement, aggregate * vec3(1.46, 1.32, 1.12), edge_aggregate * .76);
    float photo_tone = smoothstep(photo_road_tone_m.x - 55.0, photo_road_tone_m.x, position.y)
        * (1.0 - smoothstep(photo_road_tone_m.y, photo_road_tone_m.y + 55.0, position.y));
    float aggregate_luminance = dot(pavement, vec3(0.2126, 0.7152, 0.0722));
    pavement = mix(pavement, vec3(aggregate_luminance) * vec3(1.03, 1.06, 1.07) * 1.10,
        photo_tone * (0.89 - shoulder_dust * 0.26));
    if (!gravel) {
        for (int i = 0; i < photo_road_count; i++) {
            vec4 zone = photo_road_zones[i];
            float blend = smoothstep(zone.x - 24.0, zone.x, position.y)
                * (1.0 - smoothstep(zone.y, zone.y + 24.0, position.y));
            pavement = mix(pavement, vec3(aggregate_luminance * zone.z) * vec3(1.04, 1.02, 0.98),
                blend * zone.w * (1.0 - shoulder_dust * 0.38));
        }
    }
    if (vidraru_asphalt && !gravel) {
        float at_dam = smoothstep(61268.0, 61302.0, position.y) *
            (1.0 - smoothstep(61672.0, 61710.0, position.y));
        vec3 weathered_aggregate = vec3(aggregate_luminance * 1.24) * vec3(1.014, 1.014, 1.0);
        pavement = mix(pavement, weathered_aggregate, at_dam * (0.87 - shoulder_dust * 0.18));
    }
    vec3 gravel_tint = aggregate * vec3(1.32, 1.09, .76) + vec3(.10, .061, .031);
    vec3 dry_color = gravel ? mix(gravel_tint, gravel_tint * .72, wheel_path * .65) : pavement;

    float line_x = road_width * .5 - .50;
    float edge_line = paint_band(abs(position.x) - line_x, .057, paint_aa);
    float dash_pos = abs(mod(position.y, 13.0) - 3.48);
    float dash = 1.0 - smoothstep(3.48 - fwidth(position.y) * .5, 3.48 + max(.001, fwidth(position.y) * .5), dash_pos);
    float center_line = paint_band(position.x, .067, paint_aa) * dash;
    float worn = mix(.70, 1.0, smoothstep(.23, .62, grain)) * (1.0 - .42 * bowl - .57 * scar);
    float paint = gravel ? 0.0 : max(edge_line, center_line) * worn;
    vec3 line_pigment = mix(vec3(.71, .68, .59), vec3(.80, .56, .19), center_line);
    dry_color = mix(dry_color, line_pigment, paint * .88);
    dry_color *= 1.0 - bowl * .20 - scar * .28 - clamp(depth * 1.22, .0, .22);

    float damp = wetness * mix(.72, 1.0, weathering) * exposure;
    float puddle = 0.0;
    if (wetness > .15) {
        if (!custom_corridor_surface && wetness > .40) {
            float standing = road_noise(position * vec2(.75, .19)) * .64 + weathering * .24 + edge_grime * .24;
            puddle = smoothstep(.73, .85, standing + wetness * .35) * smoothstep(.40, .79, wetness);
        }
        puddle = max(puddle, custom_corridor_surface ? retained_water
            : smoothstep(.08, .68, bowl) * smoothstep(.15, .55, wetness));
        if (gravel) {
            puddle *= mix(.37, .93, bowl);
        }
    }
    vec3 wet_color = dry_color * mix(vec3(.60, .65, .71), vec3(.64, .69, .74), paint);
    puddle *= outside;
    float snow_amount = surface_snow(world_p.y + (weathering - 0.5) * 42.0, snow_line_local_m) * outside;
    float snow_cover = custom_corridor_surface ? snow_amount * mix(.99, .75, wheel_path) : 0.0;
    puddle *= 1.0 - snow_cover;
    vec3 surface_color = mix(dry_color, wet_color, damp) * (1.0 - puddle * .19);
    if (custom_corridor_surface && puddle > 0.0) {
        float water_column = 1.0 - exp(-water_depth_m * mix(8.0, 29.0, water_silt));
        vec3 sediment = mix(vec3(.023, .034, .032), vec3(.092, .066, .035), water_silt);
        surface_color = mix(surface_color, sediment, puddle * water_column * .85);
    }
    if (snow_cover > 0.0) {
        vec3 powder = texture(road_snow, world_p.xz / 3.1).rgb;
        surface_color = mix(surface_color, mix(vec3(.66, .72, .79), powder, .31), snow_cover);
    }
    ALBEDO = mix(surface_color, surface_color * vec3(1.09, 1.13, 1.19), road_frost * exposure * 0.55);
    float dry_roughness = clamp(.59 + material_roughness * .42 + distress.g * .08 + distress.b * .14 + repairs * mix(-.13, .09, repair_age), .58, .99);
    float surface_roughness = mix(dry_roughness, gravel ? .51 : .39, damp);
    float pooled_roughness = mix(.092, .032, smoothstep(.001, .042, water_depth_m));
    surface_roughness = mix(surface_roughness, pooled_roughness + rain_strength * .034, puddle);
    surface_roughness = mix(surface_roughness, 0.22, road_frost * exposure * 0.65);
    ROUGHNESS = mix(mix(surface_roughness, min(.65, surface_roughness + .04), paint * (1.0 - puddle)), .78, snow_cover);
    SPECULAR = mix(.23, .43, damp);

    // The road mesh has UVs and radial normals. Build a view-space frame from the
    // rasterized triangles so grades and real pothole slopes affect the reflection.
    float height_dx = dFdx(repair_height);
    float height_dy = dFdy(repair_height);
    float jacobian = uv_dx.x * uv_dy.y - uv_dx.y * uv_dy.x;
    if (abs(jacobian) > .000000001) {
        vec3 across = normalize((pos_dx * uv_dy.y - pos_dy * uv_dx.y) / jacobian);
        vec3 along = (pos_dy * uv_dx.x - pos_dx * uv_dy.x) / jacobian;
        along = normalize(along - across * dot(across, along));
        vec3 geometric = cross(across, along);
        geometric *= dot(geometric, NORMAL) < .0 ? -1.0 : 1.0;
        vec2 perturbation = texture_normal * mix(.65, .14, puddle);
        perturbation *= 1.0 - paint * .60;
        vec2 seam_slope = vec2(height_dx * uv_dy.y - height_dy * uv_dx.y,
            height_dy * uv_dx.x - height_dx * uv_dy.x) / jacobian;
        perturbation -= clamp(seam_slope, vec2(-.32), vec2(.32)) * (1.0 - puddle * .8);
        NORMAL = normalize(geometric + across * perturbation.x + along * perturbation.y);
    }
    if (puddle > .002) {
        vec2 waves = vec2(0.0);
        if (rain_strength > .01 && pixel_size < .075) {
            waves = rain_ripple(material_position, pixel_size) * rain_strength * outside
                * mix(.09, .18, smoothstep(.001, .03, water_depth_m));
        }
        vec3 flat_water = normalize(mat3(VIEW_MATRIX) * vec3(waves.x, 1.0, waves.y));
        NORMAL = normalize(mix(NORMAL, flat_water, puddle));
    }
}
