shader_type spatial;
#include "res://native/transfagarasan/sector_snow.gdshaderinc"
#include "res://native/transfagarasan/vidraru_cliff_photo.gdshaderinc"
#include "res://native/transfagarasan/terrain_horizon.gdshaderinc"
uniform sampler2D rock_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D alpine_cover_map : repeat_disable, filter_linear_mipmap;
uniform vec4 alpine_cover_bounds;
uniform bool alpine_cover_enabled = false;
uniform sampler2D soil_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D road_scan : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff_color : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff_arm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cliff_height : hint_default_black, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D scree_color : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D scree_arm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D scree_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform bool scree_enabled = false;
uniform bool dn7c_slope_refinement = false;
uniform bool terrain_color_masks = false;
uniform bool meadow_scan_enabled = false;
uniform sampler2D meadow_color : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D meadow_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 photo_talus = vec4(0.0, 0.0, 1.0, 1.0);
uniform int photo_zone_count;
uniform vec4 photo_zone_bounds[4];
uniform vec2 photo_zone_mix[4];
uniform bool cliff_height_enabled = false;
uniform sampler2D floor_color : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D floor_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D floor_arm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D verge_color : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D verge_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D verge_arm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D land_cover_map : hint_default_black, filter_linear, repeat_disable;
uniform vec4 land_cover_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool land_cover_enabled = false;
uniform bool scanned_detail = false;
uniform float road_scan_size = 2.5;
uniform float verge_wetness = 0.0;
uniform float gravel_shoulder = 0.0;
uniform bool verge_blend = false;
uniform float elevation_origin_m = 0.0;
uniform sampler2D snow_field : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float snow_line_m = 1000000.0;
uniform float autumn_color = 0.0;
uniform float spring_growth = 0.0;
uniform float fallen_leaves = 0.0;
uniform float summer_dryness = 0.0;
uniform float plant_dormancy = 0.0;
uniform float scan_detail_distance = 170.0;
uniform bool reservoir_shore = false;
uniform sampler2D reservoir_mask : filter_linear, repeat_disable;
uniform vec2 reservoir_origin;
uniform vec2 reservoir_span = vec2(1.0);
uniform float reservoir_level;
uniform vec3 reservoir_sun = vec3(0.0, 1.0, 0.0);
uniform float terrain_cloud_cover = 0.0;
uniform float reservoir_turbidity = 0.2;
uniform bool vidraru_rock_transition = false;
uniform vec2 vidraru_rock_origin;
uniform vec4 vidraru_west_rock = vec4(428.0, 26500.0, 161.0, 208.0);
uniform float night_landscape_fill = 0.0;
varying vec3 world_p;
varying vec3 world_n;
varying float terrain_sun_visibility;
varying vec4 terrain_masks;

