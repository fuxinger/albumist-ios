import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

/// Photos at the airport near home on the way out and back through the whole analysis (E30-91 R4, `Trip.homeAirport`): they
/// are in the trip's album and in every count of its photos and days, and on no map, in no country and no town.
@Suite("Photos at the airport near home, through the analysis")
struct HomeAirportPipelineTests {
    static let airport = GeoCoordinate(latitude: 48.3538, longitude: 11.7861)
    static let answers = FakeGeocoder.defaultAnswers + [
        (airport, PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern", locality: "Oberding")),
    ]

    @Test func thePhotosAtTheAirportCountEverywhereAndLieNowhere() async throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2025-02-01", to: "2025-07-31", at: Fixture.Places.munichHome, perDay: 2, hour: 9, skipping: [("2025-05-09", "2025-05-20")])
        let out = lib.photo(at: Fixture.date("2025-05-09 17:10"), Self.airport)
        let there = lib.daily(from: "2025-05-10", to: "2025-05-12", at: Fixture.Places.rome, perDay: 6, hour: 9)
        let back = lib.photo(at: Fixture.date("2025-05-13 08:30"), Self.airport)
        let album = Set(there + [out, back])
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.privacy.allowOnlineGeocoding = true
        let store = try AlbumistStore(url: nil), now = Fixture.date("2025-11-16")
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: lib.assets, inventory: CollectionInventory()),
                                        analyzer: FakeContentAnalyzer(), geocoder: FakeGeocoder(answers: Self.answers), map: PipelineTests.map,
                                        conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar,
                                        time: ManualTime().source, now: { now })
        _ = try await pipeline.run()
        let snapshot = try #require(try await pipeline.latestProposals())
        let facts = try await pipeline.currentFacts()
        let trips = try #require(try await store.value([Trip].self, forKey: AnalysisPipeline.Key.trips))
        let trip = try #require(trips.first)
        #expect(trips.count == 1)

        // The album, and no other suggestion that comes from the airport.
        let proposal = try #require(snapshot.proposals.first { $0.kind == .trip })
        #expect(proposal.assetIDs == album && proposal.title == "Rom, Mai 2025", "\(proposal.title)")
        #expect(proposal.dateRange == DateInterval(start: Fixture.date("2025-05-09 17:10"), end: Fixture.date("2025-05-13 08:30")))
        #expect(!snapshot.proposals.contains { $0.id != proposal.id && !$0.assetIDs.isDisjoint(with: [out, back]) })

        // The trip's page: every photo and day, but its places are Rome's alone.
        let own = facts.filter { $0.tripID == trip.id }
        #expect(Set(own.map(\.id)) == album && own.filter(\.atHome).map(\.id).sorted() == [out, back].sorted())
        let geometry = TripGeometry.build(trip: trip, facts: own, airborne: [], timeZone: Fixture.utc)
        #expect(geometry.photoCount == 20 && geometry.places.count == 1 && geometry.places.allSatisfy { $0.photoCount == 18 })
        #expect(geometry.firstDay.day == 9 && geometry.lastDay.day == 13)
        let photos = TripPhotos.collect(geometry: geometry, facts: facts)
        #expect(Set(photos.all) == album && Set(photos.byPlace.flatMap { $0 }) == Set(there) && Set(photos.film) == Set(there))
        // Nor does the map draw them or the film fly there (`DrawnPhotos`).
        let made = MapSummary.make(MapInput(facts: facts, trips: trips))
        #expect(Set(TripPhotos.locations(of: own, drawn: made.drawn).keys) == Set(there))
        #expect(made.summary.trip(trip.id)?.geometry.places.map(\.photoCount) == [18])

        // One trip, to Italy: the airport adds neither a trip to Germany nor a town.
        #expect(CountryPhotos.collect(countryCode: "DE", facts: facts).tripCount == 0)
        #expect(CountryPhotos.collect(countryCode: "IT", facts: facts).tripCount == 1)
        let count = TravelCount.make(MapInput(facts: facts, trips: trips).countInput)
        let atlas = TravelAtlas(count: count)
        #expect(atlas.tripCount == 1 && atlas.trips.map(\.place) == ["Rom"] && atlas.trips.map(\.photoCount) == [20])
        #expect(atlas.favoriteTripCity == "Rom" && atlas.longestTripDays == 5)
        #expect(count.countryCodes == ["IT"] && count.towns.map(\.name) == ["Rom"])
    }
}
