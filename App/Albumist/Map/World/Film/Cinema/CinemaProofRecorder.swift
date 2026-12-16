import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import AlbumistMap

enum CinemaRecorderError: Error, LocalizedError {
    case writerStartFailed((any Error)?)
    case frameAppendFailed(Int, (any Error)?)
    case writerFinishFailed(AVAssetWriter.Status, (any Error)?)

    var errorDescription: String? {
        switch self {
        case .writerStartFailed(let e): "AVAssetWriter startWriting fehlgeschlagen: \(e?.localizedDescription ?? "unbekannt")"
        case .frameAppendFailed(let idx, let e): "Frame \(idx) konnte nicht geschrieben werden: \(e?.localizedDescription ?? "unbekannt")"
        case .writerFinishFailed(let s, let e): "AVAssetWriter Status \(s.rawValue): \(e?.localizedDescription ?? "unbekannt")"
        }
    }
}

struct CinemaRenderReport: Codable, Sendable {
    let width: Int
    let height: Int
    let fps: Int
    let totalFrames: Int
    let wallClockRenderSeconds: Double
    let gpuFrameTimeMs_p50: Double
    let gpuFrameTimeMs_p95: Double
    let gpuFrameTimeMs_p99: Double
    let gpuFrameTimeMs_max: Double
    /// Fallback-Host-Messung pro Frame (relevant auf virtualisierten CI-Simulatoren mit gpuStartTime == 0).
    let wallFrameTimeMs_p50: Double
    let wallFrameTimeMs_p95: Double
    let peakPlaybackFootprintMB: Double
}

final class CinemaProofRecorder {
    private let stage: CinemaMetalStage

    init(stage: CinemaMetalStage) {
        self.stage = stage
    }

    func record(
        timeline: CinemaTimeline,
        fps: Int = 60,
        outputMP4: URL,
        keyframeStripPNG: URL,
        keyframeSeconds: [Double] = [2.0, 6.0, 9.5, 11.0, 16.0, 17.5, 20.0, 22.0]
    ) async throws -> CinemaRenderReport {
        try? FileManager.default.removeItem(at: outputMP4)

        let writer = try AVAssetWriter(outputURL: outputMP4, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: stage.width,
            AVVideoHeightKey: stage.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 14_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: stage.width,
            kCVPixelBufferHeightKey as String: stage.height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: pixelAttrs)
        writer.add(input)

        guard writer.startWriting() else {
            throw CinemaRecorderError.writerStartFailed(writer.error)
        }
        writer.startSession(atSourceTime: .zero)

        var texCacheOpt: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, stage.device, nil, &texCacheOpt)
        guard let texCache = texCacheOpt, let pool = adaptor.pixelBufferPool else {
            throw PhotoSpatializerError.pixelBufferCreationFailed
        }

        let totalFrames = Int((timeline.duration * Double(fps)).rounded())
        let keyFrameIndices = Set(keyframeSeconds.map { Int(($0 * Double(fps)).rounded()) })
        var capturedKeyFrames: [(Int, CGImage)] = []
        var gpuTimesMs: [Double] = []
        var wallFrameTimesMs: [Double] = []
        gpuTimesMs.reserveCapacity(totalFrames)
        wallFrameTimesMs.reserveCapacity(totalFrames)

        var peakMB = CinemaMemoryProbe.physicalFootprintMB()
        let wallStart = CFAbsoluteTimeGetCurrent()

        for idx in 0..<totalFrames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            let frameWallStart = CFAbsoluteTimeGetCurrent()
            let gpuMs = try autoreleasepool { () -> Double in
                var pbOpt: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOpt) == kCVReturnSuccess,
                      let pb = pbOpt
                else { throw PhotoSpatializerError.pixelBufferCreationFailed }

                var cvTexOpt: CVMetalTexture?
                CVMetalTextureCacheCreateTextureFromImage(
                    kCFAllocatorDefault, texCache, pb, nil, .bgra8Unorm, stage.width, stage.height, 0, &cvTexOpt
                )
                guard let cvTex = cvTexOpt, let metalTex = CVMetalTextureGetTexture(cvTex) else {
                    throw PhotoSpatializerError.textureCreationFailed
                }

