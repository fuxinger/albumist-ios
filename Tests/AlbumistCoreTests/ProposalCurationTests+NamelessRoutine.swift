import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// Routine visits to a place no map names stay trips of their own (Fuchs 16.12.2026, E30-69; BEFUNDE Z251).
extension ProposalCurationRuleTests {
    /// A spot on the water that these tests give no name (the real offline map knows its country, Denmark).
    static let namelessSpot = GeoCoordinate(latitude: 54.60, longitude: 11.90)
    /// A harbour town 50 km from it.
    static let harbourSpot = GeoCoordinate(latitude: 54.43, longitude: 11.19)
    static let harbour = PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Schleswig-Holstein",
                                         locality: "Fehmarn")

    /// Facts as the offline map gives them: the harbour town near it, nothing on the open water, the home town elsewhere.
    func offlineFacts(_ lib: LibraryBuilder) -> [AssetFacts] {
        lib.assets.map { asset -> AssetFacts in
            guard let c = asset.usableLocation else { return AssetFacts(asset: asset) }
            if GeoMath.distance(c, Self.namelessSpot) < 10_000 { return AssetFacts(asset: asset) }
            let place = GeoMath.distance(c, Self.harbourSpot) < 10_000 ? Self.harbour : Self.munich
            return AssetFacts(asset: asset, place: place, placeSource: .gpsReverseGeocoded)
        }
    }

    /// Day trips within a year to a spot no place names: each visit is a trip, as one visit there is, and every photo of
    /// them is in a suggestion. Three such visits are routine visits, and a routine visit is no trip of its own only where
    /// the album of its destination holds it; a destination without a name has no album. Before, three visits had no
    /// suggestion at all, 0 of 45 photos and no stand-in (Fable round A148, F1).
    @Test(arguments: [1, 3])
    func visitsToAPlaceWithoutANameStayTrips(visits: Int) {
        var lib = everydayLibrary()
        let days = Array(["2025-03-08", "2025-05-10", "2025-07-12"].prefix(visits))
        var photos = Set<AssetID>()
        for day in days { photos.formUnion(trip(&lib, Self.namelessSpot, from: day, to: day, perDay: 15)) }
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets)
        let suggestions = germanEngine { $0.trips.includeDayTrips = true }
            .suggestions(for: AnalysisSnapshot(facts: offlineFacts(lib), trips: trips))
        let tripsThere = suggestions.open.filter { $0.kind == .trip && !photos.isDisjoint(with: $0.assetIDs) }
        #expect(tripsThere.count == visits)
        #expect(tripsThere.map(\.assetIDs.count) == Array(repeating: 15, count: visits))
        #expect(Set(tripsThere.map(\.title)).count == visits, "\(tripsThere.map(\.title))")
        #expect(tripsThere.allSatisfy { $0.title.hasPrefix("Unbekannter Aufnahmeort") }, "\(tripsThere.map(\.title))")
        let held = suggestions.open.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        #expect(held.isSuperset(of: photos), "\(held.intersection(photos).count) of \(photos.count) photos in a suggestion")
        // No album without a name, and nothing stands in for the trips.
        #expect(!suggestions.open.contains { $0.kind != .trip && !photos.isDisjoint(with: $0.assetIDs) })
        #expect(!suggestions.standIns.contains { $0.reason == .routineVisit })
    }

    /// A weekend at the anchorage and in the harbour town, three times within a year: the harbour town has its album, the
    /// open water none. Each weekend stays a trip with both days; as a routine visit of the harbour town the days at the
    /// anchorage were in no suggestion.
    @Test func weekendsAlsoAtAPlaceWithoutANameStayTrips() {
        let weekends = [("2025-03-08", "2025-03-09"), ("2025-05-10", "2025-05-11"), ("2025-07-12", "2025-07-13")]
        var lib = everydayLibrary(away: weekends)
        var photos = Set<AssetID>()
        for (saturday, sunday) in weekends {
            photos.formUnion(trip(&lib, Self.namelessSpot, from: saturday, to: saturday, perDay: 15))
            photos.formUnion(trip(&lib, Self.harbourSpot, from: sunday, to: sunday, perDay: 15))
        }
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets)
        let suggestions = germanEngine().suggestions(for: AnalysisSnapshot(facts: offlineFacts(lib), trips: trips))
        let tripsThere = suggestions.open.filter { $0.kind == .trip && !photos.isDisjoint(with: $0.assetIDs) }
        #expect(tripsThere.map(\.assetIDs.count) == [30, 30, 30], "\(tripsThere.map(\.title))")
        let held = suggestions.open.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        #expect(held.isSuperset(of: photos), "\(held.intersection(photos).count) of \(photos.count) photos in a suggestion")
        #expect(!suggestions.standIns.contains { $0.reason == .routineVisit && tripsThere.map(\.id).contains($0.dropped) })
    }

    /// A weekend in the harbour town with a few photos from the water stays a routine visit in the town's album, as before:
    /// a visit with days at a place without a name stays a routine visit where the albums of its other destinations hold
    /// most of it (`ProposalEngine.routineShare`, 60 %), like any routine visit. Second check of E30-69, M1: two photos
    /// from the ferry on eight weekends made eight trips beside the album. At 20 photos in the town, 13 on the water are
    /// 60.6 % in the town (album), 14 are 58.8 % (each weekend a trip with all its photos).
    @Test(arguments: [(weekends: 3, atSea: 4, inAlbum: true), (weekends: 8, atSea: 2, inAlbum: true),
                      (weekends: 3, atSea: 13, inAlbum: true), (weekends: 3, atSea: 14, inAlbum: false)])
    func aFewPhotosOnTheWaterKeepARoutineVisitInItsAlbum(weekends: Int, atSea: Int, inAlbum: Bool) {
        let dates = (0..<weekends).map { i in
            let saturday = Fixture.calendar.date(byAdding: .day, value: 28 * i, to: Fixture.date("2025-02-08"))!
            let sunday = Fixture.calendar.date(byAdding: .day, value: 1, to: saturday)!
            return (Self.day(saturday), Self.day(sunday))
        }
        var lib = everydayLibrary(away: dates)
        var town = Set<AssetID>(), water = Set<AssetID>()
        for (saturday, sunday) in dates {
            town.formUnion(trip(&lib, Self.harbourSpot, from: saturday, to: saturday, perDay: 20))
            water.formUnion(trip(&lib, Self.namelessSpot, from: sunday, to: sunday, perDay: atSea))
        }
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets)
        let suggestions = germanEngine().suggestions(for: AnalysisSnapshot(facts: offlineFacts(lib), trips: trips))
        let tripsThere = suggestions.open.filter { $0.kind == .trip && !town.isDisjoint(with: $0.assetIDs) }
        let album = suggestions.open.first { $0.kind != .trip && $0.assetIDs.isSuperset(of: town) }
        // The weekends that are trips hold all photos of the town: no album of it beside them (E30-116).
        #expect(album?.title == (inAlbum ? "Fehmarn" : nil))
        let visits = suggestions.standIns.filter { $0.suggestion == album?.id && $0.reason == .routineVisit }
        if inAlbum {
            #expect(tripsThere.isEmpty, "\(tripsThere.map(\.title))")
            #expect(visits.count == weekends)
            // The photos from the water too (Z330): they were in no suggestion.
            #expect(album?.assetIDs == town.union(water))
        } else {
            #expect(tripsThere.map(\.assetIDs.count) == Array(repeating: 20 + atSea, count: weekends), "\(tripsThere.map(\.title))")
            #expect(visits.isEmpty)
        }
    }

    static func day(_ date: Date) -> String {
        let c = Fixture.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The other side stays: three visits within a year to a place with a name are routine visits, no trips: the album of
    /// that place holds them (E30-50), here the town's album, which the album of the visits gives way to (I-11).
    @Test func visitsToANamedPlaceStayInItsAlbum() {
        var lib = everydayLibrary()
        var photos = Set<AssetID>()
        for day in ["2025-03-08", "2025-05-10", "2025-07-12"] {
            photos.formUnion(trip(&lib, Self.harbourSpot, from: day, to: day, perDay: 15))
        }
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets)
        let suggestions = germanEngine { $0.trips.includeDayTrips = true }
            .suggestions(for: AnalysisSnapshot(facts: offlineFacts(lib), trips: trips))
        #expect(suggestions.open.filter { $0.kind == .trip && !photos.isDisjoint(with: $0.assetIDs) }.isEmpty)
        let album = suggestions.open.first { $0.kind != .trip && Set($0.assetIDs).isSuperset(of: photos) }
        #expect(album?.title == "Fehmarn")
        let visits = suggestions.standIns.filter { $0.suggestion == album?.id && $0.reason == .routineVisit }
        #expect(visits.count == 3 && Set(visits.compactMap(\.dropped)).count == 3)
        #expect(visits.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) } == photos)
    }
}
