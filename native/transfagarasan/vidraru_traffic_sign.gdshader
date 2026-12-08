shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform bool use_panel_color = false;
uniform vec4 panel_color : source_color = vec4(1.0);

void fragment() {
    vec3 paint = use_panel_color ? panel_color.rgb : COLOR.rgb;
    ALBEDO = paint;
    ROUGHNESS = 0.71;
    SPECULAR = 0.20;
    EMISSION = paint * 0.20;
}
