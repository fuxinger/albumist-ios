#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import Testing
import Vision
import AlbumistMap

/// What Apple's prints tell of real pictures, on the Mac itself: the iPhone simulator's Vision gives every picture the same print (Z543).
/// The photos are the film proof's (Wikimedia Commons, free to use, `FilmProof/FOTOS.md`). The log has numbers only.
@Suite("Photo print: Apple's Vision on the Mac")
struct PhotoPrintVisionTests {
    private static let motifs = ["montepulciano", "san-quirico", "siena", "florenz-ponte-vecchio", "kopenhagen", "paris"]
    /// Three tries of each motif: the share of the picture's left and of its upper edge that the hand moved out of it.
    private static let tries = [CGPoint.zero, CGPoint(x: 0.03, y: 0), CGPoint(x: 0, y: 0.05)]

    private struct Made {
        var motif: String, vision: FeaturePrintObservation, own: PhotoPrint
    }

    @Test("Three tries of one motif are the same photo, two motifs never", .timeLimit(.minutes(5)))
    func triesAndMotifs() async throws {
        let request = GenerateImageFeaturePrintRequest(.revision2)
        var made: [Made] = []
        for motif in Self.motifs {
            let photo = try Self.photo(motif)
            for away in Self.tries {
                let part = CGRect(x: Double(photo.width) * away.x, y: Double(photo.height) * away.y,
                                  width: Double(photo.width) * (1 - away.x), height: Double(photo.height) * (1 - away.y))
                let vision = try await request.perform(on: #require(photo.cropping(to: part)), orientation: .up)
                made.append(Made(motif: motif, vision: vision, own: try #require(PhotoPrint(vision.data), "\(vision.data.count) bytes")))
            }
        }
        for (index, a) in made.enumerated() {
            for b in made.dropFirst(index + 1) {
                let far = a.own.distance(to: b.own), apples = try a.vision.distance(to: b.vision)
                print("A180_APART \(a.motif) \(b.motif) \(far) by Vision \(apples)")
                #expect((far <= AlikePhotos.distance) == (a.motif == b.motif), "\(a.motif) and \(b.motif): \(far)")
            }
        }
    }

    private static func photo(_ name: String) throws -> CGImage {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("App/AlbumistTests/FilmProof/\(name).jpg")
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil), "\(name).jpg could not be read")
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
}
#endif
