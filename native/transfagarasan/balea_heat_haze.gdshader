shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled, shadows_disabled;

uniform sampler2D scene_color : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float heat = 0.0;

void vertex() {
    POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
    float depth = texture(scene_depth, SCREEN_UV).r;
    vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
    vec3 direction = mat3(INV_VIEW_MATRIX) * normalize(view.xyz);
    float distance_m = length(view.xyz) / max(abs(view.w), 0.00001);
    float horizon = 1.0 - smoothstep(0.025, 0.145, abs(direction.y + 0.022));
    float layer = horizon * smoothstep(24.0, 98.0, distance_m)
        * (depth < 0.00001 ? 0.16 : (1.0 - smoothstep(640.0, 1850.0, distance_m)));
    float amount = heat * layer;
    if (amount < 0.007) {
        discard;
    }
    float x = SCREEN_UV.x * 91.0;
    float y = SCREEN_UV.y * 150.0;
    float shimmer = sin(x + sin(y * 0.31 - TIME * 1.4) * 2.1 + TIME * 2.8);
    float fine = sin(y * 1.13 + x * 0.37 - TIME * 3.6);
    vec2 shift = vec2(0.00046 * fine, 0.00155 * shimmer + 0.00066 * fine) * amount;
    vec2 displaced = clamp(SCREEN_UV + shift, vec2(0.001), vec2(0.999));
    ALBEDO = texture(scene_color, displaced).rgb;
}
