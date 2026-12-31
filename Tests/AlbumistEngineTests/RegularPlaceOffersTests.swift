import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A place found by itself (`RegularPlace`, A274): what stays offered where a visit is no trip of its own any more, and what stays a trip. From the
/// review of 30.12.2026. Someone lives in Munich and is in Hamburg every third weekend. Invented lives.
@Suite("Places the user is regularly at: what is offered")
struct RegularPlaceOffersTests {
    typealias Setup = HomePipelineTests.Setup
    private static let flat = HomePipelineTests.hamburg, coast = GeoCoordinate(latitude: 54.8, longitude: 9.4)
    private static let airport = GeoCoordinate(latitude: 48.3538, longitude: 11.7861)
    private static func day(_ plus: Int) -> String { RecurringHolidayReferenceTests.day("2025-06-06", plus: plus) }

    private struct Stay {
        var first: Int, last: Int
        var place = RegularPlaceOffersTests.flat
        var perDay = 8, everyNthDay = 1
    }
    private static func visits(_ count: Int, nights: Int) -> [Stay] { (0..<count).map { Stay(first: 21 * $0, last: 21 * $0 + nights) } }

    /// `byPlane`: a photo at the airport at home on the day before each stay and on the day after it.
    private static func life(_ stays: [Stay], byPlane: Bool = false) -> LibraryBuilder {
        var lib = LibraryBuilder()
        let around = byPlane ? 1 : 0
        lib.daily(from: "2024-10-01", to: "2026-11-10", at: Fixture.Places.munichHome, perDay: 2, hour: 9,
                  skipping: stays.map { (day($0.first - around), day($0.last + around)) })
        for stay in stays {
            if byPlane { lib.photo(at: Fixture.date(day(stay.first - 1) + " 17:10"), airport) }
            lib.daily(from: day(stay.first), to: day(stay.last), at: stay.place, perDay: stay.perDay, everyNthDay: stay.everyNthDay, hour: 7)
            if byPlane { lib.photo(at: Fixture.date(day(stay.last + 1) + " 08:30"), airport) }
        }
        return lib
    }
    private func start(_ lib: LibraryBuilder, _ store: AlbumistStore? = nil, finds: Bool, naming more: [(GeoCoordinate, String)] = [],
                       change: (inout OrganizationSettings) -> Void = { _ in }) throws -> Setup {
        let answers = HomePipelineTests.answers + more.map {
            ($0.0, PlaceComponents(isoCountryCode: "DE", country: "Germany", administrativeArea: "Schleswig-Holstein", locality: $0.1))
        }
        return try HomePipelineTests().setup({ $0 = lib }, store: store, findsRegularPlaces: finds, answers: answers, change: change)
    }
    private func run(_ s: Setup, _ scope: OrganizationScope? = nil) async throws -> ProposalSnapshot {
        _ = try await s.pipeline.run(scope: scope)
        return try #require(try await s.pipeline.latestProposals())
    }
    private func trips(_ s: ProposalSnapshot) -> [AlbumProposal] { s.proposals.filter { $0.kind == .trip }.sorted { $0.id.rawValue < $1.id.rawValue } }
    private func photos(_ s: ProposalSnapshot) -> Set<AssetID> { Set(s.proposals.flatMap(\.assetIDs)) }