                let t = Double(idx) / Double(fps)
                let frame = timeline.frame(at: t)
                let ms = try stage.render(frame: frame, frameIndex: idx, into: metalTex)

                if keyFrameIndices.contains(idx), let img = Self.snapshotCGImage(from: pb) {
                    capturedKeyFrames.append((idx, img))
                }

                let pts = CMTime(value: Int64(idx), timescale: CMTimeScale(fps))
                guard adaptor.append(pb, withPresentationTime: pts) else {
                    throw CinemaRecorderError.frameAppendFailed(idx, writer.error)
                }
                return ms
            }
            let frameWallMs = (CFAbsoluteTimeGetCurrent() - frameWallStart) * 1000.0
            gpuTimesMs.append(gpuMs)
            wallFrameTimesMs.append(frameWallMs)

            if idx % 30 == 29 {
                CVMetalTextureCacheFlush(texCache, 0)
            }
            if idx % 60 == 0 {
                peakMB = max(peakMB, CinemaMemoryProbe.physicalFootprintMB())
            }
        }

        input.markAsFinished()
        await writer.finishWriting()
        CVMetalTextureCacheFlush(texCache, 0)

        guard writer.status == .completed else {
            throw CinemaRecorderError.writerFinishFailed(writer.status, writer.error)
        }
        let wallSec = CFAbsoluteTimeGetCurrent() - wallStart

        try Self.writeKeyframeStrip(capturedKeyFrames.sorted { $0.0 < $1.0 }.map(\.1), to: keyframeStripPNG)

        func percentile(_ values: [Double], _ p: Double) -> Double {
            guard !values.isEmpty else { return 0 }
            let sorted = values.sorted()
            let i = min(sorted.count - 1, Int(Double(sorted.count - 1) * p))
            return (sorted[i] * 100).rounded() / 100
        }

        return CinemaRenderReport(
            width: stage.width,
            height: stage.height,
            fps: fps,
            totalFrames: totalFrames,
            wallClockRenderSeconds: (wallSec * 100).rounded() / 100,
            gpuFrameTimeMs_p50: percentile(gpuTimesMs, 0.50),
            gpuFrameTimeMs_p95: percentile(gpuTimesMs, 0.95),
            gpuFrameTimeMs_p99: percentile(gpuTimesMs, 0.99),
            gpuFrameTimeMs_max: percentile(gpuTimesMs, 1.00),
            wallFrameTimeMs_p50: percentile(wallFrameTimesMs, 0.50),
            wallFrameTimeMs_p95: percentile(wallFrameTimesMs, 0.95),
            peakPlaybackFootprintMB: (peakMB * 10).rounded() / 10
        )
    }

    private static func snapshotCGImage(from pb: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), bpr = CVPixelBufferGetBytesPerRow(pb)
        let data = Data(bytes: base, count: h * bpr)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        return CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bpr,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info,
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    private static func writeKeyframeStrip(_ images: [CGImage], to url: URL) throws {
        guard !images.isEmpty else { return }
        let cols = 4, rows = max(1, (images.count + cols - 1) / cols)
        let tileW = 270, tileH = 480, pad = 10
        let W = cols * tileW + (cols + 1) * pad
        let H = rows * tileH + (rows + 1) * pad

        guard let ctx = CGContext(
            data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        ctx.setFillColor(CGColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

        for (i, img) in images.enumerated() {
            let col = i % cols
            let row = i / cols
            let x = pad + col * (tileW + pad)
            let y = H - pad - (row + 1) * tileH - row * pad
            ctx.draw(img, in: CGRect(x: x, y: y, width: tileW, height: tileH))
        }

        if let out = ctx.makeImage(),
           let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, out, nil)
            CGImageDestinationFinalize(dest)
        }
    }
}
