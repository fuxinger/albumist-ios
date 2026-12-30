import Foundation
import Testing
@testable import AlbumistOwnWorld

/// How a photo arises out of the landscape (A272), over an invented valley: 256 points across, sky above, a far range, a slope before the feet.
struct OwnWorldRevealTests {
    typealias Point = SIMD4<Float>
    static let width = 256, height = 144

    /// The rows from which on the range and the near slope show.
    static let range = 48, slope = 96

    /// What the page draws there.
    private static func drawn(_ column: Int, _ row: Int) -> Point {
        let wave = Float((column * 7 + row * 13) % 32) / 320
        if row < range { return Point(0.45, 0.62, 0.85, 0) }
        return row < slope ? Point(0.30 + wave, 0.36 + wave, 0.38, 0) : Point(0.28 + wave, 0.42 + wave, 0.16, 0)
    }

    private static func metres(_ row: Int) -> Float {
        if row < range { return 600_000 }
        return row < slope ? Float(9_000 - 60 * (row - range)) : Float(200 - 4 * (row - slope))
    }

    private static func sight(metres: (Int, Int) -> Float = { _, row in Self.metres(row) }) -> OwnWorldSight {
        OwnWorldSight(colours: OwnWorldField(width: width, height: height, drawn), metres: (0..<width * height).map { metres($0 % width, $0 / width) })
    }

    /// The photo of the same place: warmer, with a bluer sky. `kinds`: over what the valley has.
    private static func photo(near: (Int, Int) -> Bool = { _, row in row >= slope }, kinds: (Int, Int) -> Point? = { _, _ in nil }) -> OwnWorldRevealPhoto {
        let colours = OwnWorldField(width: width, height: height) { column, row in
            let point = drawn(column, row)
            return row < range ? Point(0.20, 0.42, 0.80 + Float(row) / 1_000, 0) : Point(point.x * 1.15 + 0.03, point.y * 0.95 + 0.02, point.z * 0.8 + 0.04, 0)
        }
        let what = OwnWorldField(width: width, height: height) { column, row in kinds(column, row) ?? (row < range ? Point(1, 1, 0, 0) : .zero) }
        return OwnWorldRevealPhoto(colours: colours, kinds: what, near: (0..<width * height).map { near($0 % width, $0 / width) })
    }

    // MARK: Order

    @Test func theSkyComesFirstAndTheFeetLast() throws {
        let order = try #require(OwnWorldRevealOrder(Self.photo(), over: Self.sight())).field
        let line = [10, 60, 85, 110, 140].map { order[128, $0].x }
        #expect(line[0] < 0.02 && line[4] > 0.9 && zip(line, line.dropFirst()).allSatisfy(<), "\(line)")
        // The landscape falls away at the same edge: it knows the slope, so nothing is a piece of its own.
        #expect(order.points.allSatisfy { $0.y == 0 })
        #expect(order[128, 20].z > 0.95 && order[128, 60].z < 0.05)
    }

    @Test func whatTheLandscapeDoesNotKnowComesAsOnePiece() throws {
        // Flowers before the lens, where the landscape shows the range going on.
        func isFlower(_ column: Int, _ row: Int) -> Bool { row >= 70 && (60..<200).contains(column) }
        let sight = Self.sight { _, row in row < Self.range ? 600_000 : Float(9_000 - 60 * (row - Self.range)) }
        let made = try #require(OwnWorldRevealOrder(Self.photo(near: isFlower), over: sight)), order = made.field
        #expect(order[130, 120].y > 0.95 && order[20, 120].y < 0.05 && made.near[120 * Self.width + 130] == order[130, 120].y)
        let piece = [80, 100, 120, 140].map { order[130, $0].x }
        #expect(piece[0] >= 0.6 && piece[3] <= 0.96 && zip(piece, piece.dropFirst()).allSatisfy { $0 <= $1 }, "\(piece)")
        // Around it all stays in the order of its distance.
        #expect(order[20, 60].x < 0.4 && order[20, 80].x < order[130, 80].x)
    }

    @Test func aPersonComesWholeWithTheirGround() throws {
        // Standing on the slope, the head before the far range.
        func isPerson(_ column: Int, _ row: Int) -> Bool { (120..<136).contains(column) && (70..<120).contains(row) }
        let photo = Self.photo(near: { _, _ in false }, kinds: { column, row in isPerson(column, row) ? Point(0, 0, 0, 1) : nil })
        let order = try #require(OwnWorldRevealOrder(photo, over: Self.sight())).field, body = [74, 90, 110].map { order[128, $0].x }
        #expect(try #require(body.max()) - (try #require(body.min())) < 0.05, "\(body)")
        #expect(abs(order[40, 74].x - body[0]) > 0.1)
    }

    @Test func aTreeBeforeTheSkyComesWithIt() throws {
        func isTree(_ column: Int, _ row: Int) -> Bool { (40..<70).contains(column) && (12..<60).contains(row) }
        let photo = Self.photo(kinds: { column, row in isTree(column, row) ? Point(0, 0, 1, 0) : nil })
        let order = try #require(OwnWorldRevealOrder(photo, over: Self.sight())).field
        #expect(abs(order[55, 30].x - 0.1) < 0.02 && abs(order[55, 55].x - 0.1) < 0.02 && order[150, 58].x > 0.12)
    }

