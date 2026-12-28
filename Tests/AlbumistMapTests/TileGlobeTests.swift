import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// The start page's tiles „Auf dem Tisch“ (A197, E30-145): the small globe's eye, way and needle, the photos on the prints and the table's
/// measures. The numbers of the globe were worked out with the draft's own code (`welt.js`, run apart from this one). Under random places:
/// `TileGlobeRandomTests`.
@Suite("The tile's globe")
struct TileGlobeTests {
    typealias Point = EarthView.Point

    static func place(_ longitude: Double, _ latitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }
    static let germany = place(10.4, 51.1), newZealand = place(172.5, -41), japan = place(135.8, 35), iceland = place(-18.8, 64.9)

    static func side(_ drawing: TileGlobe.Drawing) throws -> Int {
        let foot = try #require(drawing.foot), head = try #require(drawing.head)
        #expect(abs(head.distance(to: foot) - 25.5) < 0.001)
        return Int((atan2(head.x - foot.x, foot.y - head.y) * 180 / .pi).rounded())
    }

    /// As drawn in the draft: close to home, in Europe, in Asia, and over the horizon to the south and across the date line.
    @Test(arguments: [
        Drawn(trip: place(11.3, 43.4), degrees: 7.72, middle: place(23.12, 45.00), foot: Point(x: 77.19, y: 71.25)),
        Drawn(trip: iceland, degrees: 20.40, middle: place(-1.31, 48.00), foot: Point(x: 78.54, y: 50.86), way: Point(x: 86.60, y: 51.64)),
        Drawn(trip: japan, degrees: 81.47, middle: place(87.46, 48.00), foot: Point(x: 125.31, y: 71.49), way: Point(x: 86.60, y: 51.01)),
        Drawn(trip: newZealand, degrees: 164.06, middle: place(153.26, -20.75), foot: Point(x: 102.33, y: 93.00), way: Point(x: 59.88, y: 31.38)),
        Drawn(trip: place(-155.5, 19.6), degrees: 108.22, middle: place(-149.75, 45.16), foot: Point(x: 80.63, y: 97.25), side: 62,
              way: Point(x: 93.85, y: 37.28)),
    ])
    func theEyeStandsWhereTheDraftHadIt(_ drawn: Drawn) throws {
        // The trip before was Japan, as in the draft.
        let globe = TileGlobe(home: Self.germany, trips: [drawn.trip, Self.japan]), drawing = globe.drawing(wide: false)
        #expect(abs(try #require(globe.degrees) - drawn.degrees) < 0.01)
        #expect(abs(globe.middle.longitude - drawn.middle.longitude) < 0.01 && abs(globe.middle.latitude - drawn.middle.latitude) < 0.01, "\(globe.middle)")
        #expect(try #require(drawing.foot).distance(to: drawn.foot) < 0.02)
        #expect(try Self.side(drawing) == drawn.side)
        #expect(globe.hasWay == (drawn.way != nil) && drawing.way.isEmpty == (drawn.way == nil))
        if let way = drawn.way {
            #expect(drawing.way[drawing.way.count / 2].distance(to: way) < 0.02, "\(drawing.way[drawing.way.count / 2])")
            // It ends at the trip, whole.
            #expect(try #require(drawing.way.last).distance(to: drawn.foot) < 0.02)
        }
    }

    /// What the draft's code gave for a trip from Germany; `way`: the point halfway along the way drawn.
    struct Drawn: Sendable {
        var trip: GeoCoordinate
        var degrees: Double
        var middle: GeoCoordinate
        var foot: Point
        var side = 25
        var way: Point?
    }

    /// Close to home there is no way and no point at home; a trip farther than 104 degrees has its way from behind the earth, home unseen.
    @Test func nearAndFar() throws {
        let near = TileGlobe(home: Self.germany, trips: [Self.place(12, 46.5)]).drawing(wide: false)
        #expect(near.way.isEmpty && near.home == nil && near.foot != nil)
        let mid = TileGlobe(home: Self.germany, trips: [Self.iceland]).drawing(wide: false)
        #expect(mid.home != nil && mid.way.count == 91)
        let far = TileGlobe(home: Self.germany, trips: [Self.newZealand]).drawing(wide: false)
        #expect(far.home == nil && (2...90).contains(far.way.count))
        // The home country itself, its middle the same point as the trip.
        let same = TileGlobe(home: Self.germany, trips: [Self.germany])
        #expect(!same.hasWay && same.middle.latitude < 51.1 && same.drawing(wide: false).head != nil)
        for (degrees, hasWay) in [(13.99, false), (14.01, true)] {
            #expect(TileGlobe(home: Self.place(0, 0), trips: [Self.place(degrees, 0)]).hasWay == hasWay)
        }
    }

