import Foundation
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport

/// There and back by plane on one day: a day in a town next to its airport is a visit, a few hours at an airport are none
/// (E30-106 rule 5), whatever photo there is of the way, at the airport one flew from or out of the window (BEFUNDE Z388,
/// Z389). No other library has such days, nor an airport outside the home area (second check of 22.12.2026, round 2, K5).
extension LibraryKindTests {
    struct AirportDay {
        /// In a town, or only at an airport.
        var inTown: Bool
        /// The photos there, and those of the way.
        var there: Set<AssetID>, way: Set<AssetID>
        /// The country, and what a failure calls the day.
        var code: String, text: String
    }

    /// Where such a day goes: the middle of the town, or of its airport.
    struct AirportTown {
        let town: Town, spot: GeoCoordinate, code: String, inTown: Bool
    }

    /// The towns 1.8 to 3.7 km from their airport: a photo 200 m from the middle is at the airport as the count of countries
    /// has it (4 km), and not at the building (1.5 km).
    static let townsNextToTheirAirport = towns.filter { town in
        Airports.airport(at: town.place, within: 1_800) == nil && Airports.airport(at: town.place, within: 3_700) != nil
    }

    /// The country of a place if the place search and the app's map agree on it.
    static func certainCountry(at place: GeoCoordinate) -> String? {
        let map = DecisionLifecycleTests.map.lookup(place)
        guard map.countryIsCertain, let code = map.country?.isoCode, TownGeocoder.answer(place)?.isoCountryCode == code else { return nil }
        return code
    }

    /// The airport farthest from home up to 80 km, outside the home area (from 35 km), in the same country. Nil where there is
    /// none. From one nearer by a photo ten hours before the next is no part of the trip: the way led past home, so the
    /// user may have been there again (`TripDetector.wentHomeUnseen`).
    static func airportOutsideTheHomeArea(of home: Town) -> GeoCoordinate? {
        Airports.all.filter { (35_000...80_000).contains(GeoMath.distance($0, home.place)) && certainCountry(at: $0) == home.code }
            .max { GeoMath.distance($0, home.place) < GeoMath.distance($1, home.place) }
    }

    /// A place in the home country next to an airport, too far from it to count as there: 6 km farther from home, north or
    /// south.
    static func besideTheAirport(_ airport: GeoCoordinate, of home: Town) -> GeoCoordinate? {
        let north = 6_000 / 111_195.0 * (airport.latitude < home.place.latitude ? -1 : 1)
        let place = GeoCoordinate(latitude: airport.latitude + north, longitude: airport.longitude)
        return certainCountry(at: place) == home.code && Airports.airport(at: place) == nil ? place : nil
    }

    /// The count and the suggestions agree on every such day: the town is visited and has its trip or album, the hours at an
    /// airport are no visit and no album. A trip with photos from elsewhere is left to the other rules, and so are hours too
    /// short for a trip (fewer than five photos): the count of trips does not see them, and they count for their place.
    static func airportDaysAreJudged(_ count: TravelCount, _ result: Result, in scene: Scene) -> String? {
        let counted = Dictionary(count.trips.map { ($0.id, $0) }) { first, _ in first }
        for day in scene.airportDays {
            let trips = result.trips.filter { trip in trip.geotaggedAssetIDs.contains { day.there.contains($0) } }
            guard trips.allSatisfy({ day.there.union(day.way).isSuperset(of: $0.geotaggedAssetIDs) }) else { continue }
            for trip in trips.compactMap({ counted[$0.id] }) where (trip.countries[day.code] != nil) != day.inTown {
                return "\(day.text): \(day.code) " + (day.inTown ? "does not count" : "counts")
            }
            let holders = result.snapshot.proposals.filter { !day.there.isDisjoint(with: $0.assetIDs) }
            if day.inTown, holders.isEmpty { return day.text + " is in no suggestion" }
            if !day.inTown, !trips.isEmpty, let album = holders.first(where: { $0.kind != .trip }) { return "\(day.text): „\(album.title)“ holds photos of it" }
        }
        return nil
    }
}

extension LibraryKindTests.Maker {
    /// In a third of the libraries one to four such days, all to the same place, with nobody at home. In a town two at most:
    /// from the third on they are in the album of the place, and such a visit counts for no country (T1-F1). Made last, with a
    /// random row of its own: the libraries stay as they were. Only between two planned trips with days at home on both
    /// sides, and not where photos at home are rare, somebody else's or of another time.
    mutating func airportDays(_ plans: [Plan], _ scene: inout Scene) {
        guard ![.wrongClock, .foreign, .twoHomes, .sparse].contains(kind) else { return }
        var random = LibraryPropertyTests.random(scene.seed, 0xE30_0388)
        guard Int.random(in: 0..<3, using: &random) == 0 else { return }
        let inTown = Bool.random(using: &random)
        guard let place = Self.place(inTown: inTown, from: [home, homeTown(on: totalDays)], &random) else { return }
        var taken: [Int] = []
        // On the way there the photos at home's end of the flight are at the airport, or with one in three next to it.
        let beside = Int.random(in: 0..<3, using: &random) == 0
        for _ in 0..<Int.random(in: 1...(inTown ? 2 : 4), using: &random) {
            let day = Int.random(in: 30..<(totalDays - 30), using: &random)
            guard isFree(day..<(day + 1), of: plans, margin: 8), taken.allSatisfy({ abs($0 - day) > 16 }), abs(day - moveDay) > 60 else { continue }
            taken.append(day)
            flyThere(place, beside: beside, on: day, &scene, &random)
        }
    }

