import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// Names and folders of trips against the places of their photos. Two faults planted in the names on 21.12.2026 (a trip
/// never named after its town; the folder of the country with the fewest photos) left all random tests green.
extension LibraryKindTests {
    /// A trip that holds one planned trip is named after a town, a region, a lake or a country of its photos; after the
    /// night after the town that holds nearly all of them (`mainTown`); its folder is the country with most of its photos
    /// (E30-23, E30-91 R2: of two with as many the first; one photo in twenty apart either is right here). After the night
    /// no title names a place twice (before it the same towns do, and a library checked only up to there hides the rest).
    static func namesFit(_ result: Result, night: Bool) -> String? {
        for trip in result.tripSuggestions {
            guard result.library.trips.contains(where: { trip.assetIDs.isSubset(of: $0.photos) }) else { continue }
            let spots = trip.assetIDs.compactMap { result.places[$0].map(Spot.init) }
            guard !spots.isEmpty else { continue }
            if let text = nameFits(trip, spots: spots, night: night) { return "„\(trip.title)“ in \(trip.folderPath): " + text }
        }
        for trip in result.tripSuggestions where night {
            if let twice = namedTwice(trip.title) { return "„\(trip.title)“ in \(trip.folderPath): names \(twice) twice" }
        }
        return nil
    }

    /// A place the title lists twice: „Singapur, Singapur & Johor Bahru, März 2022“.
    static func namedTwice(_ title: String) -> String? {
        var seen = Set<String>()
        return title.replacingOccurrences(of: " & ", with: ", ").components(separatedBy: ", ").first { !seen.insert($0).inserted }
    }

    /// Where a photo was taken, with the names the geocoder and the app's own map give the place.
    struct Spot {
        let place: GeoCoordinate
        let name: PlaceComponents?
        let map: PlaceComponents?
        /// Whether the app's map is certain of the country; near a border it is not, and the photo waits for the place search. The app
        /// asks it for the middle of the photo's square of 100 m (Z229): beside Genf the map was certain of the photo and not of the
        /// middle, so one of three French photos waited, and France did not count before the night (years 7451 and 7532, Z587).
        let mapIsCertain: Bool
        /// The town, when every other one is at least five kilometres farther.
        let clearTown: String?

        init(_ place: GeoCoordinate) {
            let match = DecisionLifecycleTests.map.lookup(place), near = TownGeocoder.near(place)
            self.place = place
            let answer = TownGeocoder.answer(near, map: match)
            name = answer
            map = match.components(language: .german)
            mapIsCertain = match.countryIsCertain && DecisionLifecycleTests.map.lookup(GeoCell(place, sizeMeters: 100).center).countryIsCertain
            let isClear = near.count == 1 || near.count > 1 && near[1].distance - near[0].distance >= 5_000
            clearTown = near.first.flatMap { $0.distance <= 20_000 && isClear && $0.town.name == answer?.locality ? $0.town.name : nil }
        }
    }

    static func nameFits(_ trip: AlbumProposal, spots: [Spot], night: Bool) -> String? {
        let names = Set(spots.flatMap { answer in
            [answer.name, answer.map].compactMap { $0 }.flatMap { [$0.locality, $0.administrativeArea, $0.inlandWater, $0.country] }
        }.compactMap { $0 })
        if !names.contains(where: trip.title.contains) { return "names no place of its \(spots.count) photos (\(names.sorted().prefix(6)))" }
        if night, let town = mainTown(spots), !trip.title.contains(town) {
            return "is not named after \(town), where most of its \(spots.count) photos were taken"
        }
        let folders = countriesWithMost(spots, night: night)
        if !folders.isEmpty, !folders.contains(where: { countryNames($0).contains(trip.folderPath.last ?? "") }) {
            return "is not in the folder of the country with most of its \(spots.count) photos (\(folders.sorted()))"
        }
        return nil
    }

    /// The countries that may hold the most photos, one in twenty apart. Where the map is certain of the country, a photo is in
    /// the one the place search names; near a border, where the map draws coarser and the app names a field of up to a few
    /// kilometres after one of its photos, in either. Until the night has looked up every place, so are photos the map is certain
    /// of, next to others across the border: Kreuzlingen under the name of Konstanz (Z467).
    static func countriesWithMost(_ spots: [Spot], night: Bool) -> Set<String> {
        var sure: [String: Int] = [:], possible: [String: Int] = [:]
        for spot in spots {
            let names = [spot.name, spot.map].compactMap { $0?.isoCountryCode }
            var codes = Set(spot.mapIsCertain ? Array(names.prefix(1)) : names)
            if !night {
                codes.formUnion(spots.filter { GeoMath.distance($0.place, spot.place) <= 10_000 }.compactMap { $0.name?.isoCountryCode })
            }
            for code in codes { possible[code, default: 0] += 1 }
            // Before the night a photo near a border or on the coast may have no country yet: it speaks for its own and against none
            // (Z578: 4 of 13 in Basel waited, and 11 in Maastricht gave the folder until then).
            if codes.count == 1, night || spot.mapIsCertain, let code = codes.first { sure[code, default: 0] += 1 }
        }
        return Set(possible.filter { country in
            country.value + spots.count / 20 >= sure.filter { $0.key != country.key }.values.max() ?? 0
        }.keys)
    }

