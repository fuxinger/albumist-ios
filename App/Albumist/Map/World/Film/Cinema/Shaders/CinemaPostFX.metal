#include <metal_stdlib>
#include "CinemaShaderTypes.h"
using namespace metal;

static inline float luminance(float3 c) {
    return dot(c, float3(0.2126, 0.7152, 0.0722));
}

// -----------------------------------------------------------------------------
// PASS 4A: Separables Reverse-Z-Bokeh (Horizontal) + Fast-Path + Halation-Seed
// -----------------------------------------------------------------------------
kernel void postFXBokehHAndBright(
    texture2d<float, access::sample> sceneHDR   [[texture(0)]],
    depth2d<float, access::sample>   sceneDepth [[texture(1)]], // depth32Float: als Tiefentextur deklariert
    texture2d<float, access::write>  tempHDR    [[texture(2)]],
    texture2d<float, access::write>  brightOut  [[texture(3)]],
    constant CinemaPostFXUniforms&   u          [[buffer(0)]],
    uint2                            gid        [[thread_position_in_grid]]
) {
    const uint W = tempHDR.get_width();
    const uint H = tempHDR.get_height();
    if (gid.x >= W || gid.y >= H) return;

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 inv = u.viewportAndNear.zw;
    float2 uv = (float2(gid) + 0.5) * inv;

    float centerDepth = sceneDepth.sample(s, uv);
    float coc = clamp(abs(centerDepth - u.dofParams.x) * u.dofParams.y, 0.0, u.dofParams.z);

    float3 col;
    if (coc < 0.35) {
        // Fast-Path: spart 12 Textur-Samples auf scharfen Pixeln / Relief-Frames
        col = sceneHDR.sample(s, uv).rgb;
    } else {
        float3 sum = float3(0.0);
        float wSum = 0.0;
        const int taps = 6;
        for (int i = -taps; i <= taps; ++i) {
            float offsetPx = float(i) * (coc / float(taps));
            float2 suv = clamp(uv + float2(offsetPx * inv.x, 0.0), 0.0, 1.0);
            float sd = sceneDepth.sample(s, suv);
            float w = (sd >= centerDepth - 0.015) ? 1.0 : saturate(coc * 0.25);
            sum += sceneHDR.sample(s, suv).rgb * w;
            wSum += w;
        }
        col = (wSum > 1e-4) ? (sum / wSum) : sceneHDR.sample(s, uv).rgb;
    }
    tempHDR.write(float4(col, coc), gid);

    if ((gid.x & 1) == 0 && (gid.y & 1) == 0) {
        uint2 halfGid = gid / 2;
        if (halfGid.x < brightOut.get_width() && halfGid.y < brightOut.get_height()) {
            float lum = luminance(col);
            float excess = max(0.0, lum - 1.05);
            float3 halo = col * (excess / max(lum, 1e-4)) * float3(1.18, 0.88, 0.62);
            brightOut.write(float4(halo, 1.0), halfGid);
        }
    }
}

// -----------------------------------------------------------------------------
// PASS 4B: Separables Bokeh (Vertikal) mit Fast-Path & CoC-Kanten-Schutz
// -----------------------------------------------------------------------------
kernel void postFXBokehV(
    texture2d<float, access::sample> tempHDR [[texture(0)]],
    texture2d<float, access::write>  postHDR [[texture(1)]],
    constant CinemaPostFXUniforms&   u       [[buffer(0)]],
    uint2                            gid     [[thread_position_in_grid]]
) {
    const uint W = postHDR.get_width();
    const uint H = postHDR.get_height();
    if (gid.x >= W || gid.y >= H) return;

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 inv = u.viewportAndNear.zw;
    float2 uv = (float2(gid) + 0.5) * inv;
    float4 center = tempHDR.sample(s, uv);
    float coc = center.a;

    if (coc < 0.35) {
        postHDR.write(float4(center.rgb, 1.0), gid);
        return;
    }

    float3 sum = float3(0.0);
    float wSum = 0.0;
    const int taps = 6;
    for (int i = -taps; i <= taps; ++i) {
        float offsetPx = float(i) * (coc / float(taps));
        float2 suv = clamp(uv + float2(0.0, offsetPx * inv.y), 0.0, 1.0);
        float4 smp = tempHDR.sample(s, suv);
        // Verhindert Hintergrund-Ausbluten in scharfe Vordergrundkanten
        float w = (i == 0) ? 1.0 : mix(0.15, 1.0, step(coc * 0.5, smp.a));
        sum += smp.rgb * w;
        wSum += w;
    }
    postHDR.write(float4(sum / max(wSum, 1e-4), 1.0), gid);
}

