import CoreGraphics
import Metal
import QuartzCore
import simd
import SwiftUI
import UIKit
import AlbumistMap

/// What the shader below gets, in the same order there.
struct FilmSwingUniforms: Equatable {
    var lines: FilmSwing.Lines
    /// x: which size of the full photo is sampled (0: all of it); y: how much of the photo's own light there is (`FilmSwingTextures.light`).
    var more: SIMD4<Float>

    fileprivate var values: [SIMD4<Float>] { [lines.x, lines.y, lines.z, lines.lens, lines.search, more] }
}

/// A photo's layers (`FilmSwingLayers`) and the photo itself, where the graphics chip reads them.
struct FilmSwingTextures: @unchecked Sendable {
    let photo: any MTLTexture
    let own: any MTLTexture
    let ground: any MTLTexture
    let depths: any MTLTexture
    let subject: (any MTLTexture)?
    /// The photo in its own light (HDR), where it shows in it.
    var light: PhotoLightTexture?

    /// `colors`: what the photo is drawn in; the renderer's layer has the same.
    nonisolated init?(_ layers: FilmSwingLayers, photo image: UIImage, on device: any MTLDevice, colors: CFString = CGColorSpace.sRGB) {
        func texture(_ format: MTLPixelFormat, _ bytesPerPoint: Int, _ values: [some Any]) -> (any MTLTexture)? {
            let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: layers.width, height: layers.height, mipmapped: false)
            form.usage = [.shaderRead]
            guard let made = device.makeTexture(descriptor: form) else { return nil }
            values.withUnsafeBytes { raw in
                guard let base = raw.baseAddress, raw.count == layers.width * layers.height * bytesPerPoint else { return }
                made.replace(region: MTLRegionMake2D(0, 0, layers.width, layers.height), mipmapLevel: 0, withBytes: base,
                             bytesPerRow: layers.width * bytesPerPoint)
            }
            return made
        }
        guard let own = texture(.rgba8Unorm, 4, layers.own), let ground = texture(.rgba8Unorm, 4, layers.ground),
              let depths = texture(.rg16Unorm, 4, layers.depths), 
              let photo = FilmDepthMetalPipeline.shared?.makeColorTexture(from: image, colors: colors) else { return nil }
        self.photo = photo
        self.own = own
        self.ground = ground
        self.depths = depths
        subject = layers.subject.isEmpty ? nil : texture(.rg8Unorm, 2, layers.subject)
    }
}

/// Draws a photo that swings (`FilmSwing`): each point of the screen follows its line through the photo's depth, meets the photo's own
/// layer, cut where something stands before something farther away, and behind it the ground. One pass gives the picture and, for the
/// place's name to stand between the two, the subject by itself.
final class FilmSwingPipeline: @unchecked Sendable {
    nonisolated static let shared = FilmSwingPipeline()

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let picture: any MTLRenderPipelineState
    /// The same into a layer that can be brighter than white.
    private let bright: any MTLRenderPipelineState
    private let both: any MTLRenderPipelineState

    private nonisolated init?() {
        guard let depth = FilmDepthMetalPipeline.shared, let library = try? depth.device.makeLibrary(source: Self.source, options: nil),
              let corners = library.makeFunction(name: "filmSwingVertex") else { return nil }
        func state(_ name: String, _ pictures: Int, _ format: MTLPixelFormat = .bgra8Unorm) -> (any MTLRenderPipelineState)? {
            let form = MTLRenderPipelineDescriptor()
            form.vertexFunction = corners
            form.fragmentFunction = library.makeFunction(name: name)
            for index in 0..<pictures { form.colorAttachments[index].pixelFormat = format }
            return try? depth.device.makeRenderPipelineState(descriptor: form)
        }
        guard let picture = state("filmSwingPicture", 1), let bright = state("filmSwingPicture", 1, PhotoLightTexture.format),
              let both = state("filmSwingBoth", 2) else { return nil }
        device = depth.device
        queue = depth.commandQueue
        self.picture = picture
        self.bright = bright
        self.both = both
    }

    /// Into `whole` and, if there is one, the subject alone into `subject`.
    func draw(_ textures: FilmSwingTextures, _ uniforms: FilmSwingUniforms, whole: any MTLTexture, subject: (any MTLTexture)?,
              with buffer: any MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        for (index, target) in [whole, subject].enumerated() {
            guard let target else { continue }
            pass.colorAttachments[index].texture = target
            pass.colorAttachments[index].loadAction = .dontCare
            pass.colorAttachments[index].storeAction = .store
        }
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(subject != nil ? both : whole.pixelFormat == PhotoLightTexture.format ? bright : picture)
        uniforms.values.withUnsafeBytes { raw in
            if let base = raw.baseAddress { encoder.setFragmentBytes(base, length: raw.count, index: 0) }
        }
        let light = textures.light?.texture ?? textures.photo
        for (index, texture) in [textures.photo, textures.own, textures.ground, textures.depths, textures.subject, light].enumerated() {
            encoder.setFragmentTexture(texture, index: index)
        }
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    nonisolated static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct SwingUniforms { float4 x, y, z, lens, search, more; };
    struct SwingVertex { float4 position [[position]]; float2 uv; };
    struct SwingBoth { float4 picture [[color(0)]]; float4 subject [[color(1)]]; };

    vertex SwingVertex filmSwingVertex(uint corner [[vertex_id]]) {
        float2 uv = float2(corner >> 1, corner & 1);
        return SwingVertex{ float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0), uv };
    }

