shader_type spatial;
render_mode cull_disabled;

uniform vec4 pigment : source_color = vec4(0.16, 0.11, 0.08, 1.0);
uniform float density : hint_range(0.0, 1.0) = 1.0;
uniform vec2 strand_motion = vec2(0.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform bool underlay = false;
uniform vec4 scalp_color : source_color = vec4(0.73, 0.56, 0.45, 1.0);
uniform sampler2D measured_coverage : source_color, filter_linear_mipmap, repeat_disable;
uniform bool use_measured_coverage = false;
uniform bool thin_scan_fibers = false;
uniform float groom_volume : hint_range(0.0, 1.0) = 0.0;
uniform vec3 groom_crown;
uniform vec3 groom_up = vec3(0.0, 1.0, 0.0);
uniform vec3 neck_base;
uniform vec3 neck_top;
uniform float neck_radius = 0.0;
uniform vec3 shoulder_center;
uniform vec3 shoulder_left;
uniform vec3 shoulder_right;
uniform float shoulder_radius = 0.0;
uniform float cloth_lift = 0.0;
uniform vec3 head_acceleration;
varying vec3 fiber_axis;
varying float cap_layer;
varying float fiber_seed;

vec3 clear_capsule(vec3 point, vec3 base, vec3 end, float radius) {
    vec3 axis = end - base;
    float along = clamp(dot(point - base, axis) / max(dot(axis, axis), 0.00001), 0.0, 1.0);
    vec3 outward = point - (base + axis * along);
    float gap = length(outward);
    float clearance = radius + 0.003;
    return outward * (max(clearance - gap, 0.0) / max(gap, 0.0005));
}

void vertex() {
    float tip = 1.0 - UV.y;
    float freedom = tip * tip * (1.0 - COLOR.b);
    if (thin_scan_fibers) {
        float depth = abs((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z);
        float projection_depth = mix(depth, 1.0, PROJECTION_MATRIX[3][3]);
        float metres_per_pixel = 2.0 * projection_depth / (VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1]);
        float half_width = clamp(0.33 * metres_per_pixel - 0.000044, 0.0, 0.00026);
        VERTEX += normalize(TANGENT) * (2.0 * UV.x - 1.0) * half_width * (1.0 - 0.65 * tip);
    }
    vec3 world_shift = vec3(strand_motion.x, -0.003 * wetness, strand_motion.y) - head_acceleration * 0.0013;
    if (neck_radius > 0.0 && COLOR.b < 0.5 && tip > 0.04) {
        vec3 point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_shift * freedom;
        vec3 from_crown = point - groom_crown;
        float height = dot(from_crown, groom_up);
        float lift = groom_volume * (1.0 - 0.45 * wetness) * 0.028;
        float near_crown = 1.0 - smoothstep(0.055, 0.21, abs(height));
        float root_fade = smoothstep(0.04, 0.44, tip);
        vec3 outward = normalize(from_crown + 0.045 * groom_up + vec3(0.00001));
        vec3 fullness = mix(outward, groom_up, smoothstep(0.005, 0.09, height) * 0.52)
            * (lift * near_crown * root_fade * mix(1.0, 0.58, smoothstep(0.055, 0.12, height)));
        point += fullness;
        if (distance(point, neck_top) < 0.32) {
            vec3 correction = clear_capsule(point, neck_base, neck_top, neck_radius);
            point += correction;
            vec3 shoulder_end = distance(point, shoulder_left) < distance(point, shoulder_right) ? shoulder_left : shoulder_right;
            correction += clear_capsule(point, shoulder_center, shoulder_end, shoulder_radius + cloth_lift * 0.15);
            fullness += correction * smoothstep(0.04, 0.28, tip);
        }
        world_shift = world_shift * freedom + fullness;
        freedom = 1.0;
    }
    VERTEX += inverse(mat3(MODEL_MATRIX)) * world_shift * freedom;
}

void fragment() {
    if (COLOR.r > density) {
        discard;
    }
    // The exported V coordinate runs along the strand.
    fiber_axis = normalize(BINORMAL);
    cap_layer = COLOR.b;
    fiber_seed = COLOR.r;
    float variation = mix(0.54, 1.30, COLOR.r) * mix(0.69, 1.12, COLOR.g);
    float root = smoothstep(0.42, 0.96, UV.y) * (1.0 - cap_layer);
    ALBEDO = pigment.rgb * variation * mix(1.0, 0.58, wetness) * mix(1.0, 0.68, root);
    if (underlay) {
        // Only the inner crown supplies additional optical density to a CT groom.
        float coverage = smoothstep(0.17, 0.66, UV.y);
        float measured = 0.6;
        if (use_measured_coverage) {
            measured = texture(measured_coverage, UV).r;
            coverage *= mix(0.38, 1.0, smoothstep(0.02, 0.70, measured));
        }
        vec2 cell = floor(UV * vec2(960.0, 420.0));
        float threshold = fract(52.9829189 * fract(dot(cell, vec2(0.06711056, 0.00583715))));
        if (threshold >= coverage) {
            discard;
        }
        ALBEDO = mix(scalp_color.rgb, ALBEDO, mix(0.32, 0.93, sqrt(coverage) * mix(0.64, 1.0, measured)));
    }
    ROUGHNESS = mix(0.39, 0.88, cap_layer);
    SPECULAR = 0.17;
}

void light() {
    vec3 half_vector = normalize(LIGHT + VIEW);
    float along = clamp(dot(fiber_axis, half_vector), -1.0, 1.0);
    along += (fiber_seed - 0.5) * 0.08;
    float broad = pow(max(0.0, 1.0 - (along + 0.17) * (along + 0.17)), 10.0);
    float primary = pow(max(0.0, 1.0 - (along - 0.11) * (along - 0.11)), mix(36.0, 72.0, wetness));
    float secondary = pow(max(0.0, 1.0 - (along + 0.24) * (along + 0.24)), mix(16.0, 34.0, wetness));
    float front = dot(NORMAL, LIGHT);
    float diffuse = mix(0.29 + 0.53 * abs(front), max(front, 0.0), cap_layer);
    float visibility = 0.27 + 0.73 * abs(front);
    vec3 transmission = mix(vec3(0.31, 0.21, 0.14), ALBEDO, 0.55);
    float glint = mix(0.88, 1.18, smoothstep(0.82, 0.98, fiber_seed));
    vec3 sheen = (vec3(0.14, 0.13, 0.11) * primary * glint + transmission * 0.42 * secondary + ALBEDO * (0.28 * broad))
        * visibility * (1.0 - cap_layer * 0.90) * mix(1.0, 1.52, wetness);
    DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * (diffuse * ATTENUATION / PI);
    SPECULAR_LIGHT += sheen * LIGHT_COLOR * (ATTENUATION / PI);
}

