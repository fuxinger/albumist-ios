import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import ImageIO
import Metal
import os
import Photos
import UIKit
import Vision
import AlbumistCore
import AlbumistMap

/// Compact single-channel (`R8`, `0 ... 255`, `255` = nearest foreground) depth map (~15 KB at `96 × 160`) paired with
/// the normalized depth at the composition's focal anchor (`focusDepth`) so the primary subject stays locked on screen.
struct FilmDepthMap: @unchecked Sendable, Equatable {
    let bytes: [UInt8]
    let width: Int
    let height: Int
    let focusDepth: Float
    let source: FilmDepthSource
    var prebuiltColor: (any MTLTexture)?
    var prebuiltDepth: (any MTLTexture)?

    nonisolated init(bytes: [UInt8], width: Int, height: Int, focus: CGPoint, source: FilmDepthSource,
                     prebuiltColor: (any MTLTexture)? = nil, prebuiltDepth: (any MTLTexture)? = nil) {
        self.bytes = bytes
        self.width = width
        self.height = height
        self.focusDepth = Self.sampleNormalized(bytes: bytes, width: width, height: height, at: focus)
        self.source = source
        self.prebuiltColor = prebuiltColor
        self.prebuiltDepth = prebuiltDepth
    }

    nonisolated static func == (lhs: FilmDepthMap, rhs: FilmDepthMap) -> Bool {
        lhs.width == rhs.width && lhs.height == rhs.height && lhs.source == rhs.source
            && lhs.focusDepth == rhs.focusDepth && lhs.bytes == rhs.bytes
    }

    nonisolated func withPrebuiltTextures(for image: UIImage) -> FilmDepthMap {
        guard let shared = FilmDepthMetalPipeline.shared else { return self }
        var copy = self
        copy.prebuiltColor = shared.makeColorTexture(from: image)
        copy.prebuiltDepth = shared.makeDepthTexture(from: self)
        return copy
    }

    nonisolated static func sampleNormalized(bytes: [UInt8], width: Int, height: Int, at point: CGPoint) -> Float {
        guard width >= 2, height >= 2, bytes.count >= width * height else { return 0.5 }
        let fx = min(max(Double(point.x), 0), 1) * Double(width - 1)
        let fy = min(max(Double(point.y), 0), 1) * Double(height - 1)
        let x0 = Int(fx), y0 = Int(fy)
        let x1 = min(x0 + 1, width - 1), y1 = min(y0 + 1, height - 1)
        let tx = Float(fx - Double(x0)), ty = Float(fy - Double(y0))
        let d00 = Float(bytes[y0 * width + x0]) / 255.0
        let d10 = Float(bytes[y0 * width + x1]) / 255.0
        let d01 = Float(bytes[y1 * width + x0]) / 255.0
        let d11 = Float(bytes[y1 * width + x1]) / 255.0
        let top = d00 + (d10 - d00) * tx
        let bottom = d01 + (d11 - d01) * tx
        return min(max(top + (bottom - top) * ty, 0.05), 0.95)
    }

    nonisolated func cropped(to window: CGRect, focus inCropFocus: CGPoint) -> FilmDepthMap {
        guard width >= 2, height >= 2, bytes.count >= width * height else { return self }
        if abs(window.minX) < 1e-4, abs(window.minY) < 1e-4,
           abs(window.width - 1) < 1e-4, abs(window.height - 1) < 1e-4 {
            return FilmDepthMap(bytes: bytes, width: width, height: height, focus: inCropFocus, source: source)
        }
        var out = [UInt8](repeating: 0, count: width * height)
        for row in 0..<height {
            let v = window.minY + (CGFloat(row) / CGFloat(height - 1)) * window.height
            for col in 0..<width {
                let u = window.minX + (CGFloat(col) / CGFloat(width - 1)) * window.width
                let val = Self.sampleNormalized(bytes: bytes, width: width, height: height, at: CGPoint(x: u, y: v))
                out[row * width + col] = UInt8((min(max(val, 0), 1) * 255.0).rounded())
            }
        }
        return FilmDepthMap(bytes: out, width: width, height: height, focus: inCropFocus, source: source)
    }
}

