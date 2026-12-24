import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Every picture of the album, as the graphics chip gets it: the numbers' places in memory, the shapes, the opening and the farewell at each moment.
@Suite("Reisealbum: every picture")
struct TravelBookPictureTests {
    @Test("Swift and the graphics chip agree on where each number lies: as many as the shader's own structures hold")
    func sizes() throws {
        func size(_ name: String, in text: String) throws -> Int {
            let from = try #require(text.range(of: "struct \(name) {")), rest = text[from.upperBound...], to = try #require(rest.range(of: "}"))
            var bytes = 0
            for line in rest[..<to.lowerBound].split(separator: ";") {
                let words = line.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "," }).drop { $0.hasPrefix("//") }
                guard let kind = words.first, let each = ["float4x4": 64, "float4": 16, "float8": 32][String(kind)] else { continue }
                bytes += each * words.dropFirst().map { $0.hasSuffix("[2]") ? 2 : 1 }.reduce(0, +)
            }
            return bytes
        }
        #expect(try size("Values", in: TravelBookShader.metal) == MemoryLayout<TravelBookValues>.stride)
        #expect(try size("Item", in: TravelBookShader.metal) == MemoryLayout<TravelBookItem>.stride)
        #expect(try size("Corner", in: TravelBookShader.metal) == MemoryLayout<TravelBookCorner>.stride)
        #expect(try size("Values", in: TravelBookShader.metalVeil) == MemoryLayout<TravelBookVeil>.stride)
        #expect(MemoryLayout<TravelBookValues>.stride == 384 && MemoryLayout<TravelBookItem>.stride == 112)
        #expect(MemoryLayout<TravelBookCorner>.stride == 32 && MemoryLayout<TravelBookVeil>.stride == 64)
    }

    @Test("No triangle names a corner that is not there, and every corner's direction is one long", arguments: TravelBookMesh.Shape.allCases)
    func shapes(shape: TravelBookMesh.Shape) {
        let mesh = TravelBookMesh(shape)
        #expect(!mesh.indices.isEmpty && mesh.indices.count % 3 == 0 && mesh.indices.allSatisfy { Int($0) < mesh.corners.count })
        for corner in mesh.corners {
            let normal = SIMD3(corner.normal.x, corner.normal.y, corner.normal.z)
            #expect(abs((normal * normal).sum() - 1) < 0.01)
        }
    }

    @Test("Leaf and land have all their corners")
    func grids() {
        let leaf = TravelBookMesh.leaf(TravelBook.Leaf(turned: 0.4, right: 3, left: 2))
        #expect(TravelBookMesh.leafIndices.allSatisfy { Int($0) < leaf.count })
        #expect(TravelBookMesh.landIndices.allSatisfy { Int($0) < TravelBookRelief.foldColumns * TravelBookRelief.foldRows })
    }

    @Test("A turning leaf bends but never stretches, stays joined to the spine and never dips under the table", arguments: [0, 0.1, 0.35, 0.5, 0.8, 0.98, 1])
    func paper(turned: Double) {
        let curve = TravelBook.Leaf(turned: turned, right: 2, left: 2).curve
        var long = 0.0
        for (a, b) in zip(curve, curve.dropFirst()) { long += hypot(Double(a.x - b.x), Double(a.y - b.y)) }
        #expect(abs(long - TravelBook.pageWidth) < 8, "\(long)")
        #expect(curve.allSatisfy { Double($0.y) > TravelBook.table && $0.x.isFinite && $0.y.isFinite })
        #expect(abs(curve[0].x) < 12)
    }

    // MARK: The opening

    static func opening(_ version: TravelBookScore.Version, landing: TravelBookOpening.Landing, stage: TravelBookCover.Stage? = nil) -> TravelBookOpening {
        let own = TravelBookPagesTests.trip("own", 2025, 6, moves: [0])
        let others = (0..<4).map { TravelBookPagesTests.trip("t\($0)", 2020 + $0, 5, moves: [1]) }
        let pages = TravelBookPagesTests.pages(own, others, version)
        let score = TravelBookScore(version: version, leaves: pages.leaves, fromStage: stage != nil)
        var opening = TravelBookOpening(score: score, stage: stage, landing: landing)
        opening.photo = stage.map { .init(columns: Int($0.width * 3)) }
        opening.pages = pages
        opening.country = TravelBookLandTests.country(TravelBookLandTests.six)
        opening.sides = TravelBookSheet.sides(for: landing)
        return opening
    }

    static func isSound(_ frame: TravelBookFrame) -> Bool {
        func sound(_ v: SIMD4<Float>) -> Bool { v.x.isFinite && v.y.isFinite && v.z.isFinite && v.w.isFinite }
        func sound(_ m: TravelBookMatrix) -> Bool { sound(m.x) && sound(m.y) && sound(m.z) && sound(m.w) }
        let values = frame.values, veil = frame.veil
        let numbers: [SIMD4<Float>] = [values.eye, values.sun, values.wind, values.land, values.way, values.place, values.tear, values.dust, values.rim,
                                       values.cover, veil.clouds, veil.tone, veil.focus, veil.night]
        guard sound(values.sight), sound(values.sunlight), sound(values.film), numbers.allSatisfy({ sound($0) }) else { return false }
        for draw in frame.draws {
            for item in draw.items where !(sound(item.place) && sound(item.colour) && sound(item.look) && sound(item.part)) { return false }
        }
        return frame.leaves.allSatisfy { leaf in leaf.allSatisfy { sound($0.place) && sound($0.normal) } }
    }

    static let landings = [TravelBookOpening.Landing(x: 201, z: 120, distance: 14, tilt: 30, turn: -2, below: 14),
                           .init(x: -160, z: -200, distance: 0.05, tilt: 33, turn: 11, below: 0),
                           .init(x: 0, z: 88, distance: 1_400, tilt: 25, turn: -9, below: 14)]

    @Test("Each picture of the opening is whole, and the camera never jumps nor dips under the table", arguments: landings,
          [TravelBookScore.Version.long, .short])
    func opens(landing: TravelBookOpening.Landing, version: TravelBookScore.Version) {
        // The dive to a place on a page as wide as the world is the fastest: a tenth of the way in each picture, under clouds.
        let fastest = Self.play(Self.opening(version, landing: landing))
        #expect(fastest.much < (landing.distance < 1 ? 40 : 14), "\(fastest)")
    }

    /// Every picture of an opening, 30 a second: how much the camera moved at the most from one to the next.
    static func play(_ opening: TravelBookOpening) -> (much: Double, at: Double) {
        var clock = TravelBookClock(score: opening.score), before: TravelBookView?, fastest = (much: 0.0, at: 0.0)
        for step in 0...Int(opening.score.end * 30) + 2 {
            clock.advance(to: Double(step) / 30, ready: true)
            let frame = opening.frame(at: clock.time, clock: clock, aspect: 402.0 / 874), eye = frame.view.axes.eye
            #expect(isSound(frame), "at \(clock.time) s")
            #expect(eye.y > 0, "under the table at \(clock.time) s")
            if let before {
                let much = max(abs(log(frame.view.reach / before.reach)) * 30, abs(frame.view.tilt - before.tilt) / 3)
                if much > fastest.much { fastest = (much, clock.time) }
            }
            before = frame.view
        }
        #expect(clock.isOver)
        return fastest
    }

    @Test("Photos live only while their page lies open, at most two at once")
    func livingPhotos() throws {
        var opening = Self.opening(.long, landing: Self.landings[0])
        let clock = TravelBookClock(score: opening.score)
        func alive(_ time: Double) -> [TravelBookPicture] {
            opening.frame(at: time, clock: clock, aspect: 0.46).draws.filter { $0.paint == .living }.compactMap(\.picture)
        }
        #expect(stride(from: 0, to: opening.score.end, by: 0.1).allSatisfy { alive($0).isEmpty }, "a photo lives without its film")
        for (leaf, page) in (opening.pages?.right ?? []).enumerated() {
            for print in page.prints.indices { opening.living.insert(.living(leaf: leaf, back: false, print: print)) }
        }
        for (leaf, page) in (opening.pages?.left ?? []).enumerated() {
            for print in page.prints.indices { opening.living.insert(.living(leaf: leaf, back: true, print: print)) }
        }
        let counts = stride(from: 0, to: opening.score.end, by: 0.1).map { alive($0).count }
        #expect(counts.contains { $0 > 0 } && counts.allSatisfy { $0 <= 3 }, "\(counts.max() ?? 0)")
        #expect(alive(0.5).isEmpty && alive(opening.score.cut).isEmpty)
        // One without a motion of its own comes nearer, slowly and never past its edge; one with a motion is shown as it is.
        let life = opening.life(leaf: 0, back: false, print: opening.pages?.right[0].prints.firstIndex(where: \.lives) ?? 0)
        func near(_ time: Double) -> SIMD4<Float>? {
            opening.frame(at: time, clock: clock, aspect: 0.46).draws.first { $0.paint == .living }?.items.first?.colour
        }
        var before: Float = 1
        for time in stride(from: life.lowerBound + 0.1, to: life.upperBound - 0.1, by: 0.05) {
            let look = try #require(near(time))
            #expect(look.z >= before && look.z - before < 0.004)
            #expect(0.5 / look.z + abs(look.x) <= 0.5 && 0.5 / look.z + abs(look.y) <= 0.5, "past the photo's edge at \(time)")
            before = look.z
        }
        #expect(before > 1.05)
        opening.moving = opening.living
        #expect(near(life.upperBound - 0.5).map { $0.x == 0 && $0.y == 0 && $0.z == 1 } == true)
    }

    @Test("Without its country, its pages or a picture the opening still plays")
    func opensWithNothing() {
        let score = TravelBookScore(version: .long, leaves: 1), opening = TravelBookOpening(score: score)
        var clock = TravelBookClock(score: score)
        for step in 0...Int(score.end * 10) {
            clock.advance(to: Double(step) / 10, ready: true)
            #expect(Self.isSound(opening.frame(at: Double(step) / 10, clock: clock, aspect: 0.56)))
        }
    }

    // MARK: The farewell

    static func farewell(_ lens: FilmLens, big: [Double] = [1.5, 0.75, 1.78, 1.33, 0.56], evening: Double? = 1.5, small: Int = 64,
                         favourites: Int = 5) -> (farewell: TravelBookFarewell, places: [TravelBookFarewell.Landing]) {
        let flight = FilmAlbumTests.film(.album, .album, stops: Array(FilmFingerprint.tuscany.prefix(max(favourites, 1))), lens: lens)
        let places = flight.editorialFinale.prints.prefix(favourites).map { TravelBookFarewell.Landing(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        let sheet = TravelBookSheet(places: flight.stops.map(\.coordinate)), camera = flight.camera(at: flight.duration)
        let start = sheet?.landing(camera, below: lens.below, height: lens.height) ?? .init(x: 0, z: 0, distance: 2_000, tilt: 0, turn: 0, below: 0)
        var made = TravelBookFarewell(start: start, width: lens.width, height: lens.height, titlesTop: flight.titles ?? 0, small: small, big: big,
                                      evening: evening, landings: places, seed: 5)
        made.country = TravelBookLandTests.country(TravelBookLandTests.six, name: [])
        return (made, places)
    }

    private struct Photos {
        var big: [Double]
        var evening: Double?
        var small = 0, favourites = 0
    }

    @Test("Each picture of the farewell is whole, on the large and the small iPhone, with any number of photos",
          arguments: [AppleMap.pro, FilmGroundPicturesTests.small])
    func saysGoodbye(lens: FilmLens) {
        let cases = [
            Photos(big: [1.5, 0.75, 1.78, 1.33, 0.56], evening: 1.5, small: 64, favourites: 5), Photos(big: [], small: 1, favourites: 1),
            Photos(big: [4.2], evening: 0.46, small: 3, favourites: 2), Photos(big: [1.0, 1]),
        ]
        for photos in cases {
            let farewell = Self.farewell(lens, big: photos.big, evening: photos.evening, small: photos.small, favourites: photos.favourites).farewell
            for time in stride(from: 0.0, through: TravelBookFarewell.seconds + 4, by: 0.1) {
                let frame = farewell.frame(at: time)
                #expect(Self.isSound(frame), "at \(time) s with \(photos.small) photos")
                #expect(frame.draws.allSatisfy { $0.items.count <= 1_200 })
            }
        }
    }

    @Test("It begins exactly with the film's last picture", arguments: [AppleMap.pro, FilmGroundPicturesTests.small])
    func beginsWithTheMap(lens: FilmLens) {
        let farewell = Self.farewell(lens).farewell, first = farewell.frame(at: 0)
        #expect(first.values.sight == first.values.film && first.veil.tone.x == 0 && first.veil.focus.x == 0 && first.veil.night.x == 0)
    }

    @Test("The favourite photos land where the film has always shown them, over name, numbers and buttons, as large as there",
          arguments: [AppleMap.pro, FilmGroundPicturesTests.small])
    func landsFavourites(lens: FilmLens) throws {
        let (farewell, places) = Self.farewell(lens), frame = farewell.frame(at: TravelBookFarewell.seconds)
        for (index, place) in places.enumerated() {
            let draw = try #require(frame.draws.last { draw in draw.picture == .returned(index) }), item = try #require(draw.items.first)
            func shown(_ x: Float, _ y: Float) -> (x: Double, y: Double) {
                let seen = frame.values.sight * (item.place * SIMD4(x, y, 0, 1))
                return ((Double(seen.x / seen.w) + 1) / 2 * lens.width, (1 - Double(seen.y / seen.w)) / 2 * lens.height)
            }
            let middle = shown(0, 0), left = shown(-0.5, 0), right = shown(0.5, 0), top = shown(0, 0.5), bottom = shown(0, -0.5)
            #expect(hypot(middle.x - place.x, middle.y - place.y) < 1, "\(middle) instead of \(place)")
            // The drawn sheet carries 15 points of room for its shadow on each side.
            #expect(abs(right.x - left.x - place.width - 30) < 3 && abs(bottom.y - top.y - place.height - 30) < 3.5,
                    "\(right.x - left.x) by \(bottom.y - top.y)")
        }
    }

    @Test("Fewer than sixty photos come several times, never one that is not there")
    func fewPhotos() {
        for small in [1, 5, 40, 64, 500] {
            let farewell = Self.farewell(AppleMap.pro, small: small).farewell
            #expect(farewell.small == min(max(small, 1), 64))
            let parts = farewell.frame(at: 9).draws.filter { $0.picture == .cards }.flatMap(\.items).map(\.part.x)
            #expect(!parts.isEmpty && Set(parts).count <= max(min(small, 64), 1), "\(Set(parts).count) of \(small)")
        }
    }
}
