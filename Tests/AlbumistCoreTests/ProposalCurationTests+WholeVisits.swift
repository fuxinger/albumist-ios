import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The album that stands for routine visits holds every photo of them (Fuchs 14.12.2026, E30-50; BEFUNDE Z330), also in
/// the cases the 30 written before the fix do not have (`CityAlbumCasesTests`).
extension ProposalCurationRuleTests {
    /// 21 km up the river from Regensburg: no place of the visits, a town of its own.
    static let upriverSpot = GeoCoordinate(latitude: 48.9170, longitude: 11.8720)
    static let baselSpot = GeoCoordinate(latitude: 47.5596, longitude: 7.5886)
    static let freiburgSpot = GeoCoordinate(latitude: 47.9990, longitude: 7.8421)
    var visitPlaces: [(GeoCoordinate, PlaceComponents)] {
        townPlaces + [(Self.upriverSpot, place("DE", "Deutschland", "Bayern", "Kelheim")),
                      (Self.baselSpot, place("CH", "Schweiz", "Basel-Stadt", "Basel")),
                      (Self.freiburgSpot, place("DE", "Deutschland", "Baden-Württemberg", "Freiburg"))]
    }
    static let saturdays = ["2025-03-08", "2025-05-10", "2025-07-12"]
    static func sunday(after saturday: String) -> String { day(Fixture.date(saturday).addingTimeInterval(86_400)) }
    func library(awayOn saturdays: [String] = saturdays) -> LibraryBuilder {
        everydayLibrary(away: saturdays.map { ($0, Self.sunday(after: $0)) })
    }