struct FilmSceneAnalysis: Sendable {
    let focus: CGPoint
    let faces: [FilmNormalizedRect]
    let salientBoxes: [FilmNormalizedRect]
}

/// 4-tier local on-device depth extractor (`Sprint C`): CoreML -> Native HEIC Disparity -> Foreground Mask -> Synthesis.
enum FilmDepthExtractor {
    private struct ModelState: @unchecked Sendable {
        var bundled: VNCoreMLModel?
        var checkedBundle = false
    }

    private static let modelLock = OSAllocatedUnfairLock(initialState: ModelState())

    private nonisolated static func activeCoreMLModel() -> VNCoreMLModel? {
        let existing: (model: VNCoreMLModel?, needsLoad: Bool) = modelLock.withLockUnchecked { state in
            if state.checkedBundle { return (state.bundled, false) }
            state.checkedBundle = true
            return (nil, true)
        }
        if !existing.needsLoad { return existing.model }
        guard let url = Bundle.main.url(forResource: "FilmDepth", withExtension: "mlmodelc"),
              let mlModel = try? MLModel(contentsOf: url),
              let vnModel = try? VNCoreMLModel(for: mlModel)
        else { return nil }
        modelLock.withLockUnchecked { state in state.bundled = vnModel }
        return vnModel
    }

    /// Only the faces. Vision holds the thread it is asked on (`OwnQueue`). Nil: no answer, which is not „no face“ (Z624).
    nonisolated static func faces(in uprightCG: CGImage) -> [FilmNormalizedRect]? {
        let request = VNDetectFaceRectanglesRequest()
        guard (try? VNImageRequestHandler(cgImage: uprightCG, orientation: .up, options: [:]).perform([request])) != nil else { return nil }
        return rects(of: request)
    }

    private nonisolated static func rects(of request: VNDetectFaceRectanglesRequest) -> [FilmNormalizedRect] {
        // In steps with their types: as one expression it took the compiler 6 seconds, and it gave up for the Intel simulator (Z572).
        let faces: [VNFaceObservation] = request.results ?? []
        return faces.map { face in
            let box = face.boundingBox
            return FilmNormalizedRect(x: Double(box.minX), y: Double(1 - box.maxY), width: Double(box.width), height: Double(box.height))
        }
    }

    nonisolated static func analyzeScene(_ uprightCG: CGImage) -> FilmSceneAnalysis {
        let handler = VNImageRequestHandler(cgImage: uprightCG, orientation: .up, options: [:])
        let faceReq = VNDetectFaceRectanglesRequest()
        let salReq = VNGenerateAttentionBasedSaliencyImageRequest()
        try? handler.perform([faceReq, salReq])

        let faces = rects(of: faceReq)
        var sumX = 0.0, sumY = 0.0, weight = 0.0
        var salientBoxes: [FilmNormalizedRect] = []
        for obj in salReq.results?.first?.salientObjects ?? [] {
            let b = obj.boundingBox
            let rect = FilmNormalizedRect(x: Double(b.minX), y: Double(1 - b.maxY),
                                          width: Double(b.width), height: Double(b.height))
            salientBoxes.append(rect)
            let w = Double(max(obj.confidence, 0.05)) * rect.area
            sumX += rect.midX * w
            sumY += rect.midY * w
            weight += w
        }
        let focus: CGPoint
        if weight > 0 {
            focus = CGPoint(x: sumX / weight, y: sumY / weight)
        } else if let primaryFace = faces.max(by: { $0.area < $1.area }) {
            focus = CGPoint(x: primaryFace.midX, y: primaryFace.midY)
        } else {
            focus = CGPoint(x: 0.5, y: 0.45)
        }
        return FilmSceneAnalysis(focus: focus, faces: faces, salientBoxes: salientBoxes)
    }

