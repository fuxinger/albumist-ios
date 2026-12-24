import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The report's lines about the light line's jumps and the bare map (Z557, Z558).
@Suite("Trip film: the report names where the line jumped and where the map lay bare")
struct FilmLineMeasurementTests {
    static let moment = FilmMoment(second: 63.24, scene: .ground, stop: 4)
    static let place = FilmLineWatch.Place(leg: 2, along: 0.5)

    /// When, and how far beside its ground the line lies at one place.
    struct Frame {
        var at: Double, x: Double, y: Double

        init(_ at: Double, _ x: Double, _ y: Double) { (self.at, self.x, self.y) = (at, x, y) }
    }

    /// The line at one place, frame after frame, and how far apart map and pictures have it.
    static func watched(_ frames: [Frame], apart: Double? = nil) -> FilmLineMeasurement {
        var watch = FilmLineWatch()
        for frame in frames {
            watch.frame(at: frame.at, moment: moment, pictures: 0.4, spots: [place: .init(x: frame.x, y: frame.y, apart: apart)])
        }
        return watch.measured
    }

    @Test("Over hills the line moves against flat ground, evenly: no jump, also after a frame that came late or where it comes to rest")
    func evenly() {
        // 90 points a second, one frame 0.15 s late, then at rest.
        var frames: [Frame] = [], at = 0.0
        for index in 0..<40 {
            at += index == 20 ? 0.15 : 1.0 / 60
            frames.append(Frame(at, 0, 90 * at))
        }
        let rest = 90 * at
        for index in 1...10 { frames.append(Frame(at + Double(index) * 0.1, 0, rest)) }
        let line = Self.watched(frames)
        #expect(line.frames == 48 && line.jumps == 0)
        #expect((line.farthest?.points ?? 0) < 0.01)
    }

    @Test("A jump counts once, with its second, its scene and the frame before it")
    func jumps() throws {
        let still = (0..<20).map { Frame(Double($0) / 60, 3, -20) }
        let jumped = (20..<40).map { Frame(Double($0) / 60 + 0.05, 3 + 8.4, -20 - 11.2) }
        let line = Self.watched(still + jumped)
        #expect(line.jumps == 1)
        let farthest = try #require(line.farthest)
        #expect(abs(farthest.points - 14) < 1e-9 && farthest.gap == 67 && farthest.pictures == 40 && farthest.at == Self.moment)
        #expect(line.line.contains("jumps over 4 pt 1, farthest 14.0 pt at 63.2 s (ground, stop 4, pictures 40 %), frame 67 ms;"))
    }

    @Test("The film stood, or the map did not show: nothing is compared across it")
    func stands() {
        var watch = FilmLineWatch()
        for index in 0..<30 {
            if index == 15 { watch.paused() }
            let x = index < 15 ? 0.0 : 50
            watch.frame(at: Double(index) / 60, moment: Self.moment, pictures: 0, spots: [Self.place: .init(x: x, y: 0)])
        }
        #expect(watch.measured.jumps == 0 && watch.measured.frames == 26)
        #expect(Self.watched([Frame(0, 0, 0), Frame(0.02, 0, 0), Frame(1.5, 50, 0), Frame(1.52, 50, 0), Frame(1.54, 50, 0)]).jumps == 0)
    }

    @Test("How far apart the pictures and the map have it, and how long the line's own pictures waited")
    func apart() {
        #expect(Self.watched([Frame(0, 0, 0), Frame(0.02, 0, 0)], apart: 22.04).apart?.points == 22.04)
        #expect(Self.watched([Frame(0, 0, 0), Frame(0.02, 0, 0)]).apart == nil)
        var watch = FilmLineWatch()
        watch.drew(waited: 0.001)
        watch.drew(waited: 0.0045)
        watch.drew(waited: -.infinity)
        #expect(watch.measured.pictures == 3 && watch.measured.longestWait == 5)
        #expect(watch.measured.line.hasSuffix("pictures and map farthest apart -; drawn 3, waited 1.8 ms each (longest 5)"))
        let hold = { FilmGroundHold(camera: RoadTrip.film(roads: []).camera(at: 20), lens: AppleMap.pro, share: $0) }
        #expect(hold(0.5).apart((3, 4), apple: (0, 0)) == 5)
        #expect(hold(1).apart((3, 4), apple: (0, 0)) == nil && hold(0).apart((3, 4), apple: (0, 0)) == nil && hold(0.5).apart(nil, apple: (0, 0)) == nil)
    }

    @Test("Always the same places behind the light, some more as it comes nearer")
    func places() {
        let far = FilmLineWatch.places(upTo: 0.61, length: 80_000, across: 20_000), near = FilmLineWatch.places(upTo: 0.61, length: 80_000, across: 9_000)
        #expect(far == [9, 8, 7, 6, 5, 4].map { $0 / 16.0 })
        #expect(near.count == 6 && near.allSatisfy { ($0 * 64).truncatingRemainder(dividingBy: 1) == 0 })
        #expect(Set(far).intersection(near).count >= 1)
        #expect(FilmLineWatch.places(upTo: 0.02, length: 80_000, across: 20_000) == [0])
        #expect(FilmLineWatch.places(upTo: 0, length: 80_000, across: 20_000).isEmpty && FilmLineWatch.places(upTo: 1, length: 0, across: 5).isEmpty)
        #expect(FilmLineWatch.places(upTo: 1, length: .infinity, across: 5).isEmpty && FilmLineWatch.places(upTo: 1, length: 5, across: .nan).isEmpty)
    }

