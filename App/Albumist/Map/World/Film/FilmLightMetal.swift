import CoreGraphics
import Metal
import QuartzCore
import simd
import UIKit
import AlbumistMap

/// 16-byte-aligned uniform block (`10 × SIMD4<Float>` = 160 bytes) shared identically with MSL `Uniforms`.
struct FilmLightUniforms: Sendable {
    var viewportAndCounts = SIMD4<Float>(1, 1, 0, 0)
    /// x: currentEDRHeadroom (>= 1.0), y: cometTailPoints, z: cometBoost (`0 ... 1`), w: unused.
    var edrAndComet = SIMD4<Float>(1, 0, 0, 0)
    var hole0 = SIMD4<Float>.zero
    var hole1 = SIMD4<Float>.zero
    var hole2 = SIMD4<Float>.zero
    var hole3 = SIMD4<Float>.zero
    var photo0 = SIMD4<Float>.zero
    var photo1 = SIMD4<Float>.zero
    var photo2 = SIMD4<Float>.zero
    var photo3 = SIMD4<Float>.zero
}

/// Single-pass Metal EDR pipeline (`rgba16Float`, premultiplied alpha) replacing 22 `CAShapeLayer`s and both nested
/// full-screen `CALayer.mask` buffers (`A5`, `Sprint B`).
final class FilmLightMetalPipeline: @unchecked Sendable {
    static let shared = FilmLightMetalPipeline()