    nonisolated static func extract(uprightCG: CGImage, assetID: AssetID?, scene: FilmSceneAnalysis) async -> FilmDepthMap {
        let w = FilmDepthSynthesizer.defaultWidth, h = FilmDepthSynthesizer.defaultHeight
        if let vnModel = activeCoreMLModel(),
           let mlDepth = extractCoreMLDepth(uprightCG, model: vnModel, width: w, height: h, focus: scene.focus) {
            return mlDepth
        }
        if Task.isCancelled { return synthesized(scene: scene, width: w, height: h) }
        if let assetID,
           let data = await fetchLocalAssetData(for: assetID),
           let native = extractDisparityFromImageData(data, width: w, height: h, focus: scene.focus) {
            return native
        }
        if !Task.isCancelled,
           let maskDepth = extractForegroundMaskDepth(uprightCG, scene: scene, width: w, height: h) {
            return maskDepth
        }
        return synthesized(scene: scene, width: w, height: h)
    }

    private nonisolated static func synthesized(scene: FilmSceneAnalysis, width: Int, height: Int) -> FilmDepthMap {
        let bytes = FilmDepthSynthesizer.synthesize(
            width: width, height: height,
            focus: (x: Double(scene.focus.x), y: Double(scene.focus.y)),
            faces: scene.faces, salientBoxes: scene.salientBoxes
        )
        return FilmDepthMap(bytes: bytes, width: width, height: height, focus: scene.focus, source: .saliencySynthesis)
    }

    private nonisolated static func extractCoreMLDepth(
        _ cgImage: CGImage, model: VNCoreMLModel, width: Int, height: Int, focus: CGPoint
    ) -> FilmDepthMap? {
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }

