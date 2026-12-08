uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;

vec3 opaque_position(sampler2D depth_buffer, vec2 uv, mat4 inv_projection) {
    float z = textureLod(depth_buffer, uv, 0.0).r;
    vec3 ndc = vec3(uv * 2.0 - 1.0, z);
    if (CLIP_SPACE_FAR < 0.0) {
        ndc.z = z * 2.0 - 1.0;
    }
    vec4 position = inv_projection * vec4(ndc, 1.0);
    return position.xyz / max(position.w, 0.000001);
}

// RGB carries already-lit bottom radiance. Alpha carries the fraction of
// light transmitted, so the material can supply its own scattering color.
vec4 water_bottom(sampler2D depth_sampler, sampler2D color_sampler, vec2 uv, vec3 surface, vec3 normal_view, vec3 up_view,
        mat4 projection, mat4 inv_projection, vec3 extinction) {
    vec3 bottom = opaque_position(depth_sampler, uv, inv_projection);
    float thickness = dot(surface - bottom, up_view);
    float path = length(bottom - surface);
    if (path > 48.0 || bottom.z > surface.z || thickness < -0.001) {
        return vec4(0.0);
    }
    vec3 ray = refract(normalize(surface), normal_view, 1.0 / 1.333);
    vec3 hit = surface + ray * min(thickness / max(0.15, -dot(ray, up_view)), 24.0);
    vec4 clip = projection * vec4(hit, 1.0);
    vec2 target = clip.xy / max(clip.w, 0.001) * 0.5 + 0.5;
    vec2 edges = min(target, 1.0 - target);
    target = mix(uv, target, smoothstep(0.0, 0.035, min(edges.x, edges.y)));
    vec3 candidate = opaque_position(depth_sampler, target, inv_projection);
    if (candidate.z < surface.z && dot(surface - candidate, up_view) >= 0.0) {
        uv = target;
        path = length(candidate - surface);
    }
    vec3 transmission = exp(-extinction * path);
    return vec4(textureLod(color_sampler, uv, 0.0).rgb * transmission,
        dot(transmission, vec3(0.2126, 0.7152, 0.0722)));
}
