import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistOwnWorld

/// The landscape from exactly above on the album's page at the film's end (A244): it lies where its corners say, with the trip's places on
/// it, and where the page reaches farther there is the same sea. The picture is an invented one in the sample trip's sea.
struct OwnWorldAboveTests {
    /// As the real one is turned against the page: 18 km a side, 0.2 degrees.
    static let corners = [[-16.4174, -151.8255921], [-16.4163898, -151.6570415], [-16.5790646, -151.6559185], [-16.5800854, -151.82461]]
    static let above = OwnWorldAbove(file: "oben.webp", corners: corners)
    static let sea = SIMD3<UInt8>(3, 50, 88)
    static let stops = OwnWorldTrip.sample.stops.map(\.coordinate)
    static let wide = 1_240, tall = 900

    static func sheet() throws -> TravelBookSheet { try #require(TravelBookSheet(places: stops)) }

    /// Which point of the picture shows a place, reckoned apart from the app: between the corners, as they are.
    static func pixel(_ place: GeoCoordinate, side: Int, corners: [[Double]] = corners) -> SIMD2<Double> {
        var at = SIMD2(0.5, 0.5)
        func found(_ at: SIMD2<Double>) -> SIMD2<Double> {
            let upper = (0..<2).map { corners[0][$0] + (corners[1][$0] - corners[0][$0]) * at.x }
            let lower = (0..<2).map { corners[3][$0] + (corners[2][$0] - corners[3][$0]) * at.x }
            return SIMD2(upper[1] + (lower[1] - upper[1]) * at.y, upper[0] + (lower[0] - upper[0]) * at.y)
        }
        let aim = SIMD2(place.longitude, place.latitude)
        for _ in 0..<20 {
            let now = found(at), off = aim - now, step = 1e-3
            let x = (found(at + SIMD2(step, 0)) - now) / step, y = (found(at + SIMD2(0, step)) - now) / step
            let whole = x.x * y.y - x.y * y.x
            at.x += (off.x * y.y - off.y * y.x) / whole
            at.y += (x.x * off.y - x.y * off.x) / whole
        }
        return at * Double(side)
    }

    /// Open sea with a red spot, `radius` points of the picture large, at every place.
    static func picture(_ places: [GeoCoordinate], side: Int = 1_024, radius: Double = 9, edge: SIMD3<UInt8>? = nil) throws -> OwnWorldAbove.Picture {
        let water: [UInt8] = [sea.x, sea.y, sea.z, 255], red: [UInt8] = [230, 20, 20, 255]
        var rgba = (0..<side * side).flatMap { _ in water }
        for middle in places.map({ pixel($0, side: side) }) {
            let columns = max(Int(middle.x - radius), 0)...min(Int(middle.x + radius), side - 1)
            for row in max(Int(middle.y - radius), 0)...min(Int(middle.y + radius), side - 1) {
                for column in columns where hypot(Double(column) + 0.5 - middle.x, Double(row) + 0.5 - middle.y) < radius {
                    let at = 4 * (row * side + column)
                    rgba.replaceSubrange(at..<at + 4, with: red)
                }
            }
        }
        if let edge {
            let land: [UInt8] = [edge.x, edge.y, edge.z, 255]
            for row in 0..<side / 3 { rgba.replaceSubrange(4 * row * side..<4 * row * side + 4, with: land) }
        }
        return try #require(OwnWorldAbove.Picture(width: side, height: side, rgba: rgba))
    }

    /// The middle of the red around a point of the page, in the book's points; nil: there is none.
    static func spot(_ page: OwnWorldAbove.Picture, near at: (x: Double, z: Double)) -> SIMD2<Double>? {
        var sum = SIMD2<Double>.zero, all = 0.0
        let step = TravelBookSheet.width / Double(page.width)
        for row in 0..<page.height {
            for column in 0..<page.width {
                let point = SIMD2((Double(column) + 0.5) * step - TravelBookSheet.width / 2, (Double(row) + 0.5) * step - TravelBookSheet.height / 2)
                let red = Double(page.rgba[4 * (row * page.width + column)]) - 20
                guard red > 0, abs(point.x - at.x) < 16, abs(point.y - at.z) < 16 else { continue }
                sum += point * red
                all += red
            }
        }
        return all > 0 ? sum / all : nil
    }

    /// How far the spots lie from where the page has their places: less than a point, and a picture three points aside is found.
    @Test func everyPlaceLiesWhereThePageHasIt() throws {
        let sheet = try Self.sheet(), points = Self.stops.map(sheet.point), picture = try Self.picture(Self.stops, radius: 6)
        let lie = try #require(Self.above.lie(on: sheet))
        func farthest(_ lie: OwnWorldAbove.Lie) throws -> (least: Double, most: Double) {
            let page = try #require(OwnWorldAbove.page(picture, lie, wide: Self.wide, tall: Self.tall))
            let off = try points.map { point -> Double in
                let off = try #require(Self.spot(page, near: point)) - SIMD2(point.x, point.z)
                return (off * off).sum().squareRoot()
            }
            return (off.min() ?? 9, off.max() ?? 9)
        }
        // Two of the sample's places lie closer together than the spots are wide apart: each is looked for alone.
        #expect(Set(points.map { "\(Int($0.x / 16)) \(Int($0.z / 16))" }).count == points.count)
        let right = try farthest(lie)
        #expect(right.most < 1, "\(right)")
        var aside = lie
        aside.middle += SIMD2(1.8, 2.4)
        let wrong = try farthest(aside)
        #expect(wrong.least > 2 && wrong.most < 4, "\(wrong)")
        #expect(lie.strays < 0.5, "\(lie.strays)")
    }

    /// North is up and east is right: an island in the picture's north west lies there on the page.
    @Test func itIsNotTurnedAround() throws {
        let sheet = try Self.sheet(), lie = try #require(Self.above.lie(on: sheet))
        let place = GeoCoordinate(latitude: -16.47, longitude: -151.79), point = sheet.point(place)
        #expect(point.x < 0 && point.z < 0)
        let page = try #require(OwnWorldAbove.page(try Self.picture([place]), lie, wide: 620, tall: 450))
        let spot = try #require(Self.spot(page, near: point))
        #expect(abs(spot.x - point.x) < 1 && abs(spot.y - point.z) < 1, "\(spot), \(point)")
    }

    /// The page of a small island reaches far beyond the picture: there lies the same sea, and nobody sees where the picture ends.
    @Test func theSeaGoesOnBeyondThePicture() throws {
        // A trip once around the island: its page is 38 by 28 km.
        let round = [GeoCoordinate(latitude: -16.4468, longitude: -151.7543), GeoCoordinate(latitude: -16.5436, longitude: -151.7)]
        let sheet = try #require(TravelBookSheet(places: round)), lie = try #require(Self.above.lie(on: sheet))
        #expect(lie.across.x < TravelBookSheet.width && lie.down.y < TravelBookSheet.height)
        var picture = try Self.picture([])
        // As restless as the real sea at its edge.
        picture = try #require(.init(width: picture.width, height: picture.height, rgba: picture.rgba.enumerated().map { at, value in
            at % 4 == 3 ? 255 : UInt8(clamping: Int(value) + (at / 4 % 7) + (at / 4 / picture.width / 60 % 2 == 0 ? 8 : -8))
        }))
        let page = try #require(OwnWorldAbove.page(picture, lie, wide: 620, tall: 450))
        #expect(page.rgba.count == 620 * 450 * 4)
        var most = 0
        for row in 0..<450 {
            for column in 1..<620 {
                let at = 4 * (row * 620 + column), part = lie.part(x: Double(column) * 2 - 620, z: Double(row) * 2 - 450)
                let rim = min(part.x, 1 - part.x, part.y, 1 - part.y)
                guard abs(rim) < 0.01 else { continue }
                for colour in 0..<3 { most = max(most, abs(Int(page.rgba[at + colour]) - Int(page.rgba[at - 4 + colour]))) }
            }
        }
        #expect(most <= 2, "an edge of \(most)")
        let corner = (0..<3).map { Int(page.rgba[$0]) }, middle = [Self.sea.x, Self.sea.y, Self.sea.z].map(Int.init)
        #expect(zip(corner, middle).allSatisfy { abs($0 - $1) < 12 }, "\(corner)")
    }

    /// Land at the picture's edge does not end there: Apple's picture stays, unless the page needs no more than ours.
    @Test func landAtTheEdge() throws {
        let sheet = try Self.sheet(), lie = try #require(Self.above.lie(on: sheet)), picture = try Self.picture([], edge: SIMD3(60, 80, 40))
        #expect(OwnWorldAbove.page(picture, lie, wide: 310, tall: 225) == nil)
        var large = lie
        (large.across, large.down) = (lie.across * 4, lie.down * 4)
        let whole = try #require(OwnWorldAbove.page(picture, large, wide: 310, tall: 225))
        #expect(whole.rgba[0] == Self.sea.x && whole.rgba[1] == Self.sea.y && whole.rgba[2] == Self.sea.z)
    }

    @Test func wrongCornersAreRefused() {
        let right = Self.corners
        #expect(Self.above.isRight && Self.above.shows(Self.stops))
        let wrong: [(String, [[Double]])] = [
            ("none", []), ("three", Array(right.prefix(3))), ("longitude first", right.map { [$0[1], $0[0]] }), ("mirrored", [1, 0, 3, 2].map { right[$0] }),
            ("upside down", [3, 2, 1, 0].map { right[$0] }), ("turned", [1, 2, 3, 0].map { right[$0] }), ("one point", Array(repeating: right[0], count: 4)),
            ("a trapezium", [right[0], [right[1][0], right[1][1] - 0.02], right[2], right[3]]), ("three numbers", right.map { $0 + [1] }),
        ]
        for (name, corners) in wrong { #expect(!OwnWorldAbove(file: "a", corners: corners).isRight, "\(name)") }
        let elsewhere = OwnWorldAbove(file: "a", corners: right.map { [$0[0] + 1, $0[1]] })
        #expect(elsewhere.isRight && !elsewhere.shows(Self.stops))
        #expect(OwnWorldAbove.Picture(width: 2, height: 2, rgba: [1, 2, 3]) == nil)
    }

    /// The landscape's file brings it; a wrong one is left out alone, and the album has Apple's picture.
    @Test func theLandscapeBringsIt() throws {
        func package(_ label: String, picture: Bool = true) throws -> (OwnWorldPackage, OwnWorldPackage?) {
            let place = OwnWorldPackageTests.Place()
            defer { place.clear() }
            var files = OwnWorldPackageTests.files.filter { $0.name != "welt/paket.json" }
            if picture { files.append((name: "welt/oben.webp", bytes: Data([1, 2]))) }
            files.append((name: "welt/paket.json", bytes: Data(#"{"nummer":8,"ort":"Insel","oben":\#(label)}"#.utf8)))
            return (try place.load(OwnWorldPackageTests.zip(files)), place.shelf.package())
        }
        let corners = "\(Self.corners)", label = #"{"datei":"oben.webp","breite":2048,"hoehe":2048,"ecken":\#(corners)}"#
        let (taken, kept) = try package(label)
        #expect(taken.above == Self.above && kept == taken)
        #expect(try package(label, picture: false).0.above == nil)
        let far = "\(Self.corners.map { [$0[0] + 1, $0[1]] })"
        for wrong in ["null", "7", "{}", #"{"datei":"oben.webp"}"#, #"{"datei":"oben.webp","ecken":[]}"#, #"{"datei":"oben.webp","ecken":\#(far)}"#] {
            let (taken, kept) = try package(wrong)
            #expect(taken.above == nil && kept == taken && taken.number == 8 && taken.place == "Insel", "\(wrong)")
        }
    }
}
