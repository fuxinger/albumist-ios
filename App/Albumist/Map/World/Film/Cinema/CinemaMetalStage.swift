import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Metal
import simd
import AlbumistMap

private struct LoadedLDI {
    let asset: CinemaSpatialAsset
    let fgColor: any MTLTexture
    let bgColor: any MTLTexture
    let fgDepth: any MTLTexture
    let bgDepth: any MTLTexture
}

/// 6-Pass-HDR-Metal-Pipeline für den 24-Sekunden-PoC („Tiefe & Horizont“).
/// Benötigt `#import "CinemaShaderTypes.h"` im App-Bridging-Header.
/// Vollständig thread-sicher (kein UIKit-Aufruf im Renderpfad; Typografie via CoreText).
final class CinemaMetalStage {
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let width: Int
    let height: Int

    private let terrain: CinemaTerrainPackage
    private let cacheDir: URL
    private let assetLookup: [String: CinemaSpatialAsset]
    private var ldiRingBuffer: [String: LoadedLDI] = [:]
    private var ldiLRU: [String] = []
    private let maxCachedLDIs = 2

    private let normalAOTex: any MTLTexture
    private let skyLUTTex: any MTLTexture
    private let sceneHDRTex: any MTLTexture
    private let sceneDepthTex: any MTLTexture
    private let tempBokehTex: any MTLTexture
    private let postHDRTex: any MTLTexture
    private let halationA: any MTLTexture
    private let halationB: any MTLTexture

    private let terrainIndices: any MTLBuffer
    private let terrainIndexCount: Int
    private let portalIndices: any MTLBuffer
    private let portalIndexCount: Int

    private let prepPipe: any MTLComputePipelineState
    private let skyLUTPipe: any MTLComputePipelineState
    private let skyBgPipe: any MTLRenderPipelineState
    private let terrainPipe: any MTLRenderPipelineState
    private let portalPipe: any MTLRenderPipelineState
    private let bokehHPipe: any MTLComputePipelineState
    private let bokehVPipe: any MTLComputePipelineState
    private let haloBlurPipe: any MTLComputePipelineState
    private let postFinalPipe: any MTLRenderPipelineState

    private let depthNoneState: any MTLDepthStencilState
    private let depthReverseZState: any MTLDepthStencilState
    private let depthPortalWriteState: any MTLDepthStencilState

    private var captionTex: any MTLTexture
    private var lastCaptionKey: String = ""

    private static let nearPlane: Float = 0.5
    private static let terrainGridSize = 256
    private static let portalCols = 192
    private static let portalRows = 128