    /// The town that must name the trip: it holds at least 60 % of the photos and nearly all lie within 50 km of it (A70).
    /// Here 70 % and all, and only photos clearly in the town (`Spot.clearTown`): the app names all photos of a field of up to
    /// a few kilometres after one of them.
    static func mainTown(_ spots: [Spot]) -> String? {
        let towns = Dictionary(grouping: spots.filter { $0.clearTown != nil }) { $0.clearTown ?? "" }
        guard let (town, photos) = towns.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }), photos.count * 10 >= spots.count * 7,
              let center = GeoMath.centroid(photos.map(\.place)),
              spots.allSatisfy({ GeoMath.distance($0.place, center) <= 45_000 }) else { return nil }
        return town
    }

    // MARK: Sixty trips with a known name

    /// A day of a reference trip.
    struct ReferenceDay: Decodable, Sendable {
        let day: Int
        let place: Int
        let photos: [String]
    }

    /// A trip with the folder and the names it must get, written from the rules and the places without the app
    /// (`Fixtures/TripPlaces/trips-v1.json`, research `kampagnen/linux/orte/REISEN.md`, 22.12.2026).
    struct ReferenceTrip: Decodable, Sendable, CustomTestStringConvertible {
        let id: Int
        let kind: String
        let days: [ReferenceDay]
        let folder: String
        let titleContainsAny: [String]
        let cityAt60Percent: String?

        var testDescription: String { "\(id) \(kind)" }
    }

    static let referenceTrips: [ReferenceTrip] = {
        let trips = try? JSONDecoder().decode([ReferenceTrip].self, from: fixture("TripPlaces/trips-v1"))
        return trips ?? []
    }()

    /// Eleven photos in Maastricht and thirteen in Basel, some of them so near the border that the app has no country for them before the
    /// night (Z578, route 6612): until then either country may give the folder, after it only Switzerland; and with all of them clearly in
    /// Basel only Switzerland from the start.
    @Test func aPhotoWaitingForItsCountrySpeaksAgainstNone() throws {
        let maastricht = Spot(GeoCoordinate(latitude: 50.848, longitude: 5.689))
        // From the south of the town towards the border: the first the map is not certain of.
        let basel = stride(from: 47.530, through: 47.600, by: 0.002).map { Spot(GeoCoordinate(latitude: $0, longitude: 7.590)) }
        let clear = try #require(basel.first), waiting = try #require(basel.first { !$0.mapIsCertain })
        try #require(maastricht.mapIsCertain && clear.mapIsCertain)
        try #require([clear, waiting].allSatisfy { $0.name?.isoCountryCode == "CH" && $0.map?.isoCountryCode == "CH" })
        func trip(_ certain: Int) -> [Spot] {
            Array(repeating: maastricht, count: 11) + Array(repeating: clear, count: certain) + Array(repeating: waiting, count: 13 - certain)
        }
        #expect(Self.countriesWithMost(trip(9), night: false) == ["CH", "NL"])
        #expect(Self.countriesWithMost(trip(9), night: true) == ["CH"])
        #expect(Self.countriesWithMost(trip(13), night: false) == ["CH"])
    }

    /// The photo of 19.12.2023 in years 7451 (Z587): the map is certain of France where it was taken, but not in the middle of its square.
    @Test func thePhotoWaitsWhenTheMiddleOfItsSquareIsNearABorder() throws {
        let annemasse = GeoCoordinate(latitude: 46.1967211174991, longitude: 6.2376721358092455)
        try #require(DecisionLifecycleTests.map.lookup(annemasse).countryIsCertain)
        #expect(!Spot(annemasse).mapIsCertain)
        #expect(Spot(GeoCoordinate(latitude: 46.20801410707869, longitude: 6.14465166283895)).mapIsCertain)
    }

    @Test func theReferenceTripsAreThere() {
        #expect(Self.referenceTrips.count == 60)
        #expect(Self.referenceTrips.allSatisfy { trip in trip.days.allSatisfy { day in Self.towns.contains { $0.id == day.place } } })
    }

    /// Home is Honolulu, far from all of them and at home in no folder but its own.
    @Test(arguments: referenceTrips)
    func aTripHasTheNameAndFolderOfItsPlaces(_ reference: ReferenceTrip) async throws {
        let home = try #require(Self.hometowns.first { $0.name == "Honolulu" })
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-01", to: "2025-04-20", at: home.place, perDay: 1, hour: 20)
        builder.daily(from: "2025-06-01", to: "2025-08-31", at: home.place, perDay: 1, hour: 20)
        var ids: [AssetID] = []
        for day in reference.days {
            let town = try #require(Self.towns.first { $0.id == day.place })
            let noon = Fixture.date("2025-05-04").addingTimeInterval((Double(day.day) * 24 + 10 - town.longitude / 15) * 3_600)
            for index in day.photos.indices { ids.append(builder.photo(at: noon.addingTimeInterval(Double(index) * 1_200), town.place, jitterMeters: 20)) }
        }
        let library = Library(assets: builder.assets, trips: [], albums: [], description: "reference trip \(reference.id)")
        let analysis = try Self.analysis(library)
        _ = try await analysis.pipeline.run()
        _ = try await analysis.pipeline.run(mode: .refinement)
        let snapshot = try #require(try await analysis.pipeline.latestProposals())
        let trip = try #require(snapshot.proposals.first { $0.kind == .trip && $0.assetIDs == Set(ids) })
        let folders = Set(Self.towns.filter { $0.country == reference.folder }.flatMap { Self.countryNames($0.code) })
        #expect(trip.folderPath.count == 2 && trip.folderPath[0] == "Reisen" && folders.contains(trip.folderPath[1]), "\(trip.title), \(trip.folderPath)")
        #expect((reference.titleContainsAny + folders).contains(where: trip.title.contains), "\(trip.title)")
        if let city = reference.cityAt60Percent { #expect(trip.title.contains(city), "\(trip.title)") }
    }
}