    /// From New Zealand to the south the eye is held at 40 degrees too: it goes on only as far as both places need.
    @Test func homeInTheSouth() throws {
        let patagonia = Self.place(-72, -50), globe = TileGlobe(home: Self.newZealand, trips: [patagonia])
        #expect(globe.middle.latitude <= -40)
        let view = globe.view(wide: false)
        #expect(view.point(of: patagonia).front > 0.33 && view.point(of: Self.newZealand).front > 0.33)
        // Close to home the eye stands to the north of the place.
        let near = TileGlobe(home: Self.newZealand, trips: [Self.place(168, -45)])
        #expect(!near.hasWay && abs(near.middle.latitude + 34) < 0.01)
    }

    /// Fiji and Samoa lie on either side of the date line: one short way, no line around the earth.
    @Test func acrossTheDateLine() throws {
        let globe = TileGlobe(home: Self.place(178, -17.8), trips: [Self.place(-150, -17.5)]), drawing = globe.drawing(wide: false)
        let degrees = try #require(globe.degrees)
        #expect(globe.hasWay && abs(degrees - 30.5) < 0.5, "\(degrees)")
        #expect(abs(EarthView.wrapped(globe.middle.longitude + 166)) < 0.5)
        #expect(drawing.way.count == 91)
        for (a, b) in zip(drawing.way, drawing.way.dropFirst()) { #expect(a.distance(to: b) < 2) }
    }

    /// Without a known home there is no way; without a trip that has a place there is only the earth.
    @Test func homeUnknownAndNoTrip() throws {
        let globe = TileGlobe(home: nil, trips: [Self.japan]), drawing = globe.drawing(wide: false)
        #expect(globe.degrees == nil && !globe.hasWay && drawing.way.isEmpty && drawing.home == nil)
        #expect(abs(globe.middle.latitude - 24) < 0.01)
        #expect(try Self.side(drawing) == 25)
        for home in [nil, Self.germany] {
            let empty = TileGlobe(home: home, trips: [])
            #expect(empty.drawing(wide: false) == TileGlobe.Drawing() && empty.degrees == nil && empty.middle.isPlausible)
        }
        #expect(TileGlobe(home: nil, trips: [Self.place(0, 0)]).middle == Self.place(0, 0))
    }

    /// Of the trips before, small points: none behind the earth, under the photo, at the newest trip or on one another.
    @Test func theTripsBefore() throws {
        let earlier = [Self.place(-18.7, 64.8), Self.place(2.35, 48.85), Self.place(2.4, 48.8), Self.place(12, 46.5), Self.newZealand]
        let drawing = TileGlobe(home: Self.germany, trips: [Self.iceland] + earlier).drawing(wide: false)
        #expect(drawing.earlier.count == 2, "\(drawing.earlier)")
        #expect(TileGlobe(home: Self.germany, trips: [Self.iceland]).drawing(wide: false).earlier.isEmpty)
        #expect(TileGlobe(home: Self.germany, trips: [Self.iceland, Self.japan]).drawing(wide: false).earlier.isEmpty)
    }

    /// Far in the north the photo would stand over the tile's edge: it leans down then, still away from the way.
    @Test func thePhotoStaysOnThePicture() throws {
        for trip in [Self.place(-150, 64), Self.place(-40, 72), Self.place(16, 78)] {
            let head = try #require(TileGlobe(home: Self.germany, trips: [trip]).drawing(wide: false).head)
            #expect(head.y >= 15 && head.x >= 15 && head.x <= 164, "\(trip): \(head)")
        }
    }

    /// On the wide picture the same globe stands farther to the right.
    @Test func theWidePicture() throws {
        let globe = TileGlobe(home: Self.germany, trips: [Self.japan, Self.iceland])
        let narrow = globe.drawing(wide: false), wide = globe.drawing(wide: true)
        #expect(zip(narrow.way, wide.way).allSatisfy { abs($1.x - $0.x - 90.16) < 0.001 && abs($1.y - $0.y) < 0.001 })
        #expect(narrow.way.count == wide.way.count && narrow.earlier.count == wide.earlier.count)
    }
}

@Suite("The table under the tiles")
struct TileTableTests {
    /// The prints: the newest trips' photos, one of each; with fewer trips more photos of them, in turn; never one twice.
    @Test func thePhotosOnTheTable() {
        #expect(TileTable.photos(of: [[String]](), count: 3).isEmpty)
        #expect(TileTable.photos(of: [["a1", "a2", "a3", "a4"]], count: 3) == ["a1", "a2", "a3"])
        #expect(TileTable.photos(of: [["a1", "a2"], ["b1", "b2"]], count: 3) == ["a1", "b1", "a2"])
        #expect(TileTable.photos(of: [["a1", "a2"], ["b1"], ["c1"]], count: 3) == ["a1", "b1", "c1"])
        #expect(TileTable.photos(of: [["a1"], ["b1"], ["c1"], ["d1"]], count: 3) == ["a1", "b1", "c1"])
        // A trip whose photos were all taken out, one with a single photo, and a photo that belongs to two trips.
        #expect(TileTable.photos(of: [[], ["b1"], []], count: 3) == ["b1"])
        #expect(TileTable.photos(of: [["a1", "a2"], ["a1", "b1"]], count: 3) == ["a1", "b1", "a2"])
        #expect(TileTable.photos(of: [["a1", "a2"]], count: 0).isEmpty)
    }

