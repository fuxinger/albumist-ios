#if ALBUMIST_OWNER
import CoreVideo
import Foundation
import Synchronization
import UIKit
import Vision
import AlbumistCore
import AlbumistMap

/// What stands in front in a photo of the new start page, so the thread can go behind it (A299): Apple's own cut of people and things, or all that
/// stands under a clear sky. All of it is worked out on this iPhone from the photo's points, and nothing is kept.
enum VoyagePhotoFront {
    struct Found: Sendable {
        /// nil: nothing stands in front. A simulator knows only the sky.
        var front: VoyageFront.Full?
        /// Whole persons, also from behind, in shares of the photo.
        var people: [CGRect] = []
    }

    /// Vision holds the thread it is asked on.
    private static let looking = OwnQueue(label: "app.albumist.voyage.front")
    /// The kept numbers of its work, for the report.
    static let paceKey = "voyage.frontPace"
    private static let pace = Mutex(Pace())

    /// nil: the caller went away before its turn.
    static func found(in photo: CGImage) async -> Found? {
        await looking.run {
            let clock = ContinuousClock(), start = clock.now, found = look(at: photo)
            let line = pace.withLock { $0.adds((clock.now - start) / .milliseconds(1), found.front != nil) }
            UserDefaults.standard.set(line, forKey: paceKey)
            return found
        }
    }

    /// Where there is most to see from left to right, for a part of the photo this wide (in shares of it); nil: nowhere more than in the middle.
    static func middle(of photo: UIImage, wide: Double) async -> Double? {
        await looking.run { () -> Double? in
            guard photo.imageOrientation == .up, let points = photo.cgImage else { return nil }
            let asked = VNGenerateAttentionBasedSaliencyImageRequest()
            try? VNImageRequestHandler(cgImage: points, orientation: .up, options: [:]).perform([asked])
            return asked.results?.first.flatMap { picture(of: $0.pixelBuffer) }.flatMap { VoyageFound.middle(of: $0, wide: wide) }
        } ?? nil
    }

    nonisolated private static func look(at photo: CGImage) -> Found {
        let handler = VNImageRequestHandler(cgImage: photo, orientation: .up, options: [:])
        let subjects = VNGenerateForegroundInstanceMaskRequest(), people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = false
        // Each by itself: one that fails takes nothing from the other.
        try? handler.perform([people])
        try? handler.perform([subjects])
        var found = Found()
        for person in people.results ?? [] where person.confidence > 0.5 {
            let box = person.boundingBox
            found.people.append(CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
        }
        if let subject = subjects.results?.first, !subject.allInstances.isEmpty,
           let mask = try? subject.generateScaledMaskForImage(forInstances: subject.allInstances, from: handler) {
            found.front = picture(of: mask)
        }
        // No single thing stands in front: then everything under a clear sky does, as the film already cuts it (`FilmCutout.Quality.carries`).
        if found.front == nil, let cutout = FilmCutoutPictures.cutout(UIImage(cgImage: photo)) {
            let part = stride(from: 3, to: cutout.subject.count, by: 4).map { cutout.subject[$0] }
            let full = VoyageFront.Full(columns: cutout.width, rows: cutout.height, part: part, isGround: true)
            found.front = full.closed(over: max(cutout.width / 120, 2))
        }
        return found
    }

    /// Vision's mask, a number from 0 to 1 for each point, as bytes.
    nonisolated private static func picture(of mask: CVPixelBuffer) -> VoyageFront.Full? {
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float,
              CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let columns = CVPixelBufferGetWidth(mask), rows = CVPixelBufferGetHeight(mask), wide = CVPixelBufferGetBytesPerRow(mask)
        guard columns > 1, rows > 1 else { return nil }
        let part = [UInt8](unsafeUninitializedCapacity: columns * rows) { bytes, count in
            for row in 0..<rows {
                let line = (base + row * wide).assumingMemoryBound(to: Float.self)
                for column in 0..<columns { bytes[row * columns + column] = UInt8(min(max(line[column], 0), 1) * 255) }
            }
            count = columns * rows
        }
        return VoyageFront.Full(columns: columns, rows: rows, part: part)
    }

    private struct Pace {
        var count = 0
        var fronts = 0
        var sum = 0.0
        var longest = 0.0

        mutating func adds(_ milliseconds: Double, _ hasFront: Bool) -> String {
            count += 1
            fronts += hasFront ? 1 : 0
            sum += milliseconds
            longest = max(longest, milliseconds)
            return "\(count) photos, \(fronts) with something in front, \(Int(sum / Double(count))) ms each, longest \(Int(longest)) ms"
        }
    }
}
#endif
