import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The veil over parts of Apple's map (`FilmGroundVeil`). Until 22.12.2026 no test looked at the ground's colours within one
/// picture: Fuchs found the pale parts and the hard border beside them in the recording.
@Suite("Trip film: no pale veil over the ground, and no border beside it")
struct FilmGroundVeilTests {
    static let width = 402, height = 874
    typealias Color = SIMD3<Double>

    /// Fields, hedges and woods as from 25 km: patches of one colour each, dark lines between them, and grain.
    static func fields(_ x: Int, _ y: Int, base: Color = Color(104, 100, 74)) -> Color {
        if x % 14 == 0 || y % 11 == 0 { return Color(52, 58, 48) + 3 * noise(x, y) }
        return base + 26 * noise(x / 14, y / 11) + 5 * noise(x, y)
    }

    static func noise(_ a: Int, _ b: Int) -> Double {
        var hash = UInt64(truncatingIfNeeded: a &* 73_856_093 ^ b &* 19_349_663) &* 0x9E37_79B9_7F4A_7C15
        hash ^= hash >> 29
        return Double(hash % 1_000) / 500 - 1
    }

    /// The same under a veil of `share`: everything lighter, white stays white; and browner, as in another season.
    static func veiled(_ color: Color, share: Double = 0.24, cast: Color = Color(8, 0, 2)) -> Color { 255 - (255 - color - cast) * (1 - share) }

