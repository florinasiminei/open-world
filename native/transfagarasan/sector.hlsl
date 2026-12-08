#include "sector_lighting.hlsli"

[[vk::binding(3, 0)]] SamplerState terrainSampler;
[[vk::binding(6, 0)]] Texture2D<float4> soilAlbedo;
[[vk::binding(7, 0)]] Texture2D<float4> rockAlbedo;

struct Camera {
    float4 clipX;
    float4 clipY;
    float4 clipZ;
    float4 clipW;
    float4 cameraPosition;
};
[[vk::push_constant]] ConstantBuffer<Camera> camera;

struct Vertex {
    [[vk::location(0)]] float3 worldPosition : POSITION;
    [[vk::location(1)]] float3 normal : NORMAL;
    [[vk::location(2)]] float2 metres : TEXCOORD0;
};
struct Fragment {
    float4 position : SV_Position;
    float2 metres : TEXCOORD0;
    float3 normal : TEXCOORD1;
    float3 tangent : TEXCOORD2;
    float3 view : TEXCOORD3;
};

Fragment vs_main(Vertex input) {
    Fragment output;
    float4 p = float4(input.worldPosition, 1);
    output.position = float4(dot(camera.clipX,p), dot(camera.clipY,p), dot(camera.clipZ,p), dot(camera.clipW,p));
    output.metres = input.metres;
    output.normal = input.normal;
    output.tangent = float3(1, 0, 0);
    output.view = camera.cameraPosition.xyz - input.worldPosition;
    return output;
}

float4 ps_terrain(Fragment f) : SV_Target0 {
    float3 p = camera.cameraPosition.xyz - f.view;
    float3 normal = normalize(f.normal);
    float elevation = originElevation + p.y;
    float patches = sin(dot(p.xz, float2(0.069, 0.031))) * sin(dot(p.xz, float2(-0.041, 0.052)));
    float alpine = smoothstep(1880.0, 2170.0, elevation + patches * 40.0);
    float exposure = smoothstep(0.12, 0.39, 1.0 - normal.y + 0.045 * patches);
    float rock_fraction = saturate(exposure + (1.0 - exposure) * alpine * 0.55);
    float3 soil = soilAlbedo.Sample(terrainSampler, p.xz * 0.48).rgb;
    float3 weights = abs(normal);
    weights *= weights;
    weights *= weights;
    weights /= max(dot(weights, float3(1, 1, 1)), 0.001);
    float3 rock = rockAlbedo.Sample(terrainSampler, p.zy * 0.18).rgb * weights.x
        + rockAlbedo.Sample(terrainSampler, p.xz * 0.18).rgb * weights.y
        + rockAlbedo.Sample(terrainSampler, p.xy * 0.18).rgb * weights.z;
    // Estimate microrelief from the existing samples and fade it as the footprint grows.
    float grain = dot(lerp(soil, rock, rock_fraction), float3(0.2126, 0.7152, 0.0722));
    float3 dpdx = ddx(p), dpdy = ddy(p);
    float3 across_x = cross(dpdy, normal), across_y = cross(normal, dpdx);
    float determinant = dot(dpdx, across_x);
    float detail = 1.0 - smoothstep(0.10, 0.60, max(length(dpdx), length(dpdy)));
    float amplitude = detail * lerp(0.035, 0.090, rock_fraction);
    float3 surface_gradient = across_x * ddx(grain) + across_y * ddy(grain);
    normal = normalize(normal - surface_gradient * (sign(determinant) * amplitude / max(abs(determinant), 0.00001)));
    soil *= lerp(float3(0.74, 0.92, 0.58), float3(0.98, 0.96, 0.79), alpine);
    float3 base = lerp(soil, rock, rock_fraction) * (1.0 + 0.16 * patches);
    float3 ambient = lerp(skyHorizon, skyZenith, saturate(normal.y)) * 0.68;
#ifdef OPENGLOBE_RAY_QUERY
    ambient += sector_diffuse_bounce(p, normalize(f.normal), f.view, soilAlbedo, rockAlbedo, terrainSampler);
#endif
    float3 direct = sunRadiance * (0.32 * saturate(dot(normal, normalize(sunDirection))));
    direct *= sector_sun_visibility(p, normalize(f.normal), f.view);
    float3 shaded = base * (ambient + direct) * lerp(1.0, 0.76, wetness);
    return float4(apply_sector_fog(shaded, f.view, camera.cameraPosition.y), 1.0);
}

float4 ps_traveler(Fragment f) : SV_Target0 {
    float3 vehicle = float3(0.97, 0.48, 0.06);
    float3 pedestrian = float3(0.12, 0.77, 0.94);
    float3 color = lerp(vehicle, pedestrian, f.metres.x) * lerp(0.58, 1.0, f.metres.y);
    return float4(apply_sector_fog(color, f.view, camera.cameraPosition.y), 1.0);
}

float4 ps_markings(Fragment f) : SV_Target0 {
    float3 paint = float3(0.61, 0.62, 0.59);
    paint *= lerp(1.0, 0.66, wetness);
    return float4(apply_sector_fog(paint, f.view, camera.cameraPosition.y), 1.0);
}