    init(
        device: any MTLDevice,
        terrain: CinemaTerrainPackage,
        assets: [CinemaSpatialAsset],
        cacheDir: URL,
        width: Int = 1080,
        height: Int = 1920
    ) throws {
        guard let queue = device.makeCommandQueue() else {
            throw PhotoSpatializerError.metalUnavailable
        }
        self.device = device
        self.queue = queue
        self.terrain = terrain
        self.cacheDir = cacheDir
        self.width = width
        self.height = height
        self.assetLookup = Dictionary(uniqueKeysWithValues: assets.map { ("s\($0.stopIndex)_\($0.slot.rawValue)", $0) })

        let library = try Self.makeLibrary(device: device)

        self.prepPipe = try Self.makeCompute(device, library, "bakeTerrainNormalAO")
        self.skyLUTPipe = try Self.makeCompute(device, library, "computeSkyLUT")
        self.bokehHPipe = try Self.makeCompute(device, library, "postFXBokehHAndBright")
        self.bokehVPipe = try Self.makeCompute(device, library, "postFXBokehV")
        self.haloBlurPipe = try Self.makeCompute(device, library, "blurHalation")

        self.skyBgPipe = try Self.makeRender(device, library, vs: "skyBackgroundVS", fs: "skyBackgroundFS",
                                             colorFormat: .rgba16Float, depthFormat: .depth32Float, blend: false)
        self.terrainPipe = try Self.makeRender(device, library, vs: "atmosphericTerrainVS", fs: "atmosphericTerrainFS",
                                               colorFormat: .rgba16Float, depthFormat: .depth32Float, blend: false)
        self.portalPipe = try Self.makeRender(device, library, vs: "spatialPortalVS", fs: "spatialPortalFS",
                                              colorFormat: .rgba16Float, depthFormat: .depth32Float, blend: true)
        self.postFinalPipe = try Self.makeRender(device, library, vs: "postFXFinalVS", fs: "postFXFinalFS",
                                                 colorFormat: .bgra8Unorm, depthFormat: .invalid, blend: false)

        let dsNone = MTLDepthStencilDescriptor()
        dsNone.isDepthWriteEnabled = false
        dsNone.depthCompareFunction = .always
        self.depthNoneState = device.makeDepthStencilState(descriptor: dsNone)!

        let dsRevZ = MTLDepthStencilDescriptor()
        dsRevZ.isDepthWriteEnabled = true
        dsRevZ.depthCompareFunction = .greaterEqual
        self.depthReverseZState = device.makeDepthStencilState(descriptor: dsRevZ)!

        let dsPortal = MTLDepthStencilDescriptor()
        dsPortal.isDepthWriteEnabled = true
        dsPortal.depthCompareFunction = .always // Strikt Back-to-Front (BG -> FG) verhindert Dreiecks-Zacken
        self.depthPortalWriteState = device.makeDepthStencilState(descriptor: dsPortal)!

        let demSize = terrain.manifest.projection.gridSize
        self.normalAOTex = try Self.makeTex(device, .rgba16Float, demSize, demSize, [.shaderRead, .shaderWrite], .private)
        self.skyLUTTex = try Self.makeTex(device, .rgba16Float, 128, 64, [.shaderRead, .shaderWrite], .private)
        self.sceneHDRTex = try Self.makeTex(device, .rgba16Float, width, height, [.renderTarget, .shaderRead], .private)
        self.sceneDepthTex = try Self.makeTex(device, .depth32Float, width, height, [.renderTarget, .shaderRead], .private)
        self.tempBokehTex = try Self.makeTex(device, .rgba16Float, width, height, [.shaderRead, .shaderWrite], .private)
        self.postHDRTex = try Self.makeTex(device, .rgba16Float, width, height, [.shaderRead, .shaderWrite], .private)
        self.halationA = try Self.makeTex(device, .rgba16Float, width / 2, height / 2, [.shaderRead, .shaderWrite], .private)
        self.halationB = try Self.makeTex(device, .rgba16Float, width / 2, height / 2, [.shaderRead, .shaderWrite], .private)
        self.captionTex = try Self.makeTex(device, .rgba8Unorm, 800, 180, [.shaderRead], .shared)

        let (tBuf, tCount) = Self.makeGridIndices(device: device, cols: Self.terrainGridSize, rows: Self.terrainGridSize)
        self.terrainIndices = tBuf
        self.terrainIndexCount = tCount

        let (pBuf, pCount) = Self.makeGridIndices(device: device, cols: Self.portalCols, rows: Self.portalRows)
        self.portalIndices = pBuf
        self.portalIndexCount = pCount

        try bakeNormalAO()
    }

    private func bakeNormalAO() throws {
        guard let cb = queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else {
            throw PhotoSpatializerError.metalUnavailable
        }
        var params = CinemaTerrainPrepParams(
            extentMeters: Float(terrain.manifest.projection.extentMeters),
            minElevation: Float(terrain.manifest.elevation.minMeters),
            maxElevation: Float(terrain.manifest.elevation.maxMeters),
            aoRadiusMeters: 600.0
        )
        enc.setComputePipelineState(prepPipe)
        enc.setTexture(terrain.heightTexture, index: 0)
        enc.setTexture(normalAOTex, index: 1)
        enc.setBytes(&params, length: MemoryLayout<CinemaTerrainPrepParams>.stride, index: 0)
        Self.dispatch2D(enc, prepPipe, normalAOTex.width, normalAOTex.height)
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
    }

    // MARK: - Haupt-Render-Funktion

