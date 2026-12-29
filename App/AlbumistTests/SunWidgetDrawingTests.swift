#if ALBUMIST_OWNER
import AlbumistMap
import AlbumistSunWidget
import Foundation
import Testing
import UIKit
@testable import Albumist

/// The sun widget's pictures as Apple's system writes them (A254, E30-203): how they are worked out is tested on Linux (`SunWidgetSceneryTests`), but
/// the photo is read and every layer is written by the iPhone.
///
/// Breaks they catch: a landscape or the moon missing in the app, so that the small widget stays without a picture; a sun with a black square
/// around it, because its layer lost its transparency; a picture written with the wrong side up; files a widget cannot open.
struct SunWidgetDrawingTests {
    private struct Pixels {
        let width: Int, height: Int
        private let bytes: [UInt8]

        init?(_ file: URL) {
            guard let image = UIImage(contentsOfFile: file.path)?.cgImage, let colors = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            (width, height) = (image.width, image.height)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            bytes.withUnsafeMutableBytes { buffer in
                CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: colors,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                    .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            self.bytes = bytes
        }

        /// How opaque and how bright a place is, 0 to 255; places from the upper left corner, in shares.
        func opaque(_ x: Double, _ y: Double) -> Int { Int(bytes[at(x, y) + 3]) }
        func bright(_ x: Double, _ y: Double) -> Int { (0..<3).reduce(0) { $0 + Int(bytes[at(x, y) + $1]) } / 3 }
        private func at(_ x: Double, _ y: Double) -> Int { (min(Int(y * Double(height)), height - 1) * width + min(Int(x * Double(width)), width - 1)) * 4 }
    }

    @Test(arguments: SunWidgetDrawing.landscapes) func aLandscapeOfTheAppBecomesTheTenPicturesOfADay(landscape: String) async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "albumist-sun-\(UUID().uuidString)"), folder = SunWidgetFolder(place)
        defer { try? FileManager.default.removeItem(at: place) }
        let drawing = try #require(SunWidgetDrawing(folder: folder, scale: 1), "the moon's surface is in the app")
        // A full moon: 24 December 2026, by the almanac.
        let outcome = await drawing.make(.landscape(landscape), .small, night: Date(timeIntervalSince1970: 1_798_070_000), trip: nil)
        guard case .made(let scene) = outcome else {
            Issue.record("\(landscape): \(outcome)")
            return
        }
        #expect(scene.source == landscape && scene.pictures.count == SunWidgetPlan.allPictures)
        for (number, picture) in scene.pictures.enumerated() {
            let back = try #require(Pixels(folder.file("back", of: number, in: scene.name)), "\(number): the photo")
            #expect(back.width == 164 && back.height == 164)
            #expect(back.opaque(0.5, 0.5) == 255 && back.opaque(0.02, 0.98) == 255, "\(number): nothing shows through the photo")
            let sun = try #require(Pixels(folder.file("sun", of: number, in: scene.name)), "\(number): the sun")
            // The sun stands in the middle of its layer, or nearer to an edge where the widget ends.
            let x = (picture.x - picture.sun.x) / picture.sun.width, y = (picture.y - picture.sun.y) / picture.sun.height
            #expect(sun.opaque(x, y) > 250, "\(number): the sun is there")
            #expect(sun.opaque(0.005, 0.005) < 60, "\(number): and has no square around it")
            // By day the sky at the top is lighter than the land at the foot; upside down it would be darker.
            if number == 4 { #expect(back.bright(0.05, 0.05) > back.bright(0.5, 0.97), "the right side up") }
            #expect((Pixels(folder.file("ink", of: number, in: scene.name)) != nil) == picture.isNight, "\(number): only the moon has ink")
        }
    }
}
#endif
