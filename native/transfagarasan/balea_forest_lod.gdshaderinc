float forest_lod_hash(vec2 pixel) {
    // Shuffle four thresholds within each 2x2 block to avoid a fixed screen pattern.
    uvec2 p = uvec2(pixel);
    uvec2 block = p >> uvec2(1u);
    uint phase = (block.x * 1597334677u) ^ (block.y * 3812015801u);
    phase = (phase ^ (phase >> 16u)) * 2246822519u;
    uint index = ((p.x & 1u) | ((p.y & 1u) << 1u)) ^ (phase & 3u);
    return (float(index) + float((phase >> 24u) & 255u) * (1.0 / 256.0)) * 0.25;
}

float forest_lod_mix(float distance_m, float variation, float scale) {
    float shift = (variation - 0.5) * 55.0;
    return smoothstep((207.0 + shift) * scale, (368.0 + shift) * scale, distance_m);
}

float forest_mesh_refinement(float distance_m, float variation, float scale) {
    float shift = (variation - 0.5) * 24.0;
    return 1.0 - smoothstep((48.0 + shift) * scale, (122.0 + shift) * scale, distance_m);
}

float forest_detail_shadow(float distance_m, float detail_progress) {
    return (1.0 - smoothstep(34.0, 70.0, distance_m)) * detail_progress;
}
