import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A place found by itself (`RegularPlace`, A274) and what the user decided about its trips, before it was found and while the run still works: what
/// the review found (30.12.2026). Someone lives in Munich and is in Hamburg every third weekend. Invented lives.
@Suite("Places the user is regularly at, and what the user decided")
struct RegularPlaceDecisionsTests {
    typealias Setup = HomePipelineTests.Setup
    private let base = HomePipelineTests()
    private static let coast = GeoCoordinate(latitude: 54.8, longitude: 9.4), flat = HomePipelineTests.hamburg
    private static func day(_ plus: Int) -> String { RecurringHolidayReferenceTests.day("2025-06-06", plus: plus) }

    private struct Stay { var first: Int, last: Int, place: GeoCoordinate }

    /// `visits` by their first day, `nights` each, and other stays.
    private static func life(_ visits: [Int], nights: Int = 3, until: String = "2026-11-10",
                             more: [Stay] = []) -> LibraryBuilder {
        var lib = LibraryBuilder()
        let stays = visits.map { (day($0), day($0 + nights), flat) } + more.map { (day($0.first), day($0.last), $0.place) }
        lib.daily(from: "2025-01-01", to: until, at: Fixture.Places.munichHome, perDay: 2, hour: 18, skipping: stays.map { ($0.0, $0.1) })
        for stay in stays { lib.daily(from: stay.0, to: stay.1, at: stay.2, perDay: 8, hour: 9) }
        return lib
    }
    private static func everyThirdWeek(_ count: Int) -> [Int] { (0..<count).map { 21 * $0 } }
    private func start(_ lib: LibraryBuilder, _ store: AlbumistStore? = nil, finds: Bool = true) throws -> Setup {
        try base.setup({ $0 = lib }, store: store, findsRegularPlaces: finds)
    }
    private func all(_ s: Setup) async throws -> ProposalSnapshot { try #require(try await s.pipeline.latestProposals()) }
    private func trips(_ s: Setup) async throws -> [AlbumProposal] {
        try await all(s).proposals.filter { $0.kind == .trip }.sorted { $0.dateRange!.start < $1.dateRange!.start }
    }
    private func choose(_ trip: AlbumProposal, _ s: Setup) async throws {
        try await s.store.setValue([trip.id: ProposalDecision.createNew(title: nil, folderPath: nil)], forKey: AnalysisPipeline.Key.decisions)
    }

    /// Four months after the last regular visit a weekend in the next town, 11 km from the flat: a trip of its own, as without the place. One at the
    /// flat is the habit it was.
    @Test(arguments: [(53.6511, true), (53.5511, false)]) func aWeekendAfterItsTime(latitude: Double, isATrip: Bool) async throws {
        let place = GeoCoordinate(latitude: latitude, longitude: 9.9937)
        let lib = Self.life(Self.everyThirdWeek(12), nights: 2, more: [Stay(first: 21 * 11 + 120, last: 21 * 11 + 122, place: place)])
        for finds in [false, true] {
            let s = try start(lib, finds: finds)
            _ = try await s.pipeline.run()
            #expect(try await trips(s).map(\.assetIDs.count) == (isATrip ? [3 * 8] : []), "finds \(finds)")
        }
    }

    /// Random lives with regular months and rare visits to the flat, to other places in its town and to the towns around it, some going on to the
    /// coast: the place takes trips away, it never brings one up there, and no photo is in no suggestion any more that was in one.
    @Test(arguments: [2, 27, 34]) func itNeverBringsATripUpThere(seed: Int) async throws {
        var random = RandomLibraryTests.Seeded(state: UInt64(seed) &* 7_919 &+ 11), day = 0
        var stays: [Stay] = []
        while day < 900 {
            let isRegular = Bool.random(using: &random)
            for _ in 0..<Int.random(in: isRegular ? 5...14 : 1...4, using: &random) {
                let isAtTheFlat = Int.random(in: 0..<10, using: &random) < (isRegular ? 8 : 3), nights = Int.random(in: 0...4, using: &random)
                let north = isAtTheFlat ? 0 : [4.0, 7, 11, 14, 25].randomElement(using: &random)! / 111.2
                stays.append(Stay(first: day, last: day + nights, place: .init(latitude: Self.flat.latitude + north, longitude: Self.flat.longitude)))
                day += nights + 1
                if Int.random(in: 0..<8, using: &random) == 0 {
                    stays.append(Stay(first: day, last: day + Int.random(in: 0...6, using: &random), place: Self.coast))
                    day = stays.last!.last + 1
                }
                day += Int.random(in: isRegular ? 3...25 : 30...130, using: &random)
            }
        }
        let lib = Self.life([], until: Self.day(day), more: stays), places = Dictionary(uniqueKeysWithValues: lib.assets.map { ($0.id, $0.usableLocation) })
        var suggested: [[Set<AssetID>]] = [], albums: [Set<AssetID>] = []
        for finds in [false, true] {
            let s = try start(lib, finds: finds)
            _ = try await s.pipeline.run()
            suggested.append(try await trips(s).map { trip in
                Set(trip.assetIDs.filter { id in places[id].flatMap(\.self).map { GeoMath.distance($0, Self.flat) < 30_000 } ?? false })
            })
            albums.append(Set(try await all(s).proposals.flatMap(\.assetIDs)))
        }
        for trip in suggested[1] { #expect(suggested[0].contains(trip), "\(trip.count) photos") }
        #expect(albums[0].isSubset(of: albums[1]), "\(albums[0].subtracting(albums[1]).count) photos")
    }

    /// Chosen on the second day of a visit, the trip has the rest of it as well once that is there.
    @Test func aChosenTripGetsTheRestOfItsVisit() async throws {
        let whole = Self.life(Self.everyThirdWeek(20), until: Self.day(21 * 19 + 3)), end = Fixture.date(Self.day(21 * 19 + 2))
        var part = whole
        part.assets = whole.assets.filter { $0.creationDate! < end }
        let old = try start(part, finds: false)
        _ = try await old.pipeline.run()
        let last = try #require(try await trips(old).last)
        try await choose(last, old)
        let s = try start(whole, old.store)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await all(s).proposals.first { $0.id == last.id }?.assetIDs.count == 4 * 8)
        }
    }

