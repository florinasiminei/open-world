shader_type spatial;
render_mode cull_back, specular_disabled;

uniform sampler2D soil_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rock_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
    vec3 n = abs(normalize(world_normal));
    vec2 coord = n.y >= max(n.x, n.z) ? world_pos.xz : (n.x > n.z ? world_pos.zy : world_pos.xy);
    vec3 soil = texture(soil_map, coord * .22).rgb;
    vec3 rock = texture(rock_map, coord * .115).rgb;
    vec3 moss = mix(vec3(.24,.30,.15), vec3(.44,.48,.27), COLOR.a);
    float grain = dot(soil, vec3(.299,.587,.114));
    vec3 land = moss * (.72 + 1.22 * grain);
    vec3 beach = vec3(.62,.54,.39) * (.77 + grain * .75);
    vec3 cliff = rock * vec3(1.01, .98, .93) * (.67 + COLOR.a * .44);
    land = mix(land, beach, COLOR.g);
    land = mix(land, cliff, COLOR.r);
    ALBEDO = mix(land, vec3(.85,.89,.92) * (.76 + grain * .43), COLOR.b);
    ROUGHNESS = .92;
}