    // Where the line `from + way * near` meets the depth between `low` (behind it, by `under`) and `high` (before it, by `over`), and
    // how far behind it that still is.
    static float2 swingMeets(texture2d<float> depths, sampler soft, float2 from, float2 way, bool ground,
                            float low, float high, float under, float over) {
        for (int turn = 0; turn < 4; ++turn) {
            float at = low + (high - low) * clamp(-under / (over - under), 0.1, 0.9);
            float2 near = depths.sample(soft, from + way * at, level(0.0)).rg;
            float off = at - (ground ? near.g : near.r);
            if (off < 0.0) { low = at; under = off; } else { high = at; over = off; }
        }
        return float2(low, -under);
    }

    static SwingBoth swing(float2 uv, constant SwingUniforms &u, bool wantsSubject, texture2d<float> photo, texture2d<float> own,
                           texture2d<float> ground, texture2d<float> depths, texture2d<float> subject, texture2d<float> light) {
        constexpr sampler soft(address::clamp_to_edge, filter::linear);
        constexpr sampler sharp(address::clamp_to_edge, filter::linear, mip_filter::linear);
        float3 at = float3(uv, 1.0), camera = float3(u.x.w, u.y.w, u.z.w);
        float deep = dot(u.z.xyz, at);
        float2 seen = float2(dot(u.x.xyz, at), dot(u.y.xyz, at)) / deep, aside = camera.xy - seen * camera.z;
        float2 from = 0.5 + u.lens.xy * (seen + aside * u.lens.z), way = u.lens.xy * aside * u.lens.w;

        float3 color = float3(0.0);
        float4 front = float4(0.0);
        float left = 1.0, last = 1.0001;
        float2 before = last - depths.sample(soft, from + way * last, level(0.0)).rg;
        bool found = false;
        float2 span = float2(0.0), miss = float2(0.0);
        int steps = int(u.search.y);
        for (int step = 1; step <= steps; ++step) {
            float now = 1.0001 - 1.0002 * float(step) / float(steps);
            float2 off = now - depths.sample(soft, from + way * now, level(0.0)).rg;
            if (before.x >= 0.0 && off.x < 0.0) {
                float2 meets = swingMeets(depths, soft, from, way, false, now, last, off.x, before.x), place = from + way * meets.x;
                float4 around = depths.gather(soft, place, int2(0), component::x);
                float4 pair = float4(max(around.xy, around.zw), min(around.xy, around.zw));
                // Between two things, one before the other, the photo has nothing: there the line goes on.
                if (max(meets.y, max(pair.x, pair.y) - min(pair.z, pair.w)) <= u.search.x) {
                    float4 met = own.sample(soft, place, level(0.0));
                    float3 taken = photo.sample(sharp, place, level(u.more.x)).rgb;
                    if (u.more.y > 0.0) { taken = mix(taken, light.sample(sharp, place, level(u.more.x)).rgb, u.more.y); }
                    met.rgb = mix(met.rgb, taken * met.a, smoothstep(0.95, 1.0, met.a));
                    color += left * met.rgb;
                    if (wantsSubject) { front += left * met * subject.sample(soft, place, level(0.0)).r; }
                    left *= 1.0 - met.a;
                    if (left < 0.01) { break; }
                }
            }
            if (!found && before.y >= 0.0 && off.y < 0.0) {
                found = true;
                span = float2(now, last);
                miss = float2(off.y, before.y);
            }
            last = now;
            before = off;
        }
        if (left > 0.004) {
            float2 place = found ? from + way * swingMeets(depths, soft, from, way, true, span.x, span.y, miss.x, miss.y).x : from;
            float4 behind = float4(ground.sample(soft, place, level(0.0)).rgb, 1.0);
            color += left * behind.rgb;
            if (wantsSubject) { front += left * behind * subject.sample(soft, place, level(0.0)).g; }
        }
        SwingBoth out;
        out.picture = float4(color, 1.0);
        out.subject = front;
        return out;
    }

    fragment float4 filmSwingPicture(SwingVertex in [[stage_in]], constant SwingUniforms &u [[buffer(0)]],
                                     texture2d<float> photo [[texture(0)]], texture2d<float> own [[texture(1)]],
                                     texture2d<float> ground [[texture(2)]], texture2d<float> depths [[texture(3)]],
                                     texture2d<float> light [[texture(5)]]) {
        return swing(in.uv, u, false, photo, own, ground, depths, own, light).picture;
    }

