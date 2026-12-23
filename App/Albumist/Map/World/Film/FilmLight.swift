import Metal
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

@MainActor
final class FilmLightView: UIView {
    static let noActions: [String: any CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "path": NSNull(), "opacity": NSNull(),
        "hidden": NSNull(), "transform": NSNull(), "lineWidth": NSNull(),
        "strokeColor": NSNull(), "contents": NSNull(),
    ]
    static let dotRadius: CGFloat = 3
    static let clearMargin: CGFloat = 4
    static let clearFade: CGFloat = 10

    var darkCore: UIColor?
    var isSatellite = true

    private let metalLayer: CAMetalLayer?
    private let pipeline: FilmLightMetalPipeline?
    private let fallbackShape: CAShapeLayer?
    private(set) var holes: [CGRect] = []
    var cardHoles: [CGRect] = []
    private(set) var cachedDots = FilmLightDots()
    /// Whether the line winds along roads (`FilmRoad`), so its glow is drawn for itself (`draw(_:as:comet:)`).
    var winds = false
    private var vertices: [FilmLightVertex] = []
    private var winding: [FilmLightVertex] = []
    private var vertexRing: [(any MTLBuffer)?] = [nil, nil, nil]
    private var ringCapacities: [Int] = [0, 0, 0]
    private var ringIndex = 0
    private var wasCleared = false
    private var activeCometTail: Float = 0
    private var activeCometBoost: Float = 0

    override init(frame: CGRect) {
        let shared = FilmLightMetalPipeline.shared
        pipeline = shared
        if let shared {
            let ml = CAMetalLayer()
            ml.device = shared.device
            ml.pixelFormat = .rgba16Float
            ml.isOpaque = false
            ml.framebufferOnly = true
            ml.maximumDrawableCount = 2
            ml.allowsNextDrawableTimeout = true
            ml.presentsWithTransaction = false
            ml.wantsExtendedDynamicRangeContent = true
            if let linearSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) {
                ml.colorspace = linearSpace
            }
            ml.actions = Self.noActions
            metalLayer = ml
            fallbackShape = nil
        } else {
            metalLayer = nil
            let shape = CAShapeLayer()
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
            shape.lineWidth = CGFloat(FilmLight.coreWidth)
            shape.actions = Self.noActions
            fallbackShape = shape
        }
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        if let metalLayer {
            layer.addSublayer(metalLayer)
        } else if let fallbackShape {
            layer.addSublayer(fallbackShape)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        syncDrawableSize()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        syncDrawableSize()
    }