    /// The photos of `visits` in no open suggestion.
    func lost(_ visits: Set<AssetID>, _ suggestions: Suggestions) -> Int {
        visits.subtracting(suggestions.open.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }).count
    }

    /// Weekends with a day at each of two places the user goes to again and again: each place's album holds its own
    /// day, and the photos from the way are in the album of the nearer one.
    @Test func aWeekendAtTwoRegularPlacesIsWholeInTheirAlbums() throws {
        var lib = library()
        var lake = Set<AssetID>(), town = Set<AssetID>(), way = Set<AssetID>()
        for saturday in Self.saturdays {
            lake.formUnion(trip(&lib, Self.innsbruckSpot, from: saturday, to: saturday, perDay: 12))
            town.formUnion(trip(&lib, Self.regensburgSpot, from: Self.sunday(after: saturday), to: Self.sunday(after: saturday), perDay: 12))
            way.formUnion(lib.daily(from: Self.sunday(after: saturday), to: Self.sunday(after: saturday), at: Self.upriverSpot, perDay: 2, hour: 8))
        }
        let suggestions = germanEngine().suggestions(for: analysis(lib, places: visitPlaces))
        #expect(!suggestions.open.contains { $0.kind == .trip })
        #expect(suggestions.open.first { $0.title == "Innsbruck" }?.assetIDs == lake)
        #expect(suggestions.open.first { $0.title == "Regensburg" }?.assetIDs == town.union(way))
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty)
    }

    /// Weekends in Basel with an evening in Freiburg and the Sunday in another German town each time: 18 photos from
    /// Basel, 30 from across the border. All 48 are in the album „Basel“, in the folder of Basel's country.
    @Test(arguments: [true, false])
    func theAlbumStaysInTheFolderOfItsPlace(cities: Bool) throws {
        var lib = library()
        var visits = Set<AssetID>()
        let sundays = [("Konstanz", GeoCoordinate(latitude: 47.6779, longitude: 9.1732)), ("Titisee", GeoCoordinate(latitude: 47.9050, longitude: 8.1580)),
                       ("Rottweil", GeoCoordinate(latitude: 48.1650, longitude: 8.6240))]
        for (saturday, town) in zip(Self.saturdays, sundays) {
            visits.formUnion(trip(&lib, Self.baselSpot, from: saturday, to: saturday, perDay: 6))
            visits.formUnion(lib.daily(from: saturday, to: saturday, at: Self.freiburgSpot, perDay: 4, hour: 17))
            visits.formUnion(trip(&lib, town.1, from: Self.sunday(after: saturday), to: Self.sunday(after: saturday), perDay: 6))
        }
        let spots = visitPlaces + sundays.map { ($0.1, place("DE", "Deutschland", "Baden-Württemberg", $0.0)) }
        let suggestions = germanEngine { $0.places.includesCities = cities }.suggestions(for: analysis(lib, places: spots))
        #expect(!suggestions.open.contains { $0.kind == .trip }, "\(suggestions.open.map(\.title))")
        let basel = try #require(suggestions.open.first { $0.title == "Basel" }, "\(suggestions.open.map(\.title))")
        #expect(basel.assetIDs == visits)
        #expect(basel.folderPath == ["Reisen", "Schweiz"])
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty)
    }

    /// Three visits of five photos, three of them in the town: with the two others the album holds fifteen, enough for one
    /// (ten). The nine in the town alone were too few, and three routine visits stayed trips against E30-50. With two of
    /// each visit excluded nine are left in all: too few, as before.
    @Test func theAlbumCountsAllItWillHold() throws {
        var lib = everydayLibrary()
        var visits = Set<AssetID>(), excluded: [UserOverride] = []
        for day in Self.saturdays {
            let inTown = trip(&lib, Self.regensburgSpot, from: day, to: day, perDay: 3)
            visits.formUnion(inTown + lib.daily(from: day, to: day, at: Self.upriverSpot, perDay: 2, hour: 15))
            excluded += inTown.prefix(2).map { UserOverride(scope: .asset($0), decision: .excludeFromAnalysis) }
        }
        let a = analysis(lib, places: visitPlaces)
        let suggestions = germanEngine().suggestions(for: a)
        #expect(suggestions.open.map(\.title) == ["Regensburg"])
        #expect(suggestions.open.first?.assetIDs == visits)
        #expect(!germanEngine().proposals(for: a, overrides: OverrideSet(excluded)).contains { $0.title == "Regensburg" })
    }

    /// Photos the user excluded or ignored are in no album of the visits, wherever they were taken.
    @Test(arguments: [UserOverride.Decision.excludeFromAnalysis, .ignoreAsset], [true, false])
    func excludedPhotosStayOut(decision: UserOverride.Decision, cities: Bool) throws {
        var lib = everydayLibrary()
        var town: [AssetID] = [], upriver: [AssetID] = []
        for day in Self.saturdays {
            town += trip(&lib, Self.regensburgSpot, from: day, to: day, perDay: 9)
            upriver += lib.daily(from: day, to: day, at: Self.upriverSpot, perDay: 2, hour: 17)
        }
        let out = [town[0], upriver[0]]
        let overrides = OverrideSet(out.map { UserOverride(scope: .asset($0), decision: decision) })
        let suggestions = germanEngine { $0.places.includesCities = cities }.suggestions(for: analysis(lib, places: visitPlaces), overrides: overrides)
        let album = try #require(suggestions.open.first { $0.title == "Regensburg" })
        #expect(album.assetIDs == Set(town + upriver).subtracting(out))
    }

    /// Three visits of five photos beside a week there with 150: nearly the same photos as the week's album, which holds
    /// none of the visits. The town's album goes with the week (curation rule 2), the album of the visits stays.
    @Test func theVisitsNeverGiveWayToATrip() throws {
        var lib = library(awayOn: Self.saturdays + ["2025-09-06", "2025-09-08", "2025-09-10"])
        var visits = Set<AssetID>()
        for day in Self.saturdays { visits.formUnion(trip(&lib, Self.innsbruckSpot, from: day, to: day, perDay: 5)) }
        let week = Set(trip(&lib, Self.innsbruckSpot, from: "2025-09-06", to: "2025-09-11", perDay: 25))
        let suggestions = germanEngine().suggestions(for: analysis(lib, places: visitPlaces))
        #expect(suggestions.open.filter { $0.kind == .trip }.map(\.assetIDs) == [week], "\(suggestions.open.map(\.title))")
        #expect(lost(visits, suggestions) == 0, "\(suggestions.open.map { "\($0.title) \($0.assetIDs.count)" })")
        #expect(suggestions.standIns.filter { $0.reason == .routineVisit }.count == 3)
    }

    /// A place the user named holds nearly all photos of the visits there: it stays the one album of them, and takes the
    /// rest over; its count, its days and its time say so.
    @Test func aNamedPlaceTakesTheWholeVisits() throws {
        var lib = library(awayOn: Self.saturdays)
        var atHouse: [AssetID] = [], upriver: [AssetID] = []
        for saturday in Self.saturdays {
            atHouse += trip(&lib, Self.regensburgSpot, from: saturday, to: saturday, perDay: 19)
            upriver += trip(&lib, Self.upriverSpot, from: Self.sunday(after: saturday), to: Self.sunday(after: saturday), perDay: 1)
        }
        let a = analysis(lib, places: visitPlaces)
        let dates = Dictionary(a.facts.map { ($0.id, $0.asset.creationDate!) }) { first, _ in first }
        let named = FrequentPlace(id: .stable("fp", "house"), centroid: Self.regensburgSpot, radiusMeters: 100, assetIDs: atHouse.sorted(),
                                  distinctDays: 3, firstDate: dates[atHouse[0]]!, lastDate: dates[atHouse.last!]!, userName: "Bei Anna")
        let suggestions = germanEngine().suggestions(for: AnalysisSnapshot(facts: a.facts, trips: a.trips, frequentPlaces: [named]))
        #expect(suggestions.open.map(\.title) == ["Bei Anna"])
        let album = try #require(suggestions.open.first)
        #expect(album.assetIDs == Set(atHouse + upriver))
        #expect(album.reasons == [.recurringPlace(count: 60, days: 6)])
        #expect(album.dateRange == DateInterval(start: dates[atHouse[0]]!, end: dates[upriver.last!]!))
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty)
    }

    /// With regions as albums too, a region of the town's name holds the visits as well: the town's album is the one that
    /// takes them over, not the region's.
    @Test func theTownNotItsRegionTakesTheVisits() throws {
        let city = GeoCoordinate(latitude: 47.8095, longitude: 13.0550), across = GeoCoordinate(latitude: 47.7290, longitude: 12.8770)
        var lib = everydayLibrary(away: [("2025-08-02", "2025-08-06")])
        var visits = Set<AssetID>()
        for day in Self.saturdays {
            visits.formUnion(trip(&lib, city, from: day, to: day, perDay: 12))
            visits.formUnion(lib.daily(from: day, to: day, at: across, perDay: 1, hour: 18))
        }
        let valley = Set(trip(&lib, GeoCoordinate(latitude: 47.3910, longitude: 12.6370), from: "2025-08-02", to: "2025-08-06", perDay: 8))
        let a = analysis(lib, places: places + [(city, place("AT", "Österreich", "Salzburg", "Salzburg")),
                                                (across, place("DE", "Deutschland", "Bayern", "Bad Reichenhall")),
                                                (GeoCoordinate(latitude: 47.3910, longitude: 12.6370),
                                                 place("AT", "Österreich", "Salzburg", "Saalbach-Hinterglemm"))])
        let suggestions = germanEngine { $0.places.apply(.countriesRegionsCities) }.suggestions(for: a)
        let town = try #require(suggestions.open.first { $0.kind == .placeCollection(.locality) && $0.title.hasPrefix("Salzburg") },
                                "\(suggestions.open.map { "\($0.title) \($0.kind)" })")
        #expect(town.assetIDs == visits)
        let region = try #require(suggestions.open.first { $0.kind == .placeCollection(.administrativeArea) && $0.title.hasPrefix("Salzburg") })
        #expect(region.assetIDs.isSuperset(of: valley) && region.assetIDs.subtracting(valley).isStrictSubset(of: visits))
    }

    /// In the trial year a visit over New Year is in the album whole, like a trip then is: its photos from the old year have
    /// no facts, the visit has them all.
    @Test func aVisitOverNewYearIsWholeInTheTrialYear() throws {
        let weekends = [("2025-12-31", "2026-01-01"), ("2026-03-07", "2026-03-08"), ("2026-05-09", "2026-05-10")]
        var lib = everydayLibrary(away: weekends)
        var visits = Set<AssetID>()
        for (from, to) in weekends { visits.formUnion(trip(&lib, Self.regensburgSpot, from: from, to: to, perDay: 8)) }
        var a = analysis(lib, places: visitPlaces)
        a.facts = a.facts.filter { $0.asset.creationDate! >= Fixture.date("2026-01-01") }
        a.trips = a.trips.filter { !Set(a.facts.map(\.id)).isDisjoint(with: $0.geotaggedAssetIDs) }
        let suggestions = germanEngine().suggestions(for: a)
        #expect(suggestions.open.first { $0.title == "Regensburg" }?.assetIDs == visits, "\(suggestions.open.map { "\($0.title) \($0.assetIDs.count)" })")
    }

    /// Two places near each other the user goes to again and again, each on days of its own, with two photos at the other
    /// place on each visit to the first. The first one's album holds its visits whole, the other one's what was taken there:
    /// from its first visit to its last (E30-50), as a town's album all of it. A photo from there can be in both, none is in
    /// no album.
    @Test(arguments: [true, false])
    func aPhotoAtTheOtherRegularPlaceStaysInItsAlbumToo(cities: Bool) throws {
        let nearby = GeoCoordinate(latitude: Self.regensburgSpot.latitude, longitude: Self.regensburgSpot.longitude + 0.1)
        let others = ["2025-04-05", "2025-06-07", "2025-08-09"]
        var lib = everydayLibrary(away: (Self.saturdays + others).map { ($0, $0) })
        var visits = Set<AssetID>(), atTheOther: [Set<AssetID>] = []
        for day in Self.saturdays {
            visits.formUnion(trip(&lib, Self.regensburgSpot, from: day, to: day, perDay: 8))
            atTheOther.append(Set(lib.daily(from: day, to: day, at: nearby, perDay: 2, hour: 16)))
        }
        let otherVisits = others.reduce(into: Set<AssetID>()) { $0.formUnion(trip(&lib, nearby, from: $1, to: $1, perDay: 8)) }
        let a = analysis(lib, places: visitPlaces + [(nearby, place("DE", "Deutschland", "Bayern", "Barbing"))])
        let suggestions = germanEngine { $0.places.includesCities = cities }.suggestions(for: a)
        #expect(Set(suggestions.open.map(\.title)) == ["Regensburg", "Barbing"])
        #expect(suggestions.open.first { $0.title == "Regensburg" }?.assetIDs == atTheOther.reduce(visits) { $0.union($1) })
        #expect(suggestions.open.first { $0.title == "Barbing" }?.assetIDs == atTheOther.dropFirst(cities ? 0 : 1).reduce(otherVisits) { $0.union($1) })
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty)
    }

    /// The album of repeated trips takes the visits over: every number and time it says of itself follows, also those of
    /// its first reason (Fable's check of Z330, K4).
    @Test func whatAnAlbumSaysOfItselfFollowsThePhotosItTakesOver() throws {
        var lib = LibraryBuilder()
        let ids = lib.daily(from: "2025-05-01", to: "2025-08-28", at: Self.regensburgSpot, perDay: 2, hour: 12)
        let a = analysis(lib, places: visitPlaces)
        let byID = Dictionary(a.facts.map { ($0.id, $0) }) { first, _ in first }
        func date(_ index: Int) throws -> Date { try #require(byID[ids[index]]?.asset.creationDate) }
        let (start, end) = (try date(20), try date(199))
        let album = AlbumProposal(id: .stable("trip-place", "region"), kind: .placeCollection(.administrativeArea), title: "Salzburg",
                                  folderPath: ["Reisen"], assetIDs: Set(ids[20..<200]),
                                  reasons: [.photosInPlaceDuringPeriod(count: 180, place: "Salzburg", start: start, end: end),
                                            .recurringPlace(count: 180, days: 90)],
                                  dateRange: DateInterval(start: start, end: end), madeOfTrips: true)
        let after = germanEngine().takingOver(Set(ids[0..<30]), into: album, facts: byID)
        #expect(after.assetIDs == Set(ids[0..<200]))
        #expect(after.reasons == [.photosInPlaceDuringPeriod(count: 200, place: "Salzburg", start: try date(0), end: end),
                                  .recurringPlace(count: 200, days: 100)])
        #expect(after.dateRange == DateInterval(start: try date(0), end: end))
    }

    /// Two trips with one id, as only a damaged list of trips could hold them, end no analysis (Fable's check of Z330, K2).
    @Test func twoTripsWithOneIDEndNoAnalysis() throws {
        var lib = library()
        for saturday in Self.saturdays { _ = trip(&lib, Self.regensburgSpot, from: saturday, to: Self.sunday(after: saturday), perDay: 6) }
        var a = analysis(lib, places: visitPlaces)
        try #require(a.trips.count == 3)
        a.trips[1].id = a.trips[0].id
        #expect(germanEngine().suggestions(for: a).open.contains { $0.title == "Regensburg" })
    }
}