    /// The run has found the place and still works, or was paused: on screen are the trips of before. One the user chooses or names then stays.
    @Test(arguments: [false, true]) func aTripMeantWhileTheRunWorks(chosen: Bool) async throws {
        let lib = Self.life(Self.everyThirdWeek(20)), before = try start(lib, finds: false)
        _ = try await before.pipeline.run()
        let trip = try await trips(before)[5], s = try start(lib, before.store), control = AnalysisRunControl()
        await s.pipeline.setStopPointProbe { if $0 == .suggestionsBeforeSaving { control.pause() } }
        _ = try await s.pipeline.run(control: control)
        await s.pipeline.setStopPointProbe(nil)
        #expect(try await trips(s).contains { $0.id == trip.id })
        if chosen {
            try await choose(trip, s)
        } else {
            try await s.store.setValue([trip.id: "Hafengeburtstag"], forKey: AnalysisPipeline.Key.titles)
        }
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await trips(s).map(\.assetIDs) == [trip.assetIDs])
        }
    }

    /// Two parts joined in the Reise-Werkstatt, or one split, are the user's as well: the weekend at the flat with the week at the coast after it.
    @Test(arguments: [false, true]) func aTripJoinedOrSplitStays(joined: Bool) async throws {
        let lib = Self.life(Self.everyThirdWeek(20), more: [Stay(first: 21 * 6 + 5, last: 21 * 6 + 10, place: Self.coast)]), old = try start(lib, finds: false)
        _ = try await old.pipeline.run()
        let corrections = joined ? TripCorrections().merging(DateInterval(start: Fixture.date(Self.day(21 * 6)), end: Fixture.date(Self.day(21 * 6 + 11))))
            : TripCorrections(forcedBreaks: [Fixture.date(Self.day(21 * 4 + 2))])
        try await old.pipeline.setTripCorrections(corrections)
        _ = try await old.pipeline.run()
        let theirs = try await trips(old).filter { trip in joined ? trip.assetIDs.count == (4 + 6) * 8 : trip.assetIDs.count == 2 * 8 }
        #expect(theirs.count == (joined ? 1 : 2))
        let s = try start(lib, old.store)
        _ = try await s.pipeline.run()
        let coast = try await trips(old).filter { !joined && $0.assetIDs.count == 6 * 8 }
        #expect(try await trips(s).map(\.assetIDs) == (theirs + coast).map(\.assetIDs))
    }

    /// After two long pauses the visits are trips again. When the user comes often again, the time of the place goes on over them: they go, and the
    /// start page says so and names the place.
    @Test func tripsThatGoLaterAreTold() async throws {
        let pause = [21 * 11 + 68, 21 * 11 + 68 + 69], visits = Self.everyThirdWeek(12) + pause + (1...6).map { pause[1] + 14 * $0 }
        var store: AlbumistStore?, shown: Set<Date> = [], most = 0
        for count in 13...18 {
            let s = try start(Self.life(Array(visits.prefix(count)), until: Self.day(visits[count - 1] + 6)), store)
            store = s.store
            _ = try await s.pipeline.run()
            let now = Set(try await trips(s).map(\.dateRange!.start)), notice = try await s.pipeline.homeChangeNotice()
            if !shown.isSubset(of: now) {
                #expect(try await notice?.foundPlaces == s.pipeline.recurringPlaceReport()?.regular?.map(\.id))
            }
            (shown, most) = (now, max(most, now.count))
        }
        #expect(most == 3 && shown.isEmpty)
    }

    /// A weekend at the flat and straight on to the coast is one journey, whole as without the place, also once it is chosen, named or split: nothing
    /// of the visit before it comes or goes. The same after a long stay at the flat; a day out from there is part of the visit.
    @Test(arguments: [3, 9]) func whoGoesOnFromThereIsOnAJourney(nights: Int) async throws {
        let from = 21 * 6 + nights + 1
        var others = Self.everyThirdWeek(20).filter { $0 < 21 * 6 || $0 > from + 6 }
        others.removeAll { $0 == 21 * 6 }
        let stays = others.map { Stay(first: $0, last: $0 + 3, place: Self.flat) }
            + [Stay(first: 21 * 6, last: 21 * 6 + nights, place: Self.flat), Stay(first: from, last: from + 4, place: Self.coast)]
        let lib = Self.life([], more: stays), s = try start(lib), whole = (nights + 1 + 5) * 8
        _ = try await s.pipeline.run()
        let trip = try #require(try await trips(s).first)
        #expect(try await trips(s).count == 1 && trip.assetIDs.count == whole)
        try await choose(trip, s)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await trips(s).map(\.assetIDs) == [trip.assetIDs])
            #expect(try await s.pipeline.homeChangeNotice() == nil)
        }
        try await s.store.setValue([AlbumistID: ProposalDecision](), forKey: AnalysisPipeline.Key.decisions)
        try await s.pipeline.setTripCorrections(TripCorrections(forcedBreaks: [Fixture.date(Self.day(from + 2))]))
        _ = try await s.pipeline.run()
        #expect(try await trips(s).map(\.assetIDs.count).reduce(0, +) == whole)
    }

    /// One evening at the flat and two days in the towns around it, 17 and 25 km away, are a visit, and its photos are in the album of the town with those
    /// of the others. A weekend in one of these towns without the flat is a trip.
    @Test(arguments: [true, false]) func daysOutFromThere(isAtTheFlat: Bool) async throws {
        func north(_ kilometers: Double) -> GeoCoordinate { .init(latitude: Self.flat.latitude + kilometers / 111.2, longitude: Self.flat.longitude) }
        let day = 21 * 6, stays = Self.everyThirdWeek(20).filter { $0 != day }.map { Stay(first: $0, last: $0 + 3, place: Self.flat) }
            + [Stay(first: day, last: day, place: isAtTheFlat ? Self.flat : north(17)), Stay(first: day + 1, last: day + 1, place: north(17)),
               Stay(first: day + 2, last: day + 2, place: north(25))]
        let lib = Self.life([], more: stays), s = try start(lib)
        _ = try await s.pipeline.run()
        #expect(try await trips(s).map(\.assetIDs.count) == (isAtTheFlat ? [] : [3 * 8]))
        let around = Set(lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Self.flat) < 30_000 } ?? false }.map(\.id))
        #expect(try await Set(all(s).proposals.flatMap(\.assetIDs)) == around)
    }

    /// „Nicht jetzt“ to a trip that stayed because the user had chosen it is their own tap: the start page tells of no place found.
    @Test func whatTheUserPutAsideIsNoNews() async throws {
        let lib = Self.life(Self.everyThirdWeek(20)), old = try start(lib, finds: false)
        _ = try await old.pipeline.run()
        let trip = try await trips(old)[5]
        try await choose(trip, old)
        let s = try start(lib, old.store)
        _ = try await s.pipeline.run()
        #expect(try await s.pipeline.homeChangeNotice()?.foundPlaces?.count == 1)
        try await s.pipeline.dismissHomeChangeNotice()
        try await s.store.setValue([AlbumistID: ProposalDecision](), forKey: AnalysisPipeline.Key.decisions)
        try await s.store.addOverride(.notNow(trip))
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            #expect(try await trips(s).isEmpty)
            #expect(try await s.pipeline.homeChangeNotice() == nil)
        }
    }

    /// The album of the town made from the short visits before (E30-50), named, chosen or put aside: that goes on with the place, and there is no
    /// second album of the same photos.
    @Test(arguments: ["named", "chosen", "declined"]) func whatTheUserSaidOfTheTownsAlbum(said: String) async throws {
        let lib = Self.life(Self.everyThirdWeek(20), nights: 2), old = try start(lib, finds: false)
        _ = try await old.pipeline.run()
        let town = try #require(try await all(old).proposals.first { $0.title == "Hamburg" })
        switch said {
        case "named": try await old.store.setValue([town.id: "Bei Kim"], forKey: AnalysisPipeline.Key.titles)
        case "chosen": try await choose(town, old)
        default: try await old.store.addOverride(.notNow(town))
        }
        let s = try start(lib, old.store)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let there = try await all(s).proposals.filter { !$0.assetIDs.isDisjoint(with: town.assetIDs) }
            #expect(there.count == (said == "declined" ? 0 : 1))
            guard let album = there.first else { continue }
            #expect(album.id == town.id && album.assetIDs == town.assetIDs)
            let titles = try await s.store.value([AlbumistID: String].self, forKey: AnalysisPipeline.Key.titles) ?? [:]
            let decisions = try await s.store.value([AlbumistID: ProposalDecision].self, forKey: AnalysisPipeline.Key.decisions) ?? [:]
            #expect(said == "named" ? titles[album.id] == "Bei Kim" : decisions[album.id]?.isAccepted == true)
        }
    }

    /// Only the photos of one year are looked at (`OrganizationScope`): the visits are no trips there either.
    @Test func inATrialYear() async throws {
        let lib = Self.life(Self.everyThirdWeek(24), more: [Stay(first: 21 * 12 + 8, last: 21 * 12 + 14, place: Self.coast)]), s = try start(lib)
        let years = Dictionary(uniqueKeysWithValues: lib.assets.map { ($0.id, Fixture.calendar.component(.year, from: $0.creationDate!)) })
        _ = try await s.pipeline.run(scope: .year(2026))
        #expect(try await trips(s).map(\.assetIDs.count) == [7 * 8])
        let album = try #require(try await all(s).proposals.first { $0.kind != .trip && $0.title == "Hamburg" })
        #expect(album.assetIDs.allSatisfy { years[$0] == 2026 })
    }
}