    @discardableResult
    func render(frame: CinemaFrame, frameIndex: Int, into targetTexture: any MTLTexture) throws -> Double {
        guard let cb = queue.makeCommandBuffer() else { throw PhotoSpatializerError.metalUnavailable }

        let sunDir = Self.sunDirection(azimuthDeg: frame.atmosphere.sunAzimuthDegrees, elevationDeg: frame.atmosphere.sunElevationDegrees)
        let sunTint = SIMD4<Float>(Float(frame.atmosphere.sunTint.r), Float(frame.atmosphere.sunTint.g), Float(frame.atmosphere.sunTint.b), 1)
        let skyTint = SIMD4<Float>(Float(frame.atmosphere.skyTint.r), Float(frame.atmosphere.skyTint.g), Float(frame.atmosphere.skyTint.b), 1)
        let ambTint = SIMD4<Float>(Float(frame.atmosphere.ambientTint.r), Float(frame.atmosphere.ambientTint.g), Float(frame.atmosphere.ambientTint.b), 1)

        // PASS 1: Sky-LUT
        if let enc = cb.makeComputeCommandEncoder() {
            var skyU = CinemaSkyUniforms(
                sunDirAndTurbidity: SIMD4<Float>(sunDir.x, sunDir.y, sunDir.z, 2.2),
                sunTint: sunTint, skyTint: skyTint, ambientTint: ambTint
            )
            enc.setComputePipelineState(skyLUTPipe)
            enc.setTexture(skyLUTTex, index: 0)
            enc.setBytes(&skyU, length: MemoryLayout<CinemaSkyUniforms>.stride, index: 0)
            Self.dispatch2D(enc, skyLUTPipe, skyLUTTex.width, skyLUTTex.height)
            enc.endEncoding()
        }

        // PASS 2 & 3: Scene HDR (immer sauber gecleart gegen uninitialisierten VRAM)
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = sceneHDRTex
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0.01, green: 0.01, blue: 0.015, alpha: 1.0)
        rp.colorAttachments[0].storeAction = .store
        rp.depthAttachment.texture = sceneDepthTex
        rp.depthAttachment.loadAction = .clear
        rp.depthAttachment.clearDepth = 0.0
        rp.depthAttachment.storeAction = .store

        if let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
            let isBreathCut = frame.portal?.transition == .breathCut && (frame.portal?.outgoingAlpha ?? 0) > 0.001
            let portalCoversAll = isBreathCut || ((frame.portal?.alpha ?? 0) >= 0.999)
            let needTerrain = !portalCoversAll

