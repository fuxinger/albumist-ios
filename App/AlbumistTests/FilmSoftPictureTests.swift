import CoreGraphics
import UIKit
import XCTest
@testable import Albumist
import AlbumistMap

/// Core Graphics blends the film's own layers over Apple's pictures of the ground just as `FilmGroundVeil` and `FilmGroundTone`
/// work it out (their Linux tests), and reads the pictures row by row from the top.
final class FilmSoftPictureTests: XCTestCase {
    /// A picture of two halves, the upper one of one colour, the lower one of another.
    private func picture(upper: UIColor, lower: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: 80, height: 80), format: format).image { context in
            upper.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 80, height: 40))
            lower.setFill()
            context.fill(CGRect(x: 0, y: 40, width: 80, height: 40))
        }
    }

    private func color(_ red: Double, _ green: Double, _ blue: Double) -> UIColor {
        UIColor(red: CGFloat(red / 255), green: CGFloat(green / 255), blue: CGFloat(blue / 255), alpha: 1)
    }

    /// The point in the middle of the row `y` is red, green and blue as `color` says, 0 ... 255.
    private func expect(_ image: CGImage?, y: Int, _ color: [Double], line: UInt = #line) throws {
        let image = try XCTUnwrap(image, line: line), points = try XCTUnwrap(FilmSoftPicture.points(image, width: 80, height: 80), line: line)
        for part in 0..<3 { XCTAssertEqual(Double(points[(y * 80 + 40) * 4 + part]), color[part], accuracy: 2.5, "\(part)", line: line) }
    }

    func testLayersBlendAsWorkedOut() async throws {
        let taken = picture(upper: color(120, 100, 80), lower: color(60, 90, 200))
        try expect(taken.cgImage, y: 20, [120, 100, 80])
        try expect(taken.cgImage, y: 60, [60, 90, 200])
        // The upper half is burnt, all of it is dodged in blue.
        let layer = FilmGroundVeil.Layer(columns: 1, rows: 2, values: [204, 230, 255, 255, 255, 255, 255, 255])
        let look = FilmGroundLook(burn: layer, dodge: SIMD3(0, 0, 0.2)), data = try XCTUnwrap(taken.pngData())
        let unpacked = await FilmSoftPicture.unpacked(data, foot: 0, looks: [.none, look])
        let images = try XCTUnwrap(unpacked)
        XCTAssertEqual(images.count, 2)
        // As it is, whatever was blended into the other one.
        try expect(images.first, y: 18, [120, 100, 80])
        try expect(images.first, y: 62, [60, 90, 200])
        // 1 - (1 - colour) / burn, then colour / (1 - dodge).
        try expect(images.last, y: 18, [86.25, 83.2, 100])
        try expect(images.last, y: 62, [60, 90, 250])
    }

    func testAPictureThatCannotBeReadIsNone() async {
        let unpacked = await FilmSoftPicture.unpacked(Data([1, 2, 3]), foot: 0, looks: [.none])
        XCTAssertNil(unpacked)
    }
}
