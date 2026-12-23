import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

/// The smallest cases of what a photo counts as: sorted or not (E30-91), and which countries are visited (E30-92).
extension SmallestCasesTests {
    // MARK: Sorted or not

    static func proposal(_ id: String, _ kind: ProposalKind, _ title: String, _ ids: [AssetID]) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: kind, title: title, folderPath: [], assetIDs: Set(ids), reliability: .likely, reasons: [])
    }

    /// What each photo counts as, when `albums` are the ones in Photos.
    static func status(_ facts: [AssetFacts], open proposals: [AlbumProposal], notNow: [AlbumProposal] = [], albums: [CollectionSnapshot] = [],
                       settings: OrganizationSettings) -> Set<OverallStatus> {
        let matches = AlbumMatcher().match(proposals, against: CollectionInventory(albums))
        let snapshot = ProposalSnapshot(generatedAt: Fixture.date("2024-07-01"), scope: .all, proposals: proposals, matches: matches,
                                        dismissed: notNow)
        let states = LibraryStatus.compute(facts: facts, snapshot: snapshot, settings: settings, contentAnalyzed: Set(facts.map(\.id)),
                                           calendar: Fixture.calendar)
        let resolver = OrganizationStatusResolver(primaryAreas: settings.primaryAreas)
        return Set(facts.compactMap { states[$0.id].map(resolver.overall) })
    }

    static func hours(_ count: Int, at place: GeoCoordinate) -> [AssetSnapshot] {
        var library = LibraryBuilder()
        for hour in 0..<count { _ = library.photo(at: Fixture.date("2024-05-01").addingTimeInterval(Double(hour) * 3_600), place) }
        return library.assets
    }

    /// 17 (E30-91, R12): in one of the albums it fits is sorted; it need not be in all.
    @Test func inOneFittingAlbumIsSorted() {
        let rome = PlaceComponents(isoCountryCode: "IT", country: "Italien", locality: "Rom")
        let photos = Self.hours(12, at: GeoCoordinate(latitude: 41.8986, longitude: 12.4769))
        let album = CollectionSnapshot(id: CollectionID("rom"), title: "Rom", assetIDs: Set(photos.map(\.id)))
        let facts = photos.map { AssetFacts(asset: $0, place: rome, placeSource: .gpsReverseGeocoded, albumIDs: [album.id]) }
        let town = Self.proposal("rom", .placeCollection(.locality), "Rom", facts.map(\.id))
        // Forty more photos of Italy, so that the album „Rom“ does not pass for „Italien“.
        let country = Self.proposal("it", .placeCollection(.country), "Italien", facts.map(\.id) + (0..<40).map { AssetID("more-\($0)") })
        var settings = OrganizationSettings()
        settings.primaryAreas = [.places]
        #expect(Self.status(facts, open: [town, country], albums: [album], settings: settings) == [.fullyOrganized])
    }

    /// 19 (E30-91, R16): „Nicht jetzt“ puts off a suggestion; its photos stay unsorted.
    @Test func notNowLeavesThePhotosUnsorted() {
        let facts = Self.hours(5, at: Cases.granada.place).map { AssetFacts(asset: $0, tripID: AlbumistID("trip")) }
        let trip = Self.proposal("trip", .trip, "Granada, Mai 2024", facts.map(\.id))
        var settings = OrganizationSettings()
        settings.primaryAreas = [.trips]
        #expect(Self.status(facts, open: [], notNow: [trip], settings: settings) == [.unorganized])
    }

    /// 29 (E30-92, T2-F2): in the album of its trip is sorted, though the album of the month is only suggested.
    @Test func inTheTripAlbumIsSortedWithoutTheMonth() {
        let photos = Self.hours(5, at: Cases.granada.place)
        let album = CollectionSnapshot(id: CollectionID("trip"), title: "Granada, Mai 2024", assetIDs: Set(photos.map(\.id)))
        let facts = photos.map { AssetFacts(asset: $0, tripID: AlbumistID("trip"), albumIDs: [album.id]) }
        let trip = Self.proposal("trip", .trip, "Granada, Mai 2024", facts.map(\.id))
        let month = Self.proposal("month", .chronology(.month), "Mai 2024", facts.map(\.id) + (0..<60).map { AssetID("other-\($0)") })
        var settings = OrganizationSettings()
        settings.enabledAreas.insert(.chronology)
        settings.primaryAreas = [.trips]
        #expect(Self.status(facts, open: [trip, month], albums: [album], settings: settings) == [.fullyOrganized])
    }

    // MARK: Places

    /// 18 (E30-91, R15): an album of a place in the home country holds the trips there, no photo from home. With three
    /// photos of no trip there: with its trips alone the town has no album (E30-116).
    @Test func theAlbumOfTheHomeCountryHasNoPhotoFromHome() async throws {
        var life = Self.year(away: 100...103, 150...153)
        for day in [100, 101, 102, 103, 150, 151, 152, 153] { Self.photos(&life, Cases.berlin, day: day) }
        Self.photos(&life, Cases.berlin, day: 180, hours: Array(Self.five.prefix(3)))
        let analysis = try Cases.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home)
        _ = try await Cases.told(analysis)
        let facts = try await analysis.pipeline.currentFacts()
        let trips = try await AnalysisPipeline.storedTrips(in: analysis.store)
        let atHome = Set(facts.filter(\.atHome).map(\.id))
        var settings = LibraryPropertyTests.Analysis.settings
        settings.places.includesCountries = true
        let made = ProposalEngine(settings: settings, calendar: Fixture.calendar)
            .suggestions(for: AnalysisSnapshot(facts: facts, trips: trips, home: Self.home)).open
        let places = made.filter { if case .placeCollection = $0.kind { true } else { false } }
        #expect(!atHome.isEmpty && !places.isEmpty)
        #expect(places.allSatisfy { $0.assetIDs.isDisjoint(with: atHome) }, "\(places.map { "\($0.title) \($0.assetIDs.count)" })")
    }

    /// 30 (P1-11): Crimea is an area of its own, whatever country the search answers with.
    @Test func crimeaHasNoCountry() async throws {
        let answer = PlaceComponents(isoCountryCode: "RU", country: "Russland", administrativeArea: "Krim", locality: "Jalta")
        let places = try await SeaAndOverseasTests.away(at: GeoCoordinate(latitude: 44.4952, longitude: 34.1663), .init(place: answer)).places
        #expect(!places.isEmpty && places.allSatisfy { $0?.isoCountryCode == nil && $0?.disputedArea == "crimea" && $0?.locality == "Jalta" })
    }

    // MARK: Countries visited

    /// The count of these trips by hand, for the cases that need its input.
    static func count(_ told: Cases.Told, altitudes: [AssetID: Double] = [:], minimumPhotos: Int? = nil) async throws -> TravelCount {
        var rules = TravelCount.Rules()
        if let minimumPhotos { rules.minimumPhotos = minimumPhotos }
        return TravelCount.make(TravelCountInput(facts: try await told.analysis.pipeline.currentFacts(), trips: told.trips, homeSettings: home,
                                                 altitudes: altitudes, rules: rules))
    }

    /// 22 (E30-92, T1-F1): a trip counts as soon as it is found, before its album is made.
    @Test func aTripCountsBeforeItsAlbumIsMade() async throws {
        var life = Self.year(away: 100...100)
        Self.photos(&life, Cases.granada, day: 100)
        let told = try await Self.told(life)
        #expect(told.tripAlbums.count == 1 && told.count.trips.count == 1, "\(told.text)")
    }

    /// 23 (E30-92, T1-F2): a trip in the home country adds no country.
    @Test func aTripAtHomeAddsNoCountry() async throws {
        var life = Self.year(away: 100...100)
        Self.photos(&life, Cases.berlin, day: 100)
        let told = try await Self.told(life)
        #expect(told.tripAlbums.count == 1 && told.count.countryCodes.isEmpty, "\(told.text) \(told.count.countryCodes)")
    }

    /// 24 (E30-92, T1-F3): three photos make a country, not the five of an album.
    @Test func threePhotosMakeACountry() async throws {
        var life = Self.year(away: 100...101)
        Self.photos(&life, Cases.segovia, day: 100, hours: [10, 11, 12])
        Self.photos(&life, Cases.bordeaux, day: 101, hours: [12, 13])
        let told = try await Self.told(life)
        #expect(told.count.countryCodes == ["ES"] && told.count.towns.map(\.name) == ["Segovia"], "\(told.text) \(told.count.countryCodes)")
    }

    /// 25 (E30-92, T1-F5): Hong Kong is on the list, but no part of „x of 195 countries“.
    @Test func hongKongIsNoStateOfTheWorldsShare() async throws {
        var life = Self.year(away: 100...100)
        Self.photos(&life, Self.hongKong, day: 100)
        let told = try await Self.told(life)
        #expect(told.count.countryCodes == ["HK"] && told.count.stateCount == 0, "\(told.text) \(told.count.countryCodes)")
    }

    /// 26 (E30-92, T1-F8): exactly 24 hours at an airport are no change of planes any more. Two photos make no country, so
    /// the case asks for two.
    @Test func aDayAtTheAirportIsNoChangeOfPlanes() async throws {
        var life = Self.year(away: 96...110)
        Self.photos(&life, Cases.granada, day: 100)
        let landed = Life.moment(101, 12, Cases.oslo.timeZone)
        for later in [0, 86_400.0] {
            _ = life.builder.photo(at: landed.addingTimeInterval(later), GeoCoordinate(latitude: 60.1939, longitude: 11.1004), jitterMeters: 0)
        }
        Self.photos(&life, Cases.bordeaux, day: 103)
        let count = try await Self.count(Self.told(life), minimumPhotos: 2)
        #expect(count.trips.flatMap(\.transfers).isEmpty && count.countryCodes == ["ES", "NO", "FR"], "\(count.countryCodes)")
    }

    /// 27 (E30-92, T1-F9): a country passed by train counts; only a change of planes does not.
    @Test func aCountryPassedByTrainCounts() async throws {
        var life = Self.year(away: 98...104)
        Self.photos(&life, Cases.lyon, day: 100)
        Self.photos(&life, Self.brig, day: 101, hours: [12, 12.05, 12.1])
        Self.photos(&life, Self.milan, day: 101, hours: [17, 18, 19, 20, 21])
        let told = try await Self.told(life)
        #expect(told.count.countryCodes == ["FR", "CH", "IT"], "\(told.text) \(told.count.countryCodes)")
    }

    /// 28 (E30-92, T1-F10): a photo from the plane has the day of the place below it: 16:00 UTC over Japan is the next day.
    @Test func aPhotoFromThePlaneHasTheDayBelowIt() async throws {
        let firstOfMay = Self.day("2024-05-01")
        var life = Self.year(away: firstOfMay - 11...firstOfMay + 9)
        Self.photos(&life, Cases.tokyo, day: firstOfMay - 2)
        let afternoon = Life.moment(firstOfMay, 16, Fixture.utc)
        let flight = life.builder.photo(at: afternoon, GeoCoordinate(latitude: 36.6, longitude: 138.5), jitterMeters: 0)
        let told = try await Self.told(life)
        let count = try await Self.count(told, altitudes: [flight: 11_000])
        #expect(told.tripAlbums.first?.contains(flight) == true)
        #expect(count.trips.map(\.lastDay) == [LocalDay(year: 2024, month: 5, day: 2)], "\(count.trips.map(\.lastDay))")
    }
}
