#ifndef OPENGLOBE_SECTOR_LIGHTING
#define OPENGLOBE_SECTOR_LIGHTING

[[vk::binding(4, 0)]] cbuffer SurfaceParams {
    float3 sunDirection; float roadWidth;
    float3 sunRadiance; float wetness;
    float3 skyHorizon; float seconds;
    float3 skyZenith; float rain;
    float tileMetres; float reliefMetres; float reflectionQueries; float diffuseQueries;
    float originElevation; float fogBaseElevation; float fogFalloff; float valleyExtinction;
    float3 fogColor; float aerialExtinction;
};

#ifdef OPENGLOBE_RAY_QUERY
[[vk::binding(8, 0)]] RaytracingAccelerationStructure sectorGeometry;

float sector_shadow_distance(float3 origin, float3 direction) {
    RayDesc ray;
    ray.Origin = origin;
    ray.Direction = direction;
    ray.TMin = 0.018;
    ray.TMax = 420.0;
    RayQuery<RAY_FLAG_FORCE_OPAQUE | RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> query;
    query.TraceRayInline(sectorGeometry, RAY_FLAG_NONE, 0xff, ray);
    while (query.Proceed()) {}
    return query.CommittedStatus() == COMMITTED_TRIANGLE_HIT ? query.CommittedRayT() : ray.TMax;
}
#endif

float sector_sun_visibility(float3 position, float3 surfaceNormal, float3 view) {
#ifdef OPENGLOBE_RAY_QUERY
    float distance_to_camera = length(view);
    float reach = 1.0 - smoothstep(150.0, 230.0, distance_to_camera);
    float3 sun = normalize(sunDirection);
    if (reach > 0.0 && dot(surfaceNormal, sun) > 0.002) {
        float3 origin = position + surfaceNormal * 0.035;
        float hit = sector_shadow_distance(origin, sun);
        float visibility = step(420.0, hit);
        float soft_weight = 1.0 - smoothstep(55.0, 85.0, distance_to_camera);
        if (soft_weight > 0.0) {
            // The solar disc subtends about 0.53 degrees. Probe both axes near the viewer.
            float3 tangent = normalize(cross(sun, abs(sun.y) < 0.98 ? float3(0, 1, 0) : float3(1, 0, 0)));
            float3 axis = normalize(tangent + cross(sun, tangent) * 0.62) * 0.0040;
            float left = step(420.0, sector_shadow_distance(origin, normalize(sun + axis)));
            float right = step(420.0, sector_shadow_distance(origin, normalize(sun - axis)));
            visibility = lerp(visibility, (visibility + left + right) * (1.0 / 3.0), soft_weight);
        }
        return lerp(1.0, visibility, reach);
    }
#endif
    return 1.0;
}

float3 sector_sky(float3 direction) {
    return lerp(skyHorizon, skyZenith, sqrt(saturate(direction.y)));
}

#ifdef OPENGLOBE_RAY_QUERY
float3 sector_diffuse_bounce(float3 position, float3 normal, float3 view,
                            Texture2D<float4> soil, Texture2D<float4> rock, SamplerState samplerState) {
    float weight = diffuseQueries * (1.0 - smoothstep(45.0, 100.0, length(view)));
    if (weight <= 0.0) return 0.0;
    float3 axis = normalize(cross(normal, abs(normal.y) > 0.9 ? float3(1,0,0) : float3(0,1,0)));
    float3 forward = cross(axis, normal);
    float3 incident = 0.0;
    [unroll] for (int i = 0; i < 2; ++i) {
        RayDesc ray;
        ray.Origin = position + normal * 0.05;
        ray.Direction = normalize(normal + 1.65 * (i == 0 ? axis : -axis) + 0.45 * forward);
        ray.TMin = 0.05;
        ray.TMax = 75.0;
        RayQuery<RAY_FLAG_FORCE_OPAQUE> query;
        query.TraceRayInline(sectorGeometry, RAY_FLAG_NONE, 0xff, ray);
        while (query.Proceed()) {}
        if (query.CommittedStatus() == COMMITTED_TRIANGLE_HIT) {
            float distance_m = query.CommittedRayT();
            float3 hit = ray.Origin + ray.Direction * distance_m;
            float alpine = smoothstep(1650.0, 2130.0, originElevation + hit.y);
            float3 diffuse = lerp(soil.SampleLevel(samplerState, hit.xz * 0.48, 5).rgb,
                                  rock.SampleLevel(samplerState, hit.xz * 0.18, 5).rgb, alpine);
            if (query.CommittedGeometryIndex() != 0) diffuse = float3(0.11, 0.10, 0.09);
            float3 sun = normalize(sunDirection);
            float lit = step(420.0, sector_shadow_distance(hit - ray.Direction * 0.075 + sun * 0.025, sun));
            incident += diffuse * (skyZenith * 0.46 + sunRadiance * lit * saturate(sun.y) * 0.48)
                * (1.0 - smoothstep(40.0, 75.0, distance_m));
        }
    }
    return incident * (weight * 0.5);
}
#endif

float3 apply_sector_fog(float3 color, float3 view, float camera_height) {
    // Integrate an exponential density along the ray from its lower endpoint.
    // Taylor expansion gives a stable limit for almost horizontal rays.
    float length_scaled = abs(view.y) * fogFalloff;
    float shape = length_scaled < 0.01
        ? 1.0 - 0.5 * length_scaled + length_scaled * length_scaled / 6.0
        : (1.0 - exp(-length_scaled)) / max(length_scaled, 0.01);
    float low_height = originElevation + camera_height - max(0.0, view.y);
    float relative_density = exp(clamp((fogBaseElevation - low_height) * fogFalloff, -12.0, 4.0));
    float extinction = aerialExtinction + valleyExtinction * relative_density * shape;
    float transmission = exp(-extinction * length(view));
    return lerp(fogColor, color, transmission);
}

#endif
