import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import ImageIO
import Metal
import UIKit
import UniformTypeIdentifiers
import Vision
import AlbumistMap

enum PhotoSpatializerError: Error, LocalizedError {
    case metalUnavailable
    case shaderLibraryUnavailable(String)
    case modelInputMissing
    case modelOutputUnsupported
    case pixelBufferCreationFailed
    case cgImageMissing
    case textureCreationFailed

    var errorDescription: String? {
        switch self {
        case .metalUnavailable: "Kein Metal-Device verfügbar."
        case .shaderLibraryUnavailable(let fn): "Metal-Compute-Funktion fehlt: \(fn)"
        case .modelInputMissing: "Core-ML-Modell hat keinen erwarteten Bildeingang."
        case .modelOutputUnsupported: "Core-ML-Ausgabeformat (weder CVPixelBuffer noch MLMultiArray) nicht unterstützt."
        case .pixelBufferCreationFailed: "CVPixelBuffer für Core-ML-Inferenz konnte nicht erstellt werden."
        case .cgImageMissing: "UIImage besitzt kein CGImage."
        case .textureCreationFailed: "Metal-Textur konnte nicht allokiert werden."
        }
    }
}

struct CinemaSpatialInput: Sendable {
    let stopIndex: Int
    let slot: CinemaPhotoSlot
    let imageName: String
    let imageURL: URL
}

/// Sequenzieller Spatial-Builder für den 24-Sekunden-PoC.
/// Architekturregel gegen iOS Jetsam: Das Core-ML-Modell lebt ausschließlich innerhalb von
/// `prepareBatch(...)` und wird vor Rückkehr vollständig entladen.
/// Benötigt `#import "CinemaShaderTypes.h"` im App-Bridging-Header.
final class PhotoSpatializer {
    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let upsamplePipe: any MTLComputePipelineState
    private let ldiPipe: any MTLComputePipelineState
    private let pullPipe: any MTLComputePipelineState
    private let pushPipe: any MTLComputePipelineState
    private let smoothPipe: any MTLComputePipelineState

    init(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()) throws {
        guard let device, let queue = device.makeCommandQueue() else {
            throw PhotoSpatializerError.metalUnavailable
        }
        self.device = device
        self.queue = queue

        let library = try Self.makeLibrary(device: device)
        self.upsamplePipe = try Self.makePipeline(device: device, library: library, name: "jointBilateralUpsampleDepth")
        self.ldiPipe = try Self.makePipeline(device: device, library: library, name: "buildLDILayers")
        self.pullPipe = try Self.makePipeline(device: device, library: library, name: "pushPullDownsample")
        self.pushPipe = try Self.makePipeline(device: device, library: library, name: "pushPullUpsample")
        self.smoothPipe = try Self.makePipeline(device: device, library: library, name: "disocclusionSmooth")
    }

    func prepareBatch(
        inputs: [CinemaSpatialInput],
        modelURL: URL,
        cacheDir: URL
    ) throws -> CinemaSpatialBatchReport {
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let batchStart = CFAbsoluteTimeGetCurrent()
        let beforeMB = CinemaMemoryProbe.physicalFootprintMB()
        var peakMB = beforeMB
        var builtAssets: [CinemaSpatialAsset] = []

        try autoreleasepool {
            let compiledURL: URL
            if modelURL.pathExtension == "mlmodelc" {
                compiledURL = modelURL
            } else {
                compiledURL = try MLModel.compileModel(at: modelURL)
            }

            let config = MLModelConfiguration()
            #if targetEnvironment(simulator)
            // Der Simulator hat keine Neural Engine: Core ML rechnet dort nur auf der CPU, so ausdrücklich und ohne Umweg.
            config.computeUnits = .cpuOnly
            #else
            config.computeUnits = .cpuAndNeuralEngine
            #endif
            let model = try MLModel(contentsOf: compiledURL, configuration: config)
            let ioSpec = try Self.inspectModelIO(model)

            peakMB = max(peakMB, CinemaMemoryProbe.physicalFootprintMB())

            for item in inputs {
                let asset = try autoreleasepool { () -> CinemaSpatialAsset in
                    let result = try processSingle(
                        input: item,
                        model: model,
                        ioSpec: ioSpec,
                        cacheDir: cacheDir
                    )
                    peakMB = max(peakMB, CinemaMemoryProbe.physicalFootprintMB())
                    return result
                }
                builtAssets.append(asset)
            }
        }

        let afterUnloadMB = CinemaMemoryProbe.physicalFootprintMB()
        let totalMs = (CFAbsoluteTimeGetCurrent() - batchStart) * 1000.0

        return CinemaSpatialBatchReport(
            modelName: modelURL.lastPathComponent,
            totalPrepMilliseconds: (totalMs * 10).rounded() / 10,
            footprintBeforePrepMB: (beforeMB * 10).rounded() / 10,
            peakFootprintDuringPrepMB: (peakMB * 10).rounded() / 10,
            footprintAfterModelUnloadMB: (afterUnloadMB * 10).rounded() / 10,
            assets: builtAssets
        )
    }

