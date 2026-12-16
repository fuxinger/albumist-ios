#include <metal_stdlib>
#include "CinemaShaderTypes.h"
using namespace metal;

kernel void computeSkyLUT(
    texture2d<float, access::write> skyLUT [[texture(0)]],
    constant CinemaSkyUniforms&     u      [[buffer(0)]],
    uint2                           gid    [[thread_position_in_grid]]
) {
    const uint W = skyLUT.get_width();
    const uint H = skyLUT.get_height();
    if (gid.x >= W || gid.y >= H) return;

    float azimuth = (float(gid.x) + 0.5) / float(W) * 6.2831853;
    float v = (float(gid.y) + 0.5) / float(H);
    float elev = mix(-0.12, 1.5707963, v * v);

    float cosE = cos(elev);
    float3 viewDir = float3(cosE * sin(azimuth), sin(elev), -cosE * cos(azimuth));
    float3 sunDir = normalize(u.sunDirAndTurbidity.xyz);

    float cosTheta = clamp(dot(viewDir, sunDir), -1.0, 1.0);
    float zenith = saturate(viewDir.y);

    float3 zenithCol = u.skyTint.rgb * float3(0.45, 0.65, 1.15);
    float3 horizonCol = mix(u.skyTint.rgb * 1.15, u.sunTint.rgb * 1.25, 0.55);
    float horizonFactor = pow(1.0 - zenith, 3.2);
    float3 sky = mix(zenithCol, horizonCol, horizonFactor);

    const float g = 0.76;
    float g2 = g * g;
    float miePhase = (1.0 - g2) / (4.0 * 3.1415926 * pow(max(0.05, 1.0 + g2 - 2.0 * g * cosTheta), 1.5));
    float sunHeightAtten = saturate(sunDir.y * 2.5 + 0.35);
    float3 mieGlow = u.sunTint.rgb * miePhase * 0.42 * sunHeightAtten * (0.4 + 0.8 * horizonFactor);

    float sunDisc = smoothstep(0.99935, 0.99985, cosTheta) * 5.5 * sunHeightAtten;
    float3 color = sky + mieGlow + u.sunTint.rgb * sunDisc;

    float below = smoothstep(0.02, -0.08, viewDir.y);
    color = mix(color, mix(u.ambientTint.rgb * 0.8, horizonCol * 0.65, 0.5), below);

    skyLUT.write(float4(max(color, float3(0.0)), 1.0), gid);
}