kernel void blurHalation(
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::write>  dstTex [[texture(1)]],
    constant float2&                 dir    [[buffer(0)]],
    uint2                            gid    [[thread_position_in_grid]]
) {
    const uint W = dstTex.get_width();
    const uint H = dstTex.get_height();
    if (gid.x >= W || gid.y >= H) return;

    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 inv = float2(1.0 / float(W), 1.0 / float(H));
    float2 uv = (float2(gid) + 0.5) * inv;

    const float weights[5] = { 0.227027, 0.1945946, 0.1216216, 0.054054, 0.016216 };
    float3 sum = srcTex.sample(s, uv).rgb * weights[0];
    for (int i = 1; i < 5; ++i) {
        float2 off = dir * inv * float(i) * 2.2;
        sum += srcTex.sample(s, uv + off).rgb * weights[i];
        sum += srcTex.sample(s, uv - off).rgb * weights[i];
    }
    dstTex.write(float4(sum, 1.0), gid);
}

// -----------------------------------------------------------------------------
// PASS 5 + 6: ACES Filmic Tone Mapping + 35-mm-Grain + Vignette + Typografie
// -----------------------------------------------------------------------------
struct PostVSOut {
    float4 position [[position]];
    float2 uv;
};

vertex PostVSOut postFXFinalVS(uint vid [[vertex_id]]) {
    float2 pos[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    PostVSOut o;
    o.position = float4(pos[vid], 0.0, 1.0);
    o.uv = float2(pos[vid].x * 0.5 + 0.5, 0.5 - pos[vid].y * 0.5);
    return o;
}

static inline float3 acesFilmic(float3 x) {
    const float3x3 m1 = float3x3(
        float3(0.59719, 0.07600, 0.02840),
        float3(0.35458, 0.90834, 0.13383),
        float3(0.04823, 0.01566, 0.83777)
    );
    const float3x3 m2 = float3x3(
        float3( 1.60475, -0.10208, -0.00327),
        float3(-0.53108,  1.10813, -0.07276),
        float3(-0.07367, -0.00605,  1.07602)
    );
    float3 v = m1 * x;
    float3 a = v * (v + 0.0245786) - 0.000090537;
    float3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
    return saturate(m2 * (a / b));
}

static inline float pcgGrain(uint2 px, uint frame) {
    uint h = px.x * 374761393u + px.y * 668265263u + frame * 1442695041u;
    h = (h ^ (h >> 13)) * 1274126177u;
    return float(h ^ (h >> 16)) / 4294967295.0 - 0.5;
}

fragment float4 postFXFinalFS(
    PostVSOut                        in         [[stage_in]],
    texture2d<float, access::sample> postHDR    [[texture(0)]],
    texture2d<float, access::sample> halation   [[texture(1)]],
    texture2d<float, access::sample> captionTex [[texture(2)]],
    constant CinemaPostFXUniforms&   u          [[buffer(0)]]
) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float3 hdr = postHDR.sample(s, in.uv).rgb;
    float3 halo = halation.sample(s, in.uv).rgb * u.gradeParams.y;
    hdr += halo;

    float3 col = acesFilmic(hdr);
    float lum = luminance(col);
    float3 shadows = col * float3(0.97, 0.99, 1.03);
    float3 highlights = col * float3(1.02, 1.00, 0.97);
    col = mix(shadows, highlights, smoothstep(0.2, 0.8, lum));

    float2 centered = in.uv * 2.0 - 1.0;
    float vig = 1.0 - dot(centered, centered) * u.gradeParams.w;
    col *= saturate(vig);

    uint2 px = uint2(in.uv * u.viewportAndNear.xy);
    float midWeight = 4.0 * lum * (1.0 - lum);
    float grain = pcgGrain(px, uint(u.captionAndFrame.y)) * u.gradeParams.z * (0.35 + 0.65 * midWeight);
    col = saturate(col + grain);

    col = pow(col, float3(1.0 / 2.2));
    col *= (1.0 - saturate(u.gradeParams.x));

    if (u.captionAndFrame.x > 0.005 && u.captionRect.z > 0.0) {
        float2 capUV = (in.uv - u.captionRect.xy) / u.captionRect.zw;
        if (capUV.x >= 0.0 && capUV.x <= 1.0 && capUV.y >= 0.0 && capUV.y <= 1.0) {
            float4 cap = captionTex.sample(s, capUV);
            float a = cap.a * u.captionAndFrame.x;
            col = col * (1.0 - a) + cap.rgb * u.captionAndFrame.x;
        }
    }

    return float4(saturate(col), 1.0);
}