    @Test func aPhotoOfSkyAloneHasNoOrder() {
        #expect(OwnWorldRevealOrder(Self.photo(), over: Self.sight { _, _ in 600_000 }) == nil)
    }

    // MARK: Colours

    @Test func theLandscapeTakesThePhotosTone() throws {
        let photo = Self.photo(near: { _, _ in false }), sight = Self.sight()
        let tone = OwnWorldTone(photo, over: sight, near: [Float](repeating: 0, count: Self.width * Self.height))
        let table = try #require(tone.table)
        var before: Float = 0, after: Float = 0, count: Float = 0
        for row in stride(from: 52, to: 140, by: 4) {
            for column in stride(from: 4, to: 252, by: 8) {
                let own = sight.colours[column, row], wanted = photo.colours[column, row]
                let turned = Point((0..<3).map { line in
                    Float(table[line][0] * Double(own.x) + table[line][1] * Double(own.y) + table[line][2] * Double(own.z) + tone.lift[line])
                } + [0])
                before += abs(own.x - wanted.x) + abs(own.y - wanted.y) + abs(own.z - wanted.z)
                after += abs(turned.x - wanted.x) + abs(turned.y - wanted.y) + abs(turned.z - wanted.z)
                count += 3
            }
        }
        #expect(after / count < 0.02 && after < before * 0.6, "\(before / count) \(after / count)")
        // Grey stays about grey, whatever else the photo's colours do.
        let grey = (0..<3).map { colour in table[colour].reduce(0, +) * 0.5 + tone.lift[colour] }
        #expect(try #require(grey.max()) - (try #require(grey.min())) < 0.15, "\(grey)")
        #expect(tone.backGain.allSatisfy { (0.8...1.2).contains($0) } && tone.white == 0)
    }

    @Test func whiteStaysWhiteWhereThePhotoKnowsIt() {
        var photo = Self.photo(near: { _, _ in false })
        var colours = photo.colours
        for point in 0..<400 { colours.points[point] = Point(0.97, 0.98, 0.99, 0) }
        photo = OwnWorldRevealPhoto(colours: colours, kinds: photo.kinds, near: photo.near)
        #expect(abs(OwnWorldTone(photo, over: Self.sight(), near: [Float](repeating: 0, count: photo.near.count)).white - 0.8) < 0.001)
    }

    @Test func equationsAreSolved() throws {
        let found = try #require(OwnWorldTone.solved([[0, 2, 1], [3, 0, 1], [1, 1, 1]], [[7], [6], [6]]))
        #expect(zip(found.map { $0[0] }, [1, 2, 3]).allSatisfy { abs($0 - $1) < 1e-9 }, "\(found)")
        #expect(OwnWorldTone.solved([[1, 2], [2, 4]], [[1], [2]]) == nil)
    }

    // MARK: Around it

