// TEXCOORD0 is (metres across, metres along) the DN7C ribbon.
#include "sector_lighting.hlsli"

[[vk::binding(0, 0)]] Texture2D<float4> asphaltAlbedo;
[[vk::binding(1, 0)]] Texture2D<float4> asphaltNormal;
[[vk::binding(2, 0)]] Texture2D<float> asphaltRoughness;
[[vk::binding(3, 0)]] SamplerState roadSampler;
[[vk::binding(5, 0)]] Texture2D<float> asphaltHeight;
#ifdef OPENGLOBE_RAY_QUERY
[[vk::binding(6, 0)]] Texture2D<float4> reflectionSoil;
[[vk::binding(7, 0)]] Texture2D<float4> reflectionRock;
#endif
struct Camera {
    float4 clipX, clipY, clipZ, clipW, cameraPosition;
};
[[vk::push_constant]] ConstantBuffer<Camera> camera;

struct Fragment {
    float4 position : SV_Position;
    float2 metres : TEXCOORD0;
    float3 normal : TEXCOORD1;
    float3 tangent : TEXCOORD2;
    float3 view : TEXCOORD3;
};

float3 fresnel(float3 f0, float cosine)
{
    return f0 + (1.0 - f0) * pow(1.0 - saturate(cosine), 5.0);
}

float2 ripple(float2 metres, float age_seconds) {
    float2 cell = floor(metres * 4.0);
    float2 random = frac(sin(float2(dot(cell, float2(127.1,311.7)),dot(cell,float2(269.5,183.3))))*43758.5453);
    float2 offset = frac(metres * 4.0) - lerp(0.27, 0.73, random);
    float radius = length(offset);
    float age = frac(age_seconds * (1.45 + random.x*0.68) + random.y);
    float wave = radius - age*0.25;
    return offset/max(radius,0.001) * sin(52.0*wave) *
           (1.0-smoothstep(0.025,0.080,abs(wave))) * smoothstep(0,0.16,age) *
           (1.0-smoothstep(0.40,0.95,age));
}

float3 road_environment(float3 position, float3 surface_normal, float3 direction,
                         float viewing_distance, float roughness, float standing) {
    float3 sky = sector_sky(direction);
#ifdef OPENGLOBE_RAY_QUERY
    // Trace only resolvable glossy areas. The existing sky handles misses and distant pixels.
    float weight = reflectionQueries * (1.0 - smoothstep(48.0, 82.0, viewing_distance))
        * (1.0 - smoothstep(0.13, 0.26, roughness)) * smoothstep(0.10, 0.45, standing);
    if (weight > 0.0 && dot(surface_normal, direction) > 0.01) {
        RayDesc ray;
        ray.Origin = position + surface_normal * 0.035;
        ray.Direction = direction;
        ray.TMin = 0.035;
        ray.TMax = 125.0;
        RayQuery<RAY_FLAG_FORCE_OPAQUE> query;
        query.TraceRayInline(sectorGeometry, RAY_FLAG_NONE, 0xff, ray);
        while (query.Proceed()) {}
        if (query.CommittedStatus() == COMMITTED_TRIANGLE_HIT) {
            float hit_distance = query.CommittedRayT();
            float3 hit = ray.Origin + direction * hit_distance;
            float mip = clamp(log2(max(1.0, roughness * hit_distance * 2.0)), 1.0, 8.0);
            float rock = smoothstep(1680.0, 2150.0, hit.y + originElevation);
            // The BLAS lists terrain first and road second. Shade a coarse diffuse
            // proxy at the hit point using the textures already bound to this pass.
            float3 albedo;
            if (query.CommittedGeometryIndex() == 0) {
                albedo = lerp(reflectionSoil.SampleLevel(roadSampler, hit.xz * 0.48, mip).rgb,
                              reflectionRock.SampleLevel(roadSampler, hit.xz * 0.18, mip).rgb, rock);
            } else {
                albedo = asphaltAlbedo.SampleLevel(roadSampler, hit.xz / tileMetres, mip).rgb * 0.65;
            }
            float3 bounce = albedo * (skyZenith * 0.80 + sunRadiance * 0.15);
            bounce = apply_sector_fog(bounce, -direction * hit_distance, position.y);
            return lerp(sky, bounce, weight * (1.0 - smoothstep(90.0, 125.0, hit_distance)));
        }
    }
#endif
    return sky;
}