    let device: any MTLDevice
    let commandQueue: any MTLCommandQueue
    let pipelineState: any MTLRenderPipelineState
    /// For the glow along a road (`FilmLightMeshBuilder.appendWinding`): where its pieces overlap, the brightest shows.
    let windingState: any MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shaderSource, options: nil),
              let vertexFn = library.makeFunction(name: "filmLightVertex"),
              let fragmentFn = library.makeFunction(name: "filmLightFragment")
        else { return nil }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFn
        descriptor.fragmentFunction = fragmentFn
        if let attachment = descriptor.colorAttachments[0] {
            attachment.pixelFormat = .rgba16Float
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.rgbBlendOperation = .add
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            attachment.alphaBlendOperation = .add
        }
        guard let state = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        descriptor.colorAttachments[0]?.rgbBlendOperation = .max
        descriptor.colorAttachments[0]?.alphaBlendOperation = .max
        guard let winding = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.device = device
        commandQueue = queue
        pipelineState = state
        windingState = winding
    }

    static func attributionKeepFactor(at point: CGPoint, holes: [CGRect], margin: CGFloat = 4, fade: CGFloat = 10) -> Double {
        var mask = 1.0
        for hole in holes.prefix(4) {
            let expanded = hole.insetBy(dx: -margin, dy: -margin)
            let dx = abs(point.x - expanded.midX) - expanded.width * 0.5
            let dy = abs(point.y - expanded.midY) - expanded.height * 0.5
            let outside = hypot(max(dx, 0), max(dy, 0))
            let inside = min(max(dx, dy), 0)
            let dist = Double(outside + inside)
            let x = min(max(dist / Double(max(fade, 0.001)), 0), 1)
            mask *= x * x * (3 - 2 * x)
        }
        return mask
    }

    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexIn {
        float4 posAndLocal;
        float4 primaryColor;
        float4 secondaryColor;
        float4 params;
        float4 piece;
    };

    struct Uniforms {
        float4 viewportAndCounts;
        float4 edrAndComet;
        float4 hole0;
        float4 hole1;
        float4 hole2;
        float4 hole3;
        float4 photo0;
        float4 photo1;
        float4 photo2;
        float4 photo3;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 viewPos;
        float2 local;
        float4 primaryColor;
        float4 secondaryColor;
        float4 params;
        float4 piece;
    };

    inline float holeMask(float2 p, float4 hole, bool active) {
        if (!active) { return 1.0; }
        float2 q = abs(p - hole.xy) - hole.zw;
        float dist = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
        return smoothstep(0.0, 10.0, dist);
    }

    inline float photoMask(float2 p, float4 photo, bool active) {
        if (!active) { return 1.0; }
        float2 q = (p - photo.xy) / max(photo.zw, float2(1.0));
        return smoothstep(0.95, 1.08, length(q));
    }

    inline float3 preserveHueEDR(float3 rgb, float headroom) {
        float knee = 0.82;
        float peak = max(rgb.r, max(rgb.g, rgb.b));
        if (peak <= knee) { return rgb; }
        float avail = max(headroom - knee, 1e-4);
        float excess = peak - knee;
        return rgb * ((knee + avail * (excess / (excess + avail))) / peak);
    }

    vertex VertexOut filmLightVertex(uint vid [[vertex_id]],
                                     constant VertexIn *vertices [[buffer(0)]],
                                     constant Uniforms &uniforms [[buffer(1)]]) {
        VertexIn in = vertices[vid];
        float2 vw = max(uniforms.viewportAndCounts.xy, float2(1.0));
        float2 ndc = float2((in.posAndLocal.x / vw.x) * 2.0 - 1.0,
                            1.0 - (in.posAndLocal.y / vw.y) * 2.0);
        VertexOut out;
        out.position = float4(ndc, 0.0, 1.0);
        out.viewPos = in.posAndLocal.xy;
        out.local = in.posAndLocal.zw;
        out.primaryColor = in.primaryColor;
        out.secondaryColor = in.secondaryColor;
        out.params = in.params;
        out.piece = in.piece;
        return out;
    }

    fragment float4 filmLightFragment(VertexOut in [[stage_in]],
                                      constant Uniforms &u [[buffer(1)]]) {
        int kind = int(in.params.x + 0.5);
        float3 rgb = float3(0.0);
        float a = 0.0;

        if (kind == 0 || kind == 1 || kind == 6 || kind == 7) {
            float d = (kind == 0) ? abs(in.local.x) : length(in.local);
            float behind = in.local.y;
            if (kind == 7) {
                float along = clamp(in.local.x, 0.0, in.piece.x);
                d = length(in.local - float2(along, 0.0));
                behind = mix(in.piece.y, in.piece.z, along / max(in.piece.x, 1e-3));
            }
            float wake = (kind == 6 && u.edrAndComet.y > 0.5)
                ? u.edrAndComet.z
                : (((kind == 0 || kind == 7) && behind >= 0.0 && u.edrAndComet.y > 0.5)
                    ? (u.edrAndComet.z * exp(-behind / u.edrAndComet.y))
                    : 0.0);
            float coreHalf = in.params.y * (1.0 + 0.45 * wake);
            float glowRadius = max(in.params.z, 0.5);
            float haloStrength = in.params.w;

            float haloA = haloStrength * exp(-(d * d) / 4.5) * (1.0 - smoothstep(1.2, max(coreHalf + 2.5, 2.0), d));
            float gNorm = clamp(1.0 - d / glowRadius, 0.0, 1.0);
            float glowBoost = 1.0 + 0.36 * wake;
            float glowA = min(in.secondaryColor.a * glowBoost * (0.56 * pow(gNorm, 1.9) + 0.20 * pow(gNorm, 4.5)), 1.0);
            rgb = in.secondaryColor.rgb * (1.0 + 0.28 * wake) * glowA;
            a = glowA + haloA * (1.0 - glowA);

            float coreA = in.primaryColor.a * (1.0 - smoothstep(max(coreHalf - 0.55, 0.0), coreHalf + 0.55, d));
            float3 coreRGB = in.primaryColor.rgb * (1.0 + 0.25 * wake);
            rgb = coreRGB * coreA + rgb * (1.0 - coreA);
            a = coreA + a * (1.0 - coreA);
        } else if (kind == 2) {
            float d = length(in.local);
            float r = in.params.y;
            float border = in.params.z;
            float outerA = in.secondaryColor.a * (1.0 - smoothstep(r + border - 0.55, r + border + 0.55, d));
            float innerA = in.primaryColor.a * (1.0 - smoothstep(max(r - 0.55, 0.0), r + 0.55, d));
            rgb = in.primaryColor.rgb * innerA + in.secondaryColor.rgb * outerA * (1.0 - innerA);
            a = innerA + outerA * (1.0 - innerA);
        } else if (kind == 3) {
            float d = abs(length(in.local) - in.params.y);
            float glowHalf = max(in.params.z, 0.5);
            float coreHalf = in.params.w;
            float g = clamp(1.0 - d / glowHalf, 0.0, 1.0);
            float glowA = in.secondaryColor.a * pow(g, 2.0);
            float coreA = in.primaryColor.a * (1.0 - smoothstep(max(coreHalf - 0.55, 0.0), coreHalf + 0.55, d));
            rgb = in.primaryColor.rgb * coreA + in.secondaryColor.rgb * glowA * (1.0 - coreA);
            a = coreA + glowA * (1.0 - coreA);
        } else if (kind == 4) {
            float r = length(in.local) / max(in.params.z, 1.0);
            float corona = in.secondaryColor.a * pow(clamp(1.0 - r, 0.0, 1.0), 2.15);
            float coreA = in.primaryColor.a * (1.0 - smoothstep(0.14, 0.30, r));
            rgb = in.primaryColor.rgb * coreA + in.secondaryColor.rgb * corona * (1.0 - coreA);
            a = coreA + corona * (1.0 - coreA);
        } else if (kind == 5) {
            float2 q = in.local / max(float2(in.params.y, in.params.z), float2(0.1));
            float e = length(q);
            a = in.primaryColor.a * pow(clamp(1.0 - e, 0.0, 1.0), 1.6);
            rgb = float3(0.0);
        }

        float mask = 1.0;
        float hCount = u.viewportAndCounts.z;
        mask *= holeMask(in.viewPos, u.hole0, hCount > 0.5);
        mask *= holeMask(in.viewPos, u.hole1, hCount > 1.5);
        mask *= holeMask(in.viewPos, u.hole2, hCount > 2.5);
        mask *= holeMask(in.viewPos, u.hole3, hCount > 3.5);

        if (kind <= 2 || kind >= 6) {
            float pCount = u.viewportAndCounts.w;
            mask *= photoMask(in.viewPos, u.photo0, pCount > 0.5);
            mask *= photoMask(in.viewPos, u.photo1, pCount > 1.5);
            mask *= photoMask(in.viewPos, u.photo2, pCount > 2.5);
            mask *= photoMask(in.viewPos, u.photo3, pCount > 3.5);
        }
        if (a > 1e-4) {
            rgb = preserveHueEDR(rgb / a, max(u.edrAndComet.x, 1.0)) * a;
        }
        return float4(rgb * mask, a * mask);
    }
    """
}

enum FilmLightMeshBuilder {
    static func srgbToLinear(_ c: CGFloat) -> Float {
        let v = Double(max(c, 0))
        let lin = v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        return Float(lin)
    }

    static func linearRGBA(_ color: UIColor, opacity: Double = 1.0, edrGain: Float = 1.0) -> SIMD4<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let alpha = Float(min(max(Double(a) * opacity, 0), 1))
        return SIMD4<Float>(srgbToLinear(r) * edrGain, srgbToLinear(g) * edrGain, srgbToLinear(b) * edrGain, alpha)
    }

    static func uniforms(size: CGSize, holes: [CGRect], photos: [CGRect], clearMargin: CGFloat,
                         edrHeadroom: Float = 1.0, cometTail: Float = 0.0, cometBoost: Float = 0.0) -> FilmLightUniforms {
        var u = FilmLightUniforms()
        let activeHoles = Array(holes.prefix(4))
        let activePhotos = Array(photos.prefix(4))
        u.viewportAndCounts = SIMD4<Float>(Float(max(size.width, 1)), Float(max(size.height, 1)),
                                           Float(activeHoles.count), Float(activePhotos.count))
        u.edrAndComet = SIMD4<Float>(max(edrHeadroom, 1.0), cometTail, cometBoost, 0)
        func packHole(_ rect: CGRect) -> SIMD4<Float> {
            let r = rect.insetBy(dx: -clearMargin, dy: -clearMargin)
            return SIMD4<Float>(Float(r.midX), Float(r.midY), Float(r.width * 0.5), Float(r.height * 0.5))
        }
        func packPhoto(_ rect: CGRect) -> SIMD4<Float> {
            SIMD4<Float>(Float(rect.midX), Float(rect.midY), Float(max(rect.width * 0.5, 1)), Float(max(rect.height * 0.5, 1)))
        }
        if activeHoles.count > 0 { u.hole0 = packHole(activeHoles[0]) }
        if activeHoles.count > 1 { u.hole1 = packHole(activeHoles[1]) }
        if activeHoles.count > 2 { u.hole2 = packHole(activeHoles[2]) }
        if activeHoles.count > 3 { u.hole3 = packHole(activeHoles[3]) }
        if activePhotos.count > 0 { u.photo0 = packPhoto(activePhotos[0]) }
        if activePhotos.count > 1 { u.photo1 = packPhoto(activePhotos[1]) }
        if activePhotos.count > 2 { u.photo2 = packPhoto(activePhotos[2]) }
        if activePhotos.count > 3 { u.photo3 = packPhoto(activePhotos[3]) }
        return u
    }

    static func appendPolyline(
        _ rawPoints: [CGPoint],
        coreColor: SIMD4<Float>,
        glowColor: SIMD4<Float>,
        coreHalfWidth: Float,
        glowRadius: Float,
        haloStrength: Float,
        cometTailActive: Bool = false,
        into out: inout [FilmLightVertex]
    ) {
        let pts = thinned(rawPoints)
        guard pts.count >= 2 else { return }
        let radius = max(glowRadius, coreHalfWidth + 1)

        var normals: [SIMD2<Float>] = []
        var tangents: [SIMD2<Float>] = []
        normals.reserveCapacity(pts.count - 1)
        tangents.reserveCapacity(pts.count - 1)
        for i in 0..<(pts.count - 1) {
            let d = pts[i + 1] - pts[i]
            let len = max(simd_length(d), 1e-4)
            let t = d / len
            tangents.append(t)
            normals.append(SIMD2<Float>(-t.y, t.x))
        }

        var miters: [SIMD2<Float>] = Array(repeating: .zero, count: pts.count)
        miters[0] = normals[0] * radius
        miters[pts.count - 1] = normals[normals.count - 1] * radius
        if pts.count > 2 {
            for i in 1..<(pts.count - 1) {
                let sum = normals[i - 1] + normals[i]
                let len = simd_length(sum)
                if len < 1e-3 {
                    miters[i] = normals[i] * radius
                } else {
                    let m = sum / len
                    let scale = min(1.0 / max(simd_dot(m, normals[i]), 0.77), 1.30)
                    miters[i] = m * (radius * scale)
                }
            }
        }

        var distFromTip = [Float](repeating: -1.0, count: pts.count)
        if cometTailActive {
            distFromTip[pts.count - 1] = 0.0
            for i in stride(from: pts.count - 2, through: 0, by: -1) {
                distFromTip[i] = distFromTip[i + 1] + simd_distance(pts[i], pts[i + 1])
            }
        }
        let bodyParams = SIMD4<Float>(0, coreHalfWidth, glowRadius, haloStrength)
        for i in 0..<(pts.count - 1) {
            let p0 = pts[i], p1 = pts[i + 1]
            let m0 = miters[i], m1 = miters[i + 1]
            let s0 = distFromTip[i], s1 = distFromTip[i + 1]
            let a = FilmLightVertex(posAndLocal: SIMD4(p0.x + m0.x, p0.y + m0.y, radius, s0),
                                    primaryColor: coreColor, secondaryColor: glowColor, params: bodyParams)
            let b = FilmLightVertex(posAndLocal: SIMD4(p0.x - m0.x, p0.y - m0.y, -radius, s0),
                                    primaryColor: coreColor, secondaryColor: glowColor, params: bodyParams)
            let c = FilmLightVertex(posAndLocal: SIMD4(p1.x + m1.x, p1.y + m1.y, radius, s1),
                                    primaryColor: coreColor, secondaryColor: glowColor, params: bodyParams)
            let d = FilmLightVertex(posAndLocal: SIMD4(p1.x - m1.x, p1.y - m1.y, -radius, s1),
                                    primaryColor: coreColor, secondaryColor: glowColor, params: bodyParams)
            out.append(contentsOf: [a, b, c, c, b, d])
        }

        let startCapParams = SIMD4<Float>(1, coreHalfWidth, glowRadius, haloStrength)
        let tipCapParams = SIMD4<Float>(cometTailActive ? 6 : 1, coreHalfWidth, glowRadius, haloStrength)
        appendHalfCap(center: pts[0], tangent: -tangents[0], normal: normals[0], radius: radius,
                      primary: coreColor, secondary: glowColor, params: startCapParams, into: &out)
        if pts.count > 2 {
            for i in 1..<(pts.count - 1) where simd_dot(normals[i - 1], normals[i]) < 0.25 {
                let joinKind: Float = (cometTailActive && distFromTip[i] < 18.0) ? 6 : 1
                let joinParams = SIMD4<Float>(joinKind, coreHalfWidth, glowRadius, haloStrength)
                appendHalfCap(center: pts[i], tangent: tangents[i - 1], normal: normals[i - 1], radius: radius,
                              primary: coreColor, secondary: glowColor, params: joinParams, into: &out)
                appendHalfCap(center: pts[i], tangent: -tangents[i], normal: normals[i], radius: radius,
                              primary: coreColor, secondary: glowColor, params: joinParams, into: &out)
            }
        }
        appendHalfCap(center: pts[pts.count - 1], tangent: tangents[tangents.count - 1], normal: normals[normals.count - 1],
                      radius: radius, primary: coreColor, secondary: glowColor, params: tipCapParams, into: &out)
    }

    private static func appendHalfCap(
        center: SIMD2<Float>, tangent: SIMD2<Float>, normal: SIMD2<Float>, radius: Float,
        primary: SIMD4<Float>, secondary: SIMD4<Float>, params: SIMD4<Float>, into out: inout [FilmLightVertex]
    ) {
        let tip = center + tangent * radius
        let n = normal * radius
        let v0 = FilmLightVertex(posAndLocal: SIMD4(center.x + n.x, center.y + n.y, 0, radius),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v1 = FilmLightVertex(posAndLocal: SIMD4(center.x - n.x, center.y - n.y, 0, -radius),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v2 = FilmLightVertex(posAndLocal: SIMD4(tip.x + n.x, tip.y + n.y, radius, radius),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v3 = FilmLightVertex(posAndLocal: SIMD4(tip.x - n.x, tip.y - n.y, radius, -radius),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        out.append(contentsOf: [v0, v1, v2, v2, v1, v3])
    }

    static func appendQuad(
        center: CGPoint, halfX: Float, halfY: Float,
        primary: SIMD4<Float>, secondary: SIMD4<Float>, params: SIMD4<Float>,
        into out: inout [FilmLightVertex]
    ) {
        let cx = Float(center.x), cy = Float(center.y)
        let v0 = FilmLightVertex(posAndLocal: SIMD4(cx - halfX, cy - halfY, -halfX, -halfY),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v1 = FilmLightVertex(posAndLocal: SIMD4(cx - halfX, cy + halfY, -halfX, halfY),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v2 = FilmLightVertex(posAndLocal: SIMD4(cx + halfX, cy - halfY, halfX, -halfY),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        let v3 = FilmLightVertex(posAndLocal: SIMD4(cx + halfX, cy + halfY, halfX, halfY),
                                 primaryColor: primary, secondaryColor: secondary, params: params)
        out.append(contentsOf: [v0, v1, v2, v2, v1, v3])
    }
}
