uniform vec2 forest_wind_mps = vec2(0.0);

vec2 broadleaf_sway(vec3 root, float height_m, float variation, float reach, float distance_m) {
    float speed = length(forest_wind_mps);
    vec2 wind = forest_wind_mps / max(speed, 0.1);
    float force = sqrt(smoothstep(0.25, 10.0, speed));
    float phase = TIME * 1.65 - dot(root.xz, wind) * 0.087 + variation * TAU;
    float flex = reach * reach * min(height_m * 0.032, 0.67);
    // Vary the phase from tree to tree and pay for bending only within the visible range.
    float motion = (1.0 - smoothstep(150.0, 420.0, distance_m)) * force * flex;
    float along = 0.32 + 0.68 * sin(phase) + 0.17 * sin(phase * 2.19 + 1.2);
    float across = 0.27 * sin(phase * 1.48 + 2.1);
    return motion * (wind * along + vec2(-wind.y, wind.x) * across);
}