        if let pixelObs = request.results?.compactMap({ $0 as? VNPixelBufferObservation }).first,
           let resampled = resamplePixelBuffer(pixelObs.pixelBuffer, toWidth: width, toHeight: height) {
            let bytes = FilmDepthSynthesizer.normalizeFloatMap(resampled, width: width, height: height)
            if !bytes.isEmpty { return FilmDepthMap(bytes: bytes, width: width, height: height, focus: focus, source: .coreMLModel) }
        }
        if let featObs = request.results?.compactMap({ $0 as? VNCoreMLFeatureValueObservation }).first,
           let multi = featObs.featureValue.multiArrayValue,
           let resampled = resampleMultiArray(multi, toWidth: width, toHeight: height) {
            let bytes = FilmDepthSynthesizer.normalizeFloatMap(resampled, width: width, height: height)
            if !bytes.isEmpty { return FilmDepthMap(bytes: bytes, width: width, height: height, focus: focus, source: .coreMLModel) }
        }
        return nil
    }

    nonisolated static func extractDisparityFromImageData(
        _ data: Data,
        width: Int = FilmDepthSynthesizer.defaultWidth,
        height: Int = FilmDepthSynthesizer.defaultHeight,
        focus: CGPoint = CGPoint(x: 0.5, y: 0.5)
    ) -> FilmDepthMap? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let exifOrientation = (props?[kCGImagePropertyOrientation] as? UInt32) ?? 1

        let disp = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeDisparity) as? [CFString: Any]
        let dep = disp == nil ? (CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeDepth) as? [CFString: Any]) : nil
        guard let dict = disp ?? dep,
              let rawData = dict[kCGImageAuxiliaryDataInfoData] as? Data,
              let desc = dict[kCGImageAuxiliaryDataInfoDataDescription] as? [CFString: Any],
              let srcW = desc[kCGImagePropertyWidth] as? Int,
              let srcH = desc[kCGImagePropertyHeight] as? Int,
              let rowBytes = desc[kCGImagePropertyBytesPerRow] as? Int,
              let format = desc[kCGImagePropertyPixelFormat] as? UInt32,
              srcW >= 4, srcH >= 4,
              let grid = decodeAuxiliaryFloats(rawData, width: srcW, height: srcH, bytesPerRow: rowBytes, format: format)
        else { return nil }

        let resampled = resampleOrientedGrid(grid, srcW: srcW, srcH: srcH, orientation: exifOrientation, dstW: width, dstH: height)
        let bytes = FilmDepthSynthesizer.normalizeFloatMap(resampled, width: width, height: height, invertDepthToDisparity: disp == nil)
        guard !bytes.isEmpty else { return nil }
        return FilmDepthMap(bytes: bytes, width: width, height: height, focus: focus, source: .nativeDisparity)
    }

    private nonisolated static func fetchLocalAssetData(for assetID: AssetID) async -> Data? {
        guard !assetID.rawValue.isEmpty else { return nil }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID.rawValue], options: nil).firstObject,
              asset.mediaSubtypes.contains(.photoDepthEffect) else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        options.version = .current
        // Photos may never answer: without a limit this held the film's one place for pictures until the next launch (finding Z616).
        let answer = PhotoKitAnswer.image(fallback: Data?.none)
        answer.limit(.seconds(8))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard answer.begin(continuation) else { return }
                let manager = PHImageManager.default()
                answer.started(manager.requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in answer.finish(data) })
            }
        } onCancel: {
            answer.cancel()
        }
    }

    private nonisolated static func extractForegroundMaskDepth(
        _ cgImage: CGImage, scene: FilmSceneAnalysis, width: Int, height: Int
    ) -> FilmDepthMap? {
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        guard (try? handler.perform([request])) != nil,
              let obs = request.results?.first, !obs.allInstances.isEmpty,
              let maskBuffer = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler),
              let matte = resamplePixelBuffer(maskBuffer, toWidth: width, toHeight: height)
        else { return nil }

        let coverage = Double(matte.filter { $0 > 0.35 }.count) / Double(max(width * height, 1))
        guard coverage >= 0.03, coverage <= 0.88 else { return nil }
        let base = FilmDepthSynthesizer.synthesize(width: width, height: height,
                                                   focus: (x: Double(scene.focus.x), y: Double(scene.focus.y)),
                                                   faces: scene.faces, salientBoxes: [])
        let bytes = FilmDepthSynthesizer.conditionForegroundMask(matte: matte, base: base, faces: scene.faces,
                                                                 width: width, height: height)
        return bytes.isEmpty ? nil : FilmDepthMap(bytes: bytes, width: width, height: height, focus: scene.focus, source: .foregroundMask)
    }

    nonisolated static func halfToFloat(_ bits: UInt16) -> Float {
        let sign = (bits >> 15) & 0x1, exp = Int((bits >> 10) & 0x1F), frac = Float(bits & 0x3FF) / 1024.0
        let mag: Float = exp == 0 ? frac * powf(2.0, -14.0) : (exp == 31 ? (frac != 0 ? .nan : .infinity) : (1.0 + frac) * powf(2.0, Float(exp - 15)))
        return sign == 1 ? -mag : mag
    }

    private nonisolated static func isHalfFormat(_ fmt: UInt32) -> Bool {
        fmt == kCVPixelFormatType_DisparityFloat16 || fmt == kCVPixelFormatType_DepthFloat16 || fmt == kCVPixelFormatType_OneComponent16Half
    }

    private nonisolated static func isFloat32Format(_ fmt: UInt32) -> Bool {
        fmt == kCVPixelFormatType_DisparityFloat32 || fmt == kCVPixelFormatType_DepthFloat32 || fmt == kCVPixelFormatType_OneComponent32Float
    }

    private nonisolated static func decodeAuxiliaryFloats(_ data: Data, width: Int, height: Int, bytesPerRow: Int, format: UInt32) -> [Float]? {
        let half = isHalfFormat(format), full = isFloat32Format(format)
        guard half || full else { return nil }
        let stride = half ? 2 : 4
        guard bytesPerRow >= width * stride, data.count >= (height - 1) * bytesPerRow + width * stride else { return nil }
        var out = [Float](repeating: 0, count: width * height)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            for y in 0..<height {
                let row = base.advanced(by: y * bytesPerRow)
                for x in 0..<width {
                    if half {
                        var bits: UInt16 = 0
                        memcpy(&bits, row.advanced(by: x * 2), 2)
                        out[y * width + x] = halfToFloat(UInt16(littleEndian: bits))
                    } else {
                        var f: Float = 0
                        memcpy(&f, row.advanced(by: x * 4), 4)
                        out[y * width + x] = f
                    }
                }
            }
        }
        return out
    }

    private nonisolated static func resampleOrientedGrid(_ grid: [Float], srcW: Int, srcH: Int, orientation: UInt32, dstW: Int, dstH: Int) -> [Float] {
        var out = [Float](repeating: 0, count: dstW * dstH)
        for y in 0..<dstH {
            let v = Double(y) / Double(max(dstH - 1, 1))
            for x in 0..<dstW {
                let u = Double(x) / Double(max(dstW - 1, 1))
                let (su, sv): (Double, Double) = switch orientation {
                case 2: (1 - u, v)
                case 3: (1 - u, 1 - v)
                case 4: (u, 1 - v)
                case 5: (v, u)
                case 6: (v, 1 - u)
                case 7: (1 - v, 1 - u)
                case 8: (1 - v, u)
                default: (u, v)
                }
                let sx = min(max(Int((su * Double(srcW - 1)).rounded()), 0), srcW - 1)
                let sy = min(max(Int((sv * Double(srcH - 1)).rounded()), 0), srcH - 1)
                out[y * dstW + x] = grid[sy * srcW + sx]
            }
        }
        return out
    }

    private nonisolated static func resamplePixelBuffer(_ pb: CVPixelBuffer, toWidth dstW: Int, toHeight dstH: Int) -> [Float]? {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
        let srcW = CVPixelBufferGetWidth(pb), srcH = CVPixelBufferGetHeight(pb)
        let rowBytes = CVPixelBufferGetBytesPerRow(pb), fmt = CVPixelBufferGetPixelFormatType(pb)
        guard srcW >= 2, srcH >= 2 else { return nil }
        var out = [Float](repeating: 0, count: dstW * dstH)
        for y in 0..<dstH {
            let sy = min(max(Int((Double(y) / Double(max(dstH - 1, 1)) * Double(srcH - 1)).rounded()), 0), srcH - 1)
            let row = base.advanced(by: sy * rowBytes)
            for x in 0..<dstW {
                let sx = min(max(Int((Double(x) / Double(max(dstW - 1, 1)) * Double(srcW - 1)).rounded()), 0), srcW - 1)
                if fmt == kCVPixelFormatType_OneComponent8 {
                    out[y * dstW + x] = Float(row.load(fromByteOffset: sx, as: UInt8.self)) / 255.0
                } else if isHalfFormat(fmt) {
                    var bits: UInt16 = 0
                    memcpy(&bits, row.advanced(by: sx * 2), 2)
                    out[y * dstW + x] = halfToFloat(bits)
                } else if isFloat32Format(fmt) {
                    var f: Float = 0
                    memcpy(&f, row.advanced(by: sx * 4), 4)
                    out[y * dstW + x] = f
                } else {
                    return nil
                }
            }
        }
        return out
    }

    private nonisolated static func resampleMultiArray(_ array: MLMultiArray, toWidth dstW: Int, toHeight dstH: Int) -> [Float]? {
        let shape = array.shape.map(\.intValue), strides = array.strides.map(\.intValue)
        let spatialAxes = shape.indices.filter { shape[$0] > 1 }
        guard spatialAxes.count >= 2, shape.count == strides.count else { return nil }
        let axisH = spatialAxes[spatialAxes.count - 2], axisW = spatialAxes[spatialAxes.count - 1]
        let srcH = shape[axisH], srcW = shape[axisW]
        let strideH = strides[axisH], strideW = strides[axisW]
        guard srcW >= 4, srcH >= 4, strideH > 0, strideW > 0 else { return nil }
        var coords = [NSNumber](repeating: 0, count: shape.count)
        var out = [Float](repeating: 0, count: dstW * dstH)
        for y in 0..<dstH {
            let sy = min(max(Int((Double(y) / Double(max(dstH - 1, 1)) * Double(srcH - 1)).rounded()), 0), srcH - 1)
            coords[axisH] = NSNumber(value: sy)
            for x in 0..<dstW {
                let sx = min(max(Int((Double(x) / Double(max(dstW - 1, 1)) * Double(srcW - 1)).rounded()), 0), srcW - 1)
                coords[axisW] = NSNumber(value: sx)
                out[y * dstW + x] = array[coords].floatValue
            }
        }
        return out
    }
}
