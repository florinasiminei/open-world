// x is the retained storm deposit, y is its lower altitude in the caller's coordinate system.
uniform vec2 storm_snow = vec2(0.0, 1000000.0);

float surface_snow(float elevation, float seasonal_line) {
    float seasonal = smoothstep(-85.0, 100.0, elevation - seasonal_line);
    float fallen = storm_snow.x * smoothstep(-70.0, 24.0, elevation - storm_snow.y);
    return max(seasonal, fallen);
}