    @Test func thePhotosSkyGoesOnAboveIt() {
        let around = OwnWorldSurround(Self.photo(), above: 200).field, half = OwnWorldSurround.size.height
        #expect(around.width == 128 && around.height == 2 * half)
        // As high as the photo and what is above and below: 544 points, so the photo's own sky ends at row 131 of 288.
        let sky = [2, 40, 80, 104].map { around[64, $0] }
        #expect(sky.allSatisfy { $0.z > $0.y && $0.y > $0.x && $0.x.isFinite }, "\(sky)")
        #expect(sky[0].z < sky[3].z && sky[0].x < sky[3].x && sky[3].z - sky[0].z < 0.35, "\(sky)")
        for (one, next) in zip(2..<120, 3..<121) { #expect(abs(around[64, one].z - around[64, next].z) < 0.02) }
        // Below it the slope's own green goes on.
        let low = around[64, 2 * half - 3]
        #expect(low.y > low.x && low.y > low.z && around[20, 2 * half - 3].y > 0.3)
    }

    @Test func aPhotoWithoutSkyGoesOnWithItsEdges() {
        let photo = Self.photo(kinds: { _, _ in .zero }), around = OwnWorldSurround(photo, above: 100).field, half = OwnWorldSurround.size.height
        #expect((0..<128).allSatisfy { around[$0, 5] == around[$0, half + 5] })
    }

    // MARK: Whole

    @Test func everythingIsThereForThePage() throws {
        let photo = Self.photo(), sight = Self.sight(), reveal = try #require(OwnWorldReveal(photo, over: sight, halfWidth: 0.6))
        #expect(reveal.welle.b == 256 && reveal.welle.h == Self.height && reveal.welle.d.count == 3 * 256 * Self.height)
        #expect(reveal.rand.b == 128 && reveal.rand.h == 576 && reveal.rand.d.count == 3 * 128 * 576)
        #expect(abs(reveal.hoch - 2.35 * 0.6) < 1e-4 && reveal.m?.count == 3 && [reveal.ma, reveal.mb, reveal.na, reveal.nb].allSatisfy { $0.count == 3 })
        // The page reads the bytes as base64.
        let word = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(reveal)) as? [String: Any])
        #expect(Set(word.keys) == ["welle", "rand", "hoch", "weiss", "ma", "mb", "na", "nb", "m"])
        #expect(((word["welle"] as? [String: Any])?["d"] as? String).flatMap { Data(base64Encoded: $0) } == reveal.welle.d)
        #expect(try JSONDecoder().decode(OwnWorldReveal.self, from: JSONEncoder().encode(reveal)) == reveal)
        // Another shape than the page looked at is refused.
        #expect(OwnWorldReveal(photo, over: OwnWorldSight(colours: sight.colours.rows(0..<100), metres: Array(sight.metres[..<25_600])), halfWidth: 0.6) == nil)
    }

    @Test func aPhotoIsKeptInEightBytesAPoint() throws {
        let photo = Self.photo(), kept = try #require(OwnWorldRevealPhoto(photo.data))
        #expect(photo.data.count == 8 * 256 * Self.height && kept.near == photo.near && kept.data == photo.data)
        #expect(zip(kept.colours.points, photo.colours.points).allSatisfy { abs($0.x - $1.x) < 0.003 && abs($0.z - $1.z) < 0.003 && $0.w == 0 })
        #expect(OwnWorldRevealPhoto(photo.data.dropLast()) == nil && OwnWorldRevealPhoto(Data()) == nil)
    }

    @Test func whatStandsBeforeTheLensReachesTheLowerEdge() throws {
        // The network's picture, half the size: grass below, a bush in the middle of the range, a hole in the grass.
        let width = 128, height = 96, kinds = LandingPicture.Kind.allCases
        var shares = [UInt8](repeating: 0, count: width * height * kinds.count)
        for row in 0..<height {
            for column in 0..<width {
                let isBush = (20..<40).contains(column) && (40..<50).contains(row), isHole = (60..<63).contains(column) && (80..<83).contains(row)
                let kind: LandingPicture.Kind = row < 32 ? .sky : (row >= 64 && !isHole) ? .ground : isBush ? .tree : .mountain
                shares[(kind.rawValue * height + row) * width + column] = 255
            }
        }
        let sky = (0..<256 * 192).map { UInt8($0 / 256 < 64 ? 1 : 0) }
        let picture = try #require(LandingPicture(width: 256, height: 192, sky: sky, kinds: shares, kindsWidth: width))
        let photo = try #require(OwnWorldRevealPhoto(colours: OwnWorldField(width: 256, height: 192) { _, _ in .one / 2 }, picture: picture))
        func near(_ column: Int, _ row: Int) -> Bool { photo.near[row * 256 + column] }
        #expect(near(10, 180) && near(123, 163) && !near(60, 90) && !near(128, 100) && !near(128, 20))
        #expect(photo.kinds[128, 20].x > 0.9 && photo.kinds[128, 20].y > 0.9 && photo.kinds[60, 90].z > 0.9 && photo.kinds[128, 100] == .zero)
    }

    // MARK: Pictures

    @Test func aBlurKeepsWhatIsThere() {
        let field = OwnWorldField(width: 40, height: 24) { column, row in Point(repeating: column == 20 && row == 12 ? 100 : 1) }
        for sigma in [0.8, 3, 14] {
            let soft = field.blurred(sigma), sum = soft.points.reduce(0) { $0 + $1.x }
            #expect(abs(sum - 1_059) < 40 && soft[20, 12].x < 60, "\(sigma) \(sum)")
        }
        #expect(field.blurred(2).points.max { $0.x < $1.x } == field.blurred(2)[20, 12])
        let line = OwnWorldField(width: 9, height: 1) { column, _ in Point(repeating: Float(column)) }.blurred(1)
        #expect(abs(line[4, 0].x - 4) < 1e-4 && line[0, 0].x > 0.2)
    }

    @Test func aPictureGetsAnotherSize() {
        let field = OwnWorldField(width: 6, height: 4) { column, row in Point(Float(column), Float(row), 0, 1) }
        #expect(field.sized(3, 2).points.map(\.x) == [0.5, 2.5, 4.5, 0.5, 2.5, 4.5] && field.sized(3, 2).points.allSatisfy { $0.w == 1 })
        let large = field.sized(12, 8)
        #expect(large[0, 0] == field[0, 0] && abs(large[5, 0].x - 2.25) < 1e-5 && large[11, 7].y == 3)
        #expect(field.grown(1)[2, 2].x == 3 && field.worn(1)[2, 2].y == 1)
    }

    @Test func numbersInOrder() {
        let order = OwnWorldOrder([5, 1, 3, 2, 4])
        #expect(order.value(at: 0) == 1 && order.value(at: 0.5) == 3 && order.value(at: 0.875) == 4.5 && order.value(at: 1) == 5)
        #expect(order.share(under: 3) == 0.4)
    }
}
