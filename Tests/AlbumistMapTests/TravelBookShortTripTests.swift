import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fuchs on his iPhone, 24.12.2026 (Z559): „Kurze Reisen sehen auf der Übersicht am Anfang komisch aus weil die Punkte fest aufeinander
/// liegen“. The tests before knew one place and long trips only, and none asked how near one another the places come on the album's page.
@Suite("Reisealbum: the places of a short trip")
struct TravelBookShortTripTests {
    /// A weekend by chance: up to eight places within one to twenty kilometres, every other time from the same bed.
    static func trip(_ seed: Int) -> [GeoCoordinate] {
        var dice = TravelBookDice(seed + 1)
        let reach = exp(dice.roll(log(1_000), log(20_000))), home = GeoCoordinate(latitude: dice.roll(-50, 65), longitude: dice.roll(-170, 170))
        let plane = AzimuthalEquidistantProjection(center: home), returns = dice.roll() < 0.5
        var places = [home]
        for _ in 0..<(1 + Int(dice.roll() * 6.99)) {
            let away = reach * dice.roll().squareRoot(), turn = dice.roll(0, 2 * .pi)
            places.append(plane.unproject(x: cos(turn) * away, y: sin(turn) * away))
            if returns { places.append(home) }
        }
        return places
    }

    /// Where something `high` over the page stands on the screen while the country is looked at.
    private static func seen(_ x: Double, _ z: Double, high: Double = 0) throws -> (x: Double, y: Double) {
        try #require(TravelBookOpening.looking.shown(Vector3(x: x, y: high, z: z), width: 402, height: 874))
    }

    private static func country(_ places: [GeoCoordinate], _ sheet: TravelBookSheet) -> TravelBookCountry {
        let stops = places.map { sheet.point($0) }, photos = places.indices.prefix(5).map { TravelBookCountry.Photo(stop: $0, aspect: 1.5, part: [0, 0, 1, 1]) }
        return TravelBookCountry(stops: stops, way: TravelBookWay(stops).points, relief: .flat, ground: nil, latitude: places[0].latitude,
                                 photos: photos, name: [], date: nil, seed: 31)
    }

    @Test("No two places stand in one another's houses: what lies too near is one point in their middle, and every place is in one", arguments: 0..<60)
    func placesStandApart(seed: Int) throws {
        let places = Self.trip(seed), sheet = try #require(TravelBookSheet(places: places)), stops = places.map { sheet.point($0) }
        let towns = TravelBookCountry.towns(stops), points = try towns.map { try Self.seen($0.x, $0.z) }
        #expect(towns.flatMap(\.stops).sorted() == Array(places.indices))
        for (a, b) in points.indices.flatMap({ a in (a + 1..<points.count).map { (a, $0) } }) {
            let (across, down) = (abs(points[a].x - points[b].x), abs(points[a].y - points[b].y))
            #expect(across >= TravelBookCountry.townWidth || down >= TravelBookCountry.townHeight, "\(across) x \(down) points apart")
        }
        for town in towns {
            let own = town.stops.map { stops[$0] }, xs = own.map(\.x), zs = own.map(\.z)
            #expect((xs.min() ?? 0) - 1e-6...(xs.max() ?? 0) + 1e-6 ~= town.x && (zs.min() ?? 0) - 1e-6...(zs.max() ?? 0) + 1e-6 ~= town.z)
        }
        #expect(Self.country(places, sheet).houses.count == 5 * min(towns.count, TravelBookCountry.mostTowns))
    }

    @Test("A short trip fills its part of the page down to 6 km across; a single place shows 14 km around it as before")
    func comesNearer() throws {
        let base = GeoCoordinate(latitude: 48.4, longitude: 9.2), plane = AzimuthalEquidistantProjection(center: base)
        func across(_ kilometres: Double) throws -> (metres: Double, points: Double) {
            let places = [base, plane.unproject(x: kilometres * 1_000, y: 0)], sheet = try #require(TravelBookSheet(places: places))
            return (sheet.metresPerPoint(z: 0) * TravelBookSheet.room.width, sheet.point(places[1]).x - sheet.point(places[0]).x)
        }
        for (kilometres, metres, points) in [(0.0, 14_000.0, 0.0), (0.5, 14_000, 11.5), (2, 6_000, 107), (6, 6_000, 322), (9, 9_000, 322), (60, 60_000, 322)] {
            let shown = try across(kilometres)
            #expect(abs(shown.metres / metres - 1) < 0.02 && abs(shown.points - points) < 3, "\(kilometres) km: \(shown)")
        }
    }

    @Test("Photos stand beside the houses, not before them, wherever there is room, and hardly one is left out")
    func photosHideNoHouses() throws {
        var hidden = 0, all = 0, prints = 0, wanted = 0
        for seed in 0..<60 {
            let places = Self.trip(seed), sheet = try #require(TravelBookSheet(places: places)), country = Self.country(places, sheet)
            let towns = try TravelBookCountry.towns(places.map { sheet.point($0) }).prefix(TravelBookCountry.mostTowns)
                .map { try Self.seen($0.x, $0.z, high: 8) }
            let boxes = try country.prints.map { print in
                let foot = try Self.seen(print.x, print.z, high: 20), head = try Self.seen(print.x, print.z, high: 28 + print.high)
                return (x: foot.x, half: (foot.y - head.y) / (print.high + 8) * (print.wide + 8) / 2, top: head.y, bottom: foot.y)
            }
            hidden += towns.filter { town in boxes.contains { abs($0.x - town.x) < $0.half && town.y > $0.top && town.y < $0.bottom } }.count
            all += towns.count
            prints += country.prints.count
            wanted += min(places.count, TravelBookCountry.mostPrints)
        }
        // Now 27 of 225 places hidden with 254 of 268 photos; before 38 of only 161 that could be told apart, with 211 photos.
        #expect(Double(hidden) < 0.14 * Double(all), "\(hidden) of \(all) hidden")
        #expect(Double(prints) > 0.92 * Double(wanted), "\(prints) of \(wanted) photos")
    }

    @Test("Flat land under a short trip does not rise higher than under a single place")
    func flatLandStaysFlat() throws {
        let world = try #require(TravelBookLandTests.world), base = GeoCoordinate(latitude: 52.4, longitude: 9.7)
        // Seventeen metres up and down, as round many a town.
        let land = (0..<65_536).map { (point: Int) -> UInt8 in 20 + UInt8((point / 8 + point / 2_048) % 4) }
        func highest(_ places: [GeoCoordinate]) throws -> Float {
            let sheet = try #require(TravelBookSheet(places: places))
            return TravelBookRelief(sheet, from: world) { _ in land }.heights.max() ?? 0
        }
        let one = try highest([base]), short = try highest([base, GeoCoordinate(latitude: 52.41, longitude: 9.72)])
        #expect(one > 1 && short > 1 && short < one * 1.15, "\(short) and \(one)")
    }
}
