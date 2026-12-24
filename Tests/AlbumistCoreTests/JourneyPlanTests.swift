import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport
import AlbumistWorldMap

/// A195: which years „Deine Zeitreise“ stops at and which photos it looks at first.
@Suite("Journey: years and candidates")
struct JourneyPlanTests {
    static let map: OfflineWorldMap = {
        do { return try WorldMapResource.load() } catch { fatalError("no world map: \(error)") }
    }()
    static let home = Fixture.Places.munichHome
    static let paris = GeoCoordinate(latitude: 48.8566, longitude: 2.3522)
    static let copenhagen = GeoCoordinate(latitude: 55.6761, longitude: 12.5683)
    static let hamburg = GeoCoordinate(latitude: 53.5511, longitude: 9.9937)
    static let salzburg = GeoCoordinate(latitude: 47.8095, longitude: 13.0550)

    /// Photos of one stay and its trip; the distance is the one from Munich.
    struct World {
        var library = LibraryBuilder()
        var assets: [AssetSnapshot] = []
        var trips: [Trip] = []

        mutating func stay(_ place: GeoCoordinate, _ from: String, _ to: String, perDay: Int = 6, kind: TripKind = .vacation,
                           distance: Double? = nil, change: (inout AssetSnapshot) -> Void = { _ in }) {
            let before = library.assets.count
            let ids = library.daily(from: from, to: to, at: place, perDay: perDay, hour: 9)
            assets += library.assets[before...].map { asset in
                var asset = asset
                change(&asset)
                return asset
            }
            let dates = library.assets[before...].compactMap(\.creationDate)
            trips.append(Trip(id: AlbumistID("trip-\(trips.count)"), start: dates.min()!, end: dates.max()!, geotaggedAssetIDs: ids,
                              inferredAssetIDs: [], centroid: place,
                              maxDistanceFromHomeMeters: distance ?? GeoMath.distance(place, JourneyPlanTests.home), distinctStops: 1, kind: kind))
        }

        func plan(home: (Date) -> JourneyPlan.Home = { _ in .place(JourneyPlanTests.home) }, asked: [GeoCoordinate] = [],
                  now: String = "2026-12-24") -> JourneyPlan {
            JourneyPlan(assets: assets, trips: trips, home: home, asked: asked, calendar: Fixture.calendar, now: Fixture.date(now),
                        lookup: { JourneyPlanTests.map.lookup($0) })
        }
    }

    @Test func everyYearWithASureTripOldestFirst() {
        var world = World()
        world.stay(Self.paris, "2019-05-01", "2019-05-05")
        world.stay(Fixture.Places.rome, "2017-05-01", "2017-05-05")
        world.stay(Self.copenhagen, "2023-05-01", "2023-05-05")
        let plan = world.plan()
        #expect(plan.years.map(\.year) == [2017, 2019, 2023])
        #expect(plan.years.map { $0.places.map(\.german) } == [["Italien"], ["Frankreich"], ["Dänemark"]])
        #expect(plan.years.map { $0.places.map(\.english) } == [["Italy"], ["France"], ["Denmark"]])
        #expect(plan.years.allSatisfy { $0.photoCount == 30 && $0.candidates.count == 30 })
        #expect(plan.isWorthwhile)
    }

    /// „Nur sichere Reisen: anderes Land oder weit entfernt“.
    @Test func onlySureTrips() {
        var world = World()
        // In the same country, 130 km away: no. Across the border for a day: no; for a weekend: yes. Far away at home: yes.
        world.stay(GeoCoordinate(latitude: 49.4521, longitude: 11.0767), "2015-05-01", "2015-05-05")
        world.stay(Self.salzburg, "2016-05-01", "2016-05-01", kind: .dayTrip, distance: 99_000)
        world.stay(Self.salzburg, "2017-05-01", "2017-05-02", kind: .weekendTrip)
        world.stay(Self.hamburg, "2018-05-01", "2018-05-05")
        world.stay(Self.paris, "2019-05-01", "2019-05-01", kind: .dayTrip)
        #expect(world.plan().years.map(\.year) == [2017, 2018, 2019])
        // Before the home that was found (a move) only what was far away from where they lived then.
        #expect(world.plan(home: { _ in .earlier }).years.map(\.year) == [2018, 2019])
        // „Kein Zuhause“: the user said that every trip counts.
        #expect(world.plan(home: { _ in .none }).years.map(\.year) == [2015, 2016, 2017, 2018, 2019])
    }

