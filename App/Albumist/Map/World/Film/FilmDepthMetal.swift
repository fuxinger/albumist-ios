import CoreGraphics
import Metal
import QuartzCore
import simd
import SwiftUI
import UIKit
import AlbumistMap

/// 48-byte uniform block shared identically with MSL `DepthUniforms`.
struct FilmDepthUniforms: Sendable, Equatable {
    /// x: uSpan, y: vSpan (`scaleAspectFill`), z: effectiveScale (with constant overscan), w: focusDepth (`0 ... 1`).
    var transform = SIMD4<Float>(1, 1, 1, 0.5)
    /// xy: zoom anchor (`0 ... 1`), zw: parallax shift in UV units.
    var anchorAndParallax = SIMD4<Float>(0.5, 0.5, 0, 0)
    /// x: bloom (`0 ... 1`), y: optical defocus UV radius, z: warm light condensation, w: IGN dither amplitude.
    var optics = SIMD4<Float>(1, 0, 0, 1.0 / 255.0)
}

/// Single-pass 2.5D Parallax Occlusion Mapping (POM) Metal pipeline (`Sprint C`).
final class FilmDepthMetalPipeline: @unchecked Sendable {
    nonisolated static let shared = FilmDepthMetalPipeline()

    let device: any MTLDevice
    let commandQueue: any MTLCommandQueue
    let pipelineState: any MTLRenderPipelineState