    fragment SwingBoth filmSwingBoth(SwingVertex in [[stage_in]], constant SwingUniforms &u [[buffer(0)]],
                                     texture2d<float> photo [[texture(0)]], texture2d<float> own [[texture(1)]],
                                     texture2d<float> ground [[texture(2)]], texture2d<float> depths [[texture(3)]],
                                     texture2d<float> subject [[texture(4)]]) {
        return swing(in.uv, u, true, photo, own, ground, depths, subject, photo);
    }
    """
}

/// The two layers one swinging photo is drawn into, both in the same pass.
@MainActor
final class FilmSwingRenderer {
    let whole: CAMetalLayer
    let subject: CAMetalLayer
    private var drawn: FilmSwingUniforms?
    private var drawnPhoto: ObjectIdentifier?
    private var drawnLight: ObjectIdentifier?
    private var drewSubject = false
    /// The film's; the start page's photo has none.
    private let gauge: FilmGauge?
    private let colors: CFString

    /// `colors`: those of its textures (`FilmSwingTextures`).
    init(gauge: FilmGauge? = nil, colors: CFString = CGColorSpace.sRGB) {
        (self.gauge, self.colors) = (gauge, colors)
        whole = Self.layer(opaque: true, colors)
        subject = Self.layer(opaque: false, colors)
    }

    private static func layer(opaque: Bool, _ colors: CFString) -> CAMetalLayer {
        let made = CAMetalLayer()
        made.device = FilmSwingPipeline.shared?.device
        made.pixelFormat = .bgra8Unorm
        made.isOpaque = opaque
        made.framebufferOnly = true
        made.allowsNextDrawableTimeout = true
        // With the card it lies in, the name between the two and each other, in the same frame.
        made.presentsWithTransaction = true
        made.colorspace = CGColorSpace(name: colors)
        made.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "opacity": NSNull(), "transform": NSNull()]
        return made
    }

    /// Its layers came to a window or left it: what was drawn before may not show.
    func forget() { drawn = nil }

    /// `largest`: the drawn part's size on the screen where it is largest, in pixels; `photo`: how wide the whole photo is in shares of
    /// the drawn part's width. `light`: how much of the photo's own light there is, where the textures have it.
    func draw(_ textures: FilmSwingTextures, _ lines: FilmSwing.Lines, photo: Double, largest: CGSize, withSubject: Bool, light: Double = 0) {
        guard let pipeline = FilmSwingPipeline.shared else { return }
        let share = gauge?.swingShare ?? 1
        let pixels = CGSize(width: min(max((largest.width * share).rounded(), 16), 2_048), height: min(max((largest.height * share).rounded(), 16), 2_048))
        let smaller = log2(max(Double(textures.photo.width) / max(photo * pixels.width, 1), 1))
        let uniforms = FilmSwingUniforms(lines: lines, more: SIMD4(Float(smaller), textures.light == nil ? 0 : Float(light), 0, 0))
        let shines = textures.light.map { ObjectIdentifier($0.texture) }
        guard uniforms != drawn || drawnPhoto != ObjectIdentifier(textures.photo) || drawnLight != shines || withSubject != drewSubject
                || whole.drawableSize != pixels else { return }
        if (whole.pixelFormat == PhotoLightTexture.format) != (shines != nil) { textures.light.show(on: whole, colors: colors) }
        for layer in [whole, subject] where layer.drawableSize != pixels { layer.drawableSize = pixels }
        var waited = CACurrentMediaTime()
        guard let picture = whole.nextDrawable(), let buffer = pipeline.queue.makeCommandBuffer() else { return }
        let front = withSubject ? subject.nextDrawable() : nil
        guard !withSubject || front != nil else { return }
        waited = CACurrentMediaTime() - waited
        pipeline.draw(textures, uniforms, whole: picture.texture, subject: front?.texture, with: buffer)
        // `@Sendable`: Metal calls it on a thread of its own.
        if let chip = gauge?.chip { buffer.addCompletedHandler { @Sendable in chip.add($0.gpuEndTime - $0.gpuStartTime) } }
        buffer.commit()
        let scheduled = CACurrentMediaTime()
        buffer.waitUntilScheduled()
        gauge?.swung(waited: waited + CACurrentMediaTime() - scheduled)
        picture.present()
        front?.present()
        (drawn, drawnPhoto, drawnLight, drewSubject) = (uniforms, ObjectIdentifier(textures.photo), shines, withSubject)
    }
}

/// Shows one of the renderer's two layers; the picture's one has them drawn.
struct FilmSwingLayerView: UIViewRepresentable {
    let renderer: FilmSwingRenderer
    var isSubject = false
    var draw: @MainActor (FilmSwingRenderer, CGFloat) -> Void = { _, _ in }

    func makeUIView(context: Context) -> FilmSwingHostView {
        FilmSwingHostView(showing: isSubject ? renderer.subject : renderer.whole) { [renderer] in renderer.forget() }
    }

    func updateUIView(_ view: FilmSwingHostView, context: Context) { draw(renderer, max(context.environment.displayScale, 2)) }
}

final class FilmSwingHostView: UIView {
    private let shown: CAMetalLayer
    private let moved: @MainActor () -> Void

    init(showing shown: CAMetalLayer, moved: @escaping @MainActor () -> Void) {
        self.shown = shown
        self.moved = moved
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityIgnoresInvertColors = true
        layer.addSublayer(shown)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        moved()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shown.frame = bounds
        CATransaction.commit()
    }
}