            if needTerrain {
                let camPos = SIMD3<Float>(Float(frame.camera.position.east), Float(frame.camera.position.up), Float(-frame.camera.position.north))
                let lookAt = SIMD3<Float>(Float(frame.camera.lookAt.east), Float(frame.camera.lookAt.up), Float(-frame.camera.lookAt.north))
                let view = Self.lookAtMatrix(eye: camPos, target: lookAt, up: SIMD3<Float>(0, 1, 0))
                let proj = Self.infiniteReverseZPerspective(fovYDegrees: Float(frame.camera.verticalFOVDegrees),
                                                            aspect: Float(width) / Float(height), near: Self.nearPlane)
                let vp = proj * view

                let texel = Float(terrain.manifest.projection.texelMeters)
                let extent = terrain.manifest.projection.extentMeters
                let elevation = terrain.manifest.elevation
                let atmosphere = frame.atmosphere
                let snapX = floor(camPos.x / texel) * texel
                let snapZ = floor(camPos.z / texel) * texel

                var tU = CinemaTerrainUniforms(
                    viewProj: vp,
                    invViewProj: vp.inverse,
                    cameraPos: SIMD4<Float>(camPos.x, camPos.y, camPos.z, Self.nearPlane),
                    snappedOriginXZ: SIMD4<Float>(snapX, snapZ, Float(extent), Float(extent * 0.5)),
                    elevationRange: SIMD4<Float>(Float(elevation.minMeters), Float(elevation.maxMeters), Float(Self.terrainGridSize), 32_000.0),
                    sunDirAndElev: SIMD4<Float>(sunDir.x, sunDir.y, sunDir.z, sunDir.y),
                    sunTint: sunTint, skyTint: skyTint, ambientTint: ambTint,
                    fogParams: SIMD4<Float>(Float(atmosphere.fogDensity), Float(atmosphere.fogFloorMeters),
                                            Float(atmosphere.fogFalloff), Float(atmosphere.atmosphericVeil))
                )

                enc.setRenderPipelineState(skyBgPipe)
                enc.setDepthStencilState(depthNoneState)
                enc.setFragmentTexture(skyLUTTex, index: 0)
                enc.setFragmentBytes(&tU, length: MemoryLayout<CinemaTerrainUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

                enc.setRenderPipelineState(terrainPipe)
                enc.setDepthStencilState(depthReverseZState)
                enc.setCullMode(.none)
                enc.setVertexBuffer(terrainIndices, offset: 0, index: 0)
                enc.setVertexBytes(&tU, length: MemoryLayout<CinemaTerrainUniforms>.stride, index: 1)
                enc.setVertexTexture(terrain.heightTexture, index: 0)
                enc.setFragmentBytes(&tU, length: MemoryLayout<CinemaTerrainUniforms>.stride, index: 0)
                enc.setFragmentTexture(terrain.heightTexture, index: 0)
                enc.setFragmentTexture(normalAOTex, index: 1)
                enc.setFragmentTexture(terrain.landcoverTexture, index: 2)
                enc.setFragmentTexture(skyLUTTex, index: 3)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: terrainIndexCount)
            }