    static func picture(_ color: (Int, Int) -> Color) -> [UInt8] {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let one = color(x, y)
                for part in 0..<3 { bytes[(y * width + x) * 4 + part] = UInt8(min(max(one[part], 0), 255)) }
            }
        }
        return bytes
    }

    static func layer(_ bytes: [UInt8], metres: Double = 15.5) -> FilmGroundVeil.Layer? {
        FilmGroundVeil.layer(over: bytes, width: width, height: height, metres: metres)
    }

    /// The average colour and the black (one of a hundred points is darker) of a part of the picture under `layer`.
    static func look(_ bytes: [UInt8], under layer: FilmGroundVeil.Layer?, x: Range<Int>, y: Range<Int> = 100..<774) -> (mean: Color, black: Double) {
        var sum = Color.zero, dark: [Double] = []
        for row in y {
            for column in x {
                let at = (row * width + column) * 4
                var color = Color(Double(bytes[at]), Double(bytes[at + 1]), Double(bytes[at + 2]))
                if let layer { color = 255 - (255 - color) / layer.burn(x: Double(column) / Double(width), y: Double(row) / Double(height)) }
                sum += color
                dark.append(color.min())
            }
        }
        return (sum / Double(dark.count), dark.sorted()[dark.count / 100])
    }

    @Test("Of a picture that is half veiled both halves look the same, and the border does not move")
    func half() throws {
        let bytes = Self.picture { $0 < 201 ? Self.fields($0, $1) : Self.veiled(Self.fields($0, $1)) }
        let layer = try #require(Self.layer(bytes)), left = 130..<196, right = 206..<272
        let before = (Self.look(bytes, under: nil, x: left), Self.look(bytes, under: nil, x: right))
        #expect(before.1.black - before.0.black > 45 && (before.1.mean - before.0.mean).min() > 30, "\(before)")
        let after = (Self.look(bytes, under: layer, x: left), Self.look(bytes, under: layer, x: right)), apart = after.1.mean - after.0.mean
        #expect(abs(after.1.black - after.0.black) < 9, "\(after)")
        #expect(max(abs(apart.x), abs(apart.y), abs(apart.z)) < 8, "\(apart)")
        // The clear half stays as it is right up to the border, and the pale one is wholly burnt from there on.
        for y in stride(from: 0.2, to: 0.8, by: 0.1) {
            #expect(layer.burn(x: 176.0 / 402, y: y).min() > 0.94, "\(y)")
            #expect(layer.burn(x: 226.0 / 402, y: y).max() < 0.86, "\(y)")
        }
    }

    @Test("What is not veiled stays as it is: clear ground, snow, and nothing is ever burnt more than its limit")
    func leavesAlone() throws {
        #expect(Self.layer(Self.picture { Self.fields($0, $1) }) == nil)
        #expect(Self.layer(Self.picture { Self.fields($0, $1, base: Color(120, 122, 126)) * 0.4 + 150 }) == nil)
        let bright = try #require(Self.layer(Self.picture { x, y in Self.fields(x, y) * 0.3 + Color(120, 116, 110) }))
        let fog = try #require(Self.layer(Self.picture { x, y in Self.veiled(Self.fields(x, y), share: 0.5) }))
        for layer in [bright, fog] { #expect(layer.values.min() ?? 0 >= UInt8(255 * FilmGroundVeil.least)) }
        // Bright ground of one kind gets no patches.
        let burns = stride(from: 0, to: bright.values.count, by: 4).map { bright.values[$0] }
        #expect(Int(burns.max() ?? 0) - Int(burns.min() ?? 0) < 14)
    }

    @Test("Dry ground is not veiled: sand, dry grass, stubble and red earth stay as light as they are, and what is dark in them never turns black",
          arguments: [(Color(200, 165, 120), Color(70, 58, 48)), (Color(172, 152, 104), Color(48, 55, 40)), (Color(168, 150, 108), Color(30, 52, 66)),
                      (Color(178, 108, 72), Color(120, 74, 52))])
    func dry(ground: Color, patch: Color) {
        let bytes = Self.picture { x, y in (Self.noise(x / 24, y / 24) < -0.5 ? patch : ground) + 6 * Self.noise(x, y) }
        for metres in [6, 15.5, 60] {
            let least = Self.layer(bytes, metres: metres)?.values.min() ?? 255
            #expect(least > 247, "\(metres) m a point: \(least)")
        }
    }

    @Test("Beside a pale coast the sea keeps its colour, and the land takes none of it on")
    func coast() throws {
        let sea = Color(16, 44, 74), bytes = Self.picture { x, y in x < 201 ? sea + Double((x &* 7 ^ y &* 13) % 7) : Self.veiled(Self.fields(x, y)) }
        let layer = try #require(Self.layer(bytes))
        #expect(layer.burn(x: 0.3, y: 0.5).min() > 0.97)
        let near = Self.look(bytes, under: layer, x: 226..<260).mean, far = Self.look(bytes, under: layer, x: 340..<390).mean
        #expect(max(abs(near.x - far.x), abs(near.y - far.y), abs(near.z - far.z)) < 6, "\(near) \(far)")
    }

    @Test("The same ground from twice as far away is burnt alike, so no picture lies as a patch in the next one")
    func fromFarther() throws {
        let near = try #require(Self.layer(Self.picture { x, y in x < 100 ? Self.fields(x, y) : Self.veiled(Self.fields(x, y)) }, metres: 8))
        let far = try #require(Self.layer(Self.picture { x, y in x < 150 ? Self.fields(x, y) : Self.veiled(Self.fields(x, y)) }, metres: 16))
        // The middle of the nearer one is the middle of the other one.
        let apart = near.burn(x: 0.75, y: 0.5) - far.burn(x: 0.625, y: 0.5)
        #expect(max(abs(apart.x), abs(apart.y), abs(apart.z)) < 0.05, "\(apart)")
    }

    @Test("The middle value of a tile's neighbours, however many it has")
    func median() {
        let grid = FilmGroundVeil.Grid(columns: 13, rows: 9)
        let values = (0..<grid.count).map { UInt8(truncatingIfNeeded: $0 &* 97 ^ $0 >> 2) }
        for reach in [1, 3, 20] {
            let found = grid.median(values, reach: reach)
            for row in 0..<grid.rows {
                for column in 0..<grid.columns {
                    let square = (max(row - reach, 0)...min(row + reach, 8)).flatMap { y in
                        (max(column - reach, 0)...min(column + reach, 12)).map { values[y * 13 + $0] }
                    }.sorted()
                    #expect(found[row * 13 + column] == square[(square.count - 1) / 2], "\(reach) \(row) \(column)")
                }
            }
        }
    }

    @Test("A picture too small, broken or without a size has no layer")
    func broken() {
        #expect(FilmGroundVeil.layer(over: [], width: 402, height: 874, metres: 10) == nil)
        #expect(FilmGroundVeil.layer(over: [1, 2, 3, 4], width: 1, height: 1, metres: 10) == nil)
        #expect(FilmGroundVeil.layer(over: Self.picture { _, _ in .zero }, width: 402, height: 874, metres: 0) == nil)
        #expect(FilmGroundVeil.layer(over: Self.picture { _, _ in Color(repeating: 255) }, width: 402, height: 874, metres: 10) == nil)
    }
}