float4 main(Fragment f) : SV_Target0
{
    static const float PI = 3.14159265;
    float2 p = f.metres;
    float scale = max(tileMetres, 0.1);
    float2 uv = p / scale;
    float3 n = normalize(f.normal);
    float3 dx = -ddx(f.view), dy = -ddy(f.view);
    float2 ux = ddx(p), uy = ddy(p);
    float det = ux.x * uy.y - ux.y * uy.x;
    float3 t = normalize((dx * uy.y - dy * ux.y) * (det < 0.0 ? -1.0 : 1.0));
    float3 b = normalize((dy * ux.x - dx * uy.x) * (det < 0.0 ? -1.0 : 1.0));
    float3 view = normalize(f.view);
    float2 uv_dx = ux / scale, uv_dy = uy / scale;
    // Restrict parallax to pixels small enough to resolve the scanned aggregate.
    float close = 1.0 - smoothstep(0.013, 0.065, max(length(ux), length(uy)));
    if (close > 0.01) {
        float height = asphaltHeight.SampleGrad(roadSampler, uv, uv_dx, uv_dy).r - 0.5;
        float2 parallax = float2(dot(view, t), dot(view, b)) / max(0.22, dot(view, n));
        uv -= clamp(parallax * height * reliefMetres, -0.012, 0.012) * (close / scale);
    }
    float3 base = asphaltAlbedo.SampleGrad(roadSampler, uv, uv_dx, uv_dy).rgb;
    float secondary = asphaltRoughness.SampleGrad(roadSampler, uv * 0.374 + 0.21, uv_dx * 0.374, uv_dy * 0.374).r;
    float3 grain = asphaltNormal.SampleGrad(roadSampler, uv, uv_dx, uv_dy).rgb * 2.0 - 1.0;
    float rough = asphaltRoughness.SampleGrad(roadSampler, uv, uv_dx, uv_dy).r;
    // Broad repairs and wheel-polished strips don't repeat at the aggregate scale.
    float patches = saturate(0.5 + 0.26 * sin(p.y * 0.147 + p.x * 2.1) +
                             0.13 * sin(p.y * 0.392 - p.x * 3.44));
    float ruts = exp(-24.0 * pow(abs(abs(p.x - roadWidth * 0.5) - 1.74) - 0.76, 2.0));
    base *= lerp(0.82, 1.12, patches) * lerp(1, 0.92, ruts);
    float standing = smoothstep(0.67, 1.0, wetness * (0.72 + patches * 0.35 + ruts * 0.16 + secondary * 0.07));
    float edgeDistance = min(p.x, roadWidth - p.x);
    float centerDistance = abs(p.x - roadWidth * 0.5);
    float aa = max(fwidth(p.x), 0.007);
    float dash = 1.0 - smoothstep(3.0, 3.0 + fwidth(p.y), fmod(max(p.y, 0.0), 9.0));
    float paint = max(1.0 - smoothstep(0.05, 0.05 + aa, abs(edgeDistance - 0.20)),
                     (1.0 - smoothstep(0.055, 0.055 + aa, centerDistance)) * dash);
    base *= lerp(1.0, 0.53, wetness);
    base = lerp(base, float3(0.51, 0.50, 0.43), paint * smoothstep(0.14, 0.46, secondary));
    rough = lerp(max(0.55, rough), 0.31, wetness);
    rough = max(0.085, lerp(rough, 0.09, standing));
    float ripple_weight = 0.065 * standing * rain * close;
    float2 rainRipple = float2(0, 0);
    if (ripple_weight > 0.0001)
        rainRipple = ripple(p, seconds) * ripple_weight;
    float2 slope = grain.xy * lerp(0.46, 0.045, standing) + rainRipple;
    n = normalize(n + t * slope.x + b * slope.y);
    float3 light = normalize(sunDirection);
    float3 halfway = normalize(view + light);
    float nv = max(0.001, dot(n, view));
    float nl = max(0.0, dot(n, light));
    float nh = saturate(dot(n, halfway));
    float a2 = pow(rough, 4.0);
    float d = a2 / (PI * pow(nh * nh * (a2 - 1.0) + 1.0, 2.0));
    float k = pow(rough + 1.0, 2.0) * 0.125;
    float g = nv / lerp(nv, 1.0, k) * nl / max(0.001, lerp(nl, 1.0, k));
    float3 F = fresnel(lerp(0.04, 0.0204, standing).xxx, dot(view, halfway));
    float3 direct = (base * (1.0 - F) / PI + d * g * F / max(0.002, 4.0 * nv * nl)) * sunRadiance * nl;
    float3 position = camera.cameraPosition.xyz - f.view;
    float3 surface_normal = normalize(f.normal);
    direct *= sector_sun_visibility(position, surface_normal, f.view);
    float3 reflection = road_environment(position, surface_normal, reflect(-view, n), length(f.view), rough, standing);
    float3 indirect = base * skyZenith * 0.32 + reflection * fresnel(0.0204.xxx, nv) * wetness * (1.0 - 0.55 * rough);
#ifdef OPENGLOBE_RAY_QUERY
    indirect += base * sector_diffuse_bounce(position, surface_normal, f.view, reflectionSoil, reflectionRock, roadSampler);
#endif
    return float4(apply_sector_fog(direct + indirect, f.view, camera.cameraPosition.y), 1.0);
}
