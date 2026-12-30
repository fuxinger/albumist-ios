import CoreGraphics
import Metal
import QuartzCore
import Testing
import UIKit
import AlbumistMap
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

    /// What lies on the chip: eight bits a colour, blue first.
    private static func bytes(_ texture: any MTLTexture) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
        texture.getBytes(&bytes, bytesPerRow: texture.width * 4, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        return bytes
    }

    private static func press() throws -> TravelBookPress {
        let device = try #require(MTLCreateSystemDefaultDevice())
        return TravelBookPress(device: device, queue: try #require(device.makeCommandQueue()))
    }

    /// A place's mark with a photo that stands out of its own frame, as on its stem.
    private static func mark() -> CALayer {
        let mark = CALayer(), photo = CALayer()
        mark.bounds = CGRect(x: 0, y: 0, width: 6, height: 6)
        photo.frame = CGRect(x: -2, y: -14, width: 10, height: 10)
        photo.backgroundColor = UIColor.red.cgColor
        (mark.shadowOpacity, mark.shadowRadius, mark.shadowOffset) = (0.4, 3, CGSize(width: 0, height: 1))
        mark.addSublayer(photo)
        return mark
    }

    @Test("Drawn ahead with the marks coming last, the picture is the one drawn at once: ground, marks, sky and dots, upright")
    func aheadIsTheSame() async throws {
        let press = try Self.press()
        let dots = TravelBookStill.dots([CGPoint(x: 8, y: 8)], tint: .blue)
        let picture = TravelBookStill.Picture(ground: try Self.plain(.green), size: Self.size, sky: [], dots: dots)
        let marks = [TravelBookStill.Mark(layer: Self.mark(), place: CGRect(x: 17, y: 50, width: 6, height: 6)),
                     TravelBookStill.Mark(layer: Self.mark(), place: CGRect(x: 30, y: 28, width: 6, height: 6))]
        #expect(marks[0].reach.contains(CGRect(x: 12, y: 33, width: 16, height: 23)) && marks[0].reach.width < 40)
        let atOnce = try press.draft(picture.width, picture.height) { sheet in picture.draw(in: sheet) { TravelBookStill.draw(marks, in: $0) } }
        let ahead = try #require(await TravelBookPrinter(press: press).last(picture)), empty = Self.bytes(ahead.texture)
        press.again(ahead, marks.map { picture.place($0.reach) }) { sheet in picture.draw(in: sheet) { TravelBookStill.draw(marks, in: $0) } }
        let one = Self.bytes(atOnce.texture), other = Self.bytes(ahead.texture)
        #expect(one.count == 80 * 160 * 4 && one != empty)
        #expect(zip(one, other).allSatisfy { abs(Int($0) - Int($1)) <= 2 })
        func colour(_ x: Int, _ y: Int) -> [Bool] { [2, 1, 0].map { other[(y * 2 * 80 + x * 2) * 4 + $0] > 128 } }
        #expect(colour(36, 70) == [false, true, false] && colour(20, 41) == [true, false, false] && colour(8, 8) == [false, false, true])
        #expect(TravelBookStill.isBlack(try #require(ahead.picture)) == false)
    }

    /// The album draws the sky by its numbers, off the main thread; the screen has it from Core Animation.
    @Test("The sky drawn by its numbers is the one its layers show")
    func skyIsTheSame() throws {
        let sky = FilmAtmosphereView(frame: CGRect(origin: .zero, size: Self.size)), press = try Self.press()
        sky.layoutIfNeeded()
        let solar = FilmSolar(elevation: 1, azimuth: 250)
        sky.update(solar: FilmSolarFrame(solar: solar, relativeAzimuth: 40, horizonWeight: 1), isLightMap: false, constellationDim: 0, safeBottom: 6)
        #expect(sky.glows.count == 3 && sky.glows.allSatisfy { $0.colours.count == $0.stops.count && $0.colours.count > 2 })
        let shown = try press.draft(80, 160) { sheet in
            sheet.scaleBy(x: 2, y: 2)
            sky.layer.render(in: sheet)
        }
        let numbers = try press.draft(80, 160) { sheet in
            sheet.scaleBy(x: 2, y: 2)
            for glow in sky.glows { glow.draw(in: sheet) }
        }
        let one = Self.bytes(shown.texture), other = Self.bytes(numbers.texture)
        let farthest = zip(one, other).map { abs(Int($0) - Int($1)) }.max() ?? 255
        print("FILM_SKY farthest \(farthest) brightest \(one.max() ?? 0)")
        #expect((one.max() ?? 0) > 20 && farthest <= 3, "\(farthest) of 255 apart")
    }

    @Test("A black still is told from one with colours")
    func tellsBlack() throws {
        #expect(TravelBookStill.isBlack(try Self.plain(.black)) == true)
        #expect(TravelBookStill.isBlack(try Self.plain(.brown)) == false)
    }
}