    /// „Nicht jetzt“ to the album of the town, or that album deleted in Photos: the visits have no other, so they stay trips and nothing changes.
    /// The same where that album is the one of three short weekends (E30-50), where photos of two visits were taken out of it before, and where the
    /// years have all photos too. Wanted again, it takes the visits.
    @Test(arguments: ["put aside", "deleted", "of short visits", "photos taken out before", "beside the years"])
    func whoDoesNotWantTheTownsAlbumKeepsTheTrips(kind: String) async throws {
        let years = { (s: inout OrganizationSettings) in if kind == "beside the years" { s.enabledAreas.insert(.chronology) } }
        let isOfShort = kind == "of short visits"
        // Else with one photo there in no trip: the town has an album beside the trips.
        let lib = Self.life(isOfShort ? Self.visits(3, nights: 2) + Self.visits(20, nights: 3).dropFirst(3)
            : Self.visits(20, nights: 3) + [Stay(first: 21 * 19 + 14, last: 21 * 19 + 14, perDay: 1)])
        let old = try start(lib, finds: false, change: years), first = try await run(old)
        let town = try #require(first.proposals.first { $0.kind != .trip && $0.title == "Hamburg" })
        if kind == "photos taken out before" {
            let out = trips(first).prefix(2).flatMap(\.assetIDs)
            try await old.store.changeOverrides(adding: out.map { UserOverride(scope: .assetInSource($0, town.id), decision: .neverAdd) })
        }
        try await old.store.addOverride(kind == "deleted" ? UserOverride(scope: .source(town.id), decision: .doNotRecreateAlbum) : .notNow(town))
        let before = try await run(old), s = try start(lib, old.store, finds: true, change: years)
        #expect(trips(before).count == (isOfShort ? 17 : 20))
        for _ in 1...2 {
            let now = try await run(s)
            #expect(try await s.pipeline.recurringPlaceReport()?.regular?.count == 1)
            #expect(trips(now) == trips(before) && photos(now) == photos(before))
            #expect(try await s.pipeline.homeChangeNotice() == nil)
        }
        for override in try await s.store.overrides() { try await s.store.removeOverride(override.id) }
        let wanted = try await run(s)
        #expect(trips(wanted).isEmpty && photos(wanted).isSuperset(of: photos(before)))
    }

