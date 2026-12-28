import CoreGraphics
import QuartzCore
import Testing
import UIKit
@testable import Albumist

/// What lies in the album as the film's last map (`TravelBookStill`): in two recordings of 23.12.2026 it was black.
@MainActor
@Suite("Trip film: the last map lies in the album as the screen shows it")
struct TravelBookStillTests {
    private static let size = CGSize(width: 40, height: 80)

    private static func plain(_ colour: UIColor) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (2, true)
        return try #require(UIGraphicsImageRenderer(size: size, format: format).image { drawing in
            colour.setFill()
            drawing.fill(CGRect(origin: .zero, size: size))
        }.cgImage)
    }

    @Test("Apple's still stays under the places' marks, the sky and the dots")
    func keepsTheStill() throws {
        let mark = CALayer(), sky = FilmAtmosphereView(frame: CGRect(origin: .zero, size: Self.size))
        mark.bounds = CGRect(x: 0, y: 0, width: 10, height: 10)
        mark.backgroundColor = UIColor.red.cgColor
        let picture = try #require(TravelBookStill.whole(try Self.plain(.green), size: Self.size, marks: [(mark, CGRect(x: 15, y: 35, width: 10, height: 10))],
                                                         sky: sky.layer, dots: [(CGPoint(x: 8, y: 8), .blue)]))
        #expect(picture.width == 80 && picture.height == 160)
        #expect(TravelBookStill.isBlack(picture) == false)
        let points = try #require(FilmSoftPicture.points(picture, width: 40, height: 80))
        func colour(_ x: Int, _ y: Int) -> [Bool] { (0..<3).map { points[(y * 40 + x) * 4 + $0] > 128 } }
        #expect(colour(36, 70) == [false, true, false] && colour(20, 40) == [true, false, false] && colour(8, 8) == [false, false, true])
    }

    @Test("A black still is told from one with colours")
    func tellsBlack() throws {
        #expect(TravelBookStill.isBlack(try Self.plain(.black)) == true)
        #expect(TravelBookStill.isBlack(try Self.plain(.brown)) == false)
    }
}
