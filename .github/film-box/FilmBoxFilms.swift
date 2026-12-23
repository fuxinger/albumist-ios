import AVFoundation
import UIKit
import AlbumistCore
import AlbumistMap

/// Small videos made of the sample photos, so the recording shows how the album plays one: the camera goes slowly across the photo. One of
/// them lies on its side as an iPhone writes an upright video, with the turn beside it.
@MainActor
enum FilmBoxFilms {
    static func make() async -> [AssetID: URL] {
        var made: [AssetID: URL] = [:]
        for (name, isTurned) in [("lissabon-tram", true), ("kopenhagen", false), ("montepulciano", false), ("siena-dom", true)] {
            guard let photo = FilmProofTests.photo(named: name), let picture = upright(photo) else { continue }
            let file = FileManager.default.temporaryDirectory.appending(path: "\(name).mov")
            do {
                try await write(picture, to: file, isTurned: isTurned)
                made[AssetID(name)] = file
            } catch {
                FilmBoxChecks.failures.append("film \(name): \(error)")
            }
        }
        return made
    }

    private static func upright(_ photo: UIImage) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: photo.size, format: format).image { _ in photo.draw(at: .zero) }.cgImage
    }

    private static func write(_ picture: CGImage, to file: URL, isTurned: Bool) async throws {
        try? FileManager.default.removeItem(at: file)
        let isWide = picture.width > picture.height, long = 960, short = 720
        // As seen, and as it lies in the file.
        let seen = isWide ? (long, short) : (short, long), lies = isTurned ? (seen.1, seen.0) : seen
        let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: lies.0,
                                                                           AVVideoHeightKey: lies.1])
        if isTurned { input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: CGFloat(seen.0), ty: 0) }
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: lies.0,
            kCVPixelBufferHeightKey as String: lies.1,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? FilmBoxMissing(line: #line) }
        writer.startSession(atSourceTime: .zero)
        for number in 0..<150 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard let pool = adaptor.pixelBufferPool else { throw FilmBoxMissing(line: #line) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw FilmBoxMissing(line: #line) }
            draw(Scene(picture: picture, seen: seen, lies: lies, isTurned: isTurned), at: Double(number) / 149, into: buffer)
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(number), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? FilmBoxMissing(line: #line) }
    }

    /// The photo a video shows, its size as seen and as it lies in the file.
    private struct Scene {
        let picture: CGImage
        let seen: (Int, Int)
        let lies: (Int, Int)
        let isTurned: Bool
    }

    private static func draw(_ scene: Scene, at share: Double, into buffer: CVPixelBuffer) {
        let picture = scene.picture, seen = scene.seen, lies = scene.lies
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let space = CGColorSpace(name: CGColorSpace.itur_709),
              let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: lies.0, height: lies.1, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                      bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else { return }
        if scene.isTurned {
            // The turn beside the film sets it upright again: here it lies on its side.
            context.translateBy(x: 0, y: CGFloat(lies.1))
            context.rotate(by: -.pi / 2)
            context.translateBy(x: CGFloat(lies.1) - CGFloat(seen.0), y: 0)
        }
        let wide = Double(seen.0), tall = Double(seen.1), fits = max(wide / Double(picture.width), tall / Double(picture.height)) * 1.25
        let size = CGSize(width: Double(picture.width) * fits, height: Double(picture.height) * fits)
        context.draw(picture, in: CGRect(x: (wide - size.width) * share, y: (tall - size.height) / 2, width: size.width, height: size.height))
    }
}