    /// No home was found: the detection calls every stay far away (`Trip.maxDistanceFromHomeMeters`), also days in one's own town
    /// (check of A195, M2).
    @Test func withoutAHomeNoTripIsSure() {
        var world = World()
        world.stay(Self.home, "2018-05-01", "2018-05-02", distance: .greatestFiniteMagnitude)
        world.stay(Self.paris, "2019-05-01", "2019-05-05", distance: .greatestFiniteMagnitude)
        #expect(world.plan(home: { _ in .unknown }).years.isEmpty)
        #expect(world.plan(home: { _ in .earlier }).years.isEmpty)
        // Also when a place answered as „öfter hier“ gives the detection something to measure from.
        world.stay(Self.hamburg, "2020-05-01", "2020-05-03")
        #expect(world.plan(home: { _ in .unknown }).years.isEmpty)
        world.trips.removeLast()
        #expect(world.plan(home: { _ in .none }).years.map(\.year) == [2018, 2019])
    }

    /// Home was in Paris until 2018: days near there are no journey, though it is another country today, and what was abroad then is
    /// (check of A195, M3).
    @Test func theHomeOfThatTimeDecides() {
        var world = World()
        let chartres = GeoCoordinate(latitude: 48.4439, longitude: 1.4890)
        world.stay(chartres, "2016-05-01", "2016-05-03", distance: 78_000)
        world.stay(Self.hamburg, "2017-05-01", "2017-05-03", distance: 745_000)
        world.stay(Self.paris, "2019-05-01", "2019-05-03")
        let moved = Fixture.date("2018-01-01")
        let plan = world.plan(home: { $0 < moved ? .place(Self.paris) : .place(Self.home) })
        #expect(plan.years.map(\.year) == [2017, 2019])
        // Then a country abroad, today a part of one's own.
        #expect(plan.years.map { $0.places.map(\.german) } == [["Deutschland"], ["Frankreich"]])
    }

    /// „Bist du hier öfter?“ is still open for a place: it may be a second home.
    @Test func placesAlbumistAsksAboutAreLeftOut() {
        var world = World()
        world.stay(Self.hamburg, "2018-05-01", "2018-05-05")
        world.stay(Self.paris, "2019-05-01", "2019-05-05")
        #expect(world.plan(asked: [Self.hamburg]).years.map(\.year) == [2019])
    }

    /// „nur Inland: Gegend statt Land“.
    @Test func atHomeTheRegionIsNamed() {
        var world = World()
        world.stay(Self.hamburg, "2018-05-01", "2018-05-05")
        world.stay(Self.hamburg, "2020-05-01", "2020-05-03")
        world.stay(Self.copenhagen, "2020-08-01", "2020-08-04")
        let plan = world.plan()
        #expect(plan.years.map { $0.places.map(\.german) } == [["Hamburg"], ["Hamburg", "Dänemark"]])
    }

    /// A change of planes is no country one was in, and its photos are not shown under another country's name.
    @Test func aCountryWithHardlyAnyPhotosIsNotNamed() throws {
        var world = World()
        world.stay(Self.paris, "2020-05-01", "2020-05-10", perDay: 6)
        world.stay(Self.copenhagen, "2020-05-20", "2020-05-20", perDay: 2, kind: .shortTrip)
        let year = try #require(world.plan().years.first)
        #expect(year.places.map(\.german) == ["Frankreich"])
        let danish = Set(world.trips[1].geotaggedAssetIDs)
        #expect(!year.candidates.contains { danish.contains($0.id) })
    }

    @Test func threeCountriesTheLargestFirst() throws {
        var world = World()
        world.stay(Self.copenhagen, "2020-02-01", "2020-02-05", perDay: 4)
        world.stay(Self.paris, "2020-05-01", "2020-05-05", perDay: 9)
        world.stay(Fixture.Places.rome, "2020-08-01", "2020-08-05", perDay: 6)
        let year = try #require(world.plan().years.first)
        #expect(year.places.map(\.german) == ["Frankreich", "Italien", "Dänemark"])
        let stop = TimeJourney.Stop(year: 2020, places: year.places, photos: [])
        #expect(stop.title(.german) == "Frankreich, Italien und mehr")
        #expect(stop.title(.english) == "France, Italy and more")
    }

    /// „Höchstens zehn Halte“: the first and the last year stay, between them those with the most photos.
    /// Eight countries in one year, none with a seventh of its photos: the year is not left out, and any of them may be shown.
    @Test func aYearInManyCountries() throws {
        var world = World()
        let places = [Self.paris, Fixture.Places.rome, Self.copenhagen, GeoCoordinate(latitude: 38.7223, longitude: -9.1393),
                      GeoCoordinate(latitude: 51.5072, longitude: -0.1276), GeoCoordinate(latitude: 50.0755, longitude: 14.4378),
                      GeoCoordinate(latitude: 64.1466, longitude: -21.9426), GeoCoordinate(latitude: 37.9838, longitude: 23.7275)]
        for (i, place) in places.enumerated() { world.stay(place, "2019-0\(i + 1)-04", "2019-0\(i + 1)-06", perDay: 4) }
        let year = try #require(world.plan().years.first)
        #expect(year.places.count == 8)
        #expect(year.places.first?.german == "Frankreich")
        #expect(year.candidates.count == 48)
        #expect(TimeJourney.Stop(year: 2019, places: year.places, photos: []).title(.german) == "Frankreich, Italien und mehr")
    }

