shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform float contact_opacity : hint_range(0.0, 1.0) = 0.64;
uniform bool broad_footprint = false;

void fragment() {
    vec2 p = (UV - vec2(0.5)) * 2.0;
    ALBEDO = vec3(0.015, 0.019, 0.024);
    float distance_to_center = length(p);
    if (broad_footprint) {
        vec2 corner = max(abs(p) - vec2(0.42, 0.53), vec2(0.0));
        float edge = length(corner / vec2(0.58, 0.47));
        ALPHA = (1.0 - smoothstep(0.03, 1.0, edge)) * 0.24;
    } else {
        ALPHA = (1.0 - smoothstep(0.18, 0.93, distance_to_center)) * contact_opacity;
    }
}
