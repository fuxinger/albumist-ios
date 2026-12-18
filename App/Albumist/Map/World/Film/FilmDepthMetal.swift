import CoreGraphics
import Metal
import QuartzCore
import simd
import SwiftUI
import UIKit
import AlbumistMap

/// 32-byte uniform block shared identically with MSL `DepthUniforms`.
struct FilmDepthUniforms: Sendable, Equatable {
    /// x: uSpan, y: vSpan (`scaleAspectFill`), z: effectiveScale (with parallax overscan), w: focusDepth (`0 ... 1`).
    var transform = SIMD4<Float>(1, 1, 1, 0.5)
    /// xy: zoom anchor (`0 ... 1`), zw: parallax shift in UV units.
    var anchorAndParallax = SIMD4<Float>(0.5, 0.5, 0, 0)
}

/// Single-pass 2.5D Parallax Occlusion Mapping (POM) Metal pipeline (`Sprint C`).
final class FilmDepthMetalPipeline: @unchecked Sendable {
    static let shared = FilmDepthMetalPipeline()

    let device: any MTLDevice
    let commandQueue: any MTLCommandQueue
    let pipelineState: any MTLRenderPipelineState

    private init?() {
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

    func makeColorTexture(from image: UIImage) -> (any MTLTexture)? {
        // Upright size in pixels (EXIF orientation applied), scaled down as a whole to at most 2,796 px on the long side,
        // so a panorama keeps its aspect and a turned photo stands upright (the city day film passes raw photos).
        let upright = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard image.cgImage != nil, upright.width >= 2, upright.height >= 2 else { return nil }
        let fit = min(1, 2_796 / max(upright.width, upright.height))
        let width = max(2, Int((upright.width * fit).rounded()))
        let height = max(2, Int((upright.height * fit).rounded()))
        let rowBytes = width * 4
        var pixels = [UInt8](repeating: 0, count: height * rowBytes)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: rowBytes, space: space, bitmapInfo: info)
            else { return false }
            ctx.interpolationQuality = .high
            // UIKit's top-left origin, so UIImage.draw applies the photo's orientation.
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            UIGraphicsPopContext()
            return true
        }
        guard drawn else { return nil }

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        pixels.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: base, bytesPerRow: rowBytes)
            }
        }
        return texture
    }

    func makeDepthTexture(from map: FilmDepthMap) -> (any MTLTexture)? {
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

    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct DepthUniforms {
        float4 transform;
        float4 anchorAndParallax;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut filmDepthVertex(uint vid [[vertex_id]]) {
        constexpr float2 pos[4] = {
            float2(-1.0,  1.0), float2(-1.0, -1.0),
            float2( 1.0,  1.0), float2( 1.0, -1.0)
        };
        constexpr float2 uvs[4] = {
            float2(0.0, 0.0), float2(0.0, 1.0),
            float2(1.0, 0.0), float2(1.0, 1.0)
        };
        VertexOut out;
        out.position = float4(pos[vid], 0.0, 1.0);
        out.uv = uvs[vid];
        return out;
    }

    fragment float4 filmDepthFragment(VertexOut in [[stage_in]],
                                      constant DepthUniforms &u [[buffer(0)]],
                                      texture2d<float> colorTex [[texture(0)]],
                                      texture2d<float> depthTex [[texture(1)]]) {
        constexpr sampler s(address::clamp_to_edge, filter::linear);

        float2 span = u.transform.xy;
        float scale = max(u.transform.z, 0.001);
        float focusD = u.transform.w;
        float2 anchor = u.anchorAndParallax.xy;
        float2 pUV = u.anchorAndParallax.zw;

        float2 uvBase = float2(0.5) + (in.uv - float2(0.5)) * span;
        float2 uvZoomed = anchor + (uvBase - anchor) / scale;

        if (length(pUV) < 1e-5) {
            return colorTex.sample(s, clamp(uvZoomed, float2(0.001), float2(0.999)));
        }

        constexpr int steps = 6;
        float stepH = 1.0 / float(steps);
        float prevH = 1.0;
        float2 uvStart = uvZoomed - (1.0 - focusD) * pUV;
        float prevD = depthTex.sample(s, clamp(uvStart, float2(0.001), float2(0.999))).r;

        float hitH = focusD;
        bool hit = (prevD >= prevH);
        if (hit) {
            hitH = 1.0;
        } else {
            for (int i = 1; i <= steps; ++i) {
                float curH = 1.0 - float(i) * stepH;
                float2 curUV = uvZoomed - (curH - focusD) * pUV;
                float curD = depthTex.sample(s, clamp(curUV, float2(0.001), float2(0.999))).r;
                if (curD >= curH) {
                    float d0 = prevH - prevD;
                    float d1 = curD - curH;
                    float w = d0 / max(d0 + d1, 1e-5);
                    hitH = mix(prevH, curH, clamp(w, 0.0, 1.0));
                    hit = true;
                    break;
                }
                prevH = curH;
                prevD = curD;
            }
        }
        if (!hit) { hitH = prevD; }

        float2 finalUV = clamp(uvZoomed - (hitH - focusD) * pUV, float2(0.001), float2(0.999));
        return colorTex.sample(s, finalUV);
    }
    """
}

/// Fixed-drawable `CAMetalLayer` view rendering 2.5D hero photos with zero `IOSurface` resize churn during blooms.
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
    private var lastUniforms: FilmDepthUniforms?

    override init(frame: CGRect) {
        if let shared = FilmDepthMetalPipeline.shared {
            let ml = CAMetalLayer()
            ml.device = shared.device
            ml.pixelFormat = .bgra8Unorm
            ml.isOpaque = true
            ml.framebufferOnly = true
            ml.allowsNextDrawableTimeout = true
            ml.presentsWithTransaction = false
            if let srgb = CGColorSpace(name: CGColorSpace.sRGB) {
                ml.colorspace = srgb
            }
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

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer?.frame = bounds
        fallbackView?.frame = bounds
        CATransaction.commit()
    }

    func configure(
        image: UIImage,
        depth: FilmDepthMap,
        targetPoints: CGSize,
        viewSize: CGSize,
        scale: Double,
        anchor: UnitPoint,
        parallax: FilmParallaxSample
    ) {
        if let fallbackView {
            fallbackView.image = image
            return
        }
        guard let pipeline, let metalLayer else { return }

        // Identity of the image itself, not its address: a weak reference cannot match a new image at a reused address.
        if image !== currentImage {
            currentImage = image
            colorTexture = pipeline.makeColorTexture(from: image)
            lastUniforms = nil
        }
        if depth != currentDepth {
            currentDepth = depth
            depthTexture = pipeline.makeDepthTexture(from: depth)
            lastUniforms = nil
        }

        let displayScale = max(window?.windowScene?.screen.scale ?? traitCollection.displayScale, 2.0)
        let resolvedTarget = CGSize(width: max(targetPoints.width, 64), height: max(targetPoints.height, 64))
        if resolvedTarget != fixedTargetPoints {
            fixedTargetPoints = resolvedTarget
            let pxW = min(resolvedTarget.width * displayScale, CGFloat(colorTexture?.width ?? 2_796))
            let pxH = min(resolvedTarget.height * displayScale, CGFloat(colorTexture?.height ?? 2_796))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            metalLayer.contentsScale = displayScale
            metalLayer.drawableSize = CGSize(width: max(pxW, 16), height: max(pxH, 16))
            CATransaction.commit()
            lastUniforms = nil
        }

        guard let colorTexture, let depthTexture else { return }
        let texAspect = Float(colorTexture.width) / Float(max(colorTexture.height, 1))
        let vw = Float(max(viewSize.width, 1)), vh = Float(max(viewSize.height, 1))
        let viewAspect = vw / vh
        let uSpan: Float = viewAspect >= texAspect ? 1.0 : (viewAspect / max(texAspect, 1e-4))
        let vSpan: Float = viewAspect >= texAspect ? (texAspect / max(viewAspect, 1e-4)) : 1.0

        let overscan = Float(1.0 + 0.032 * parallax.envelope)
        let effectiveScale = Float(max(scale, 1.0)) * overscan
        let maxPts = Float(FilmParallaxSample.maxPointOffset)
        let pxUV = Float(parallax.x) * maxPts / max(Float(resolvedTarget.width), 1) * uSpan / effectiveScale
        let pyUV = Float(parallax.y) * maxPts / max(Float(resolvedTarget.height), 1) * vSpan / effectiveScale

        var uniforms = FilmDepthUniforms(
            transform: SIMD4<Float>(uSpan, vSpan, effectiveScale, depth.focusDepth),
            anchorAndParallax: SIMD4<Float>(Float(anchor.x), Float(anchor.y), pxUV, pyUV)
        )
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

    func makeUIView(context: Context) -> FilmDepthPhotoUIView {
        let view = FilmDepthPhotoUIView(frame: CGRect(origin: .zero, size: viewSize))
        view.configure(image: image, depth: depth, targetPoints: targetPoints, viewSize: viewSize,
                       scale: scale, anchor: anchor, parallax: parallax)
        return view
    }

    func updateUIView(_ view: FilmDepthPhotoUIView, context: Context) {
        view.configure(image: image, depth: depth, targetPoints: targetPoints, viewSize: viewSize,
                       scale: scale, anchor: anchor, parallax: parallax)
    }
}
