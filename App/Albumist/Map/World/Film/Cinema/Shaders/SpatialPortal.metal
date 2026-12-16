#include <metal_stdlib>
#include "CinemaShaderTypes.h"
using namespace metal;

struct PortalVSOut {
    float4 position [[position]];
    float2 uv;
    float  disparity;
    float  linearZ;
};

vertex PortalVSOut spatialPortalVS(
    uint                             vid      [[vertex_id]],
    const device uint*               indices  [[buffer(0)]],
    constant CinemaPortalUniforms&   u        [[buffer(1)]],
    texture2d<float, access::sample> depthTex [[texture(0)]]
) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    const uint cols = 192;
    const uint rows = 128;
    uint idx = indices[vid];
    uint gx = idx % cols;
    uint gy = idx / cols;

    float2 uv = float2(float(gx) / float(cols - 1), float(gy) / float(rows - 1));
    float d = depthTex.sample(s, uv).r; // 0 = fern, 1 = nah

    float x0 = (uv.x * 2.0 - 1.0) * u.planeScale.x;
    float y0 = (1.0 - uv.y * 2.0) * u.planeScale.y;
    float z0 = -u.planeScale.z;

    float ca = cos(u.blendParams.w);
    float sa = sin(u.blendParams.w);
    float2 rotXY = float2(x0 * ca - y0 * sa, x0 * sa + y0 * ca);

    float safety = u.veilColorAndDepth.w;
    float depthSpan = mix(0.18, 0.36, safety);
    float depthScale = mix(1.0 + depthSpan, 1.0 - depthSpan * 0.78, d);
    float3 worldPos = float3(rotXY.x, rotXY.y, z0) * depthScale;

    float3 camPos = float3(u.cameraOffset.w + u.cameraOffset.x, u.cameraOffset.y, u.cameraOffset.z);
    float3 relPos = worldPos - camPos;

    PortalVSOut o;
    o.position = u.viewProj * float4(relPos, 1.0);
    o.uv = uv;
    o.disparity = d;
    o.linearZ = max(0.6, -relPos.z);
    return o;
}

struct PortalFSOut {
    float4 color [[color(0)]];
    float  depth [[depth(any)]];
};

fragment PortalFSOut spatialPortalFS(
    PortalVSOut                      in       [[stage_in]],
    constant CinemaPortalUniforms&   u        [[buffer(0)]],
    texture2d<float, access::sample> colorTex [[texture(0)]]
) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float4 tex = colorTex.sample(s, in.uv);

    float layerAlpha = (u.blendParams.z > 0.5) ? tex.a : 1.0;
    if (layerAlpha < 0.03) discard_fragment();

    // Premultiplied sRGB (aus CGContext premultipliedLast) -> Straight sRGB -> Linear Rec.709
    float3 straightSRGB = (tex.a > 1e-4) ? saturate(tex.rgb / tex.a) : float3(0.0);
    float3 linRGB = pow(straightSRGB, float3(2.2));

    float wipe = u.blendParams.y;
    float spatialReveal = smoothstep(
        clamp(1.0 - wipe * 1.35, -0.35, 1.0),
        clamp(1.35 - wipe * 1.35, 0.0, 1.35),
        (1.0 - in.uv.y) * 0.55 + (1.0 - in.disparity) * 0.45
    );
    float finalAlpha = u.blendParams.x * layerAlpha * mix(spatialReveal, 1.0, smoothstep(0.75, 1.0, wipe));

    float veilMix = (1.0 - wipe) * 0.35;
    linRGB = mix(linRGB, u.veilColorAndDepth.rgb, veilMix);

    PortalFSOut out;
    out.color = float4(linRGB, saturate(finalAlpha));
    out.depth = u.planeScale.w / in.linearZ;
    return out;
}