    /// A town next to its airport or an airport, in another country and more than 400 km from every home.
    private static func place(inTown: Bool, from homes: [LibraryKindTests.Town],
                              _ random: inout RandomLibraryTests.Seeded) -> LibraryKindTests.AirportTown? {
        let towns = inTown ? LibraryKindTests.townsNextToTheirAirport : LibraryKindTests.destinations.map(\.city)
        let far = towns.compactMap { town -> LibraryKindTests.AirportTown? in
            guard let spot = inTown ? town.place : LibraryKindTests.airport(near: town), let code = LibraryKindTests.certainCountry(at: spot),
                  homes.allSatisfy({ $0.code != code && GeoMath.distance($0.place, spot) > 400_000 }) else { return nil }
            return .init(town: town, spot: spot, code: code, inTown: inTown)
        }
        return far.randomElement(using: &random)
    }

    private mutating func flyThere(_ place: LibraryKindTests.AirportTown, beside: Bool, on day: Int, _ scene: inout Scene,
                                   _ random: inout RandomLibraryTests.Seeded) {
        let home = homeTown(on: day), inTown = place.inTown
        let from = LibraryKindTests.airportOutsideTheHomeArea(of: home) ?? LibraryKindTests.airport(near: home)
        let hours = inTown ? Double.random(in: 3...9, using: &random) : Double.random(in: 0.5...5.5, using: &random)
        let count = Int.random(in: inTown ? 6...12 : 3...8, using: &random)
        let start = firstDay.addingTimeInterval((Double(day) * 24 + Double.random(in: 9...12, using: &random)) * 3_600)
        let first = Date(timeIntervalSince1970: (start.timeIntervalSince1970 - Double(place.town.timeZone.secondsFromGMT(for: start))).rounded())
        let last = first.addingTimeInterval((hours * 3_600).rounded())
        // Nobody took a photo at home meanwhile.
        let journey = LibraryRuleTests.travelTime(home.place, place.spot) + 4 * 3_600
        for asset in photos.assets {
            guard let date = asset.creationDate, asset.location != nil, date > first - journey, date < last + journey else { continue }
            left.insert(asset.id)
        }
        away.append(LibraryKindTests.Away(first: first, last: last, place: place.spot))
        var made = LibraryKindTests.AirportDay(inTown: inTown, there: [], way: [], code: place.code, text: "")
        for number in 0..<count {
            let date = first.addingTimeInterval((hours * 3_600 * Double(number) / Double(count - 1)).rounded())
            made.there.insert(photos.photo(at: date, place.spot, jitterMeters: 200))
        }
        var way: [String] = []
        if let from, beside || Bool.random(using: &random) {
            let flight = LibraryRuleTests.travelTime(from, place.spot) + 3_600
            let next = beside ? LibraryKindTests.besideTheAirport(from, of: home) : nil
            for number in 0..<Int.random(in: 1...3, using: &random) {
                made.way.insert(photos.photo(at: (first - flight - Double(number) * 600).rounded, next ?? from, jitterMeters: 200))
            }
            way.append((next == nil ? "" : "a place next to ") + "the airport \(Int(GeoMath.distance(from, home.place) / 1_000)) km from home")
        }
        if Bool.random(using: &random) {
            let window = Self.outOfTheWindow(from: home.place, to: place.spot)
            made.way.insert(photos.photo(at: first.addingTimeInterval(-window.seconds), window.place, jitterMeters: 0))
            way.append("a photo out of the window")
        }
        made.text = (inTown ? "a day in \(place.town.name)" : "\(String(format: "%.1f", hours)) hours at the airport of \(place.town.name)")
            + " on \(RandomLibraryTests.iso(first))" + (way.isEmpty ? "" : " with " + way.joined(separator: " and "))
        scene.unsettled.formUnion(made.there.union(made.way))
        scene.airportDays.append(made)
    }

    /// A photo out of the window some 300 km before landing, and how long before the first one on the ground: at 600 km/h.
    static func outOfTheWindow(from home: GeoCoordinate, to place: GeoCoordinate) -> (place: GeoCoordinate, seconds: TimeInterval) {
        let part = min(300_000 / max(GeoMath.distance(home, place), 1), 0.5)
        let east = (home.longitude - place.longitude + 540).truncatingRemainder(dividingBy: 360) - 180
        let longitude = (place.longitude + east * part + 540).truncatingRemainder(dividingBy: 360) - 180
        let window = GeoCoordinate(latitude: place.latitude + (home.latitude - place.latitude) * part, longitude: longitude)
        return (window, (GeoMath.distance(window, place) / (600_000 / 3_600)).rounded())
    }
}

private extension Date {
    /// In whole seconds, as the photos of these libraries.
    var rounded: Date { Date(timeIntervalSince1970: timeIntervalSince1970.rounded()) }
}
