import Foundation
import Testing
@testable import AlbumistOwnWorld

/// The sky's sharpened edge (A272). Against OpenCV's on 527 free photos it is compared by hand (30.12.2026: 0.01 % of the points differ in the middle,
/// 0.9 % at most); here stand the parts that can be reckoned another way.
struct LandingSkyTests {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (state ^ (state >> 29)) &* 0xbf58_476d_1ce4_e5b9
        }
    }

    private struct Tie {
        var one: Int
        var other: Int
        var cost: Float
    }

    /// The photo's size, its size in the square, its cells there and in the answer.
    struct Lie {
        var photo: SIMD2<Int>
        var square: SIMD2<Int>
        var cells: SIMD2<Int>
        var answer: SIMD2<Int>
    }

    @Test("The cut costs as little as the best of all ways to part the points", arguments: 0..<60)
    func cut(seed: Int) {
        var dice = Dice(state: UInt64(seed) &* 7_919 &+ 3)
        func upTo(_ most: Int) -> Float { Float(Int.random(in: 0...most, using: &dice)) }
        let count = 9, leans = (0..<count).map { _ in (sky: upTo(20), rest: upTo(20)) }
        var ties: [Tie] = []
        for one in 0..<count { for other in one + 1..<count where upTo(2) == 0 { ties.append(Tie(one: one, other: other, cost: upTo(12))) } }
        var cut = LandingCut(count: count)
        for (point, lean) in leans.enumerated() { cut.lean(point, sky: lean.sky, rest: lean.rest) }
        for tie in ties { cut.join(tie.one, tie.other, tie.cost) }
        func price(_ isSky: (Int) -> Bool) -> Float {
            leans.indices.reduce(0) { $0 + (isSky($1) ? leans[$1].rest : leans[$1].sky) }
                + ties.reduce(0) { $0 + (isSky($1.one) != isSky($1.other) ? $1.cost : 0) }
        }
        let found = cut.sky(), least = (0..<(1 << count)).map { way in price { way >> $0 & 1 == 1 } }.min()
        #expect(price { found[$0] } == least)
    }

    /// Blue above grey rock with a jagged ridge; the network saw it only roughly.
    @Test func theRidgeIsFoundWhereTheColoursChange() throws {
        let width = 320, height = 240, cells = 40
        func ridge(_ column: Int) -> Int { 110 + Int(30 * sin(Double(column) / 23) + 9 * sin(Double(column) / 5)) }
        var dice = Dice(state: 11), colours: [UInt8] = [], kinds = [UInt8](repeating: 0, count: 8 * cells * 30)
        for row in 0..<height {
            for column in 0..<width {
                let noise = Int.random(in: -9...9, using: &dice), base = row < ridge(column) ? (120, 165, 225) : (105, 100, 90)
                colours += [UInt8(base.0 + noise), UInt8(base.1 + noise), UInt8(base.2 + noise), 255]
            }
        }
        for row in 0..<30 {
            for column in 0..<cells {
                // Half a cell too low, and soft.
                let share = 1 / (1 + exp((Double(row * 8) - Double(ridge(column * 8 + 4))) / 5))
                (kinds[row * cells + column], kinds[(3 * 30 + row) * cells + column]) = (UInt8(share * 255), UInt8((1 - share) * 255))
            }
        }
        let photo = try #require(LandingSky.Photo(width: width, height: height, colours: colours))
        let mask = LandingSky.mask(photo, kinds: kinds, kindsWidth: cells)
        let wrong = mask.indices.count { (mask[$0] == 1) != ($0 / width < ridge($0 % width)) }
        // OpenCV leaves 259 on such a picture, the network's rough view alone would be 1 354.
        #expect(mask.count == width * height && wrong < 300, "\(wrong)")
        #expect(LandingPicture(width: width, height: height, sky: mask, kinds: kinds, kindsWidth: cells)?.cleanSky().hangs == true)
    }

    @Test func aPhotoWithoutSkyHasNone() throws {
        let photo = try #require(LandingSky.Photo(width: 120, height: 160, colours: Array(repeating: 90, count: 120 * 160 * 4)))
        var kinds = [UInt8](repeating: 0, count: 8 * 30 * 40)
        #expect(LandingSky.mask(photo, kinds: kinds, kindsWidth: 30).allSatisfy { $0 == 0 })
        for index in 0..<30 * 40 { kinds[index] = 255 }
        #expect(LandingSky.mask(photo, kinds: kinds, kindsWidth: 30).allSatisfy { $0 == 1 })
        #expect(LandingSky.mask(photo, kinds: [], kindsWidth: 30).isEmpty)
        #expect(LandingSky.Photo(width: 120, height: 160, colours: []) == nil)
    }

    // MARK: Before and after the network

    @Test("The photo lies at the upper left of the square, and only its part of the answer counts", arguments: [
        Lie(photo: [4_032, 3_024], square: [800, 600], cells: [25, 19], answer: [200, 150]),
        Lie(photo: [3_024, 4_032], square: [600, 800], cells: [19, 25], answer: [150, 200]),
        Lie(photo: [4_032, 2_268], square: [800, 450], cells: [25, 15], answer: [200, 113])
    ])
    func grid(lie: Lie) throws {
        let grid = try #require(LandingGrid(width: lie.photo.x, height: lie.photo.y))
        #expect(SIMD2(grid.width, grid.height) == lie.square)
        let valid = grid.valid, across = lie.cells.x, down = lie.cells.y, columns = lie.answer.x, rows = lie.answer.y
        #expect(valid.count == 625 && valid.reduce(0, +) == Float(across * down) && valid[across - 1] == 1 && (across == 25 || valid[across] == 0))
        var shares = [Float](repeating: 0, count: 8 * 200 * 200)
        for row in 0..<200 { for column in 0..<200 { shares[(3 * 200 + row) * 200 + column] = column < columns && row < rows ? 1 : 0.5 } }
        let answer = try #require(grid.kinds(shares))
        #expect(answer.width == columns && answer.kinds.count == 8 * columns * rows)
        #expect(answer.kinds[3 * columns * rows..<4 * columns * rows].allSatisfy { $0 == 255 })
        #expect(answer.kinds.prefix(3 * columns * rows).allSatisfy { $0 == 0 })
        shares[5] = .nan
        #expect(grid.kinds(shares) == nil && grid.kinds([]) == nil)
    }

    @Test func aStripIsNoPhoto() {
        #expect(LandingGrid(width: 9_000, height: 900) == nil && LandingGrid(width: 0, height: 0) == nil)
    }

    // MARK: Kept

    @Test func whatWasFoundOutIsKeptAndToldWithoutTheirNames() throws {
        var results = LandingResults()
        let camera = LandingCamera(pitch: 3, roll: -1, focal: 0.72)
        let sure = LandingVerdict(ending: .exact, reason: .mountains, direction: 211, camera: camera, eye: 2_580, value: 4)
        results.photos["fotos/eins.jpg"] = .init(sure, network: 90, all: 1_400)
        results.photos["fotos/zwei.jpg"] = .init(.soft(.noCamera), network: nil, all: 3)
        results.photos["fotos/drei.jpg"] = .init(.soft(.unsure, value: -.infinity), network: 80, all: 1_200)
        (results.opened, results.heights, results.before, results.most) = (410, 900, 120, 480)
        let read = try JSONDecoder().decode(LandingResults.self, from: JSONEncoder().encode(results))
        #expect(read == results && read.photos["fotos/eins.jpg"]?.roll == -1 && read.photos["fotos/drei.jpg"]?.value == nil)
        #expect(results.lines == [
            "landing: 3 photos, 1 exactly, 0 partly, 2 softly; mountains 1, no tilt or lens 1, unsure 1",
            "landing: network ready after 410 ms, heights after 900, a photo at most 90 ms in the network and 1400 in all, app memory 120 MB before, 480 most"
        ])
        #expect(LandingResults(problem: .noNetwork).lines == ["landing: every photo softly, no network"])
        // Beside the landscape, until another one comes.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("landing-\(UUID().uuidString)"), shelf = OwnWorldShelf(folder: folder)
        defer { shelf.remove() }
        try FileManager.default.createDirectory(at: shelf.network, withIntermediateDirectories: true)
        #expect(shelf.landings() == nil)
        shelf.keep(results)
        #expect(shelf.landings() == results)
        var old = results
        old.rules -= 1
        shelf.keep(old)
        #expect(shelf.landings() == nil)
        shelf.keep(results)
        shelf.forgetLandings()
        #expect(shelf.landings() == nil && !FileManager.default.fileExists(atPath: shelf.network.path))
    }
}