    @Test("The map bare: how long, where, and on how much of the screen")
    func bare() {
        var watch = FilmBareWatch()
        func play(_ frames: Range<Int>, drawn: Bool, covered: Double, isLate: Bool = false, _ scene: FilmWorkMeasurement.Scene = .map) {
            for frame in frames {
                let at = Double(frame) / 10
                watch.frame(at: at, moment: FilmMoment(second: at, scene: scene, stop: 2),
                            .init(pictures: covered, covered: covered, isDrawn: drawn, isLate: isLate))
            }
        }
        play(0..<10, drawn: true, covered: 0)
        play(10..<23, drawn: false, covered: 0.2)
        play(23..<30, drawn: false, covered: 1)
        play(30..<34, drawn: false, covered: 0.9, isLate: true, .ground)
        play(34..<40, drawn: false, covered: 0.995)
        play(40..<43, drawn: false, covered: 0)
        watch.paused()
        watch.has([.init(second: 40.1, share: 12), .init(second: 7, share: 3)], askedAgain: 3)
        let bare = watch.measured
        #expect(bare.stretches == 3 && abs(bare.seconds - 1.9) < 1e-9 && abs(bare.late - 0.4) < 1e-9)
        #expect(bare.longest.map { ($0.seconds * 10).rounded() } == [13, 4, 2] && bare.longest.map(\.share) == [80, 10, 100])
        #expect(bare.line == "map film bare: map not all drawn and no picture over it 1.9 s in 3 pieces, longest 1.3 s at 1.0 s (map, stop 2) on 80 % of the "
            + "screen, 0.4 s at 3.0 s (ground, stop 2) on 10 % of the screen, 0.2 s at 4.0 s (map, stop 2) on 100 % of the screen; pictures late 0.4 s; "
            + "with a piece missing 2 (3 % at 7.0 s, 12 % at 40.1 s), asked for again 3")
        #expect(FilmBareMeasurement().line == "map film bare: map not all drawn and no picture over it 0.0 s in 0 pieces; pictures late 0.0 s; "
            + "with a piece missing -, asked for again 0")
    }

    @Test("How much of the screen the pictures cover, in a flight and as they come over the map")
    func covers() throws {
        let flight = RoadTrip.film(roads: []), shots = flight.groundShots(), lens = flight.lens.apple
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), most: [Double] = [], coming: [Double] = []
        for time in stride(from: 10.0, to: 25, by: 1.0 / 30) {
            let layers = cover.layers(at: time, camera: flight.camera(at: time), drawn: true, ready: Set(shots.indices))
            let sheets = layers.map { FilmGroundSheet(index: $0.index, shot: shots[$0.index], place: $0.place, opacity: $0.opacity) }
            let much = FilmGroundHold.covers(sheets, share: cover.share, lens: lens)
            if cover.share >= 1 { most.append(much) } else if cover.share > 0 { coming.append(much / cover.share) }
            if layers.isEmpty { #expect(much == 0) }
        }
        #expect(most.count > 100 && coming.count > 4)
        #expect(try #require(most.min()) > 0.97 && (try #require(most.max())) <= 1 && coming.allSatisfy { $0 > 0.9 && $0 <= 1.000001 })
    }

    @Test("A grey piece in a picture of the ground is found; the sea, a dark lake, snow and Apple's logo are none")
    func blankPieces() {
        let width = 201, height = 434, foot = 44
        func picture(_ color: (Int, Int) -> SIMD3<Int>) -> [UInt8] {
            (0..<width * height).flatMap { index -> [UInt8] in
                let shown = color(index % width, index / width)
                return [UInt8(shown.x), UInt8(shown.y), UInt8(shown.z), 255]
            }
        }
        /// Fields and roofs: grey enough on average, but never smooth.
        func land(_ x: Int, _ y: Int) -> SIMD3<Int> {
            let grain = (x * 7 + y * 13 + x * y) % 29
            return [78 + grain, 84 + grain, 70 + grain]
        }
        func share(_ color: (Int, Int) -> SIMD3<Int>) -> Double { FilmGroundBlank.share(picture(color), width: width, height: height, foot: foot) }
        #expect(share(land) == 0)
        let missing = share { x, y in (64..<128).contains(x) && (80..<144).contains(y) ? [92, 93, 92] : land(x, y) }
        #expect(abs(missing - 64.0 / Double(25 * 48)) < 1e-9 && missing > FilmGroundBlank.least)
        #expect(share { _, _ in [24, 58, 84] } == 0, "the sea")
        #expect(share { _, _ in [12, 13, 12] } == 0, "a dark lake")
        #expect(share { _, _ in [238, 239, 240] } == 0, "snow")
        #expect(share { x, y in y >= height - foot ? [92, 93, 92] : land(x, y) } == 0, "the strip with the logo never shows")
        #expect(FilmGroundBlank.share([], width: width, height: height, foot: foot) == 0 && FilmGroundBlank.share([], width: 0, height: 0, foot: 44) == 0)
    }

    @Test("Both reach the report, also after the report was kept")
    func inTheReport() throws {
        var film = FilmMeasurement(stops: 5, calm: false, length: 90)
        #expect(!film.lines.contains { $0.hasPrefix("map film line") || $0.hasPrefix("map film bare") })
        var bare = FilmBareMeasurement()
        bare.blanks([.init(second: 3, share: 4)], askedAgain: 1)
        let line = Self.watched((0..<9).map { Frame(Double($0) / 60, $0 < 5 ? 0 : 9, 0) })
        film.take(FilmMemoryMeasurement(), FilmWorkMeasurement(), line, bare)
        let kept = try JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(film))
        #expect(kept.line == line && kept.bare == bare)
        #expect(kept.lines.contains { $0.hasPrefix("map film line: ") && $0.contains("farthest 9.0 pt at 63.2 s") })
        #expect(kept.lines.contains { $0.hasPrefix("map film bare: ") && $0.contains("(4 % at 3.0 s), asked for again 1") })
    }
}