    private nonisolated init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shaderSource, options: nil),
              let vertexFn = library.makeFunction(name: "filmDepthVertex"),
              let fragmentFn = library.makeFunction(name: "filmDepthFragment")
        else { return nil }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFn
        descriptor.fragmentFunction = fragmentFn
        if let attachment = descriptor.colorAttachments[0] {
            attachment.pixelFormat = .bgra8Unorm
            attachment.isBlendingEnabled = false
        }
        guard let state = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.device = device
        commandQueue = queue
        pipelineState = state
    }

    nonisolated func makeColorTexture(from image: UIImage) -> (any MTLTexture)? {
        let maxSide = 2_048.0
        let upright: UIImage
        if image.imageOrientation == .up, image.cgImage != nil {
            upright = image
        } else {
            let pxW = Double(image.size.width * image.scale), pxH = Double(image.size.height * image.scale)
            guard pxW >= 2, pxH >= 2 else { return nil }
            let fit = min(maxSide / max(pxW, pxH), 1.0)
            let target = CGSize(width: max((pxW * fit).rounded(), 2), height: max((pxH * fit).rounded(), 2))
            let fmt = UIGraphicsImageRendererFormat.default()
            fmt.scale = 1
            fmt.opaque = true
            fmt.preferredRange = .standard
            upright = UIGraphicsImageRenderer(size: target, format: fmt).image { _ in
                image.draw(in: CGRect(origin: .zero, size: target))
            }
        }
        guard let cg = upright.cgImage, cg.width >= 2, cg.height >= 2 else { return nil }
        let scale = min(maxSide / Double(max(cg.width, cg.height)), 1.0)
        let width = max(Int((Double(cg.width) * scale).rounded()), 2)
        let height = max(Int((Double(cg.height) * scale).rounded()), 2)
        let rowBytes = width * 4
        var pixels = [UInt8](repeating: 0, count: height * rowBytes)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: rowBytes, space: space, bitmapInfo: info)
            else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: true)
        desc.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        pixels.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: base, bytesPerRow: rowBytes)
            }
        }
        if texture.mipmapLevelCount > 1, let cmd = commandQueue.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            cmd.commit()
            cmd.waitUntilCompleted()
        }
        return texture
    }

    nonisolated func makeDepthTexture(from map: FilmDepthMap) -> (any MTLTexture)? {
        guard map.width >= 2, map.height >= 2, map.bytes.count >= map.width * map.height else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: map.width, height: map.height, mipmapped: false)
        desc.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        map.bytes.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                texture.replace(region: MTLRegionMake2D(0, 0, map.width, map.height), mipmapLevel: 0,
                                withBytes: base, bytesPerRow: map.width)
            }
        }
        return texture
    }

    nonisolated static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct DepthUniforms {
        float4 transform;
        float4 anchorAndParallax;
        float4 optics;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut filmDepthVertex(uint vid [[vertex_id]]) {
        constexpr float2 pos[4] = { float2(-1, 1), float2(-1, -1), float2(1, 1), float2(1, -1) };
        constexpr float2 uvs[4] = { float2(0, 0), float2(0, 1), float2(1, 0), float2(1, 1) };
        return VertexOut{ float4(pos[vid], 0.0, 1.0), uvs[vid] };
    }

    fragment float4 filmDepthFragment(VertexOut in [[stage_in]],
                                      constant DepthUniforms &u [[buffer(0)]],
                                      texture2d<float> colorTex [[texture(0)]],
                                      texture2d<float> depthTex [[texture(1)]]) {
        constexpr sampler colorSamp(address::clamp_to_edge, filter::linear, mip_filter::linear);
        constexpr sampler depthSamp(address::clamp_to_edge, filter::linear);

        float2 span = u.transform.xy;
        float scale = max(u.transform.z, 0.001);
        float focusD = u.transform.w;
        float2 anchor = u.anchorAndParallax.xy;

        float2 uvBase = float2(0.5) + (in.uv - float2(0.5)) * span;
        float2 uvZoomed = anchor + (uvBase - anchor) / scale;
        float2 ddx = dfdx(uvZoomed), ddy = dfdy(uvZoomed);
        float2 border = min(uvZoomed, 1.0 - uvZoomed);
        float2 pUV = u.anchorAndParallax.zw * smoothstep(0.002, 0.035, min(border.x, border.y));

        if (length(pUV) < 1e-5 && u.optics.y < 1e-4 && u.optics.z < 1e-4) {
            float4 base = colorTex.sample(colorSamp, clamp(uvZoomed, float2(0.001), float2(0.999)), gradient2d(ddx, ddy));
            float l0 = dot(base.rgb, float3(0.2126, 0.7152, 0.0722));
            float ign0 = (fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715)))) - 0.5) * smoothstep(0.004, 0.03, l0);
            return float4(saturate(base.rgb + ign0 * u.optics.w), base.a);
        }

        constexpr int steps = 6;
        float stepH = 1.0 / float(steps), prevH = 1.0;
        float2 uvStart = uvZoomed - (1.0 - focusD) * pUV;
        float prevD = depthTex.sample(depthSamp, clamp(uvStart, float2(0.001), float2(0.999))).r;
        float hitH = focusD;
        bool hit = (prevD >= prevH);
        if (hit) {
            hitH = 1.0;
        } else {
            for (int i = 1; i <= steps; ++i) {
                float curH = 1.0 - float(i) * stepH;
                float curD = depthTex.sample(depthSamp, clamp(uvZoomed - (curH - focusD) * pUV, float2(0.001), float2(0.999))).r;
                if (curD >= curH) {
                    float d0 = prevH - prevD, d1 = curD - curH;
                    hitH = mix(prevH, curH, clamp(d0 / max(d0 + d1, 1e-5), 0.0, 1.0));
                    hit = true;
                    break;
                }
                prevH = curH;
                prevD = curD;
            }
        }
        if (!hit) { hitH = prevD; }

        float2 finalUV = clamp(uvZoomed - (hitH - focusD) * pUV, float2(0.001), float2(0.999));
        float defocus = u.optics.y * (0.28 + 0.72 * abs(hitH - focusD));
        float4 col;
        if (defocus > 1e-4) {
            float2 offs[4] = { float2(0.85, 0.52) * defocus, float2(-0.85, -0.52) * defocus,
                               float2(-0.52, 0.85) * defocus, float2(0.52, -0.85) * defocus };
            float3 acc = colorTex.sample(colorSamp, finalUV, gradient2d(ddx, ddy)).rgb;
            float wSum = 1.0;
            for (int k = 0; k < 4; ++k) {
                float2 tUV = clamp(finalUV + offs[k], float2(0.001), float2(0.999));
                float tapD = depthTex.sample(depthSamp, tUV).r;
                float w = 0.08 + 0.92 * (1.0 - smoothstep(0.04, 0.14, tapD - max(hitH, focusD)));
                acc += colorTex.sample(colorSamp, tUV, gradient2d(ddx, ddy)).rgb * w;
                wSum += w;
            }
            col = float4(acc / wSum, 1.0);
        } else {
            col = colorTex.sample(colorSamp, finalUV, gradient2d(ddx, ddy));
        }
        float luma = dot(col.rgb, float3(0.2126, 0.7152, 0.0722));
        float liftBell = smoothstep(0.015, 0.18, luma) * (1.0 - 0.55 * luma);
        float3 rgb = col.rgb + float3(1.0, 0.89, 0.74) * (u.optics.z * liftBell);
        float ign = (fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715)))) - 0.5) * smoothstep(0.004, 0.03, luma);
        return float4(saturate(rgb + ign * u.optics.w), col.a);
    }
    """
}

/// Fixed-drawable `CAMetalLayer` view rendering 2.5D hero photos with zero main-thread texture decode hitch and
/// aspect-preserving drawable clamping.
@MainActor
final class FilmDepthPhotoUIView: UIView {
    private static let noActions: [String: any CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "opacity": NSNull(), "transform": NSNull(),
    ]

    private let pipeline = FilmDepthMetalPipeline.shared
    private let metalLayer: CAMetalLayer?
    private let fallbackView: UIImageView?

    private weak var currentImage: UIImage?
    private var currentDepth: FilmDepthMap?
    private var colorTexture: (any MTLTexture)?
    private var depthTexture: (any MTLTexture)?
    private var fixedTargetPoints: CGSize = .zero
    private var lastDisplayScale: CGFloat = 0
    private var lastUniforms: FilmDepthUniforms?

    override init(frame: CGRect) {
        if let shared = FilmDepthMetalPipeline.shared {
            let ml = CAMetalLayer()
            ml.device = shared.device
            ml.pixelFormat = .bgra8Unorm
            ml.isOpaque = true
            ml.framebufferOnly = true
            ml.maximumDrawableCount = 2
            ml.allowsNextDrawableTimeout = true
            ml.presentsWithTransaction = false
            if let srgb = CGColorSpace(name: CGColorSpace.sRGB) { ml.colorspace = srgb }
            ml.actions = Self.noActions
            metalLayer = ml
            fallbackView = nil
        } else {
            metalLayer = nil
            let iv = UIImageView(frame: frame)
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            fallbackView = iv
        }
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityIgnoresInvertColors = true
        clipsToBounds = true
        if let metalLayer {
            layer.addSublayer(metalLayer)
        } else if let fallbackView {
            addSubview(fallbackView)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        lastUniforms = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer?.frame = bounds
        fallbackView?.frame = bounds
        CATransaction.commit()
    }

    static func opticalParams(for bloom: Double) -> SIMD4<Float> {
        let g = min(max(bloom, 0), 1)
        let settle = FilmColdOpenLayer.smoothstep((g - 0.30) / 0.66)
        let defocus = Float((1.0 - settle) * 0.0062)
        let condense = Float((1.0 - FilmColdOpenLayer.smoothstep(g / 0.58)) * 0.13)
        return SIMD4<Float>(Float(g), defocus, condense, 1.0 / 255.0)
    }

    func configure(image: UIImage, depth: FilmDepthMap, targetPoints: CGSize, viewSize: CGSize,
                   scale: Double, anchor: UnitPoint, parallax: FilmParallaxSample, bloom: Double = 1.0) {
        if let fallbackView {
            fallbackView.image = image
            return
        }
        guard let pipeline, let metalLayer else { return }

        if image !== currentImage || colorTexture == nil {
            currentImage = image
            colorTexture = depth.prebuiltColor ?? pipeline.makeColorTexture(from: image)
            lastUniforms = nil
        }
        if depth != currentDepth || depthTexture == nil {
            currentDepth = depth
            depthTexture = depth.prebuiltDepth ?? pipeline.makeDepthTexture(from: depth)
            lastUniforms = nil
        }

        guard let colorTexture, let depthTexture else { return }
        let displayScale = max(window?.windowScene?.screen.scale ?? traitCollection.displayScale, 2.0)
        let resolvedTarget = CGSize(width: max(targetPoints.width, 64), height: max(targetPoints.height, 64))
        if resolvedTarget != fixedTargetPoints || displayScale != lastDisplayScale {
            fixedTargetPoints = resolvedTarget
            lastDisplayScale = displayScale
            let fitW = CGFloat(colorTexture.width) / resolvedTarget.width
            let fitH = CGFloat(colorTexture.height) / resolvedTarget.height
            let uniformScale = max(min(displayScale, min(fitW, fitH)), 0.25)
            let pxW = max((resolvedTarget.width * uniformScale).rounded(), 16)
            let pxH = max((resolvedTarget.height * uniformScale).rounded(), 16)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            metalLayer.contentsScale = displayScale
            metalLayer.drawableSize = CGSize(width: pxW, height: pxH)
            CATransaction.commit()
            lastUniforms = nil
        }

        let texAspect = Float(colorTexture.width) / Float(max(colorTexture.height, 1))
        let vw = Float(max(viewSize.width, 1)), vh = Float(max(viewSize.height, 1))
        let viewAspect = vw / vh
        let uSpan: Float = viewAspect >= texAspect ? 1.0 : (viewAspect / max(texAspect, 1e-4))
        let vSpan: Float = viewAspect >= texAspect ? (texAspect / max(viewAspect, 1e-4)) : 1.0

        let effectiveScale = Float(max(scale, 1.0)) * 1.028
        let maxPts = Float(depth.source.maxPointOffset)
        let pxUV = Float(parallax.x) * maxPts / max(Float(resolvedTarget.width), 1) * uSpan / effectiveScale
        let pyUV = Float(parallax.y) * maxPts / max(Float(resolvedTarget.height), 1) * vSpan / effectiveScale

        var uniforms = FilmDepthUniforms(transform: SIMD4<Float>(uSpan, vSpan, effectiveScale, depth.focusDepth),
                                         anchorAndParallax: SIMD4<Float>(Float(anchor.x), Float(anchor.y), pxUV, pyUV),
                                         optics: Self.opticalParams(for: bloom))
        guard uniforms != lastUniforms else { return }
        lastUniforms = uniforms

        guard let drawable = metalLayer.nextDrawable(),
              let cmd = pipeline.commandQueue.makeCommandBuffer()
        else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store

        if let enc = cmd.makeRenderCommandEncoder(descriptor: pass) {
            enc.setRenderPipelineState(pipeline.pipelineState)
            withUnsafeBytes(of: &uniforms) { raw in
                if let base = raw.baseAddress {
                    enc.setFragmentBytes(base, length: MemoryLayout<FilmDepthUniforms>.stride, index: 0)
                }
            }
            enc.setFragmentTexture(colorTexture, index: 0)
            enc.setFragmentTexture(depthTexture, index: 1)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
        cmd.present(drawable)
        cmd.commit()
    }
}

struct FilmDepthPhotoRepresentable: UIViewRepresentable {
    let image: UIImage
    let depth: FilmDepthMap
    let targetPoints: CGSize
    let viewSize: CGSize
    let scale: Double
    let anchor: UnitPoint
    let parallax: FilmParallaxSample
    var bloom: Double = 1.0

    func makeUIView(context: Context) -> FilmDepthPhotoUIView {
        let view = FilmDepthPhotoUIView(frame: CGRect(origin: .zero, size: viewSize))
        view.configure(image: image, depth: depth, targetPoints: targetPoints, viewSize: viewSize,
                       scale: scale, anchor: anchor, parallax: parallax, bloom: bloom)
        return view
    }

    func updateUIView(_ view: FilmDepthPhotoUIView, context: Context) {
        view.configure(image: image, depth: depth, targetPoints: targetPoints, viewSize: viewSize,
                       scale: scale, anchor: anchor, parallax: parallax, bloom: bloom)
    }
}
