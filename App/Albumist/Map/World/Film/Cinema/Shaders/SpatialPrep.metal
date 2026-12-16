#include <metal_stdlib>
#include "CinemaShaderTypes.h"
using namespace metal;

static inline float luminance(float3 c) {
    return dot(c, float3(0.2126, 0.7152, 0.0722));
}

// -----------------------------------------------------------------------------
// KERNEL 1: Joint-Bilateral Upsampling (Core-ML-Tiefe -> volle Fotoauflösung)
// Verriegelt Tiefensprünge exakt auf Zypressen-, Dach- und Horizontkanten.
// -----------------------------------------------------------------------------
kernel void jointBilateralUpsampleDepth(
    texture2d<float, access::sample> colorTex     [[texture(0)]],
    texture2d<float, access::sample> lowDepthTex  [[texture(1)]],
    texture2d<float, access::write>  highDepthOut [[texture(2)]],
    constant CinemaUpsampleParams&   params       [[buffer(0)]],
    uint2                            gid          [[thread_position_in_grid]]
) {
    const uint W = highDepthOut.get_width();
    const uint H = highDepthOut.get_height();
    if (gid.x >= W || gid.y >= H) return;

    constexpr sampler linClamp(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 invSize = float2(1.0 / float(W), 1.0 / float(H));
    const float2 uv = (float2(gid) + 0.5) * invSize;
    const float centerLum = luminance(colorTex.sample(linClamp, uv).rgb);

    const float inv2SigS2 = 0.5 / (params.sigmaSpace * params.sigmaSpace);
    const float inv2SigR2 = 0.5 / (params.sigmaRange * params.sigmaRange);

    float depthSum = 0.0;
    float weightSum = 0.0;

    for (int dy = -2; dy <= 2; ++dy) {
        for (int dx = -2; dx <= 2; ++dx) {
            float2 sampleUV = clamp(uv + float2(dx, dy) * 2.0 * invSize, float2(0.0), float2(1.0));
            float sampleLum = luminance(colorTex.sample(linClamp, sampleUV).rgb);
            float2 depthUV = params.roiUV.xy + sampleUV * params.roiUV.zw;
            float d = lowDepthTex.sample(linClamp, depthUV).r;

            float ds2 = float(dx * dx + dy * dy);
            float dr = sampleLum - centerLum;
            float w = exp(-ds2 * inv2SigS2 - (dr * dr) * inv2SigR2);

            depthSum += w * d;
            weightSum += w;
        }
    }

    float finalDepth = (weightSum > 1e-5) ? (depthSum / weightSum) : 0.0;
    highDepthOut.write(float4(saturate(finalDepth), 0.0, 0.0, 1.0), gid);
}

// Tiefe am randgeklemmten Pixel (x, y) (statt eines Lambdas: die Metal-Sprachbeschreibung schließt Lambdas aus).
static inline float readDepthClamped(texture2d<float, access::read> depthTex, int x, int y, int W, int H) {
    uint2 p = uint2(clamp(x, 0, W - 1), clamp(y, 0, H - 1));
    return depthTex.read(p).r;
}

// Hilfsfunktion für lokale Protrusion (8 Strahlen × 3 Radien):
// erkennt hervorstehende Objekte (Zypressen, Türme, Personen), ohne glatte Hügel abzuschneiden.
static inline float sampleProtrusionFG(
    texture2d<float, access::read> depthTex,
    texture2d<float, access::read> visionMaskTex,
    int2                           p,
    int                            W,
    int                            H,
    float                          jumpThreshold
) {
    uint2 cp = uint2(clamp(p.x, 0, W - 1), clamp(p.y, 0, H - 1));
    float d = depthTex.read(cp).r;
    float vMask = visionMaskTex.read(cp).r;

    const int2 rayDirs[8] = {
        int2( 1, 0), int2( 1, 1), int2( 0, 1), int2(-1, 1),
        int2(-1, 0), int2(-1,-1), int2( 0,-1), int2( 1,-1)
    };
    const int radii[3] = { 4, 10, 20 };

    float maxDrop = 0.0;
    for (int r = 0; r < 3; ++r) {
        for (int i = 0; i < 8; ++i) {
            int2 np = p + rayDirs[i] * radii[r];
            uint2 clampedNP = uint2(clamp(np.x, 0, W - 1), clamp(np.y, 0, H - 1));
            float nd = depthTex.read(clampedNP).r;
            maxDrop = max(maxDrop, d - nd);
        }
    }
    float protrusion = smoothstep(jumpThreshold, jumpThreshold + 0.08, maxDrop);
    return max(vMask, protrusion);
}

// -----------------------------------------------------------------------------
// KERNEL 2: 2-Layer-LDI-Zerlegung (Protrusion + Vision) + Anti-Halo-Loch + Stats
// stats[0] = edgeJumpPixels, stats[1] = disocclusionPixels, stats[2] = fgPixels
// -----------------------------------------------------------------------------
kernel void buildLDILayers(
    texture2d<float, access::read>  colorTex      [[texture(0)]],
    texture2d<float, access::read>  depthTex      [[texture(1)]],
    texture2d<float, access::read>  visionMaskTex [[texture(2)]],
    texture2d<float, access::write> fgColorOut    [[texture(3)]], // RGBA16F (straight RGB + weiches Alpha)
    texture2d<float, access::write> fgDepthOut    [[texture(4)]], // R16F
    texture2d<float, access::write> bgColorInit   [[texture(5)]], // RGBA16F (.a = Konfidenz 0 oder 1)
    texture2d<float, access::write> bgDepthInit   [[texture(6)]], // RG16F (.r = Tiefe, .g = Konfidenz)
    texture2d<float, access::write> holeMaskOut   [[texture(7)]], // R8Unorm
    constant CinemaLDIParams&       params        [[buffer(0)]],
    device atomic_uint*             stats         [[buffer(1)]],
    uint2                           gid           [[thread_position_in_grid]]
) {
    const int W = int(colorTex.get_width());
    const int H = int(colorTex.get_height());
    if (int(gid.x) >= W || int(gid.y) >= H) return;

    const float3 rgb = colorTex.read(gid).rgb;
    const float d = depthTex.read(gid).r;

    const int px = int(gid.x);
    const int py = int(gid.y);
    float gx = abs(readDepthClamped(depthTex, px + 1, py, W, H) - readDepthClamped(depthTex, px - 1, py, W, H));
    float gy = abs(readDepthClamped(depthTex, px, py + 1, W, H) - readDepthClamped(depthTex, px, py - 1, W, H));
    if (max(gx, gy) > params.jumpThreshold) {
        atomic_fetch_add_explicit(&stats[0], 1, memory_order_relaxed);
    }

    int2 ip = int2(gid);
    float rawFG = sampleProtrusionFG(depthTex, visionMaskTex, ip, W, H, params.jumpThreshold);

    // Anti-Halo-Dilatation (Radius 4 px) + weiche 1,5-px-Federung
    bool nearFG = (rawFG > 0.35);
    float fgSum = 0.0;
    float fgWeight = 0.0;
    const int rad = params.dilationRadius;

    for (int dy = -rad; dy <= rad; ++dy) {
        for (int dx = -rad; dx <= rad; ++dx) {
            int dist2 = dx * dx + dy * dy;
            if (dist2 > rad * rad) continue;
            // Vollprüfung im engen Kern, grobe Prüfung am Rand für hohe Performance
            if (dist2 > 4 && ((dx + dy) & 1) != 0) continue;

            float nFG = sampleProtrusionFG(depthTex, visionMaskTex, ip + int2(dx, dy), W, H, params.jumpThreshold);
            if (nFG > 0.35) nearFG = true;

            if (dist2 <= 4) {
                float w = exp(-float(dist2) / (2.0 * params.featherRadius * params.featherRadius));
                fgSum += w * nFG;
                fgWeight += w;
            }
        }
    }

    float fgAlpha = (fgWeight > 1e-5) ? saturate(fgSum / fgWeight) : rawFG;
    fgAlpha = smoothstep(0.08, 0.92, fgAlpha);

    if (fgAlpha > 0.5) {
        atomic_fetch_add_explicit(&stats[2], 1, memory_order_relaxed);
    }

    float bgConf = nearFG ? 0.0 : 1.0;
    if (bgConf < 0.5) {
        atomic_fetch_add_explicit(&stats[1], 1, memory_order_relaxed);
    }

    fgColorOut.write(float4(rgb, fgAlpha), gid);
    fgDepthOut.write(float4(d, 0.0, 0.0, 1.0), gid);
    bgColorInit.write(float4(rgb * bgConf, bgConf), gid);
    bgDepthInit.write(float4(d * bgConf, bgConf, 0.0, 1.0), gid);
    holeMaskOut.write(float4(1.0 - bgConf, 0.0, 0.0, 1.0), gid);
}

// -----------------------------------------------------------------------------
// KERNEL 3: Pyramid Pull (Level k -> Level k+1) für Farbe UND Tiefe synchron
// -----------------------------------------------------------------------------
kernel void pushPullDownsample(
    texture2d<float, access::read>  srcColor [[texture(0)]],
    texture2d<float, access::read>  srcDepth [[texture(1)]],
    texture2d<float, access::write> dstColor [[texture(2)]],
    texture2d<float, access::write> dstDepth [[texture(3)]],
    uint2                           gid      [[thread_position_in_grid]]
) {
    const uint dstW = dstColor.get_width();
    const uint dstH = dstColor.get_height();
    if (gid.x >= dstW || gid.y >= dstH) return;

    const uint srcW = srcColor.get_width();
    const uint srcH = srcColor.get_height();

    float3 sumC = float3(0.0);
    float sumWC = 0.0;
    float sumD = 0.0;
    float sumWD = 0.0;

    for (uint oy = 0; oy < 2; ++oy) {
        for (uint ox = 0; ox < 2; ++ox) {
            uint2 sp = uint2(min(gid.x * 2 + ox, srcW - 1), min(gid.y * 2 + oy, srcH - 1));
            float4 c = srcColor.read(sp);
            float2 d = srcDepth.read(sp).rg;
            if (c.a > 1e-4) {
                sumC += c.rgb * c.a;
                sumWC += c.a;
            }
            if (d.g > 1e-4) {
                sumD += d.r * d.g;
                sumWD += d.g;
            }
        }
    }

    float4 outC = (sumWC > 1e-4) ? float4(sumC / sumWC, min(1.0, sumWC * 0.5)) : float4(0.0);
    float4 outD = (sumWD > 1e-4) ? float4(sumD / sumWD, min(1.0, sumWD * 0.5), 0.0, 1.0) : float4(0.0);

    dstColor.write(outC, gid);
    dstDepth.write(outD, gid);
}

// -----------------------------------------------------------------------------
// KERNEL 4: Pyramid Push (Level k+1 -> Level k)
// -----------------------------------------------------------------------------
kernel void pushPullUpsample(
    texture2d<float, access::read>   fineColor   [[texture(0)]],
    texture2d<float, access::read>   fineDepth   [[texture(1)]],
    texture2d<float, access::sample> coarseColor [[texture(2)]],
    texture2d<float, access::sample> coarseDepth [[texture(3)]],
    texture2d<float, access::write>  outColor    [[texture(4)]],
    texture2d<float, access::write>  outDepth    [[texture(5)]],
    uint2                            gid         [[thread_position_in_grid]]
) {
    const uint W = outColor.get_width();
    const uint H = outColor.get_height();
    if (gid.x >= W || gid.y >= H) return;

    constexpr sampler linClamp(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 uv = (float2(gid) + 0.5) / float2(float(W), float(H));

    float4 fC = fineColor.read(gid);
    float4 cC = coarseColor.sample(linClamp, uv);
    float3 blendedC = mix(cC.rgb, fC.rgb, fC.a);
    float  confC = max(fC.a, cC.a);

    float2 fD = fineDepth.read(gid).rg;
    float2 cD = coarseDepth.sample(linClamp, uv).rg;
    float  blendedD = mix(cD.r, fD.r, fD.g);
    float  confD = max(fD.g, cD.g);

    outColor.write(float4(blendedC, confC), gid);
    outDepth.write(float4(blendedD, confD, 0.0, 1.0), gid);
}

// -----------------------------------------------------------------------------
// KERNEL 5: Sanftes 3x3-Finish strikt innerhalb der ehemaligen Lochmaske
// -----------------------------------------------------------------------------
kernel void disocclusionSmooth(
    texture2d<float, access::read>  inColor  [[texture(0)]],
    texture2d<float, access::read>  inDepth  [[texture(1)]],
    texture2d<float, access::read>  holeMask [[texture(2)]],
    texture2d<float, access::write> outColor [[texture(3)]],
    texture2d<float, access::write> outDepth [[texture(4)]],
    uint2                           gid      [[thread_position_in_grid]]
) {
    const int W = int(inColor.get_width());
    const int H = int(inColor.get_height());
    if (int(gid.x) >= W || int(gid.y) >= H) return;

    float hole = holeMask.read(gid).r;
    if (hole < 0.01) {
        outColor.write(float4(inColor.read(gid).rgb, 1.0), gid);
        outDepth.write(float4(inDepth.read(gid).r, 0.0, 0.0, 1.0), gid);
        return;
    }

    float3 sumC = float3(0.0);
    float  sumD = 0.0;
    float  sumW = 0.0;

    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            uint2 p = uint2(clamp(int(gid.x) + dx, 0, W - 1), clamp(int(gid.y) + dy, 0, H - 1));
            float w = (dx == 0 && dy == 0) ? 4.0 : ((dx == 0 || dy == 0) ? 2.0 : 1.0);
            sumC += w * inColor.read(p).rgb;
            sumD += w * inDepth.read(p).r;
            sumW += w;
        }
    }

    outColor.write(float4(sumC / sumW, 1.0), gid);
    outDepth.write(float4(sumD / sumW, 0.0, 0.0, 1.0), gid);
}
