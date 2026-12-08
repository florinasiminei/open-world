shader_type spatial;
render_mode cull_back;

uniform sampler2D eye_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 iris_color : source_color = vec4(0.28, 0.36, 0.30, 1.0);
uniform float illumination : hint_range(0.0, 1.0) = 0.6;
const float CORNEA_IOR = 1.376;

void fragment() {
    // The two eye islands on the MakeHuman high-poly atlas have the same scale.
    vec2 center = UV.x > UV.y ? vec2(0.707, 0.296) : vec2(0.291, 0.707);
    vec2 offset = UV - center;
    float radius = length(offset);
    float limbus = 0.114;
    vec3 view_ts = vec3(dot(VIEW, normalize(TANGENT)), dot(VIEW, normalize(BINORMAL)),
        max(dot(normalize(NORMAL), VIEW), 0.0));
    vec3 ray = refract(-normalize(view_ts), vec3(0.0, 0.0, 1.0), 1.0 / CORNEA_IOR);
    vec2 iris_offset = offset + 0.012 * ray.xy * (1.0 - smoothstep(0.079, limbus, radius));
    float iris_radius = length(iris_offset);
    float neutral_pupil = 0.037;
    float pupil = mix(0.053, 0.027, illumination);
    float sample_radius = iris_radius < pupil ? iris_radius * neutral_pupil / pupil :
        neutral_pupil + (iris_radius - pupil) * (limbus - neutral_pupil) / (limbus - pupil);
    vec2 uv = iris_radius < limbus ? center + iris_offset * (sample_radius / max(iris_radius, 0.00001)) : UV;
    vec4 texel = texture(eye_atlas, uv);
    float iris = (1.0 - smoothstep(0.100, limbus, radius)) * smoothstep(0.032, 0.043, sample_radius);
    float fibers = dot(texel.rgb, vec3(0.45, 0.45, 0.10));
    float stroma = mix(0.54, 1.0, smoothstep(pupil, 0.104, iris_radius));
    float ring = smoothstep(0.095, 0.109, radius) * (1.0 - smoothstep(0.110, 0.124, radius));
    float tear = (1.0 - smoothstep(0.002, 0.030, abs(offset.y - 0.123))) *
        (1.0 - smoothstep(0.055, 0.115, abs(offset.x)));
    ALBEDO = mix(texel.rgb, iris_color.rgb * (fibers * 7.0 * stroma), iris) * (1.0 - 0.36 * ring);
    ALPHA = texel.a;
    ALPHA_SCISSOR_THRESHOLD = 0.55;
    ROUGHNESS = mix(0.21, 0.075, tear);
    SPECULAR = 0.42;
    CLEARCOAT = mix(0.57, 0.87, tear);
    CLEARCOAT_ROUGHNESS = mix(0.12, 0.045, tear);
}
