#include <metal_stdlib>
#include "CinemaShaderTypes.h"
using namespace metal;

// Höhe in Metern an `p` (statt eines Lambdas: die Metal-Sprachbeschreibung schließt Lambdas aus).
static inline float sampleHeightMeters(
    texture2d<float, access::sample> heightTex,
    sampler                          s,
    float2                           p,
    float                            minElevation,
    float                            elevSpan
) {
    return minElevation + heightTex.sample(s, clamp(p, 0.0, 1.0)).r * elevSpan;
}

kernel void bakeTerrainNormalAO(
    texture2d<float, access::sample> heightTex   [[texture(0)]],
    texture2d<float, access::write>  normalAOOut [[texture(1)]],
    constant CinemaTerrainPrepParams& params     [[buffer(0)]],
    uint2                            gid         [[thread_position_in_grid]]
) {
    const uint W = normalAOOut.get_width();
    const uint H = normalAOOut.get_height();
    if (gid.x >= W || gid.y >= H) return;

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 invSize = float2(1.0 / float(W), 1.0 / float(H));
    const float2 uv = (float2(gid) + 0.5) * invSize;
    const float elevSpan = params.maxElevation - params.minElevation;
    const float texelM = params.extentMeters / float(W);
    const float minE = params.minElevation;

    float hC = sampleHeightMeters(heightTex, s, uv, minE, elevSpan);
    float hL = sampleHeightMeters(heightTex, s, uv - float2(invSize.x, 0.0), minE, elevSpan);
    float hR = sampleHeightMeters(heightTex, s, uv + float2(invSize.x, 0.0), minE, elevSpan);
    float hU = sampleHeightMeters(heightTex, s, uv - float2(0.0, invSize.y), minE, elevSpan); // Nord (-Z)
    float hD = sampleHeightMeters(heightTex, s, uv + float2(0.0, invSize.y), minE, elevSpan); // Süd (+Z)

    float dhdx = (hR - hL) / (2.0 * texelM);
    float dhdz = (hD - hU) / (2.0 * texelM);
    float3 normal = normalize(float3(-dhdx, 1.0, -dhdz));

    const float dirs[8][2] = {
        { 1.0,  0.0}, { 0.7071,  0.7071}, { 0.0,  1.0}, {-0.7071,  0.7071},
        {-1.0,  0.0}, {-0.7071, -0.7071}, { 0.0, -1.0}, { 0.7071, -0.7071}
    };
    const int steps = 6;
    float occlusion = 0.0;

    for (int d = 0; d < 8; ++d) {
        float maxSinAngle = 0.0;
        float2 dirUV = float2(dirs[d][0], dirs[d][1]) * (params.aoRadiusMeters / params.extentMeters);
        for (int k = 1; k <= steps; ++k) {
            float frac = float(k) / float(steps);
            float distM = frac * params.aoRadiusMeters;
            float hS = sampleHeightMeters(heightTex, s, uv + dirUV * frac, minE, elevSpan);
            float deltaH = max(0.0, hS - hC);
            float sinA = deltaH / sqrt(deltaH * deltaH + distM * distM);
            maxSinAngle = max(maxSinAngle, sinA);
        }
        occlusion += maxSinAngle;
    }

    float ao = saturate(1.0 - (occlusion / 8.0) * 1.15);
    normalAOOut.write(float4(normal, ao), gid);
}