// Metric, world-anchored variation for the broad material blend. Unlike a
// magnified repeating scan, neighbouring cells have different values.
float terrain_hash(vec2 cell) {
    vec3 hash = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
    hash += dot(hash, hash.yzx + 33.33);
    return fract((hash.x + hash.y) * hash.z);
}
vec2 cliff_uv(vec2 uv, vec2 dx, vec2 dy, vec2 offset) {
    float height = textureGrad(cliff_height, uv, dx, dy).r;
    return uv + offset * (height - 0.5);
}
float terrain_variation(vec2 p) {
    vec2 cell = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = terrain_hash(cell);
    float b = terrain_hash(cell + vec2(1.0, 0.0));
    float c = terrain_hash(cell + vec2(0.0, 1.0));
    float d = terrain_hash(cell + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
void vertex() {
    world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
    terrain_masks = COLOR;
    terrain_sun_visibility = dn7c_slope_refinement
        ? terrain_solar_visibility(world_p.xz, reservoir_sun) : 1.0;
}
void fragment() {
    vec3 n = normalize(world_n);
    vec2 ground = world_p.xz;
    // Measure the pixel footprint before taking per-fragment material branches.
    vec3 world_dx = dFdx(world_p);
    vec3 world_dy = dFdy(world_p);
    float view_distance = length(VERTEX);
    float grazing = 1.0 - smoothstep(0.10, 0.48, abs(dot(NORMAL, VERTEX / max(view_distance, 0.001))));
    float filter_width = 1.0 + 0.26 * grazing;
    vec3 dx = world_dx * filter_width;
    vec3 dy = world_dy * filter_width;
    float footprint = max(length(world_dx), length(world_dy));
    float relief_visibility = 1.0 - smoothstep(0.06, 0.38, footprint);
    float normal_width = 1.0 + 0.28 * grazing;
    vec2 oblique = vec2(0.8 * ground.x + 0.6 * ground.y, -0.6 * ground.x + 0.8 * ground.y);
    float landscape = terrain_variation(oblique / 410.0);
    float patches = terrain_variation(ground / 93.0);
    float coarse = clamp(0.5 + (landscape - 0.5) * 0.72 + (patches - 0.5) * 0.45, 0.0, 1.0);
    float elevation = elevation_origin_m + world_p.y;
    float alpine = smoothstep(1740.0, 2160.0, elevation + (coarse - 0.5) * 145.0);
    float lowland = 1.0 - smoothstep(420.0, 1150.0, elevation);
    vec3 land_cover = vec3(0.0);
    if (land_cover_enabled) {
        vec2 cover_uv = (ground - land_cover_bounds.xy) / land_cover_bounds.zw;
        if (all(greaterThanEqual(cover_uv, vec2(0.0))) && all(lessThanEqual(cover_uv, vec2(1.0)))) {
            land_cover = texture(land_cover_map, cover_uv).rgb;
        }
    }
    // Sample oblique 3D sections, so the warp also varies up a vertical face.
    float fracture = terrain_variation((ground + world_p.y * vec2(0.61, -0.39)) / 9.7);
    float weathered = terrain_variation((oblique + world_p.y * vec2(-0.49, 0.84)) / 21.3);
    // Let joints pinch out where the broader weathering field changes.
    float joint_offset = fracture - mix(0.37, 0.62, weathered);
    float joint_filter = fwidth(joint_offset);
    float joint = (1.0 - smoothstep(0.025, 0.13 + joint_filter, abs(joint_offset)))
        * smoothstep(0.29, 0.67, weathered) * (1.0 - smoothstep(0.06, 0.26, joint_filter));
    vec3 rock_position = world_p + vec3(fracture - 0.5, weathered - 0.5, fracture + weathered - 1.0)
        * vec3(2.8, 3.9, 2.4);
    vec3 rock_dx = dFdx(rock_position) * filter_width;
    vec3 rock_dy = dFdy(rock_position) * filter_width;
    vec3 scree_uv = (rock_position + (weathered - 0.5) * vec3(24.0, 9.0, -17.0)) / 50.0;
    vec3 scree_dx = dFdx(scree_uv) * filter_width;
    vec3 scree_dy = dFdy(scree_uv) * filter_width;
    float exposure = smoothstep(0.16, 0.49,
        1.0 - n.y + 0.19 * (coarse - 0.43) + 0.12 * (fracture - 0.5));
    float alpine_scree = smoothstep(0.20, 0.77, coarse + 0.15 * (1.0 - n.y));
    float ridge = exposure + (1.0 - exposure) * alpine * mix(0.14, 0.34, alpine_scree);
    vec2 talus_delta = (ground - photo_talus.xy) / photo_talus.zw;
    float photo_scree = step(2.0, photo_talus.z)
        * (1.0 - smoothstep(0.30, 1.0, length(talus_delta) + (fracture - 0.5) * 0.27))
        * smoothstep(0.06, 0.24, 1.0 - n.y) * smoothstep(0.30, 0.66, weathered);
    vec2 photo_overlay = vec2(0.0);
    for (int i = 0; i < photo_zone_count; i++) {
        vec4 zone = photo_zone_bounds[i];
        vec2 delta = (ground - zone.xy) / zone.zw;
        float weight = 1.0 - smoothstep(0.22, 1.0, length(delta) + 0.29 * (fracture - 0.5));
        photo_overlay = max(photo_overlay, weight * photo_zone_mix[i]);
    }
    photo_scree = max(photo_scree, photo_overlay.y * smoothstep(0.03, 0.21, 1.0 - n.y));
    ridge = max(ridge, photo_scree * 0.82);
    float exposed_alpine = 0.0;
    if (alpine_cover_enabled) {
        vec2 uv = (ground - alpine_cover_bounds.xy) / alpine_cover_bounds.zw;
        if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
            vec4 cover = texture(alpine_cover_map, uv);
            float edge = min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y));
            float slope = 1.0 - n.y;
            float open_slope = smoothstep(1580.0, 1860.0, elevation) * (1.0 - cover.b);
            float cliff = smoothstep(0.18, 0.41, slope + 0.12 * (coarse - 0.4));
            exposed_alpine = float(cover.a > 0.0) * smoothstep(0.0, 0.04, edge)
                * max(cover.r * mix(0.48, 1.0, smoothstep(0.04, 0.25, slope)), open_slope * cliff * 0.65);
            ridge = max(ridge, exposed_alpine);
            // ESA shrub and tree cover suppress speculative rock on gentler slopes.
            float vegetated = max(cover.g, cover.b) * (1.0 - smoothstep(0.18, 0.43, slope));
            ridge = mix(ridge, exposure * 0.55, vegetated * smoothstep(0.0, 0.04, edge));
        }
    }
    vec3 weights = pow(abs(n), vec3(5.0));
    weights /= max(dot(weights, vec3(1.0)), 0.001);
    vec3 rock_top = textureGrad(rock_map, rock_position.xz * 0.18, rock_dx.xz * 0.18, rock_dy.xz * 0.18).rgb;
    vec3 rock = rock_top;
    float side_blend = smoothstep(0.025, 0.075, max(weights.x, weights.z));
    if (side_blend > 0.0) {
        vec3 triplanar = rock_top;
        if (view_distance < 520.0) {
            triplanar = textureGrad(rock_map, rock_position.zy * 0.18, rock_dx.zy * 0.18, rock_dy.zy * 0.18).rgb * weights.x
                + rock_top * weights.y
                + textureGrad(rock_map, rock_position.xy * 0.18, rock_dx.xy * 0.18, rock_dy.xy * 0.18).rgb * weights.z;
        }
        if (view_distance > 380.0) {
            vec3 far_rock = vec3(0.18 + 0.17 * weathered + 0.14 * fracture);
            triplanar = mix(triplanar, far_rock, smoothstep(380.0, 520.0, view_distance));
        }
        rock = mix(rock_top, triplanar, side_blend);
    }
    vec3 soil = textureGrad(soil_map, ground * 0.46, dx.xz * 0.46, dy.xz * 0.46).rgb;
    if (!verge_blend) {
        ridge = max(ridge, gravel_shoulder);
    }
    float meadow = smoothstep(0.27, 0.67, coarse + 0.11 * lowland) * (1.0 - land_cover.r * 0.62);
    vec3 grass = mix(vec3(0.049, 0.082, 0.033), vec3(0.181, 0.225, 0.081), meadow);
    grass *= (0.81 + soil * 0.82) * mix(vec3(1.0), vec3(1.14, 0.97, 0.79), alpine);
    vec3 spring_grass = mix(vec3(0.046, 0.142, 0.042), vec3(0.13, 0.28, 0.069), meadow) * (0.75 + soil);
    grass = mix(grass, spring_grass, spring_growth * mix(0.65, 0.96, lowland));
    float exposed_meadow = smoothstep(0.30, 0.74, (coarse + meadow) * 0.5 + 0.16 * lowland);
    grass = mix(grass, vec3(0.29, 0.215, 0.081) * (0.61 + soil.g),
        summer_dryness * exposed_meadow * mix(0.87, 0.40, alpine));
    vec3 autumn_grass = mix(vec3(0.089, 0.084, 0.031), vec3(0.32, 0.201, 0.067), meadow);
    grass = mix(grass, autumn_grass * (0.68 + soil.g), autumn_color * (0.70 + 0.22 * meadow));
    grass = mix(grass, vec3(0.128, 0.105, 0.072) * (0.55 + soil.g), plant_dormancy * 0.89);
    vec3 crops = mix(vec3(0.09, 0.22, 0.055), vec3(0.29, 0.20, 0.081),
        clamp(summer_dryness * 0.62 + autumn_color * 0.45 + plant_dormancy * 0.75, 0.0, 1.0));
    grass = mix(grass, crops * mix(0.74, 1.31, patches), land_cover.g * (1.0 - exposure) * 0.76);
    grass = mix(grass, vec3(0.21, 0.196, 0.174) * (0.7 + soil.g), land_cover.b * 0.63);
    float meadow_scan_weight = 0.0;
    vec2 meadow_uv = (ground + vec2(fracture, weathered) * 1.8) / 15.0;
    if (dn7c_slope_refinement && (!verge_blend || UV.x > 0.12)) {
        float mountain_meadow = (terrain_color_masks && !verge_blend ? terrain_masks.a
            : smoothstep(1220.0, 1870.0, elevation))
            * (1.0 - land_cover.r) * (1.0 - max(land_cover.b, land_cover.g));
        float turf = smoothstep(0.26, 0.73, weathered * 0.57 + fracture * 0.21 + coarse * 0.22);
        float bare_ground = smoothstep(0.49, 0.76, 0.62 * (1.0 - n.y) + 0.42 * fracture + 0.16 * soil.g);
        vec3 live_turf = mix(vec3(0.062, 0.090, 0.035), vec3(0.152, 0.183, 0.072), turf);
        vec3 dry_turf = mix(vec3(0.123, 0.107, 0.051), vec3(0.243, 0.198, 0.093), turf);
        float cured = clamp(summer_dryness * 0.53 + autumn_color * 0.63 + plant_dormancy, 0.0, 1.0);
        vec3 meadow_tone = mix(live_turf, dry_turf, cured);
        meadow_tone = mix(meadow_tone, vec3(0.171, 0.153, 0.116), bare_ground * 0.67);
        meadow_tone *= mix(0.76, 1.28, soil.g * 0.70 + fracture * 0.30);
        meadow_scan_weight = mountain_meadow * (1.0 - smoothstep(0.52, 0.84, 1.0 - n.y));
        if (verge_blend) {
            meadow_scan_weight *= smoothstep(0.12, 0.85, UV.x);
        }
        if (meadow_scan_enabled && meadow_scan_weight > 0.005) {
            vec3 scan = textureGrad(meadow_color, meadow_uv, dx.xz / 15.0, dy.xz / 15.0).rgb;
            // A rotated, wider sample breaks up repeated patches across the mountainside.
            vec3 wide = textureGrad(meadow_color, vec2(-ground.y, ground.x) / 57.0,
                vec2(-dx.z, dx.x) / 57.0, vec2(-dy.z, dy.x) / 57.0).rgb;
            vec3 field = mix(scan, wide, 0.22 + 0.26 * patches);
            float foliage = smoothstep(0.012, 0.105, field.g - field.b);
            vec3 seasonal = mix(vec3(0.83, 1.12, 0.94), vec3(1.14, 0.92, 0.78), cured);
            field *= mix(vec3(1.0), seasonal, foliage);
            meadow_tone = mix(meadow_tone, field, meadow_scan_weight * 0.88);
        }
        grass = mix(grass, meadow_tone * mix(1.0, 0.75, verge_wetness), mountain_meadow * 0.82);
    }
    float litter_mask = fallen_leaves * (1.0 - alpine) * smoothstep(0.23, 0.63, soil.g * 0.68 + patches * 0.32)
        * (1.0 - 0.43 * meadow) * (1.0 - ridge);
    vec3 litter = mix(vec3(0.208, 0.073, 0.024), vec3(0.319, 0.163, 0.052), coarse) * (0.64 + soil.g);
    vec3 stone = mix(vec3(0.16, 0.147, 0.12), vec3(0.34, 0.32, 0.282), coarse);
    stone = mix(stone, mix(vec3(0.177, 0.183, 0.178), vec3(0.37, 0.36, 0.326), coarse), exposed_alpine);
    stone *= 0.60 + rock * 1.42;
    grass *= mix(vec3(1.0), vec3(0.75, 1.12, 0.82), photo_overlay.x);
    vec3 surface = mix(grass, stone, ridge);
    float distant_forest_floor = land_cover.r * (1.0 - ridge) * smoothstep(75.0, 235.0, view_distance);
    surface *= mix(1.0, mix(0.55, 0.76, patches), distant_forest_floor);
    float roughness = mix(0.98, 0.84, ridge);
    float specular = 0.20;
    float relief = mix(soil.g, rock.r + (fracture - 0.5) * 0.34, ridge);
    float occlusion = 1.0;
    vec3 normal_detail = vec3(0.0);
    float detail_range = 1.0 - smoothstep(scan_detail_distance * 0.28, scan_detail_distance, view_distance);
    float exposed_joint = joint * smoothstep(0.28, 0.80, ridge) * (1.0 - smoothstep(0.85, 3.0, footprint));
    if (scanned_detail) {
        // The small-scale warp breaks recurring seams within each face of the scan.
        // Fade it before its bends become smaller than the screen footprint.
        float bend = terrain_variation((vec2(world_p.x - world_p.z, world_p.y) + ground.yx * 0.41) / 3.6);
        float bend_strength = 1.0 - smoothstep(0.20, 1.05, footprint);
        vec3 cliff_lattice = (rock_position + (bend - 0.5) * vec3(1.7, -0.75, -1.6) * bend_strength) / 2.4;
        vec2 floor_lattice = ground / 3.2;
        vec3 gx = dFdx(cliff_lattice) * filter_width;
        vec3 gy = dFdy(cliff_lattice) * filter_width;
        vec2 fx = dx.xz / 3.2;
        vec2 fy = dy.xz / 3.2;
        if (detail_range > 0.0) {
            // Fade each scan's weight to zero before omitting its texture reads.
            float cliff_blend = ridge * smoothstep(0.015, 0.08, ridge);
            cliff_blend = mix(cliff_blend, 1.0, smoothstep(0.93, 0.985, ridge));
            vec3 detailed_color = vec3(0.0);
            vec2 props = vec2(0.0);
            vec3 bump = vec3(0.0);
            if (cliff_blend < 1.0) {
                vec3 earth = textureGrad(floor_color, floor_lattice, fx, fy).rgb;
                vec2 earth_n = textureGrad(floor_normal, floor_lattice, fx * normal_width, fy * normal_width).rg * 2.0 - 1.0;
                float grass_cover = meadow_scan_enabled ? meadow_scan_weight : 0.0;
                if (grass_cover > 0.005) {
                    vec2 tuft = textureGrad(meadow_normal, meadow_uv, dx.xz / 15.0, dy.xz / 15.0).rg * 2.0 - 1.0;
                    earth_n = mix(earth_n, tuft, grass_cover);
                }
                float earth_weight = 1.0 - cliff_blend;
                detailed_color = mix(grass, earth * vec3(0.81, 0.90, 0.81),
                    mix(0.30, 0.79, 1.0 - meadow) * (1.0 - grass_cover * 0.91)) * earth_weight;
                props = textureGrad(floor_arm, floor_lattice, fx, fy).rg * earth_weight;
                bump = vec3(earth_n.x, 0.0, earth_n.y) * earth_weight;
            }
            if (cliff_blend > 0.0) {
                // The scan's normal map carries the fine relief here.
                relief = mix(relief, 0.38, detail_range * cliff_blend);
                vec2 uv_x = cliff_lattice.zy;
                vec2 uv_y = cliff_lattice.xz;
                vec2 uv_z = cliff_lattice.xy;
                float depth = (1.0 - smoothstep(12.0, 30.0, view_distance)) * cliff_blend;
                if (cliff_height_enabled && depth > 0.0) {
                    vec3 view_world = mat3(INV_VIEW_MATRIX) * VIEW;
                    // Bound the offset at grazing angles.
                    vec3 parallax = (view_world - n * dot(view_world, n))
                        * (0.055 * depth / max(0.30, dot(n, view_world)));
                    uv_x = cliff_uv(uv_x, gx.zy, gy.zy, parallax.zy);
                    uv_y = cliff_uv(uv_y, gx.xz, gy.xz, parallax.xz);
                    uv_z = cliff_uv(uv_z, gx.xy, gy.xy, parallax.xy);
                }
                vec3 c = textureGrad(cliff_color, uv_x, gx.zy, gy.zy).rgb * weights.x
                    + textureGrad(cliff_color, uv_y, gx.xz, gy.xz).rgb * weights.y
                    + textureGrad(cliff_color, uv_z, gx.xy, gy.xy).rgb * weights.z;
                vec2 arm = textureGrad(cliff_arm, uv_x, gx.zy, gy.zy).rg * weights.x
                    + textureGrad(cliff_arm, uv_y, gx.xz, gy.xz).rg * weights.y
                    + textureGrad(cliff_arm, uv_z, gx.xy, gy.xy).rg * weights.z;
                vec2 nx = textureGrad(cliff_normal, uv_x, gx.zy * normal_width, gy.zy * normal_width).rg * 2.0 - 1.0;
                vec2 ny = textureGrad(cliff_normal, uv_y, gx.xz * normal_width, gy.xz * normal_width).rg * 2.0 - 1.0;
                vec2 nz = textureGrad(cliff_normal, uv_z, gx.xy * normal_width, gy.xy * normal_width).rg * 2.0 - 1.0;
                vec3 cliff_bump = vec3(0.0, nx.y, nx.x) * weights.x
                    + vec3(ny.x, 0.0, ny.y) * weights.y + vec3(nz.x, nz.y, 0.0) * weights.z;
                c = mix(c, vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), 0.36);
                detailed_color += c * vec3(0.87, 0.94, 1.0) * mix(0.84, 1.15, weathered) * cliff_blend;
                props += arm * cliff_blend;
                bump += cliff_bump * cliff_blend;
            }
            surface = mix(surface, detailed_color, detail_range);
            roughness = mix(roughness, clamp(props.y, 0.58, 0.98), detail_range);
            occlusion = mix(1.0, clamp(props.x, 0.40, 1.0), detail_range * 0.65);
            normal_detail = bump * detail_range * 0.60;
        }
    }
    if (!verge_blend) {
        float scree_weight = smoothstep(0.26, 0.67, ridge)
            * (1.0 - land_cover.r) * smoothstep(1450.0, 1950.0, elevation)
            * mix(0.35, 0.82, smoothstep(0.23, 0.72, weathered))
            * (1.0 - smoothstep(280.0, 520.0, view_distance));
        if (!dn7c_slope_refinement && scree_enabled && scree_weight > 0.01) {
            // A stable slope blend avoids a projection flip as the surface turns.
            vec3 color = textureGrad(scree_color, scree_uv.zy, scree_dx.zy, scree_dy.zy).rgb * weights.x
                + textureGrad(scree_color, scree_uv.xz, scree_dx.xz, scree_dy.xz).rgb * weights.y
                + textureGrad(scree_color, scree_uv.xy, scree_dx.xy, scree_dy.xy).rgb * weights.z;
            vec2 arm = textureGrad(scree_arm, scree_uv.zy, scree_dx.zy, scree_dy.zy).rg * weights.x
                + textureGrad(scree_arm, scree_uv.xz, scree_dx.xz, scree_dy.xz).rg * weights.y
                + textureGrad(scree_arm, scree_uv.xy, scree_dx.xy, scree_dy.xy).rg * weights.z;
            surface = mix(surface, color * vec3(0.89, 0.94, 1.0), scree_weight);
            roughness = mix(roughness, clamp(arm.g, 0.58, 0.98), scree_weight);
            occlusion = mix(occlusion, arm.r, scree_weight * 0.65);
            if (relief_visibility > 0.0) {
                vec2 nx = textureGrad(scree_normal, scree_uv.zy, scree_dx.zy, scree_dy.zy).rg * 2.0 - 1.0;
                vec2 ny = textureGrad(scree_normal, scree_uv.xz, scree_dx.xz, scree_dy.xz).rg * 2.0 - 1.0;
                vec2 nz = textureGrad(scree_normal, scree_uv.xy, scree_dx.xy, scree_dy.xy).rg * 2.0 - 1.0;
                vec3 bump = vec3(0.0, nx.y, nx.x) * weights.x + vec3(ny.x, 0.0, ny.y) * weights.y
                    + vec3(nz.x, nz.y, 0.0) * weights.z;
                normal_detail = mix(normal_detail, bump * 0.56, scree_weight);
            }
        }
        surface *= 1.0 - exposed_joint * 0.17;
        roughness = mix(roughness, 0.93, exposed_joint * 0.65);
        relief -= exposed_joint * 0.58;
    }
    if (dn7c_slope_refinement && scree_enabled && !verge_blend) {
        float mountain = terrain_color_masks ? terrain_masks.r : smoothstep(480.0, 960.0, elevation);
        float slope = 1.0 - n.y;
        float canopy = land_cover.r;
        float rock_break = terrain_color_masks
            ? clamp(terrain_masks.g + (fracture - 0.5) * terrain_masks.g * (1.0 - terrain_masks.g) * 1.8, 0.0, 1.0)
            : smoothstep(0.25, 0.62, slope + (fracture - 0.5) * 0.18);
        float forest_break = terrain_color_masks
            ? clamp(terrain_masks.b + (weathered - 0.5) * terrain_masks.b * (1.0 - terrain_masks.b) * 1.8, 0.0, 1.0)
            : smoothstep(0.42, 0.75, slope + (weathered - 0.5) * 0.17);
        float exposed = mountain * mix(rock_break * 0.75, forest_break * 0.56, canopy);
        exposed = max(exposed, exposed_alpine * (0.50 + 0.23 * weathered));
        exposed *= 1.0 - 0.97 * max(land_cover.b, land_cover.g);
        float forest_ground = smoothstep(0.18, 0.74, canopy) * mountain
            * (1.0 - rock_break * 0.69) * (1.0 - alpine * 0.84);
        vec3 understory = mix(vec3(0.076, 0.106, 0.047), vec3(0.073, 0.056, 0.037), plant_dormancy)
            * mix(0.66, 1.34, soil.g * 0.62 + patches * 0.38);
        surface = mix(surface, understory * mix(1.0, 0.71, verge_wetness), forest_ground * 0.67);
        if (exposed > 0.008) {
            // Oblique strata reuse the scanned close-up normals already computed above.
            vec3 bed = vec3(rock_position.x, rock_position.y + rock_position.x * 0.21, rock_position.z) / 14.0;
            vec3 bx = vec3(rock_dx.x, rock_dx.y + rock_dx.x * 0.21, rock_dx.z) / 14.0;
            vec3 by = vec3(rock_dy.x, rock_dy.y + rock_dy.x * 0.21, rock_dy.z) / 14.0;
            vec3 block = textureGrad(scree_color, bed.zy, bx.zy, by.zy).rgb * weights.x
                + textureGrad(scree_color, bed.xz, bx.xz, by.xz).rgb * weights.y
                + textureGrad(scree_color, bed.xy, bx.xy, by.xy).rgb * weights.z;
            float mineral = dot(block, vec3(0.2126, 0.7152, 0.0722));
            float lichen = smoothstep(0.03, 0.12, block.g - block.b)
                * (1.0 - smoothstep(0.022, 0.078, block.r - block.g));
            float moss = smoothstep(0.54, 0.78, weathered * 0.55 + patches * 0.27 + canopy * 0.36)
                * (1.0 - alpine * 0.68) * (1.0 - smoothstep(0.64, 0.93, slope));
            vec3 rock_tone = mix(vec3(0.085, 0.085, 0.078), vec3(0.47, 0.449, 0.415),
                smoothstep(0.043, 0.37, mineral + (rock.r - 0.25) * 0.16));
            rock_tone = mix(rock_tone, block * vec3(1.02, 1.01, 0.95), 0.30);
            vec3 moss_tone = mix(vec3(0.072, 0.105, 0.041), vec3(0.111, 0.083, 0.040), plant_dormancy);
            float vegetation = max(moss * 0.68, lichen * mix(0.44, 0.20, alpine));
            rock_tone = mix(rock_tone, moss_tone * mix(0.67, 1.46, mineral), vegetation);
            surface = mix(surface, rock_tone * mix(1.0, 0.62, verge_wetness), exposed);
            roughness = mix(roughness, mix(0.84, 0.94, vegetation), exposed);
            relief = mix(relief, mineral * 1.08 - exposed_joint * 0.19, exposed * 0.74);
        }
    }
    surface = mix(surface, litter, litter_mask * 0.87);
    if (verge_blend) {
        vec3 aggregate = textureGrad(road_scan, ground / road_scan_size, dx.xz / road_scan_size, dy.xz / road_scan_size).rgb;
        float weathered_edge = UV.x + (patches - 0.5) * 0.25 + (soil.g - 0.5) * 0.11;
        float apron = 1.0 - smoothstep(0.012, 0.15, weathered_edge);
        float shoulder_width = 0.80 + 0.14 * weathered + 0.13 * fracture;
        float gravel = (1.0 - smoothstep(0.16, shoulder_width, weathered_edge)) * gravel_shoulder;
        float washed = smoothstep(0.28, 0.76, fracture + (1.0 - n.y) * 0.24);
        float pebbles = smoothstep(0.26, 0.59, rock.r);
        vec3 dusty_base = mix(grass * vec3(1.0, 0.90, 0.75), stone, 0.52);
        vec3 gravel_tint = mix(dusty_base, stone * vec3(1.08, 1.00, 0.87), pebbles * 0.72);
        float gravel_roughness = 0.91;
        if (scanned_detail && detail_range > 0.0) {
            vec2 gravel_uv = ground / 1.8;
            vec2 vx = dx.xz / 1.8;
            vec2 vy = dy.xz / 1.8;
            vec3 gravel_sample = textureGrad(verge_color, gravel_uv, vx, vy).rgb;
            vec2 gravel_props = textureGrad(verge_arm, gravel_uv, vx, vy).rg;
            vec2 gravel_bump = textureGrad(verge_normal, gravel_uv, vx * normal_width, vy * normal_width).rg * 2.0 - 1.0;
            gravel_tint = mix(gravel_tint, gravel_sample * vec3(1.02, 0.97, 0.87), detail_range * 0.88);
            gravel_roughness = mix(gravel_roughness, clamp(gravel_props.y, 0.63, 0.98), detail_range);
            occlusion = mix(occlusion, gravel_props.x, gravel * (1.0 - apron) * detail_range * 0.62);
            normal_detail = mix(normal_detail, vec3(gravel_bump.x, 0.0, gravel_bump.y) * 0.68 * detail_range, gravel);
        }
        vec3 near_asphalt = aggregate * vec3(0.85, 0.82, 0.77);
        near_asphalt *= mix(vec3(1.0), vec3(0.64, 0.68, 0.73), verge_wetness);
        gravel_tint *= 1.0 - verge_wetness * 0.24;
        vec3 exposed_soil = vec3(0.126, 0.099, 0.067) * mix(0.65, 1.31, soil.g);
        gravel_tint = mix(gravel_tint, exposed_soil, washed * (1.0 - apron) * 0.31);
        surface = mix(mix(surface, gravel_tint, gravel), near_asphalt, apron);
        roughness = mix(mix(roughness, gravel_roughness - 0.19 * verge_wetness, gravel), 0.84 - 0.52 * verge_wetness, apron);
        specular = mix(specular, 0.31 + 0.14 * verge_wetness, apron);
        relief = mix(mix(relief, rock.r, gravel), aggregate.g, apron);
        normal_detail *= 1.0 - apron;
    }
    float shaded_aspect = smoothstep(-0.2, 0.72, -n.z) * smoothstep(0.02, 0.36, 1.0 - n.y);
    float snow_amount = surface_snow(elevation + (coarse - 0.5) * 62.0 + shaded_aspect * 85.0, snow_line_m);
    float height_from_water = world_p.y - reservoir_level;
    vec3 caustic = vec3(0.0);
    if (reservoir_shore && !verge_blend && height_from_water < -0.02 && height_from_water > -12.0) {
        vec2 uv = (ground - reservoir_origin) / reservoir_span;
        if (all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
            float submerged = smoothstep(0.53, 0.66, texture(reservoir_mask, uv).r);
            float depth = -height_from_water;
            vec2 ray = ground + reservoir_sun.xz * (depth / max(0.28, reservoir_sun.y));
            float a = sin(dot(ray, vec2(3.9, 1.8)) + TIME * 1.1 + sin(ray.y * 1.37 - TIME * 0.6));
            float b = sin(dot(ray, vec2(-1.6, 4.1)) - TIME * 0.83 + sin(ray.x * 1.72 + TIME * 0.51));
            float focus = pow(1.0 - abs(a * 0.58 + b * 0.42), 8.0);
            float transmission = exp(-depth * mix(0.22, 0.78, reservoir_turbidity));
            caustic = vec3(0.25, 0.37, 0.32) * focus * transmission * submerged
                * max(0.0, reservoir_sun.y) * n.y * (1.0 - smoothstep(0.12, 0.45, footprint));
            surface *= mix(1.0, 0.55 + 0.18 * transmission, submerged);
        }
    }
    if (reservoir_shore && !verge_blend && height_from_water > -0.6 && height_from_water < 6.5) {
        vec2 uv = (ground - reservoir_origin) / reservoir_span;
        if (all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
            vec3 coast = texture(reservoir_mask, uv).rgb;
            float outside_m = coast.b * 26.0;
            float height_variation = (patches - 0.5) * 1.25 + (soil.g - 0.5) * 0.25;
            float shore_height = height_from_water + height_variation;
            float bank = (1.0 - smoothstep(3.0, 19.0, outside_m))
                * (1.0 - smoothstep(0.9, 6.2, shore_height));
            float wet_bank = bank * (1.0 - smoothstep(0.08, 1.65, shore_height));
            float gravel_gaps = smoothstep(0.20, 0.77, rock.r + (patches - 0.5) * 0.24);
            vec3 sediment = mix(vec3(0.053, 0.044, 0.033), vec3(0.142, 0.124, 0.092), gravel_gaps);
            float washed_rock = smoothstep(0.12, 0.48, 1.0 - n.y + rock.r * 0.20);
            sediment = mix(sediment, mix(vec3(0.19, 0.168, 0.129), vec3(0.34, 0.313, 0.258), gravel_gaps), washed_rock);
            surface = mix(surface, sediment, bank * 0.87);
            surface *= 1.0 - wet_bank * 0.39;
            roughness = mix(roughness, 0.66, wet_bank * 0.76);
        }
    }
    if (vidraru_rock_transition && !verge_blend) {
        vec2 abutment = (ground - vidraru_rock_origin + vec2(19.0, 13.0)) / vec2(1.0, 0.78);
        vec2 western_face = (ground - vidraru_west_rock.xy) / vidraru_west_rock.zw;
        float east_fringe = 1.0 - smoothstep(25.0, 72.0, length(abutment) + (patches - 0.5) * 22.0);
        float west_fringe = 1.0 - smoothstep(0.40, 1.0, length(western_face) + (fracture - 0.5) * 0.16);
        float rocky_shore = smoothstep(819.0, 833.0, elevation);
        float blend = max(east_fringe * 0.72, west_fringe) * rocky_shore;
        if (blend > 0.0) {
            float exposure_local = smoothstep(0.08, 0.47, 1.0 - n.y + (coarse - 0.5) * 0.46);
            // Rock structure must remain readable across the reservoir, at a coarser scale than roadside scans.
            vec3 p = rock_position / 7.8;
            vec3 gx = rock_dx / 7.8;
            vec3 gy = rock_dy / 7.8;
            vec3 mapped_rock = textureGrad(cliff_color, p.zy, gx.zy, gy.zy).rgb * weights.x
                + textureGrad(cliff_color, p.xz, gx.xz, gy.xz).rgb * weights.y
                + textureGrad(cliff_color, p.xy, gx.xy, gy.xy).rgb * weights.z;
            float grain = dot(mapped_rock, vec3(0.27, 0.62, 0.11));
            float bands = terrain_variation((vec2(ground.x * 0.68 - ground.y, world_p.y * 0.29) + 2.7 * fracture) / 5.5);
            float cleft = 1.0 - smoothstep(0.06, 0.20, abs(bands - 0.46));
            vec3 local_stone = mix(vec3(0.177, 0.185, 0.184), vec3(0.53, 0.51, 0.46),
                smoothstep(0.11, 0.65, grain * 1.55 + bands * 0.24));
            local_stone *= mix(0.65, 1.13, weathered) * (1.0 - cleft * 0.32);
            float moss = smoothstep(0.59, 0.79, bands * 0.27 + weathered * 0.55 + max(n.y, 0.0) * 0.40);
            local_stone = mix(local_stone, vec3(0.081, 0.118, 0.040) * mix(0.7, 1.35, grain), moss * 0.85);
            float slope_foot = west_fringe * (1.0 - smoothstep(852.0, 892.0, elevation));
            float rock_exposure = max(exposure_local * blend, west_fringe * rocky_shore * 0.63);
            float mineral_face = clamp(max(rock_exposure, slope_foot * 0.73), 0.0, 1.0);
            surface = mix(surface, local_stone * mix(1.0, 0.60, verge_wetness), mineral_face);
            relief = mix(relief, grain * 1.8 - cleft * 0.15, mineral_face);
            roughness = mix(roughness, mix(0.86, 0.94, moss), mineral_face);
        }
    }
    if (!verge_blend) {
        vec4 cliff_photo = vidraru_cliff_sample(world_p);
        if (cliff_photo.a > 0.0) {
            vec3 macro_color = vidraru_cliff_albedo(cliff_photo.rgb);
            float leaf = smoothstep(0.008, 0.068, macro_color.g - macro_color.r);
            // Project the scanned detail along the actual surface normal, including
            // switchback cuts and ledges where a frontal photograph would stretch.
            vec3 p = rock_position / 6.4;
            vec3 gx = rock_dx / 6.4;
            vec3 gy = rock_dy / 6.4;
            vec3 scan = textureGrad(cliff_color, p.zy, gx.zy, gy.zy).rgb * weights.x
                + textureGrad(cliff_color, p.xz, gx.xz, gy.xz).rgb * weights.y
                + textureGrad(cliff_color, p.xy, gx.xy, gy.xy).rgb * weights.z;
            vec3 slabs = scan;
            if (scree_enabled) {
                vec3 block = (rock_position + vec3(0.0, ground.y * 0.26, world_p.y * -0.36)) / 22.0;
                vec3 bx = (rock_dx + vec3(0.0, world_dx.z * 0.26, world_dx.y * -0.36)) / 22.0;
                vec3 by = (rock_dy + vec3(0.0, world_dy.z * 0.26, world_dy.y * -0.36)) / 22.0;
                slabs = textureGrad(scree_color, block.zy, bx.zy, by.zy).rgb * weights.x
                    + textureGrad(scree_color, block.xz, bx.xz, by.xz).rgb * weights.y
                    + textureGrad(scree_color, block.xy, bx.xy, by.xy).rgb * weights.z;
            }
            float chips = dot(scan, vec3(0.26, 0.63, 0.11));
            float beds_color = dot(slabs, vec3(0.26, 0.63, 0.11));
            float beds = terrain_variation(vec2(ground.y - ground.x * 0.28 - world_p.y * 0.55,
                world_p.y * 0.34 + 2.0 * fracture) / 4.2);
            float cleft = 1.0 - smoothstep(0.038, 0.125, abs(beds - 0.44));
            float moss = smoothstep(0.57, 0.78, weathered * 0.54 + fracture * 0.28 + max(n.y, 0.0) * 0.40);
            vec3 exposed = mix(vec3(0.10, 0.10, 0.084), vec3(0.48, 0.46, 0.423),
                smoothstep(0.055, 0.38, chips * 0.28 + beds_color * 0.72 + beds * 0.051));
            float photo_weight = mix(0.35, 0.72, smoothstep(25.0, 130.0, view_distance));
            vec3 stone = mix(exposed, macro_color, photo_weight + leaf * 0.24)
                * (1.0 - 0.18 * cleft);
            float photograph = dot(cliff_photo.rgb, vec3(0.2126, 0.7152, 0.0722));
            float facing = smoothstep(0.38, 0.83, n.x);
            stone *= mix(1.0, mix(0.58, 1.24, smoothstep(0.042, 0.49, photograph)),
                facing * photo_weight * (1.0 - leaf * 0.65));
            stone = mix(stone, vec3(0.067, 0.102, 0.035) * mix(0.62, 1.48, chips), moss * 0.49);
            float mineral_band = (1.0 - smoothstep(832.5, 837.5, elevation)) * smoothstep(827.0, 831.0, elevation)
                * (1.0 - smoothstep(26513.0, 26545.0, world_p.z));
            stone = mix(stone, vec3(0.46, 0.43, 0.36) * mix(0.70, 1.12, beds_color), mineral_band * 0.59);
            vec3 dormant = stone * vec3(1.34, 0.83, 0.62);
            stone = mix(stone, dormant, leaf * clamp(autumn_color * 0.68 + plant_dormancy * 0.63, 0.0, 0.74));
            stone *= mix(vec3(1.0), vec3(0.65, 0.71, 0.74), verge_wetness * (1.0 - leaf * 0.46));
            surface = mix(surface, stone, cliff_photo.a * 0.95);
            relief = mix(relief, chips * 0.72 + beds_color * 0.66 - 0.08 * cleft, cliff_photo.a * 0.75);
            roughness = mix(roughness, mix(0.82, 0.96, max(leaf, moss)), cliff_photo.a * 0.84);
        }
    }
    float shelf = mix(0.29, 1.0, smoothstep(0.29, 0.74, n.y));
    if (snow_amount > 0.0) {
        vec3 snow = textureGrad(snow_field, ground / 29.0, dx.xz / 29.0, dy.xz / 29.0).rgb;
        snow = mix(vec3(0.70, 0.77, 0.84), snow, 0.40);
        float covered_patches = smoothstep(0.24, 0.67, coarse + 0.38 * shelf + plant_dormancy * 0.12);
        float cover = snow_amount * shelf * mix(0.85, 1.0, covered_patches);
        surface = mix(surface, snow, cover);
        roughness = mix(roughness, 0.78, cover);
        normal_detail *= 1.0 - 0.68 * cover;
    }
    if (dn7c_slope_refinement) {
        float sunlight = smoothstep(0.008, 0.055, reservoir_sun.y)
            * (1.0 - terrain_cloud_cover * 0.83);
        float shade = (1.0 - terrain_sun_visibility) * sunlight;
        // The distant DEM horizon complements the engine's nearby shadow atlas.
        // Retain diffuse skylight when the sun is behind a mountain.
        AO_LIGHT_AFFECT = shade * 0.94;
        occlusion = min(occlusion, 1.0 - shade * 0.38);
        surface *= mix(vec3(1.0), vec3(0.88, 0.94, 1.0), shade * 0.32);
    }
    ALBEDO = surface;
    float sky_exposure = mix(0.63, 1.0, smoothstep(-0.2, 0.85, n.y));
    EMISSION = caustic + surface * vec3(0.45, 0.64, 1.0) * (night_landscape_fill * sky_exposure);
    ROUGHNESS = roughness;
    SPECULAR = specular;
    AO = occlusion;
    vec3 sx = (VIEW_MATRIX * vec4(world_dx, 0.0)).xyz;
    vec3 sy = (VIEW_MATRIX * vec4(world_dy, 0.0)).xyz;
    vec3 r1 = cross(sy, NORMAL);
    vec3 r2 = cross(NORMAL, sx);
    float determinant = dot(sx, r1);
    vec2 relief_gradient = vec2(dFdx(relief), dFdy(relief));
    if (abs(determinant) > 0.000001) {
        NORMAL = normalize(abs(determinant) * NORMAL - sign(determinant) * relief_visibility *
            mix(0.077, 0.105, ridge) * (r1 * relief_gradient.x + r2 * relief_gradient.y));
    }
    NORMAL = normalize(NORMAL + relief_visibility *
        (VIEW_MATRIX * vec4(normal_detail - n * dot(normal_detail, n), 0.0)).xyz);
}
