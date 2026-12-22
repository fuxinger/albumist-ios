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
    /// (E30-23, E30-91 R2: of two with as many the first; one photo in twenty apart either is right here).
    static func namesFit(_ result: Result, night: Bool) -> String? {
        for trip in result.tripSuggestions {
            guard result.library.trips.contains(where: { trip.assetIDs.isSubset(of: $0.photos) }) else { continue }
            let spots = trip.assetIDs.compactMap { result.places[$0].map(Spot.init) }
            guard !spots.isEmpty else { continue }
            if let text = nameFits(trip, spots: spots, night: night) { return "„\(trip.title)“ in \(trip.folderPath): " + text }
        }
        return nil
    }

    /// Where a photo was taken, with the names the geocoder and the app's own map give the place.
    struct Spot {
        let place: GeoCoordinate
        let name: PlaceComponents?
        let map: PlaceComponents?
        /// The town, when every other one is at least five kilometres farther.
        let clearTown: String?

        init(_ place: GeoCoordinate) {
            let match = DecisionLifecycleTests.map.lookup(place), near = TownGeocoder.near(place)
            self.place = place
            let answer = TownGeocoder.answer(near, map: match)
            name = answer
            map = match.components(language: .german)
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
        // The first analysis may know the towns only from the app's own map, which draws some borders coarser.
        let folders = countriesWithMost(spots.compactMap { ($0.name ?? $0.map)?.isoCountryCode })
            .union(night ? [] : countriesWithMost(spots.compactMap { ($0.map ?? $0.name)?.isoCountryCode }))
        if !folders.isEmpty, !folders.contains(where: { countryNames($0).contains(trip.folderPath.last ?? "") }) {
            return "is not in the folder of the country with most of its \(spots.count) photos (\(folders.sorted()))"
        }
        return nil
    }

    /// The country with most photos, and every other with nearly as many.
    static func countriesWithMost(_ codes: [String]) -> Set<String> {
        let counts = Dictionary(grouping: codes) { $0 }.mapValues(\.count), most = counts.values.max() ?? 0
        return Set(counts.filter { ($0.value + codes.count / 20) >= most }.keys)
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
        let trips = try? JSONDecoder().decode([ReferenceTrip].self, from: tripPlaces("trips-v1"))
        return trips ?? []
    }()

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
