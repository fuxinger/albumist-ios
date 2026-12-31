import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Photos taken apart for the depth effect (`FilmCutout`), on drawn ones whose sky and buildings are known to the point.
@Suite("Trip film: a photo's subject comes away from the sky, or the photo stays as it is")
struct FilmCutoutTests {
    /// A drawn photo: a sky, darker above, and in front of it two towers and a roof between them.
    struct Scene {
        var width = 600
        var height = 900
        var sky = SIMD3<Float>(0.36, 0.56, 0.86)
        var house = SIMD3<Float>(0.62, 0.48, 0.38)
        var noise: Float = 0
        var cloud = false
        /// Where the towers and the roof begin, in shares of the height, and how wide a tower is.
        var tower = 0.28, roof = 0.5, wide = 0.16
        var towers = [0.3, 0.7]
        /// Nothing but a wall.
        var walled = false
        /// Glowing clouds all over the sky.
        var glow: Float = 0

        func isHouse(_ x: Double, _ y: Double) -> Bool {
            walled || y > roof || towers.contains { abs(x - $0) < wide / 2 && y > tower + abs(x - $0) * 0.5 }
        }

        func pixels(_ longest: Int) -> FilmPixels {
            let w = width * longest / max(width, height), h = height * longest / max(width, height)
            var bytes = [UInt8](repeating: 255, count: w * h * 4), seed: UInt64 = 7
            for v in 0..<h {
                for u in 0..<w {
                    let x = (Double(u) + 0.5) / Double(w), y = (Double(v) + 0.5) / Double(h)
                    seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    let grain = noise * (Float(seed >> 40) / Float(1 << 24) - 0.5)
                    let brick: Float = (Int(x * 60) + Int(y * 90)).isMultiple(of: 2) ? 0.05 : -0.05
                    var color = isHouse(x, y) ? house + brick : sky + SIMD3(0.18, 0.14, 0.05) * Float(y)
                    if !isHouse(x, y) {
                        if cloud, hypot((x - 0.5) / 0.1, (y - 0.1) / 0.03) < 1 { color = SIMD3(0.95, 0.96, 0.98) }
                        color += SIMD3(1, 0.4, -0.3) * glow * Float(sin(x * 9 + y * 31) * sin(y * 23 - x * 5))
                    }
                    let c = ((color + grain) * 255 + 0.5).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255)), at = (v * w + u) * 4
                    (bytes[at], bytes[at + 1], bytes[at + 2]) = (UInt8(c.x), UInt8(c.y), UInt8(c.z))
                }
            }
            return FilmPixels(width: w, height: h, bytes: bytes) ?? .init(width: 1, height: 1, bytes: [0, 0, 0, 255])!
        }

        func cutout(judged: Bool = true) -> FilmCutout? { FilmCutout(photo: pixels(480), small: pixels(FilmCutout.smallSide), judged: judged) }
    }

    /// How far a colour of one of the layers lies from what was drawn, 0 to 255, over its channels.
    static func off(_ bytes: [UInt8], _ other: [UInt8], at index: Int) -> Int {
        (0..<3).map { abs(Int(bytes[index * 4 + $0]) - Int(other[index * 4 + $0])) }.max() ?? 0
    }

    @Test("The subject is whole and alone to its edge, and behind it the sky goes on", arguments: [
        Scene(), Scene(noise: 0.04), Scene(cloud: true), Scene(width: 900, height: 600), Scene(sky: [0.75, 0.8, 0.86], house: [0.25, 0.3, 0.2]),
    ])
    func takesApart(scene: Scene) throws {
        let cut = try #require(scene.cutout()), photo = scene.pixels(480)
        #expect(cut.quality.carries && (cut.width, cut.height) == (photo.width, photo.height))
        var wrong = 0, seams = 0, sky = 0, inside = 0
        for v in 0..<cut.height {
            for u in 0..<cut.width {
                let x = (Double(u) + 0.5) / Double(cut.width), y = (Double(v) + 0.5) / Double(cut.height), index = v * cut.width + u
                let near = 4.0 / Double(cut.height)
                let around = [(0, 0), (-near, 0), (near, 0), (0, -near), (0, near)].map { scene.isHouse(x + $0.0, y + $0.1) }
                let opacity = Int(cut.subject[index * 4 + 3])
                if around.allSatisfy({ $0 }) {
                    inside += 1
                    if opacity < 250 || Self.off(cut.subject, photo.bytes, at: index) > 3 { wrong += 1 }
                    // Behind the subject the sky's own colour, never a rest of the subject.
                    let color = scene.sky + SIMD3(0.18, 0.14, 0.05) * Float(y) * 0.5
                    let there = SIMD3(Float(cut.ground[index * 4]), Float(cut.ground[index * 4 + 1]), Float(cut.ground[index * 4 + 2])) / 255
                    if y < scene.roof, there.off(color) > 0.16 { seams += 1 }
                } else if !around.contains(true) {
                    sky += 1
                    if opacity > 5 { wrong += 1 }
                }
            }
        }
        #expect(Double(wrong) < 0.004 * Double(inside + sky), "\(wrong) of \(inside + sky) points in the wrong layer")
        #expect(Double(seams) < 0.01 * Double(inside), "\(seams) of \(inside) points without sky behind")
    }

    @Test("Laid on each other the two layers are the photo again")
    func addsUp() throws {
        let scene = Scene(cloud: true), cut = try #require(scene.cutout()), photo = scene.pixels(480)
        var far = 0
        for index in 0..<(cut.width * cut.height) {
            let left = 255 - Int(cut.subject[index * 4 + 3])
            let both = (0..<3).map { Int(cut.subject[index * 4 + $0]) + Int(cut.ground[index * 4 + $0]) * left / 255 }
            if (0..<3).contains(where: { abs(both[$0] - Int(photo.bytes[index * 4 + $0])) > 24 }) { far += 1 }
        }
        #expect(Double(far) < 0.004 * Double(cut.width * cut.height), "\(far) points differ")
    }

    @Test("A photo without a calm sky, or without anything clear in front of it, stays as it is")
    func staysWhole() {
        #expect(Scene(walled: true).cutout() == nil, "no sky at all")
        #expect(Scene(glow: 0.35).cutout() == nil, "a glowing evening sky")
        // Fog: the towers have nearly the sky's colour.
        #expect(Scene(sky: [0.7, 0.7, 0.72], house: [0.78, 0.78, 0.8]).cutout() == nil, "fog")
        #expect(Scene(tower: 0.02, roof: 0.06).cutout() == nil, "a strip of sky")
        #expect(Scene(tower: 0.86, roof: 0.9).cutout() == nil, "nearly only sky")
    }

    /// Z834: a strip flatter than 256 to 1 has one row of points in its small picture, and the app ended there.
    @Test("A photo as flat as a line stays as it is", arguments: [(384, 1), (1, 384), (384, 2), (2, 384), (1, 1)])
    func flatAsALine(width: Int, height: Int) throws {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for index in 0..<(width * height) where index < width * height / 2 { (bytes[index * 4], bytes[index * 4 + 1], bytes[index * 4 + 2]) = (92, 143, 219) }
        let line = try #require(FilmPixels(width: width, height: height, bytes: bytes))
        // Two points across it is a photo like any other.
        let cut = FilmCutout(photo: line, small: line, judged: false)
        #expect(min(width, height) > 1 || cut == nil)
    }

    @Test("It knows where the subject begins, how much of a box it fills, and how light the sky is")
    func measures() throws {
        let cut = try #require(Scene().cutout())
        #expect(abs(cut.skyline(0.3) - 0.28) < 0.02 && abs(cut.skyline(0.5) - 0.5) < 0.02 && abs(cut.skyline(0.05) - 0.5) < 0.02)
        #expect(cut.covered(x: 0.4...0.6, y: 0...0.45) == 0 && cut.covered(x: 0.1...0.9, y: 0.55...0.9) == 1)
        #expect(abs(cut.covered(x: 0.26...0.34, y: 0.4...0.45) - 1) < 0.01)
        #expect(cut.covered(x: -0.5 ... -0.2, y: 0...1) == 0, "beside the photo there is nothing")
        let above = try #require(cut.skyLight(0...0.1)), below = try #require(cut.skyLight(0.35...0.45))
        #expect(above > 0.2 && above < below && below < 0.6 && cut.skyLight(0.7...0.9) == nil)
        let shadow = try #require(cut.shadow(0.4))
        #expect(shadow.bytes.count == shadow.width * shadow.height * 4 && (100...103).contains(shadow.bytes[shadow.bytes.count - 1]) && shadow.bytes[3] == 0)
    }
}