    private func syncDrawableSize() {
        guard let metalLayer else {
            fallbackShape?.frame = bounds
            return
        }
        let scale = window?.windowScene?.screen.scale ?? traitCollection.displayScale
        let resolvedScale = max(scale, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = bounds
        metalLayer.contentsScale = resolvedScale
        let target = CGSize(width: max(bounds.width * resolvedScale, 1), height: max(bounds.height * resolvedScale, 1))
        if metalLayer.drawableSize != target {
            metalLayer.drawableSize = target
        }
        CATransaction.commit()
    }

    private var currentEDRGain: Float {
        guard isSatellite, darkCore == nil else { return 1.0 }
        let headroom = Float(window?.windowScene?.screen.currentEDRHeadroom ?? 1.0)
        return min(max(headroom, 1.0) * 1.15, 1.80)
    }

    func keepClear(of frames: [CGRect]) {
        guard frames != holes else { return }
        holes = frames
    }

    func clearIfHidden() {
        guard !wasCleared else { return }
        wasCleared = true
        renderMetal(vertices: [], photos: [])
        fallbackShape?.path = nil
    }

    func show(dots shown: FilmLightDots) {
        cachedDots = shown
    }

    func show(
        solid legs: [[CGPoint]],
        fading fadingLegs: [[CGPoint]],
        fadingOpacity: Double,
        head point: CGPoint?,
        ring: FilmLightRing?,
        run: FilmLightRun? = nil,
        photos: [CGRect] = [],
        feet: [FilmFoot] = [],
        tint: UIColor? = nil,
        hot: Bool = false,
        dots: FilmLightDots? = nil,
        activeSolidIndex: Int? = nil
    ) {
        wasCleared = false
        let activeDots = dots ?? cachedDots
        if dots != nil { cachedDots = activeDots }

        guard pipeline != nil, metalLayer != nil else {
            renderFallback(solid: legs, tint: darkCore ?? tint ?? FilmStyle.warmLine)
            return
        }

        vertices.removeAll(keepingCapacity: true)
        winding.removeAll(keepingCapacity: true)
        let edr = currentEDRGain
        let halo: Float = (isSatellite && darkCore == nil) ? 0.10 : 0.0
        let baseCore = darkCore ?? FilmStyle.warmWhiteLine
        let coreGain: Float = darkCore == nil ? edr : 1.0
        let glowTone = tint ?? FilmStyle.warmLine
        let glowRadius: Float = isSatellite && darkCore == nil ? 11.0 : 9.5
        let coreHalf = Float(FilmLight.coreWidth * (isSatellite && darkCore == nil ? 0.62 : 0.5))

        let cometWake = run?.isCometWake == true
        activeCometTail = cometWake ? 92.0 : 0.0
        activeCometBoost = cometWake ? Float(run?.light ?? 0) : 0.0
        let targetCometIdx = cometWake ? (activeSolidIndex ?? legs.indices.last(where: { legs[$0].count >= 2 })) : nil
        let solidCore = FilmLightMeshBuilder.linearRGBA(baseCore, opacity: 1.0, edrGain: coreGain)
        let solidGlow = FilmLightMeshBuilder.linearRGBA(glowTone, opacity: 1.0, edrGain: 1.0)
        for (idx, leg) in legs.enumerated() where leg.count >= 2 {
            draw(leg, as: FilmLightStroke(core: solidCore, glow: solidGlow, coreHalfWidth: coreHalf, glowRadius: glowRadius, halo: halo),
                 comet: idx == targetCometIdx)
        }
        if fadingOpacity > 0.001 {
            let fadeCore = FilmLightMeshBuilder.linearRGBA(baseCore, opacity: fadingOpacity, edrGain: coreGain)
            let fadeGlow = FilmLightMeshBuilder.linearRGBA(glowTone, opacity: fadingOpacity, edrGain: 1.0)
            for leg in fadingLegs where leg.count >= 2 {
                draw(leg, as: FilmLightStroke(core: fadeCore, glow: fadeGlow, coreHalfWidth: coreHalf, glowRadius: glowRadius,
                                              halo: halo * Float(fadingOpacity)))
            }
        }

        let dotFillColor = darkCore ?? FilmStyle.warmLine
        let dotRadius = Float(Self.dotRadius)
        let dotBorder: Float = 1.5
        let dotExtent = dotRadius + dotBorder + 1.0
        if !activeDots.solid.isEmpty {
            let fill = FilmLightMeshBuilder.linearRGBA(dotFillColor, opacity: 1.0)
            let edge = FilmLightMeshBuilder.linearRGBA(FilmStyle.warmWhiteLine, opacity: 1.0, edrGain: coreGain)
            for pt in activeDots.solid {
                FilmLightMeshBuilder.appendQuad(center: pt, halfX: dotExtent, halfY: dotExtent, primary: fill,
                                                secondary: edge, params: SIMD4(2, dotRadius, dotBorder, 0), into: &vertices)
            }
        }
        if !activeDots.fading.isEmpty, activeDots.fadingOpacity > 0.001 {
            let fill = FilmLightMeshBuilder.linearRGBA(dotFillColor, opacity: activeDots.fadingOpacity)
            let edge = FilmLightMeshBuilder.linearRGBA(FilmStyle.warmWhiteLine, opacity: activeDots.fadingOpacity, edrGain: coreGain)
            for pt in activeDots.fading {
                FilmLightMeshBuilder.appendQuad(center: pt, halfX: dotExtent, halfY: dotExtent, primary: fill,
                                                secondary: edge, params: SIMD4(2, dotRadius, dotBorder, 0), into: &vertices)
            }
        }

        let runTone = hot ? FilmStyle.hotLine : (run?.isCometWake == true ? glowTone : FilmStyle.warmLine)
        if let run, !run.isCometWake, run.light > 0.001 {
            let runCoreHalf = Float(FilmLight.runCore * 0.5)
            let wakeCore = run.isCometWake ? (darkCore ?? .white) : .white
            let brightGain: Float = (run.isCometWake && darkCore != nil) ? 1.0 : max(edr, 1.25)
            let faintGain: Float = (run.isCometWake && darkCore != nil) ? 1.0 : edr
            let brightCore = FilmLightMeshBuilder.linearRGBA(wakeCore, opacity: run.light, edrGain: brightGain)
            let brightGlow = FilmLightMeshBuilder.linearRGBA(runTone, opacity: min(run.light * 1.25, 1), edrGain: 1.1)
            for piece in run.bright where piece.count >= 2 {
                draw(piece, as: FilmLightStroke(core: brightCore, glow: brightGlow, coreHalfWidth: runCoreHalf, glowRadius: 12.0,
                                                halo: halo * Float(run.light)))
            }
            let faintShare = run.light * FilmLight.runFaint
            let faintCore = FilmLightMeshBuilder.linearRGBA(wakeCore, opacity: faintShare, edrGain: faintGain)
            let faintGlow = FilmLightMeshBuilder.linearRGBA(runTone, opacity: faintShare, edrGain: 1.0)
            for piece in run.faint where piece.count >= 2 {
                draw(piece, as: FilmLightStroke(core: faintCore, glow: faintGlow, coreHalfWidth: runCoreHalf, glowRadius: 11.0, halo: 0))
            }
        }

        for foot in feet where foot.strength > 0.001 {
            let shadow = SIMD4<Float>(0, 0, 0, Float(min(max(0.5 * foot.strength, 0), 1)))
            let center = CGPoint(x: foot.point.x, y: foot.point.y + 1)
            FilmLightMeshBuilder.appendQuad(center: center, halfX: 12, halfY: 5, primary: shadow,
                                            secondary: .zero, params: SIMD4(5, 11, 4, 0), into: &vertices)
        }

        if let ring, ring.opacity > 0.001 {
            let ringCore = FilmLightMeshBuilder.linearRGBA(hot ? .white : FilmStyle.warmWhiteLine,
                                                           opacity: ring.opacity, edrGain: max(edr, 1.15))
            let ringGlow = FilmLightMeshBuilder.linearRGBA(runTone, opacity: ring.opacity * (hot ? 0.58 : 0.48))
            let r = Float(ring.radius)
            let glowHalf: Float = hot ? 5.5 : 4.0
            let coreW: Float = hot ? 1.5 : 1.0
            let extent = r + glowHalf + 2.0
            FilmLightMeshBuilder.appendQuad(center: ring.center, halfX: extent, halfY: extent, primary: ringCore,
                                            secondary: ringGlow, params: SIMD4(3, r, glowHalf, coreW), into: &vertices)
        }

        if let headCenter = point ?? run?.head {
            let strength = point == nil ? (run?.light ?? 0) : 1.0
            if strength > 0.001 {
                let scale = Float((point == nil || run?.isCometWake == true) ? (run?.size ?? 1.0) : 1.0)
                let radius = max(17.0 * scale, 4.0)
                let headTone = hot ? (darkCore != nil ? FilmStyle.hotLine : .white) : (darkCore ?? FilmStyle.warmWhiteLine)
                let headGain: Float = (!hot && darkCore != nil) ? 1.0 : max(edr, 1.30)
                let headCore = FilmLightMeshBuilder.linearRGBA(headTone, opacity: strength, edrGain: headGain)
                let headGlow = FilmLightMeshBuilder.linearRGBA(runTone, opacity: strength * (hot ? 0.90 : 0.62), edrGain: 1.10)
                FilmLightMeshBuilder.appendQuad(center: headCenter, halfX: radius + 1, halfY: radius + 1,
                                                primary: headCore, secondary: headGlow,
                                                params: SIMD4(4, 0, radius, 0), into: &vertices)
            }
        }

        vertices.insert(contentsOf: winding, at: 0)
        renderMetal(vertices: vertices, winding: winding.count, photos: photos)
    }

    /// One piece of the light. Along a road its glow lies under everything else, even in every bend (`appendWinding`).
    private func draw(_ piece: [CGPoint], as stroke: FilmLightStroke, comet: Bool = false) {
        if winds { FilmLightMeshBuilder.appendWinding(piece, as: stroke, comet: comet, into: &winding) }
        FilmLightMeshBuilder.appendPolyline(piece, coreColor: stroke.core, glowColor: winds ? .zero : stroke.glow, coreHalfWidth: stroke.coreHalfWidth,
                                            glowRadius: winds ? stroke.coreHalfWidth + 2 : stroke.glowRadius, haloStrength: winds ? 0 : stroke.halo,
                                            cometTailActive: comet, rounds: winds, into: &vertices)
    }

    /// The first `winding` of `vertices` are the glow along roads (`appendWinding`).
    private func renderMetal(vertices: [FilmLightVertex], winding: Int = 0, photos: [CGRect]) {
        guard let pipeline, let metalLayer, bounds.width >= 1, bounds.height >= 1 else { return }
        if metalLayer.frame != bounds { syncDrawableSize() }
        guard let drawable = metalLayer.nextDrawable(),
              let commandBuffer = pipeline.commandQueue.makeCommandBuffer()
        else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            if !vertices.isEmpty {
                let headroom = Float(max(window?.windowScene?.screen.currentEDRHeadroom ?? 1.0, 1.0))
                var uniforms = FilmLightMeshBuilder.uniforms(size: bounds.size, holes: holes + cardHoles, photos: photos,
                                                             clearMargin: Self.clearMargin, edrHeadroom: headroom,
                                                             cometTail: activeCometTail, cometBoost: activeCometBoost)
                let byteLength = vertices.count * MemoryLayout<FilmLightVertex>.stride
                if byteLength <= 4_096 {
                    vertices.withUnsafeBytes { raw in
                        if let base = raw.baseAddress {
                            encoder.setVertexBytes(base, length: byteLength, index: 0)
                        }
                    }
                } else {
                    let slot = ringIndex
                    ringIndex = (ringIndex + 1) % 3
                    if ringCapacities[slot] < byteLength {
                        let grown = max(byteLength, max(ringCapacities[slot] * 2, 16_384))
                        vertexRing[slot] = pipeline.device.makeBuffer(length: grown, options: .storageModeShared)
                        ringCapacities[slot] = vertexRing[slot] == nil ? 0 : grown
                    }
                    if let buffer = vertexRing[slot] {
                        vertices.withUnsafeBytes { raw in
                            if let base = raw.baseAddress { memcpy(buffer.contents(), base, byteLength) }
                        }
                        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
                    }
                }
                withUnsafeBytes(of: &uniforms) { raw in
                    if let base = raw.baseAddress {
                        encoder.setVertexBytes(base, length: MemoryLayout<FilmLightUniforms>.stride, index: 1)
                        encoder.setFragmentBytes(base, length: MemoryLayout<FilmLightUniforms>.stride, index: 1)
                    }
                }
                if winding > 0 {
                    encoder.setRenderPipelineState(pipeline.windingState)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: winding)
                }
                encoder.setRenderPipelineState(pipeline.pipelineState)
                if vertices.count > winding { encoder.drawPrimitives(type: .triangle, vertexStart: winding, vertexCount: vertices.count - winding) }
            }
            encoder.endEncoding()
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func renderFallback(solid legs: [[CGPoint]], tint: UIColor) {
        guard let fallbackShape else { return }
        let path = CGMutablePath()
        for piece in legs where piece.count >= 2 { path.addLines(between: piece) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fallbackShape.frame = bounds
        fallbackShape.strokeColor = tint.cgColor
        fallbackShape.path = path
        CATransaction.commit()
    }
}

struct FilmLightRun {
    var bright: [[CGPoint]]
    var faint: [[CGPoint]]
    var head: CGPoint?
    var light: Double
    var size = 1.0
    var isCometWake = false
}

struct FilmLightDots {
    var solid: [CGPoint] = []
    var fading: [CGPoint] = []
    var fadingOpacity = 0.0

    mutating func add(_ point: CGPoint, opacity: Double) {
        if opacity >= 0.999 {
            solid.append(point)
        } else {
            fading.append(point)
            fadingOpacity = max(fadingOpacity, opacity)
        }
    }
}

struct FilmFoot {
    var point: CGPoint
    var strength: Double
}

struct FilmLightRing {
    var center: CGPoint
    var radius: Double
    var opacity: Double
}