    // MARK: - Einzelbild-Pipeline

    private struct ModelIOSpec {
        let inputName: String
        let inputWidth: Int
        let inputHeight: Int
        let outputName: String
    }

    private static func inspectModelIO(_ model: MLModel) throws -> ModelIOSpec {
        guard let (inName, inDesc) = model.modelDescription.inputDescriptionsByName.first(where: { $0.value.type == .image }),
              let constraint = inDesc.imageConstraint,
              let outName = model.modelDescription.outputDescriptionsByName.keys.first
        else {
            throw PhotoSpatializerError.modelInputMissing
        }
        return ModelIOSpec(
            inputName: inName,
            inputWidth: constraint.pixelsWide,
            inputHeight: constraint.pixelsHigh,
            outputName: outName
        )
    }

    private func processSingle(
        input: CinemaSpatialInput,
        model: MLModel,
        ioSpec: ModelIOSpec,
        cacheDir: URL
    ) throws -> CinemaSpatialAsset {
        let t0 = CFAbsoluteTimeGetCurrent()

        guard let data = try? Data(contentsOf: input.imageURL),
              let uiImage = UIImage(data: data),
              let cgImage = uiImage.cgImage
        else {
            throw PhotoSpatializerError.cgImageMissing
        }

        let width = cgImage.width
        let height = cgImage.height

        // 1. Edge-Clamped Letterboxing auf Core-ML-Eingangsgröße
        let (pixelBuffer, roiUV) = try Self.makeEdgeClampedPixelBuffer(
            from: cgImage,
            targetWidth: ioSpec.inputWidth,
            targetHeight: ioSpec.inputHeight
        )

        // 2. Core-ML-Inferenz (Depth Anything V2 Small FP16, ANE)
        let provider = try MLDictionaryFeatureProvider(dictionary: [
            ioSpec.inputName: MLFeatureValue(pixelBuffer: pixelBuffer)
        ])
        let prediction = try model.prediction(from: provider)
        guard let outVal = prediction.featureValue(for: ioSpec.outputName) else {
            throw PhotoSpatializerError.modelOutputUnsupported
        }

        // 3. Perzentil-Normalisierung (P2..P98 -> [0, 1]) + Polaritäts-Check (direkter Pointer-Read)
        let depthInfo = try Self.extractNormalizedDepth(from: outVal, roiUV: roiUV)

        // 4. Apple Vision (0 MB): Horizont, Vordergrund-Instanzmaske, Blickfang
        let visionResult = Self.analyzeWithVision(cgImage: cgImage, width: width, height: height)

        // 5. Foto-gekoppelte Licht- & Farb-Signatur (linearisiert für den HDR-Shader)
        let extractedLight = Self.extractLinearLightProfile(from: cgImage)

        // 6. GPU-Pipeline: Joint-Bilateral Upsample -> Protrusion-LDI -> volle Push-Pull-Pyramide bis 1x1
        let colorTex = try makeRGBA8Texture(from: cgImage)
        let lowDepthTex = try makeR32FloatTexture(values: depthInfo.values, width: depthInfo.width, height: depthInfo.height)
        let visionMaskTex = try makeR8Texture(bytes: visionResult.foregroundMask, width: width, height: height)

        let highDepthTex = try makeTexture(format: .r16Float, width: width, height: height, usage: [.shaderRead, .shaderWrite])
        let fgColorTex = try makeTexture(format: .rgba16Float, width: width, height: height, usage: [.shaderRead, .shaderWrite])
        let fgDepthTex = try makeTexture(format: .r16Float, width: width, height: height, usage: [.shaderRead, .shaderWrite])
        let bgColor0 = try makeTexture(format: .rgba16Float, width: width, height: height, usage: [.shaderRead, .shaderWrite])
        let bgDepth0 = try makeTexture(format: .rg16Float, width: width, height: height, usage: [.shaderRead, .shaderWrite])
        let holeMaskTex = try makeTexture(format: .r8Unorm, width: width, height: height, usage: [.shaderRead, .shaderWrite])
        let bgColorFinal = try makeTexture(format: .rgba16Float, width: width, height: height, usage: [.shaderRead, .shaderWrite])
        let bgDepthFinal = try makeTexture(format: .r16Float, width: width, height: height, usage: [.shaderRead, .shaderWrite])

        // Dynamische Pyramidentiefe bis 1x1 garantiert 100 % Lochschließung selbst bei großen Objekten
        let levels = max(2, Int(ceil(log2(Double(max(width, height))))) + 1)
        var pyramidColor: [any MTLTexture] = [bgColor0]
        var pyramidDepth: [any MTLTexture] = [bgDepth0]
        var pw = width, ph = height
        for _ in 1..<levels {
            pw = max(1, (pw + 1) / 2)
            ph = max(1, (ph + 1) / 2)
            pyramidColor.append(try makeTexture(format: .rgba16Float, width: pw, height: ph, usage: [.shaderRead, .shaderWrite]))
            pyramidDepth.append(try makeTexture(format: .rg16Float, width: pw, height: ph, usage: [.shaderRead, .shaderWrite]))
        }
        var pushColorOut: [any MTLTexture] = []
        var pushDepthOut: [any MTLTexture] = []
        for idx in 0..<(levels - 1) {
            let t = pyramidColor[idx]
            pushColorOut.append(try makeTexture(format: .rgba16Float, width: t.width, height: t.height, usage: [.shaderRead, .shaderWrite]))
            pushDepthOut.append(try makeTexture(format: .rg16Float, width: t.width, height: t.height, usage: [.shaderRead, .shaderWrite]))
        }

        guard let statsBuf = device.makeBuffer(length: 3 * MemoryLayout<UInt32>.stride, options: .storageModeShared),
              let cb = queue.makeCommandBuffer()
        else {
            throw PhotoSpatializerError.textureCreationFailed
        }
        memset(statsBuf.contents(), 0, statsBuf.length)

        // Pass A: Joint-Bilateral Upsampling
        if let enc = cb.makeComputeCommandEncoder() {
            var params = CinemaUpsampleParams(roiUV: roiUV, sigmaSpace: 1.5, sigmaRange: 0.08, _pad0: 0, _pad1: 0)
            enc.setComputePipelineState(upsamplePipe)
            enc.setTexture(colorTex, index: 0)
            enc.setTexture(lowDepthTex, index: 1)
            enc.setTexture(highDepthTex, index: 2)
            enc.setBytes(&params, length: MemoryLayout<CinemaUpsampleParams>.stride, index: 0)
            dispatch2D(encoder: enc, pipeline: upsamplePipe, width: width, height: height)
            enc.endEncoding()
        }

        // Pass B: Protrusion-LDI + Anti-Halo-Loch + Atomic Stats
        if let enc = cb.makeComputeCommandEncoder() {
            var params = CinemaLDIParams(jumpThreshold: 0.12, dilationRadius: 4, featherRadius: 1.5, _pad0: 0)
            enc.setComputePipelineState(ldiPipe)
            enc.setTexture(colorTex, index: 0)
            enc.setTexture(highDepthTex, index: 1)
            enc.setTexture(visionMaskTex, index: 2)
            enc.setTexture(fgColorTex, index: 3)
            enc.setTexture(fgDepthTex, index: 4)
            enc.setTexture(bgColor0, index: 5)
            enc.setTexture(bgDepth0, index: 6)
            enc.setTexture(holeMaskTex, index: 7)
            enc.setBytes(&params, length: MemoryLayout<CinemaLDIParams>.stride, index: 0)
            enc.setBuffer(statsBuf, offset: 0, index: 1)
            dispatch2D(encoder: enc, pipeline: ldiPipe, width: width, height: height)
            enc.endEncoding()
        }

        // Pass C: Pull-Phase (0 -> levels-1)
        for lvl in 0..<(levels - 1) {
            if let enc = cb.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pullPipe)
                enc.setTexture(pyramidColor[lvl], index: 0)
                enc.setTexture(pyramidDepth[lvl], index: 1)
                enc.setTexture(pyramidColor[lvl + 1], index: 2)
                enc.setTexture(pyramidDepth[lvl + 1], index: 3)
                dispatch2D(encoder: enc, pipeline: pullPipe, width: pyramidColor[lvl + 1].width, height: pyramidColor[lvl + 1].height)
                enc.endEncoding()
            }
        }

        // Pass D: Push-Phase (levels-1 -> 0)
        var currentCoarseC = pyramidColor[levels - 1]
        var currentCoarseD = pyramidDepth[levels - 1]
        for lvl in stride(from: levels - 2, through: 0, by: -1) {
            if let enc = cb.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pushPipe)
                enc.setTexture(pyramidColor[lvl], index: 0)
                enc.setTexture(pyramidDepth[lvl], index: 1)
                enc.setTexture(currentCoarseC, index: 2)
                enc.setTexture(currentCoarseD, index: 3)
                enc.setTexture(pushColorOut[lvl], index: 4)
                enc.setTexture(pushDepthOut[lvl], index: 5)
                dispatch2D(encoder: enc, pipeline: pushPipe, width: pushColorOut[lvl].width, height: pushColorOut[lvl].height)
                enc.endEncoding()
            }
            currentCoarseC = pushColorOut[lvl]
            currentCoarseD = pushDepthOut[lvl]
        }

        // Pass E: Sanftes Finish strikt innerhalb der Lochmaske
        if let enc = cb.makeComputeCommandEncoder() {
            enc.setComputePipelineState(smoothPipe)
            enc.setTexture(currentCoarseC, index: 0)
            enc.setTexture(currentCoarseD, index: 1)
            enc.setTexture(holeMaskTex, index: 2)
            enc.setTexture(bgColorFinal, index: 3)
            enc.setTexture(bgDepthFinal, index: 4)
            dispatch2D(encoder: enc, pipeline: smoothPipe, width: width, height: height)
            enc.endEncoding()
        }

        cb.commit()
        cb.waitUntilCompleted()

        // 7. Kanten-Sicherheitsmetrik
        let statPtr = statsBuf.contents().bindMemory(to: UInt32.self, capacity: 3)
        let totalPixels = Double(max(1, width * height))
        let edgeRatio = Double(statPtr[0]) / totalPixels
        let disoccRatio = Double(statPtr[1]) / totalPixels
        let fgRatio = Double(statPtr[2]) / totalPixels
        let safety = min(max(1.0 - 2.5 * edgeRatio - 0.35 * max(0.0, disoccRatio - 0.15), 0.35), 1.0)

        // 8. Komprimiert auf Disk schreiben
        let stem = "s\(input.stopIndex)_\(input.slot.rawValue)"
        let fgColorFile = "\(stem)_fg.png"
        let bgColorFile = "\(stem)_bg.png"
        let fgDepthFile = "\(stem)_fg_depth16.png"
        let bgDepthFile = "\(stem)_bg_depth16.png"

        try Self.writeRGBA16FloatTextureAsPNG8(fgColorTex, to: cacheDir.appendingPathComponent(fgColorFile))
        try Self.writeRGBA16FloatTextureAsPNG8(bgColorFinal, to: cacheDir.appendingPathComponent(bgColorFile))
        try Self.writeR16FloatTextureAsPNG16(fgDepthTex, to: cacheDir.appendingPathComponent(fgDepthFile))
        try Self.writeR16FloatTextureAsPNG16(bgDepthFinal, to: cacheDir.appendingPathComponent(bgDepthFile))

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        return CinemaSpatialAsset(
            stopIndex: input.stopIndex,
            slot: input.slot,
            imageName: input.imageName,
            width: width,
            height: height,
            fgColorFile: fgColorFile,
            bgColorFile: bgColorFile,
            fgDepthFile: fgDepthFile,
            bgDepthFile: bgDepthFile,
            horizonAngleDegrees: (visionResult.horizonDegrees * 100).rounded() / 100,
            attentionFocusX: (visionResult.focusX * 1000).rounded() / 1000,
            attentionFocusY: (visionResult.focusY * 1000).rounded() / 1000,
            bottomMinusTopDepth: (depthInfo.bottomMinusTop * 1000).rounded() / 1000,
            edgeJumpRatio: (edgeRatio * 10000).rounded() / 10000,
            disocclusionPercent: (disoccRatio * 1000).rounded() / 10,
            foregroundPercent: (fgRatio * 1000).rounded() / 10,
            parallaxSafetyScore: (safety * 1000).rounded() / 1000,
            extractedLight: extractedLight,
            prepMilliseconds: (elapsedMs * 10).rounded() / 10
        )
    }

    // MARK: - Vision-Analyse (0 MB Modellgröße)

    private struct VisionSummary {
        var horizonDegrees: Double
        var focusX: Double
        var focusY: Double
        var foregroundMask: [UInt8]
    }

    private static func analyzeWithVision(cgImage: CGImage, width: Int, height: Int) -> VisionSummary {
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let horizonReq = VNDetectHorizonRequest()
        let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()
        let fgReq = VNGenerateForegroundInstanceMaskRequest()

        try? handler.perform([horizonReq, saliencyReq, fgReq])

        let horizonDeg = (horizonReq.results?.first?.angle ?? 0) * 180.0 / .pi

        var focusX = 0.5
        var focusY = 0.45
        if let sal = saliencyReq.results?.first, let box = sal.salientObjects?.first?.boundingBox {
            focusX = Double(box.midX)
            focusY = Double(1.0 - box.midY)
        }

        var maskBytes = [UInt8](repeating: 0, count: width * height)
        if let obs = fgReq.results?.first, !obs.allInstances.isEmpty,
           let maskBuffer = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler) {
            CVPixelBufferLockBaseAddress(maskBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(maskBuffer, .readOnly) }
            let mw = CVPixelBufferGetWidth(maskBuffer)
            let mh = CVPixelBufferGetHeight(maskBuffer)
            let bpr = CVPixelBufferGetBytesPerRow(maskBuffer)
            let fmt = CVPixelBufferGetPixelFormatType(maskBuffer)
            if let base = CVPixelBufferGetBaseAddress(maskBuffer), mw == width, mh == height {
                if fmt == kCVPixelFormatType_OneComponent32Float {
                    for y in 0..<mh {
                        let row = base.advanced(by: y * bpr).assumingMemoryBound(to: Float.self)
                        let dstOffset = y * width
                        for x in 0..<mw {
                            maskBytes[dstOffset + x] = UInt8(clamping: Int((min(max(row[x], 0), 1) * 255.0).rounded()))
                        }
                    }
                } else if fmt == kCVPixelFormatType_OneComponent8 {
                    // Ganze Zeilen in den Puffer des Arrays kopieren (`&maskBytes[i]` zeigte nur auf ein einzelnes Element).
                    maskBytes.withUnsafeMutableBytes { dst in
                        guard let dstBase = dst.baseAddress else { return }
                        for y in 0..<mh {
                            memcpy(dstBase + y * width, base.advanced(by: y * bpr), mw)
                        }
                    }
                }
            }
        }

        return VisionSummary(horizonDegrees: Double(horizonDeg), focusX: focusX, focusY: focusY, foregroundMask: maskBytes)
    }

    // MARK: - Foto-gekoppelte Licht- & Paletten-Signatur (linear Rec.709 für HDR-Pipeline)

    private static func extractLinearLightProfile(from cgImage: CGImage) -> CinemaLightProfile {
        let s = 64
        var rgba = [UInt8](repeating: 0, count: s * s * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        if let ctx = CGContext(
            data: &rgba, width: s, height: s, bitsPerComponent: 8, bytesPerRow: s * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: s, height: s))
        }

        @inline(__always) func toLinear(_ u8: UInt8) -> Double {
            pow(Double(u8) / 255.0, 2.2)
        }

        var skyR = 0.0, skyG = 0.0, skyB = 0.0, skyN = 0.0
        var ambR = 0.0, ambG = 0.0, ambB = 0.0, ambN = 0.0
        var sunR = 1.0, sunG = 0.72, sunB = 0.44
        var bestSunScore = -1.0
        var sunXNorm = 0.5

        for y in 0..<s {
            for x in 0..<s {
                let i = (y * s + x) * 4
                let r = toLinear(rgba[i])
                let g = toLinear(rgba[i + 1])
                let b = toLinear(rgba[i + 2])
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b

                if y < s / 3 {
                    skyR += r; skyG += g; skyB += b; skyN += 1
                    let warmth = max(0, r - b)
                    let score = lum + 0.35 * warmth
                    if score > bestSunScore {
                        bestSunScore = score
                        sunR = r; sunG = g; sunB = b
                        sunXNorm = Double(x) / Double(s - 1)
                    }
                } else if y > (2 * s) / 3 {
                    ambR += r; ambG += g; ambB += b; ambN += 1
                }
            }
        }

        // sunTint auf physikalische Luminanz (maxComponent = 1.0) normieren
        let maxSun = max(max(sunR, sunG), max(sunB, 1e-4))
        let sun = CinemaColorRGB(
            r: min(1.0, sunR / maxSun),
            g: min(1.0, sunG / maxSun),
            b: min(1.0, sunB / maxSun)
        )
        let sky = CinemaColorRGB(r: skyR / max(1, skyN), g: skyG / max(1, skyN), b: skyB / max(1, skyN))
        let amb = CinemaColorRGB(
            r: (ambR / max(1, ambN)) * 0.45,
            g: (ambG / max(1, ambN)) * 0.45,
            b: (ambB / max(1, ambN)) * 0.45
        )

        let warmthIndex = min(max((sun.r - sun.b) * 1.4, 0.0), 1.0)
        let elevation = 24.0 - 15.0 * warmthIndex
        let azimuth = 85.0 + 50.0 * sunXNorm

        return CinemaLightProfile(
            sunAzimuthDegrees: (azimuth * 10).rounded() / 10,
            sunElevationDegrees: (elevation * 10).rounded() / 10,
            sunTint: sun,
            skyTint: sky,
            ambientTint: amb,
            fogDensity: 0.00014 + 0.00020 * warmthIndex,
            fogFloorMeters: 360.0
        )
    }

    // MARK: - Core ML Vor-/Nachbereitung

    private static func makeEdgeClampedPixelBuffer(
        from cgImage: CGImage,
        targetWidth: Int,
        targetHeight: Int
    ) throws -> (CVPixelBuffer, SIMD4<Float>) {
        var pbOpt: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:],
        ]
        guard CVPixelBufferCreate(
                kCFAllocatorDefault, targetWidth, targetHeight, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pbOpt
              ) == kCVReturnSuccess,
              let pb = pbOpt
        else {
            throw PhotoSpatializerError.pixelBufferCreationFailed
        }

        let srcW = Double(cgImage.width), srcH = Double(cgImage.height)
        let dstW = Double(targetWidth), dstH = Double(targetHeight)
        let scale = min(dstW / srcW, dstH / srcH)
        let drawW = Int((srcW * scale).rounded())
        let drawH = Int((srcH * scale).rounded())
        let padX = (targetWidth - drawW) / 2
        let padY = (targetHeight - drawH) / 2

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else {
            throw PhotoSpatializerError.pixelBufferCreationFailed
        }
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: base, width: targetWidth, height: targetHeight, bitsPerComponent: 8, bytesPerRow: bpr, space: cs, bitmapInfo: bitmapInfo
        ) else {
            throw PhotoSpatializerError.pixelBufferCreationFailed
        }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: padX, y: targetHeight - padY - drawH, width: drawW, height: drawH))

        let bytes = base.assumingMemoryBound(to: UInt8.self)
        if padX > 0 {
            let rightStart = padX + drawW
            for y in padY..<(padY + drawH) {
                let row = bytes.advanced(by: y * bpr)
                for x in 0..<padX { memcpy(row.advanced(by: x * 4), row.advanced(by: padX * 4), 4) }
                for x in rightStart..<targetWidth { memcpy(row.advanced(by: x * 4), row.advanced(by: (rightStart - 1) * 4), 4) }
            }
        }
        if padY > 0 {
            let bottomStart = padY + drawH
            for y in 0..<padY { memcpy(bytes.advanced(by: y * bpr), bytes.advanced(by: padY * bpr), targetWidth * 4) }
            for y in bottomStart..<targetHeight { memcpy(bytes.advanced(by: y * bpr), bytes.advanced(by: (bottomStart - 1) * bpr), targetWidth * 4) }
        }

        let roiUV = SIMD4<Float>(
            Float(padX) / Float(targetWidth),
            Float(padY) / Float(targetHeight),
            Float(drawW) / Float(targetWidth),
            Float(drawH) / Float(targetHeight)
        )
        return (pb, roiUV)
    }

    private struct NormalizedDepthInfo {
        let values: [Float]
        let width: Int
        let height: Int
        let bottomMinusTop: Double
    }

    private static func extractNormalizedDepth(
        from feature: MLFeatureValue,
        roiUV: SIMD4<Float>
    ) throws -> NormalizedDepthInfo {
        var raw: [Float] = []
        var w = 0, h = 0

        if let pb = feature.imageBufferValue {
            CVPixelBufferLockBaseAddress(pb, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
            w = CVPixelBufferGetWidth(pb)
            h = CVPixelBufferGetHeight(pb)
            let bpr = CVPixelBufferGetBytesPerRow(pb)
            let fmt = CVPixelBufferGetPixelFormatType(pb)
            guard let base = CVPixelBufferGetBaseAddress(pb) else {
                throw PhotoSpatializerError.modelOutputUnsupported
            }
            raw.reserveCapacity(w * h)
            if fmt == kCVPixelFormatType_OneComponent16Half {
                for y in 0..<h {
                    let row = base.advanced(by: y * bpr).assumingMemoryBound(to: Float16.self)
                    for x in 0..<w { raw.append(Float(row[x])) }
                }
            } else if fmt == kCVPixelFormatType_OneComponent32Float {
                for y in 0..<h {
                    let row = base.advanced(by: y * bpr).assumingMemoryBound(to: Float.self)
                    for x in 0..<w { raw.append(row[x]) }
                }
            } else {
                throw PhotoSpatializerError.modelOutputUnsupported
            }
        } else if let arr = feature.multiArrayValue {
            let dims = arr.shape.map(\.intValue)
            guard dims.count >= 2 else { throw PhotoSpatializerError.modelOutputUnsupported }
            h = dims[dims.count - 2]
            w = dims[dims.count - 1]
            let count = w * h
            raw.reserveCapacity(count)
            // Direkter Pointer-Read statt NSNumber-Boxing (~200.000 Allokationen eingespart)
            switch arr.dataType {
            case .float16:
                let ptr = arr.dataPointer.assumingMemoryBound(to: Float16.self)
                for idx in 0..<count { raw.append(Float(ptr[idx])) }
            case .float32:
                let ptr = arr.dataPointer.assumingMemoryBound(to: Float.self)
                for idx in 0..<count { raw.append(ptr[idx]) }
            case .double:
                let ptr = arr.dataPointer.assumingMemoryBound(to: Double.self)
                for idx in 0..<count { raw.append(Float(ptr[idx])) }
            default:
                throw PhotoSpatializerError.modelOutputUnsupported
            }
        } else {
            throw PhotoSpatializerError.modelOutputUnsupported
        }

        let x0 = Int(roiUV.x * Float(w)), x1 = min(w, Int((roiUV.x + roiUV.z) * Float(w)))
        let y0 = Int(roiUV.y * Float(h)), y1 = min(h, Int((roiUV.y + roiUV.w) * Float(h)))
        var roiSamples: [Float] = []
        roiSamples.reserveCapacity(max(16, (x1 - x0) * (y1 - y0) / 4))
        for y in stride(from: y0, to: y1, by: 2) {
            for x in stride(from: x0, to: x1, by: 2) {
                let v = raw[y * w + x]
                if v.isFinite { roiSamples.append(v) }
            }
        }
        guard !roiSamples.isEmpty else {
            throw PhotoSpatializerError.modelOutputUnsupported
        }
        roiSamples.sort()
        let n = roiSamples.count
        let p2 = roiSamples[min(n - 1, Int(Double(n) * 0.02))]
        let p98 = roiSamples[min(n - 1, Int(Double(n) * 0.98))]
        let span = max(p98 - p2, 1e-5)

        let norm = raw.map { min(max(($0 - p2) / span, 0), 1) }

        // Polaritäts-Diagnose: Mittelwert untere Bildhälfte minus obere Bildhälfte im ROI
        let midY = (y0 + y1) / 2
        var topSum = 0.0, topN = 0.0, botSum = 0.0, botN = 0.0
        for y in stride(from: y0, to: y1, by: 2) {
            for x in stride(from: x0, to: x1, by: 2) {
                let v = Double(norm[y * w + x])
                if y < midY { topSum += v; topN += 1 } else { botSum += v; botN += 1 }
            }
        }
        let bottomMinusTop = (botSum / max(1, botN)) - (topSum / max(1, topN))
        return NormalizedDepthInfo(values: norm, width: w, height: h, bottomMinusTop: bottomMinusTop)
    }

    // MARK: - Metal- & PNG-Hilfsfunktionen

    private static func makeLibrary(device: any MTLDevice) throws -> any MTLLibrary {
        if let def = device.makeDefaultLibrary() { return def }
        return try device.makeDefaultLibrary(bundle: Bundle(for: PhotoSpatializer.self))
    }

    private static func makePipeline(device: any MTLDevice, library: any MTLLibrary, name: String) throws -> any MTLComputePipelineState {
        guard let fn = library.makeFunction(name: name) else {
            throw PhotoSpatializerError.shaderLibraryUnavailable(name)
        }
        return try device.makeComputePipelineState(function: fn)
    }

    private func makeTexture(format: MTLPixelFormat, width: Int, height: Int, usage: MTLTextureUsage) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        desc.usage = usage
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw PhotoSpatializerError.textureCreationFailed
        }
        return tex
    }

    private func makeRGBA8Texture(from cgImage: CGImage) throws -> any MTLTexture {
        let w = cgImage.width, h = cgImage.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw PhotoSpatializerError.textureCreationFailed }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        let tex = try makeTexture(format: .rgba8Unorm, width: w, height: h, usage: .shaderRead)
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        return tex
    }

    private func makeR32FloatTexture(values: [Float], width: Int, height: Int) throws -> any MTLTexture {
        let tex = try makeTexture(format: .r32Float, width: width, height: height, usage: .shaderRead)
        values.withUnsafeBytes { ptr in
            tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: ptr.baseAddress!,
                        bytesPerRow: width * MemoryLayout<Float>.stride)
        }
        return tex
    }

    private func makeR8Texture(bytes: [UInt8], width: Int, height: Int) throws -> any MTLTexture {
        let tex = try makeTexture(format: .r8Unorm, width: width, height: height, usage: .shaderRead)
        tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width)
        return tex
    }

    /// Volle Threadgroups statt `dispatchThreads` (wie `CinemaMetalStage.dispatch2D`): ungleichmäßige Threadgroups braucht
    /// eine GPU-Familie, die der Simulator nicht sicher meldet. Jeder Kernel bricht außerhalb seines Bildes selbst ab.
    private func dispatch2D(encoder: any MTLComputeCommandEncoder, pipeline: any MTLComputePipelineState, width: Int, height: Int) {
        let tw = pipeline.threadExecutionWidth
        let th = max(1, pipeline.maxTotalThreadsPerThreadgroup / tw)
        let groups = MTLSize(width: (width + tw - 1) / tw, height: (height + th - 1) / th, depth: 1)
        encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
    }

    private static func writeRGBA16FloatTextureAsPNG8(_ tex: any MTLTexture, to url: URL) throws {
        let w = tex.width, h = tex.height
        var f16 = [Float16](repeating: 0, count: w * h * 4)
        tex.getBytes(&f16, bytesPerRow: w * 4 * MemoryLayout<Float16>.stride, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var u8 = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<f16.count {
            u8[i] = UInt8(clamping: Int((min(max(Float(f16[i]), 0), 1) * 255.0).rounded()))
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(u8) as CFData),
              let cg = CGImage(
                  width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                  space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw PhotoSpatializerError.textureCreationFailed }
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
    }

    private static func writeR16FloatTextureAsPNG16(_ tex: any MTLTexture, to url: URL) throws {
        let w = tex.width, h = tex.height
        var f16 = [Float16](repeating: 0, count: w * h)
        tex.getBytes(&f16, bytesPerRow: w * MemoryLayout<Float16>.stride, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var u16 = [UInt16](repeating: 0, count: w * h)
        for i in 0..<f16.count {
            u16[i] = UInt16(clamping: Int((min(max(Float(f16[i]), 0), 1) * 65535.0).rounded())).bigEndian
        }
        let cs = CGColorSpaceCreateDeviceGray()
        let rawData = u16.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: rawData as CFData),
              let cg = CGImage(
                  width: w, height: h, bitsPerComponent: 16, bitsPerPixel: 16, bytesPerRow: w * 2,
                  space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Big.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw PhotoSpatializerError.textureCreationFailed }
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
    }
}