    @Test func atMostTenYears() {
        var world = World()
        for year in 2008...2025 { world.stay(Self.paris, "\(year)-05-01", "\(year)-05-04", perDay: year % 2 == 0 ? 8 : 4) }
        #expect(world.plan().years.map(\.year) == [2008, 2010, 2012, 2014, 2016, 2018, 2020, 2022, 2024, 2025])
    }

    /// The year is the one of the clock there: New Year in Sydney is still the old year in Munich.
    @Test func theYearOfTheClockThere() {
        var world = World()
        world.stay(Fixture.Places.sydney, "2019-12-31", "2019-12-31", perDay: 8)
        // 09:00 to 13:19 UTC is the evening of 31 December and the first hour of the new year there (UTC+11).
        #expect(world.plan().years.map(\.year) == [2019, 2020])
    }

    @Test func noScreenshotVideoPanoramaOrTinyPicture() {
        var world = World()
        world.stay(Self.paris, "2020-05-01", "2020-05-01", perDay: 3)
        world.stay(Self.paris, "2020-05-02", "2020-05-02", perDay: 3) { $0.kind = .video }
        world.stay(Self.paris, "2020-05-03", "2020-05-03", perDay: 3) { $0.subtypes = .panorama }
        world.stay(Self.paris, "2020-05-04", "2020-05-04", perDay: 3) { $0.subtypes = .screenshot }
        world.stay(Self.paris, "2020-05-05", "2020-05-05", perDay: 3) { ($0.pixelWidth, $0.pixelHeight) = (640, 480) }
        world.stay(Self.paris, "2020-05-06", "2020-05-06", perDay: 3) { ($0.pixelWidth, $0.pixelHeight) = (9_000, 3_000) }
        world.stay(Self.paris, "2020-05-07", "2020-05-07", perDay: 3) { $0.creationDate = nil }
        world.stay(Self.paris, "2020-05-08", "2020-05-08", perDay: 3) { $0.locationAccuracy = 9_000 }
        #expect(world.plan().years.flatMap(\.candidates).map(\.id).sorted() == world.trips[0].geotaggedAssetIDs.sorted())
    }

    /// Any first part of the candidates is spread over the whole year.
    @Test func theFirstCandidatesAreSpreadOverTheYear() {
        var world = World()
        world.stay(Self.paris, "2020-02-01", "2020-02-08", perDay: 9)
        world.stay(Fixture.Places.rome, "2020-06-01", "2020-06-08", perDay: 9)
        world.stay(Self.copenhagen, "2020-10-01", "2020-10-08", perDay: 9)
        let first = world.plan().years[0].candidates.prefix(12).map(\.id)
        for trip in world.trips { #expect(first.count { trip.geotaggedAssetIDs.contains($0) } >= 3) }
    }

    @Test func withinAMomentTheFavouriteThenTheUprightOne() {
        func photo(_ n: Int, minute: Int, wide: Bool, favourite: Bool = false, burst: String? = nil) -> AssetSnapshot {
            AssetSnapshot(id: AssetID("p\(n)"), creationDate: Fixture.date("2020-05-01 10:00").addingTimeInterval(Double(minute) * 60), location: Self.paris,
                          pixelWidth: wide ? 4032 : 3024, pixelHeight: wide ? 3024 : 4032, burstIdentifier: burst, isFavorite: favourite)
        }
        let photos = [photo(1, minute: 0, wide: true), photo(2, minute: 2, wide: false), photo(3, minute: 4, wide: true, favourite: true),
                      photo(4, minute: 300, wide: false, burst: "b"), photo(5, minute: 300, wide: false, burst: "b")]
        #expect(JourneyPlan.order(photos).map(\.id.rawValue) == ["p3", "p4", "p2", "p1"])
    }

    @Test(arguments: [0, 1, 2, 3, 5, 8, 13, 100])
    func spreadIsEveryPlaceOnce(count: Int) {
        #expect(JourneyPlan.spread(count).sorted() == Array(0..<count))
    }

    @Test func emptyLibraryAndFutureDates() {
        #expect(World().plan().years.isEmpty)
        #expect(!World().plan().isWorthwhile)
        var world = World()
        world.stay(Self.paris, "2031-05-01", "2031-05-03")
        #expect(world.plan().years.isEmpty)
    }
}