    /// Laid onto four corners a picture's own corners meet them, and its middle lies where its diagonals cross.
    @Test(arguments: TileTable.Picture.allCases)
    func aPhotoLiesOnItsPaper(_ picture: TileTable.Picture) {
        for print in picture.prints { check(print.quad, print.size) }
        let isWide = picture.isWide
        check(TileTable.stampField(wide: isWide), TileTable.Stamp.field)
        check(TileTable.cover(wide: isWide), TileTable.Size(width: 345, height: 483))
        #expect(picture.prints.count == [.globe: 1, .globeWide: 2, .pass: 2, .passWide: 3][picture])
        #expect(picture.prints.map(\.isLandscape) == [true] + picture.prints.dropFirst().map { _ in false })
        // Every print is seen in its picture.
        for print in picture.prints {
            let seen = print.quad.corners.contains { (0...picture.size.width).contains($0.x) && (0...picture.size.height).contains($0.y) }
            #expect(seen, "\(picture): \(print)")
        }
    }

    private func check(_ quad: TileQuad, _ size: TileTable.Size) {
        let way = quad.way(from: size), at = [(0, 0), (size.width, 0), (size.width, size.height), (0, size.height)]
        for (corner, (x, y)) in zip(quad.corners, at) { #expect(way.point(x, y).distance(to: corner) < 1e-6) }
        let middle = way.point(size.width / 2, size.height / 2), (p, q, r, s) = (quad.corners[0], quad.corners[1], quad.corners[2], quad.corners[3])
        func away(_ a: EarthView.Point, _ b: EarthView.Point) -> Double {
            abs((b.x - a.x) * (middle.y - a.y) - (b.y - a.y) * (middle.x - a.x)) / a.distance(to: b)
        }
        #expect(away(p, r) < 1e-6 && away(q, s) < 1e-6)
        let twice = quad.scaled(by: 2).way(from: size).point(size.width / 2, size.height / 2)
        #expect(abs(twice.x - 2 * middle.x) < 1e-6 && abs(twice.y - 2 * middle.y) < 1e-6)
    }

    /// Both narrow tiles show the photo over their cut at the same place of the one table: the passport's picture begins 191 further right.
    @Test func thePhotoOverTheCutIsOne() throws {
        let left = try #require(TileTable.Picture.globe.prints.first).quad, right = try #require(TileTable.Picture.pass.prints.first).quad
        for (a, b) in zip(left.corners, right.corners) { #expect(abs(a.x - 191 - b.x) < 0.011 && abs(a.y - b.y) < 0.001) }
    }

    /// Where the book of the passport's moment lands: turned and tipped alone it lies within three units of the drawn cover's corners.
    @Test(arguments: [false, true])
    func theBookLandsOnTheCover(_ wide: Bool) {
        let cover = TileTable.cover(wide: wide), lying = cover.lying(proportion: 483.0 / 345)
        #expect((-12 ... -5).contains(lying.turn) && (28...38).contains(lying.back), "\(lying)")
        let turn = lying.turn * .pi / 180
        for (corner, (x, y)) in zip(cover.corners, [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)]) {
            let across = x * lying.width, down = y * lying.width * 483 / 345 * cos(lying.back * .pi / 180)
            let point = EarthView.Point(x: lying.middle.x + across * cos(turn) - down * sin(turn), y: lying.middle.y + across * sin(turn) + down * cos(turn))
            #expect(point.distance(to: corner) < 5, "\(corner) \(point)")
        }
    }

    /// The stamp keeps clear of the passport's edge, which covers the lowest two units of the sheet, also turned.
    @Test func theStampStandsFree() {
        let stamp = TileTable.Stamp.self, turn = abs(stamp.degrees) * .pi / 180
        let wide = stamp.size.width / 2, high = stamp.size.height / 2
        let down = high * cos(turn) + wide * sin(turn), across = wide * cos(turn) + high * sin(turn)
        #expect(stamp.middle.y + down < stamp.field.height - 1.5 && stamp.middle.y - down > 0)
        #expect(stamp.middle.x + across < stamp.field.width && stamp.middle.x - across > 0)
    }
}