    /// „Nicht jetzt“ to the frequent place there before a map named the town, or while „Länder und Orte“ was off: the album of the visits has the same
    /// photos, so what was said goes on to it. The visits stay trips from the first analysis on, never one without them. From round 2 of the review.
    @Test(arguments: ["no names yet", "no names yet, place known", "without places"]) func whatWasSaidOfTheFrequentPlaceGoesOn(kind: String) async throws {
        let lib = Self.life(Self.visits(20, nights: 3) + [Stay(first: 21 * 19 + 14, last: 21 * 19 + 14, perDay: 1)])
        let withoutPlaces = { (s: inout OrganizationSettings) in if kind == "without places" { s.enabledAreas.remove(.places) } }
        let old = try start(lib, finds: kind == "no names yet, place known") { s in
            withoutPlaces(&s)
            if kind != "without places" { s.privacy.allowOnlineGeocoding = false }
        }
        let there = Set(lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Self.flat) < 20_000 } ?? false }.map(\.id))
        let first = try await run(old), others = first.proposals.filter { $0.kind != .trip && $0.assetIDs.isSuperset(of: there) }
        #expect(others.count == 1 && trips(first).count == (kind == "no names yet, place known" ? 0 : 20))
        for p in others { try await old.store.addOverride(.notNow(p)) }
        let before = try await run(old), s = try start(lib, old.store, finds: true, change: withoutPlaces)
        #expect(trips(before).count == 20)
        for _ in 1...3 {
            let now = try await run(s)
            #expect(try await s.pipeline.recurringPlaceReport()?.regular?.count == 1)
            #expect(trips(now).map(\.assetIDs) == trips(before).map(\.assetIDs))
            #expect(try await s.pipeline.homeChangeNotice() == nil)
        }
    }

    /// On every visit also out in the next town: the region's album has the photos there, the town's album only while the visits are in it. What was
    /// said of the region's goes on to the town's all the same, and that is not offered again. From the last look of the review.
    @Test func anAlbumPutAsideIsNotOfferedAgainWithFewerPhotos() async throws {
        let next = GeoCoordinate(latitude: Self.flat.latitude - 0.09, longitude: Self.flat.longitude + 0.08)
        let lib = Self.life(Self.visits(20, nights: 3) + Self.visits(20, nights: 3).map { Stay(first: $0.first, last: $0.last, place: next, perDay: 2) }
            + [Stay(first: 21 * 19 + 14, last: 21 * 19 + 14, perDay: 1)])
        let there = Set(lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Self.flat) < 5_000 } ?? false }.map(\.id))
        let offline = try start(lib, finds: true) { $0.privacy.allowOnlineGeocoding = false }
        let region = try #require(try await run(offline).proposals.first { $0.title == "Hamburg" })
        #expect(Double(there.count) < 0.9 * Double(region.assetIDs.count))
        try await offline.store.addOverride(.notNow(region))
        let s = try start(lib, offline.store, finds: true, naming: [(next, "Musterdorf")])
        for _ in 1...3 {
            let now = try await run(s)
            #expect(trips(now).count == 20 && !now.proposals.contains { $0.kind != .trip && $0.assetIDs.isSuperset(of: there) })
        }
    }

    /// Two such places in the same months: the start page names the place the visits that went were to, not every place of that time.
    @Test func theStartPageNamesThePlaceTheyWentTo() async throws {
        func stays(_ first: Int, _ place: GeoCoordinate) -> [Stay] { (0..<20).map { Stay(first: first + 22 * $0, last: first + 22 * $0 + 3, place: place) } }
        let lib = Self.life((stays(0, Self.flat) + stays(11, Self.coast)).sorted { $0.first < $1.first }), names = [(Self.coast, "Musterstrand")]
        let old = try start(lib, finds: false, naming: names)
        #expect(try await trips(run(old)).count == 40)
        let s = try start(lib, old.store, finds: true, naming: names), found = try await run(s)
        #expect(trips(found).isEmpty)
        #expect(try await s.pipeline.homeChangeNotice()?.foundPlaces?.count == 2)
        try await s.store.addOverride(.notNow(try #require(found.proposals.first { $0.title == "Hamburg" })))
        #expect(try await trips(run(s)).count == 20)
        let places = try await s.pipeline.recurringPlaceReport()?.regular ?? [], notice = try await s.pipeline.homeChangeNotice()
        #expect(notice?.foundPlaces == places.filter { GeoMath.distance($0.center, Self.coast) < 5_000 }.map(\.id) && notice?.removed == 20)
    }

    /// The early set knows only the region, and the user puts that album aside; the town's album was put aside, or deleted in Photos, long ago. The whole
    /// set has the visits as trips at once: an album put aside that is still open from the early set is no offer.
    @Test(arguments: [false, true], [UserOverride.Decision.rejectProposal, .doNotRecreateAlbum])
    func whatWasPutAsideInTheEarlySetIsNoOffer(isTownKnown: Bool, word: UserOverride.Decision) async throws {
        let lib = Self.life(Self.visits(20, nights: 3))
        let town = try #require(try await run(start(lib, finds: true)).proposals.first { $0.title == "Hamburg" })
        let s = try start(lib, finds: true) { $0.privacy.allowOnlineGeocoding = false }
        if isTownKnown { try await s.store.addOverride(UserOverride(scope: .source(town.id), decision: word)) }
        var early = try await run(s), decisions: [AlbumistID: ProposalDecision] = [:]
        #expect(trips(early).isEmpty)
        for p in early.proposals {
            decisions[p.id] = .reject
            try await s.store.addOverride(.notNow(p))
        }
        early.isEarly = true
        try await s.store.setValue(decisions, forKey: AnalysisPipeline.Key.decisions)
        try await s.store.setValue(early, forKey: AnalysisPipeline.Key.proposals)
        let online = try start(lib, s.store, finds: true)
        for _ in 1...2 { #expect(try await trips(run(online)).count == 20) }
    }

    /// The town's album put aside stays known as such although the visits are trips again: „Abgelehnte Vorschläge wieder zeigen“ needs it. And the
    /// start page does not go on telling that the visits are no trips.
    @Test func theAlbumPutAsideCanBeWantedAgain() async throws {
        let lib = Self.life(Self.visits(20, nights: 3)), old = try start(lib, finds: false)
        _ = try await run(old)
        let s = try start(lib, old.store, finds: true), town = try #require(try await run(s).proposals.first { $0.title == "Hamburg" })
        #expect(try await s.pipeline.homeChangeNotice()?.removed == 20)
        try await s.store.addOverride(.notNow(town))
        for _ in 1...2 {
            let now = try await run(s)
            #expect(trips(now).count == 20 && now.dismissed.map(\.id) == [town.id])
            #expect(try await s.pipeline.homeChangeNotice() == nil)
        }
        for override in try await s.store.overrides() { try await s.store.removeOverride(override.id) }
        let wanted = try await run(s)
        #expect(trips(wanted).isEmpty && wanted.dismissed.isEmpty && wanted.proposals.contains { $0.id == town.id && $0.assetIDs == town.assetIDs })
    }

    /// A week in Rome in the time of the place, whose photos the user ignores: that trip went, but no home was found.
    @Test func aHolidayThatGoesIsNoNews() async throws {
        let from = 21 * 8 + 8, lib = Self.life(Self.visits(20, nights: 3) + [Stay(first: from, last: from + 6, place: Fixture.Places.rome)])
        let s = try start(lib, finds: true), rome = try #require(try await trips(run(s)).first)
        #expect(try await s.pipeline.homeChangeNotice() == nil)
        _ = try await s.store.ignoreAssets(Array(rome.assetIDs))
        #expect(try await trips(run(s)).isEmpty)
        #expect(try await s.pipeline.homeChangeNotice() == nil)
    }

    /// Visits by plane: the photos at the airport at home were in the trips (E30-91), so they are in the album of the visits.
    @Test func thePhotosAtTheAirportGoAlong() async throws {
        let lib = Self.life(Self.visits(8, nights: 3), byPlane: true)
        let before = try await run(start(lib, finds: false)), now = try await run(start(lib, finds: true))
        #expect(trips(before).count == 8 && trips(now).isEmpty)
        #expect(photos(now) == photos(before))
        #expect(now.proposals.first { $0.title == "Hamburg" }?.assetIDs.count == 8 * (4 * 8 + 2))
    }

    /// From a weekend at the flat on to the coast, with photos on every `nth` day only: a holiday from there is a trip, whole as without the place.
    @Test(arguments: [2, 3], [6, 12]) func aHolidayFromThereWithFewPhotos(nth: Int, days: Int) async throws {
        let from = 21 * 6 + 4, stays = Self.visits(24, nights: 3).filter { $0.first < from || $0.first > from + days + 1 }
        let lib = Self.life(stays + [Stay(first: from, last: from + days, place: Self.coast, perDay: 3, everyNthDay: nth)])
        let before = try await run(start(lib, finds: false)), now = try await run(start(lib, finds: true))
        let there = Set(lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Self.coast) < 20_000 } ?? false }.map(\.id))
        #expect(trips(now).map(\.assetIDs) == trips(before).filter { !$0.assetIDs.isDisjoint(with: there) }.map(\.assetIDs) && trips(now).count == 1)
        #expect(photos(now) == photos(before))
    }

    /// Who took a photo out of a trip has decided about it: it stays a trip, and the photo comes back in no other album than the town's own.
    @Test func aTripWithAPhotoTakenOutStays() async throws {
        let lib = Self.life(Self.visits(20, nights: 3)), old = try start(lib, finds: false), trip = try await trips(run(old))[4]
        try await old.store.addOverride(UserOverride(scope: .assetInSource(try #require(trip.assetIDs.min()), trip.id), decision: .neverAdd))
        let s = try start(lib, old.store, finds: true)
        for _ in 1...2 { #expect(try await trips(run(s)) == [trip]) }
    }

    /// Three short weekends, a habit (E30-50) but no such place: looking at one year only makes trips of two of them, and deleting the photos of one as
    /// well. The user did that; the start page tells of no home.
    @Test func aHabitThatEndsIsNoNews() async throws {
        let lib = Self.life([60, 130, 250].map { Stay(first: $0, last: $0 + 2) }), s = try start(lib, finds: true)
        for (scope, count) in [(OrganizationScope.all, 0), (.year(2025), 2), (.all, 0)] {
            #expect(try await trips(run(s, scope)).count == count)
            #expect(try await s.pipeline.homeChangeNotice() == nil)
        }
        await s.reader.set(assets: lib.assets.filter { asset in
            !(asset.usableLocation.map { GeoMath.distance($0, Self.flat) < 20_000 } ?? false) || asset.creationDate! > Fixture.date(Self.day(100))
        })
        #expect(try await trips(run(s)).count == 2)
        #expect(try await s.pipeline.homeChangeNotice() == nil)
    }
}