            if let portal = frame.portal, portal.alpha > 0.001 || portal.outgoingAlpha > 0.001 {
                let veilRGB = SIMD3<Float>(
                    Float(frame.atmosphere.skyTint.r + frame.atmosphere.sunTint.r) * 0.52,
                    Float(frame.atmosphere.skyTint.g + frame.atmosphere.sunTint.g) * 0.52,
                    Float(frame.atmosphere.skyTint.b + frame.atmosphere.sunTint.b) * 0.52
                )

                // Beim Breath-Cut: Outgoing zu 100 % als Basis rendern, Incoming per `portal.alpha` darüber blenden
                // -> exakt `alpha * in + (1 - alpha) * out` (konstante Helligkeit, kein Terrain-Durchbluten).
                if let outSlot = portal.outgoingSlot, portal.outgoingAlpha > 0.001 {
                    try drawPortalSlot(
                        encoder: enc, stopIndex: portal.stopIndex, slot: outSlot,
                        alpha: 1.0, wipe: 1.0,
                        dolly: portal.outgoingDolly, pan: portal.outgoingPan,
                        parallaxWeight: portal.parallaxWeight, veilRGB: veilRGB
                    )
                }
                if portal.alpha > 0.001 {
                    try drawPortalSlot(
                        encoder: enc, stopIndex: portal.stopIndex, slot: portal.slot,
                        alpha: portal.alpha, wipe: portal.wipeProgress,
                        dolly: portal.dolly, pan: portal.pan,
                        parallaxWeight: portal.parallaxWeight, veilRGB: veilRGB
                    )
                }
            }
            enc.endEncoding()
        }

        // PASS 4 & 5 & 6: Bokeh + Halation + ACES + 35-mm-Grain + CoreText-Typografie
        let captionRect = updateCaptionTextureIfNeeded(frame.caption)
        let portalActive = Float(frame.portal?.alpha ?? 0)
        let focusMeters: Float = if let p = frame.portal, p.alpha > 0.2 {
            Float(6.8 + p.focusDepth * 8.5)
        } else {
            1800.0
        }
        let focusNDC = Self.nearPlane / focusMeters
        let aperture = Float(frame.portal?.aperture ?? 0.06)

        var postU = CinemaPostFXUniforms(
            viewportAndNear: SIMD4<Float>(Float(width), Float(height), 1.0 / Float(width), 1.0 / Float(height)),
            dofParams: SIMD4<Float>(focusNDC, aperture * (portalActive > 0.2 ? 220.0 : 40.0), 10.0, portalActive),
            gradeParams: SIMD4<Float>(Float(frame.postFX.fadeToBlack), Float(frame.postFX.halationStrength),
                                      Float(frame.postFX.grainStrength), Float(frame.postFX.vignetteStrength)),
            captionRect: captionRect,
            captionAndFrame: SIMD4<Float>(Float(frame.caption?.opacity ?? 0), Float(frameIndex), Float(frame.time), 0)
        )

        if let enc = cb.makeComputeCommandEncoder() {
            enc.setComputePipelineState(bokehHPipe)
            enc.setTexture(sceneHDRTex, index: 0)
            enc.setTexture(sceneDepthTex, index: 1)
            enc.setTexture(tempBokehTex, index: 2)
            enc.setTexture(halationA, index: 3)
            enc.setBytes(&postU, length: MemoryLayout<CinemaPostFXUniforms>.stride, index: 0)
            Self.dispatch2D(enc, bokehHPipe, width, height)

            enc.setComputePipelineState(bokehVPipe)
            enc.setTexture(tempBokehTex, index: 0)
            enc.setTexture(postHDRTex, index: 1)
            enc.setBytes(&postU, length: MemoryLayout<CinemaPostFXUniforms>.stride, index: 0)
            Self.dispatch2D(enc, bokehVPipe, width, height)

            var dirH = SIMD2<Float>(1, 0)
            enc.setComputePipelineState(haloBlurPipe)
            enc.setTexture(halationA, index: 0)
            enc.setTexture(halationB, index: 1)
            enc.setBytes(&dirH, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            Self.dispatch2D(enc, haloBlurPipe, halationB.width, halationB.height)

            var dirV = SIMD2<Float>(0, 1)
            enc.setTexture(halationB, index: 0)
            enc.setTexture(halationA, index: 1)
            enc.setBytes(&dirV, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            Self.dispatch2D(enc, haloBlurPipe, halationA.width, halationA.height)
            enc.endEncoding()
        }

        let outRP = MTLRenderPassDescriptor()
        outRP.colorAttachments[0].texture = targetTexture
        outRP.colorAttachments[0].loadAction = .dontCare
        outRP.colorAttachments[0].storeAction = .store

        if let enc = cb.makeRenderCommandEncoder(descriptor: outRP) {
            enc.setRenderPipelineState(postFinalPipe)
            enc.setFragmentTexture(postHDRTex, index: 0)
            enc.setFragmentTexture(halationA, index: 1)
            enc.setFragmentTexture(captionTex, index: 2)
            enc.setFragmentBytes(&postU, length: MemoryLayout<CinemaPostFXUniforms>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        cb.commit()
        cb.waitUntilCompleted()

        if cb.gpuEndTime > cb.gpuStartTime {
            return (cb.gpuEndTime - cb.gpuStartTime) * 1000.0
        }
        return 0.0
    }

    // MARK: - Portal-Zeichnung & Ring-Buffer

    private func drawPortalSlot(
        encoder: any MTLRenderCommandEncoder,
        stopIndex: Int,
        slot: CinemaPhotoSlot,
        alpha: Double,
        wipe: Double,
        dolly: Double,
        pan: Double,
        parallaxWeight: Double,
        veilRGB: SIMD3<Float>
    ) throws {
        let key = "s\(stopIndex)_\(slot.rawValue)"
        let ldi = try loadLDI(key: key)

        let refZ: Float = 10.0
        let fovDeg: Float = 50.0
        let viewAspect = Float(width) / Float(height)
        let photoAspect = Float(ldi.asset.width) / Float(max(1, ldi.asset.height))

        let halfH = refZ * tan(fovDeg * .pi / 360.0) * 1.16
        let halfW = halfH * photoAspect
        let visibleHalfW = refZ * tan(fovDeg * .pi / 360.0) * viewAspect

        let maxPan = max(0.0, halfW - visibleHalfW * 1.12)
        let focusBias = Float(ldi.asset.attentionFocusX - 0.5) * maxPan * 0.45
        let panX = max(-maxPan, min(maxPan, focusBias + Float(pan) * maxPan * 0.72))

        let safety = Float(ldi.asset.parallaxSafetyScore)
        let amp = Float(parallaxWeight) * safety
        let camOffset = SIMD4<Float>(
            Float(pan) * 0.42 * amp,
            Float(dolly) * 0.14 * amp,
            -Float(dolly) * 1.35 * amp,
            panX
        )

        let proj = Self.infiniteReverseZPerspective(fovYDegrees: fovDeg, aspect: viewAspect, near: Self.nearPlane)
        let horizonRad = Float(max(-4.5, min(4.5, -ldi.asset.horizonAngleDegrees))) * .pi / 180.0

        var uBG = CinemaPortalUniforms(
            viewProj: proj,
            planeScale: SIMD4<Float>(halfW, halfH, refZ, Self.nearPlane),
            cameraOffset: camOffset,
            blendParams: SIMD4<Float>(Float(alpha), Float(wipe), 0.0, horizonRad),
            veilColorAndDepth: SIMD4<Float>(veilRGB.x, veilRGB.y, veilRGB.z, safety)
        )

        encoder.setRenderPipelineState(portalPipe)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(portalIndices, offset: 0, index: 0)
        // Strikt Back-to-Front ohne Dreiecks-Ausstanzung an weichen Alpha-Kanten (Fix #10)
        encoder.setDepthStencilState(depthPortalWriteState)

        // 1. Inpainted Hintergrund-Layer
        encoder.setVertexBytes(&uBG, length: MemoryLayout<CinemaPortalUniforms>.stride, index: 1)
        encoder.setVertexTexture(ldi.bgDepth, index: 0)
        encoder.setFragmentBytes(&uBG, length: MemoryLayout<CinemaPortalUniforms>.stride, index: 0)
        encoder.setFragmentTexture(ldi.bgColor, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: portalIndexCount)

        // 2. Vordergrund-Layer
        var uFG = uBG
        uFG.blendParams.z = 1.0
        encoder.setVertexBytes(&uFG, length: MemoryLayout<CinemaPortalUniforms>.stride, index: 1)
        encoder.setVertexTexture(ldi.fgDepth, index: 0)
        encoder.setFragmentBytes(&uFG, length: MemoryLayout<CinemaPortalUniforms>.stride, index: 0)
        encoder.setFragmentTexture(ldi.fgColor, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: portalIndexCount)
    }

    private func loadLDI(key: String) throws -> LoadedLDI {
        if let existing = ldiRingBuffer[key] { return existing }
        guard let asset = assetLookup[key] else { throw PhotoSpatializerError.textureCreationFailed }

        while ldiLRU.count >= maxCachedLDIs {
            let evict = ldiLRU.removeFirst()
            ldiRingBuffer.removeValue(forKey: evict)
        }

        let loaded = LoadedLDI(
            asset: asset,
            fgColor: try Self.loadRGBA8PNG(url: cacheDir.appendingPathComponent(asset.fgColorFile), device: device),
            bgColor: try Self.loadRGBA8PNG(url: cacheDir.appendingPathComponent(asset.bgColorFile), device: device),
            fgDepth: try Self.loadR16UnormPNG(url: cacheDir.appendingPathComponent(asset.fgDepthFile), device: device),
            bgDepth: try Self.loadR16UnormPNG(url: cacheDir.appendingPathComponent(asset.bgDepthFile), device: device)
        )
        ldiRingBuffer[key] = loaded
        ldiLRU.append(key)
        return loaded
    }

    // MARK: - Pass 6: Thread-sichere CoreText + CoreGraphics Typografie (Fix #15, kein UIKit)

    private func updateCaptionTextureIfNeeded(_ caption: CinemaCaptionState?) -> SIMD4<Float> {
        guard let caption, caption.opacity > 0.005 else { return .zero }
        let key = "\(caption.placement.rawValue)|\(caption.title)|\(caption.subtitle)"
        if key != lastCaptionKey {
            lastCaptionKey = key
            renderCaptionToTexture(caption)
        }
        switch caption.placement {
        case .skyTitle:
            return SIMD4<Float>(0.12, 0.16, 0.76, 0.11)
        case .lowerLeading:
            return SIMD4<Float>(0.08, 0.80, 0.76, 0.10)
        }
    }

    private func renderCaptionToTexture(_ caption: CinemaCaptionState) {
        let w = captionTex.width, h = captionTex.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 10, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))

        let centered = (caption.placement == .skyTitle)
        let titleText = centered ? caption.title.uppercased() : caption.title
        let subText = caption.subtitle.uppercased()

        let titleFont = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, centered ? 52 : 44, nil)
        let subFont = CTFontCreateWithName("HelveticaNeue-Light" as CFString, centered ? 26 : 24, nil)
        let white = CGColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1.0)
        let muted = CGColor(red: 0.88, green: 0.88, blue: 0.90, alpha: 0.92)

        func drawLine(_ text: String, font: CTFont, color: CGColor, kern: CGFloat, baselineY: CGFloat) {
            let attrs: [CFString: Any] = [
                kCTFontAttributeName: font,
                kCTForegroundColorAttributeName: color,
                kCTKernAttributeName: kern,
            ]
            let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attrs as CFDictionary)!
            let line = CTLineCreateWithAttributedString(attrStr)
            let widthLine = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            let x: CGFloat = centered ? max(20, (CGFloat(w) - widthLine) * 0.5) : 24.0
            ctx.textPosition = CGPoint(x: x, y: baselineY)
            CTLineDraw(line, ctx)
        }

        // CoreGraphics Y=0 liegt unten -> Titel oben (y=96), Untertitel darunter (y=44)
        drawLine(titleText, font: titleFont, color: white, kern: centered ? 3.0 : 0.5, baselineY: 96)
        drawLine(subText, font: subFont, color: muted, kern: 2.4, baselineY: 44)

        captionTex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
    }

    // MARK: - Mathematik & Metal-Hilfsfunktionen

    private static func sunDirection(azimuthDeg: Double, elevationDeg: Double) -> SIMD3<Float> {
        let az = Float(azimuthDeg * .pi / 180.0)
        let el = Float(elevationDeg * .pi / 180.0)
        let cosE = cos(el)
        return simd_normalize(SIMD3<Float>(cosE * sin(az), sin(el), -cosE * cos(az)))
    }

    private static func lookAtMatrix(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let z = simd_normalize(eye - target)
        let x = simd_normalize(simd_cross(up, z))
        let y = simd_cross(z, x)
        return simd_float4x4(columns: (
            SIMD4<Float>(x.x, y.x, z.x, 0),
            SIMD4<Float>(x.y, y.y, z.y, 0),
            SIMD4<Float>(x.z, y.z, z.z, 0),
            SIMD4<Float>(-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1)
        ))
    }

    private static func infiniteReverseZPerspective(fovYDegrees: Float, aspect: Float, near: Float) -> simd_float4x4 {
        let f = 1.0 / tan(fovYDegrees * .pi / 360.0)
        return simd_float4x4(columns: (
            SIMD4<Float>(f / aspect, 0, 0, 0),
            SIMD4<Float>(0, f, 0, 0),
            SIMD4<Float>(0, 0, 0, -1),
            SIMD4<Float>(0, 0, near, 0)
        ))
    }

    private static func makeGridIndices(device: any MTLDevice, cols: Int, rows: Int) -> (any MTLBuffer, Int) {
        var idx: [UInt32] = []
        idx.reserveCapacity((cols - 1) * (rows - 1) * 6)
        for y in 0..<(rows - 1) {
            for x in 0..<(cols - 1) {
                let i0 = UInt32(y * cols + x)
                let i1 = i0 + 1
                let i2 = i0 + UInt32(cols)
                let i3 = i2 + 1
                idx.append(contentsOf: [i0, i2, i1, i1, i2, i3])
            }
        }
        let buf = device.makeBuffer(bytes: idx, length: idx.count * MemoryLayout<UInt32>.stride, options: .storageModeShared)!
        return (buf, idx.count)
    }

    private static func makeLibrary(device: any MTLDevice) throws -> any MTLLibrary {
        if let def = device.makeDefaultLibrary() { return def }
        return try device.makeDefaultLibrary(bundle: Bundle(for: CinemaMetalStage.self))
    }

    private static func makeCompute(_ d: any MTLDevice, _ lib: any MTLLibrary, _ name: String) throws -> any MTLComputePipelineState {
        guard let fn = lib.makeFunction(name: name) else { throw PhotoSpatializerError.shaderLibraryUnavailable(name) }
        return try d.makeComputePipelineState(function: fn)
    }

    private static func makeRender(
        _ d: any MTLDevice, _ lib: any MTLLibrary, vs: String, fs: String,
        colorFormat: MTLPixelFormat, depthFormat: MTLPixelFormat, blend: Bool
    ) throws -> any MTLRenderPipelineState {
        guard let vFn = lib.makeFunction(name: vs), let fFn = lib.makeFunction(name: fs) else {
            throw PhotoSpatializerError.shaderLibraryUnavailable("\(vs)/\(fs)")
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vFn
        desc.fragmentFunction = fFn
        desc.colorAttachments[0].pixelFormat = colorFormat
        if blend {
            desc.colorAttachments[0].isBlendingEnabled = true
            desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        desc.depthAttachmentPixelFormat = depthFormat
        return try d.makeRenderPipelineState(descriptor: desc)
    }

    private static func makeTex(
        _ d: any MTLDevice, _ fmt: MTLPixelFormat, _ w: Int, _ h: Int, _ usage: MTLTextureUsage, _ mode: MTLStorageMode
    ) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: false)
        desc.usage = usage
        desc.storageMode = mode
        guard let t = d.makeTexture(descriptor: desc) else { throw PhotoSpatializerError.textureCreationFailed }
        return t
    }

    /// Volle Threadgroups über das ganze Bild statt `dispatchThreads`: ungleichmäßige Threadgroups braucht eine GPU-Familie,
    /// die der Simulator nicht sicher meldet. Jeder Kernel bricht außerhalb seines Bildes selbst ab, das Ergebnis ist gleich.
    private static func dispatch2D(_ enc: any MTLComputeCommandEncoder, _ pipe: any MTLComputePipelineState, _ w: Int, _ h: Int) {
        let tw = pipe.threadExecutionWidth
        let th = max(1, pipe.maxTotalThreadsPerThreadgroup / tw)
        let groups = MTLSize(width: (w + tw - 1) / tw, height: (h + th - 1) / th, depth: 1)
        enc.dispatchThreadgroups(groups, threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
    }

    /// Fix #1: `premultipliedLast` (CGContext unterstützt `.last` nicht); Ent-Prämultiplikation erfolgt im Shader.
    private static func loadRGBA8PNG(url: URL, device: any MTLDevice) throws -> any MTLTexture {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw CinemaTerrainError.imageDecodeFailed(url) }
        let w = cg.width, h = cg.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw CinemaTerrainError.imageDecodeFailed(url)
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let tex = try makeTex(device, .rgba8Unorm, w, h, .shaderRead, .shared)
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        return tex
    }

    private static func loadR16UnormPNG(url: URL, device: any MTLDevice) throws -> any MTLTexture {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw CinemaTerrainError.imageDecodeFailed(url) }
        let w = cg.width, h = cg.height
        var pixels = [UInt16](repeating: 0, count: w * h)
        let cs = CGColorSpaceCreateDeviceGray()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 16, bytesPerRow: w * 2, space: cs, bitmapInfo: info.rawValue
        ) else {
            throw CinemaTerrainError.imageDecodeFailed(url)
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let tex = try makeTex(device, .r16Unorm, w, h, .shaderRead, .shared)
        pixels.withUnsafeBytes { ptr in
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: w * 2)
        }
        return tex
    }
}
