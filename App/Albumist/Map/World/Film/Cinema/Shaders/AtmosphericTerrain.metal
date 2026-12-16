#include <metal_stdlib>
#include "CinemaShaderTypes.h"
using namespace metal;

static inline float3 sampleSky(texture2d<float, access::sample> skyLUT, float3 dir) {
    constexpr sampler s(coord::normalized, address::repeat, filter::linear);
    float3 d = normalize(dir);
    float az = atan2(d.x, -d.z);
    if (az < 0.0) az += 6.2831853;
    float u = az / 6.2831853;
    float elev = asin(clamp(d.y, -1.0, 1.0));
    float t = saturate((elev + 0.12) / (1.5707963 + 0.12));
    float v = sqrt(t);
    return skyLUT.sample(s, float2(u, clamp(v, 0.004, 0.996))).rgb;
}

static inline float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float noise2D(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

static inline float fbm3(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; ++i) {
        v += a * noise2D(p);
        p = p * 2.03 + float2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

struct SkyVSOut {
    float4 position [[position]];
    float2 ndc;
};

vertex SkyVSOut skyBackgroundVS(uint vid [[vertex_id]]) {
    float2 pos[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    SkyVSOut o;
    o.position = float4(pos[vid], 0.0, 1.0);
    o.ndc = pos[vid];
    return o;
}

fragment float4 skyBackgroundFS(
    SkyVSOut                         in     [[stage_in]],
    texture2d<float, access::sample> skyLUT [[texture(0)]],
    constant CinemaTerrainUniforms&  u      [[buffer(0)]]
) {
    float4 worldFar = u.invViewProj * float4(in.ndc, 0.001, 1.0);
    float3 rayDir = normalize(worldFar.xyz / worldFar.w - u.cameraPos.xyz);
    float3 col = sampleSky(skyLUT, rayDir);

    float3 veilCol = mix(u.skyTint.rgb, u.sunTint.rgb, 0.55) * 1.1;
    col = mix(col, veilCol, u.fogParams.w * 0.75);
    return float4(col, 1.0);
}

struct TerrainVSOut {
    float4 position [[position]];
    float3 worldPos;
    float2 demUV;
};

vertex TerrainVSOut atmosphericTerrainVS(
    uint                             vid       [[vertex_id]],
    const device uint*               indices   [[buffer(0)]],
    constant CinemaTerrainUniforms&  u         [[buffer(1)]],
    texture2d<float, access::sample> heightTex [[texture(0)]]
) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    const uint N = uint(u.elevationRange.z);
    uint idx = indices[vid];
    uint gx = idx % N;
    uint gz = idx / N;

    float2 sn = (float2(float(gx), float(gz)) / float(N - 1)) * 2.0 - 1.0;
    float2 absS = abs(sn);
    float2 signS = sign(sn);
    float maxH = u.elevationRange.w;
    float2 offsetXZ = signS * (1200.0 * absS + (maxH - 1200.0) * absS * absS * absS);

    float2 worldXZ = u.snappedOriginXZ.xy + offsetXZ;
    float2 uv = (worldXZ + u.snappedOriginXZ.w) / u.snappedOriginXZ.z;

    float hNorm = heightTex.sample(s, clamp(uv, 0.0, 1.0)).r;
    float elev = mix(u.elevationRange.x, u.elevationRange.y, hNorm);

    float edgeMask = max(abs(uv.x - 0.5), abs(uv.y - 0.5));
    float falloff = 1.0 - smoothstep(0.485, 0.50, edgeMask);
    elev *= falloff;

    TerrainVSOut o;
    o.worldPos = float3(worldXZ.x, elev, worldXZ.y);
    o.demUV = uv;
    o.position = u.viewProj * float4(o.worldPos, 1.0);
    return o;
}

fragment float4 atmosphericTerrainFS(
    TerrainVSOut                     in          [[stage_in]],
    constant CinemaTerrainUniforms&  u           [[buffer(0)]],
    texture2d<float, access::sample> heightTex   [[texture(0)]],
    texture2d<float, access::sample> normalAOTex [[texture(1)]],
    texture2d<uint,  access::read>   landcover   [[texture(2)]],
    texture2d<float, access::sample> skyLUT      [[texture(3)]]
) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = clamp(in.demUV, 0.0, 1.0);

    float4 nAO = normalAOTex.sample(s, uv);
    float3 N = normalize(nAO.xyz);
    float ao = nAO.w;

    uint2 lcCoord = uint2(uv * float2(landcover.get_width() - 1, landcover.get_height() - 1));
    uint cls = landcover.read(lcCoord).r;

    float3 baseAlbedo;
    float roughness = 0.88;
    float microAmp = 0.14;
    if (cls == 0) {
        baseAlbedo = float3(0.06, 0.10, 0.13);
        roughness = 0.16;
        microAmp = 0.03;
    } else if (cls == 1) {
        baseAlbedo = float3(0.11, 0.15, 0.09);
        roughness = 0.92;
        microAmp = 0.22;
    } else if (cls == 2) {
        baseAlbedo = float3(0.17, 0.19, 0.12);
        roughness = 0.88;
        microAmp = 0.18;
    } else if (cls == 4) {
        baseAlbedo = float3(0.28, 0.25, 0.22);
        roughness = 0.84;
        microAmp = 0.25;
    } else if (cls == 5) {
        baseAlbedo = float3(0.32, 0.24, 0.19);
        roughness = 0.78;
        microAmp = 0.12;
    } else {
        baseAlbedo = float3(0.24, 0.22, 0.15);
        roughness = 0.86;
        microAmp = 0.14;
    }

    float slope = 1.0 - saturate(N.y);
    baseAlbedo = mix(baseAlbedo, float3(0.31, 0.27, 0.23), smoothstep(0.18, 0.48, slope));

    float dist = length(in.worldPos - u.cameraPos.xyz);
    float detailFade = 1.0 - smoothstep(800.0, 9000.0, dist);
    float2 mp = in.worldPos.xz * 0.018;
    float f0 = fbm3(mp);
    float fx = fbm3(mp + float2(0.08, 0.0)) - f0;
    float fz = fbm3(mp + float2(0.0, 0.08)) - f0;
    N = normalize(N + float3(-fx, 0.0, -fz) * (microAmp * 4.5 * detailFade));
    baseAlbedo *= mix(0.88, 1.12, f0);

    float3 L = normalize(u.sunDirAndElev.xyz);
    float shadow = 1.0;
    float stepDist = 140.0;
    float elevSpan = u.elevationRange.y - u.elevationRange.x;
    for (int i = 1; i <= 8; ++i) {
        float t = stepDist * float(i) * (1.0 + 0.18 * float(i));
        float3 sp = in.worldPos + L * t;
        float2 suv = (sp.xz + u.snappedOriginXZ.w) / u.snappedOriginXZ.z;
        if (suv.x < 0.0 || suv.x > 1.0 || suv.y < 0.0 || suv.y > 1.0) break;
        float sh = u.elevationRange.x + heightTex.sample(s, suv).r * elevSpan;
        float diff = sh - sp.y;
        if (diff > 0.0) {
            shadow = min(shadow, saturate(1.0 - diff / (18.0 + 0.025 * t)));
        }
    }

    float3 V = normalize(u.cameraPos.xyz - in.worldPos);
    float NdotL = saturate(dot(N, L));
    float3 direct = baseAlbedo * u.sunTint.rgb * (NdotL * shadow * 2.45);
    float3 skyAmb = mix(u.ambientTint.rgb, u.skyTint.rgb * 0.45, N.y * 0.5 + 0.5);
    float3 indirect = baseAlbedo * skyAmb * (0.65 + 0.65 * ao);

    float3 H = normalize(L + V);
    float NdotH = saturate(dot(N, H));
    float specPow = mix(96.0, 8.0, roughness);
    float specStrength = (cls == 0) ? 1.1 : 0.04;
    float3 spec = u.sunTint.rgb * pow(NdotH, specPow) * specStrength * shadow;

    float dusk = smoothstep(15.0, 7.0, asin(clamp(L.y, -1.0, 1.0)) * 57.2958);
    float villageGlow = (cls == 5) ? (dusk * 0.18 * smoothstep(0.55, 0.85, noise2D(in.worldPos.xz * 0.04))) : 0.0;
    float3 emissive = float3(1.0, 0.68, 0.35) * villageGlow;

    float3 lit = direct + indirect + spec + emissive;

    float fogDensity = u.fogParams.x;
    float fogFloor = u.fogParams.y;
    float fogFalloff = u.fogParams.z;
    float camH = max(0.0, u.cameraPos.y - fogFloor);
    float ptH  = max(0.0, in.worldPos.y - fogFloor);
    float avgDensity = fogDensity * 0.5 * (exp(-fogFalloff * camH) + exp(-fogFalloff * ptH));
    float opticalDepth = dist * (avgDensity + 0.000038);
    float fogFactor = saturate(1.0 - exp(-opticalDepth));

    float3 viewRay = -V;
    float3 fogColor = sampleSky(skyLUT, float3(viewRay.x, max(viewRay.y, 0.03), viewRay.z));
    float sunInscatter = pow(saturate(dot(viewRay, L)), 6.0) * 0.35;
    fogColor += u.sunTint.rgb * sunInscatter;

    float3 finalCol = mix(lit, fogColor, fogFactor);
    finalCol = mix(finalCol, fogColor * 1.08, u.fogParams.w * 0.78);

    return float4(max(finalCol, float3(0.0)), 1.0);
}
