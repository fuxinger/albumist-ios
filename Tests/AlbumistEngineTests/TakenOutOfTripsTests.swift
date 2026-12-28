import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// BEFUNDE Z594: photos the user took out of a trip came back when the trip was split, merged with the next one, or either was taken
/// back, into its page, its album's suggestion, the count, the map and the film. The target values of the first two are those of
/// the check that found it (27.12.2026, code-zaehlung.md, B1): 20 + 9 photos are 29 together, and 45 stay 45 in two parts.
@Suite("Z594: photos taken out of a trip stay out")
struct TakenOutOfTripsTests {
    struct Stay {
        var from: String, to: String, perDay: Int, place: GeoCoordinate
        init(_ from: String, _ to: String, _ perDay: Int, _ place: GeoCoordinate) { (self.from, self.to, self.perDay, self.place) = (from, to, perDay, place) }
    }

    /// Home in Munich all year; one week in Rome with 48 photos, or two trips days apart, 20 and 12.
    static func library(_ stays: [Stay]) -> [AssetSnapshot] {
        var library = LibraryBuilder()
        library.daily(from: "2024-01-01", to: "2024-12-31", at: Fixture.Places.munichHome, perDay: 2, hour: 19, skipping: stays.map { ($0.from, $0.to) })
        for stay in stays { library.daily(from: stay.from, to: stay.to, at: stay.place, perDay: stay.perDay, hour: 10) }
        return library.assets
    }

    static let rome = Fixture.Places.rome, florence = Fixture.Places.florence
    static let twoTrips = library([Stay("2024-05-03", "2024-05-06", 5, rome), Stay("2024-05-12", "2024-05-15", 3, florence)])
    static let oneTrip = library([Stay("2024-05-03", "2024-05-08", 8, rome)])
    /// The same week, the last two days in Florence: three parts of it are three trips, and no three visits to one town (Z271).
    static let twoTowns = library([Stay("2024-05-03", "2024-05-06", 8, rome), Stay("2024-05-07", "2024-05-08", 8, florence)])
    static let threeTrips = library([Stay("2024-05-03", "2024-05-06", 5, rome), Stay("2024-05-12", "2024-05-15", 3, florence),
                                     Stay("2024-05-21", "2024-05-24", 4, Fixture.Places.naples)])

    static func user(_ library: [AssetSnapshot], storeURL: URL? = nil) async throws -> TripUser {
        let user = try TripUser(library, storeURL: storeURL)
        try await user.analyse()
        return user
    }

    /// The last `count` photos of a trip.
    static func last(_ count: Int, of trip: AlbumProposal, _ user: TripUser) -> Set<AssetID> {
        Set(trip.assetIDs.sorted { user.dates[$0]! < user.dates[$1]! }.suffix(count))
    }

    static func first(_ count: Int, of trip: AlbumProposal, _ user: TripUser) -> Set<AssetID> {
        Set(trip.assetIDs.sorted { user.dates[$0]! < user.dates[$1]! }.prefix(count))
    }

    static func expect(_ user: TripUser, _ counts: [Int], _ when: Comment, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let shown = try await user.counts(), wrong = try await user.differences()
        #expect(shown == counts, when, sourceLocation: sourceLocation)
        #expect(wrong == [], when, sourceLocation: sourceLocation)
    }

    @Test func merged() async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        try await user.takeOut(Self.last(3, of: trips[1], user), of: trips[1])
        try await Self.expect(user, [20, 9], "taken out")
        try await user.merge(trips[0], trips[1])
        try await Self.expect(user, [29], "merged")
        try await user.undoChange(0)
        try await Self.expect(user, [20, 9], "the merge taken back")
        trips = try await user.trips()
        try await user.merge(trips[0], trips[1])
        try await user.analyse()
        try await Self.expect(user, [29], "merged once more")
    }

    @Test func split() async throws {
        var user = try await Self.user(Self.twoTowns), trip = try await user.trips()[0]
        try await user.takeOut(Self.last(3, of: trip, user), of: trip)
        try await Self.expect(user, [45], "taken out")
        try await user.split(trip, before: 4)
        try await Self.expect(user, [32, 13], "split before the last two days")
        // The first part once more.
        trip = try await user.trips()[0]
        try await user.split(trip, before: 2)
        try await Self.expect(user, [16, 16, 13], "split again")
        try await user.undoChange(1)
        try await Self.expect(user, [16, 29], "the first split taken back")
        try await user.undoChange(0)
        try await Self.expect(user, [45], "both taken back")
    }

    /// The bigger part keeps the trip's ID: the photos taken out are in the one that gets a new one, whichever it is.
    @Test func splitWithTheTakenOutInFront() async throws {
        var user = try await Self.user(Self.oneTrip), trip = try await user.trips()[0]
        try await user.takeOut(Self.first(3, of: trip, user), of: trip)
        try await user.split(trip, before: 2)
        try await Self.expect(user, [13, 32], "split after the first two days")
        trip = try await user.trips()[1]
        try await user.takeOut(Self.last(5, of: trip, user), of: trip)
        try await user.undoChange(0)
        try await Self.expect(user, [40], "taken back, with what was taken out of the second part")
    }

    /// Each trip with photos of its own taken out, three made one, and apart again.
    @Test func severalTripsWithPhotosTakenOutOfEach() async throws {
        var user = try await Self.user(Self.threeTrips), trips = try await user.trips()
        for (trip, count) in zip(trips, [2, 3, 4]) { try await user.takeOut(Self.last(count, of: trip, user), of: trip) }
        try await Self.expect(user, [18, 9, 12], "taken out of each")
        try await user.merge(trips[0], trips[1])
        try await Self.expect(user, [27, 12], "two of them merged")
        trips = try await user.trips()
        try await user.merge(trips[0], trips[1])
        try await Self.expect(user, [39], "all three")
        try await user.undoChange(0)
        try await Self.expect(user, [18, 9, 12], "taken back")
    }

    @Test func putBackWhileMergedStaysIn() async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        let photos = Self.last(3, of: trips[1], user), one = Self.last(1, of: trips[1], user)
        try await user.takeOut(photos, of: trips[1])
        try await user.merge(trips[0], trips[1])
        trips = try await user.trips()
        try await user.putBack(one, into: trips[0])
        try await Self.expect(user, [30], "one put back")
        try await user.undoChange(0)
        try await Self.expect(user, [20, 10], "and the merge taken back")
        try await user.analyse()
        try await Self.expect(user, [20, 10], "once more")
    }

    /// "Rückgängig" on the note of a trip that is another one by now.
    @Test func putBackByTheNoteOfTheTripBefore() async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        let photos = Self.last(3, of: trips[1], user)
        try await user.takeOut(photos, of: trips[1])
        try await user.merge(trips[0], trips[1])
        try await user.putBack(photos, into: trips[1])
        try await Self.expect(user, [32], "all in again")
        try await user.analyse()
        try await Self.expect(user, [32], "and after the next analysis")
    }

    @Test func theAppStartsAgainInBetween() async throws {
        let folder = try LibraryPropertyTests.DatabaseFolder()
        var user = try await Self.user(Self.twoTrips, storeURL: folder.url), trips = try await user.trips()
        try await user.takeOut(Self.last(3, of: trips[1], user), of: trips[1])
        // The merge is stored, and the app ends before the analysis that applies it.
        let interval = TripWorkshop.mergeInterval(trips[0].dateRange!, trips[1].dateRange!, members: [AssetID](), dates: user.dates)
        try await user.analysis.pipeline.setTripCorrections(TripCorrections().merging(interval))
        user.analysis = try user.analysis.restarted(at: folder.url, pauseAfterChecks: nil)
        try await user.analyse()
        try await Self.expect(user, [29], "merged after a start")
        user.analysis = try user.analysis.restarted(at: folder.url, pauseAfterChecks: nil)
        // "Analyse neu aufbauen": the decisions stay.
        try await user.analysis.pipeline.resetAnalysis()
        try await user.analyse()
        try await Self.expect(user, [29], "built anew")
        try await user.undoChange(0)
        try await Self.expect(user, [20, 9], "taken back")
    }

    /// Installed anew, with the copy of the decisions from the iPhone's backup.
    @Test func installedAnew() async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        try await user.takeOut(Self.last(3, of: trips[1], user), of: trips[1])
        try await user.merge(trips[0], trips[1])
        let copy = try await user.analysis.store.safetyBackup()
        user.analysis = try TripUser(Self.twoTrips).analysis
        #expect(try await user.analysis.store.restore(copy, includingLibraryState: false))
        try await user.analyse()
        try await Self.expect(user, [29], "merged as before")
        try await user.undoChange(0)
        try await Self.expect(user, [20, 9], "taken back")
    }

    /// Taken out while the app still shows the trips from before the run under way: once when the run read the photos taken out
    /// already, once when its trips are stored and not shown yet.
    @Test func takenOutUnderTheTripsOfBefore() async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        let photos = Self.last(3, of: trips[1], user), old = trips[1]
        try await user.merge(trips[0], trips[1])
        try await user.takeOut(photos, of: old)
        try await Self.expect(user, [29], "taken out of the trip that is part of another by now")
        try await user.undoChange(0)
        try await Self.expect(user, [20, 9], "taken back")
        trips = try await user.trips()
        #expect(trips.map(\.assetIDs.count) == [20, 12])
    }

    /// An album made of one part, and the split taken back: what was taken out of the other part is not offered to that album
    /// (`ManagedAlbumTracker`, "Ergänzen").
    @Test func theAlbumMadeBefore() async throws {
        var user = try await Self.user(Self.oneTrip), trip = try await user.trips()[0]
        try await user.split(trip, before: 4)
        let parts = try await user.trips(), photos = InMemoryPhotoLibrary(assets: Set(Self.oneTrip.map(\.id)), collections: [])
        // The album of the first part, as after a tap on „Anlegen“.
        var plan = OrganizationPlanner().makePlan(from: [ConfirmedProposal(proposal: parts[0], decision: .createNew(title: nil, folderPath: nil))],
                                                  inventory: try await photos.currentInventory(), overrides: OverrideSet())
        (plan.confirmedAt, plan.status) = (Date(), .confirmed)
        let made = try await ChangeExecutor(library: photos, store: InMemoryPlanStore()).execute(plan), albums = try await photos.currentInventory()
        try await user.analysis.store.saveInventory(albums)
        try await user.analysis.store.saveManagedAlbums(ManagedAlbumTracker().record(made, into: [], inventory: albums))
        await user.analysis.reader.set(inventory: albums)
        let album = try #require(albums.albums.first { $0.assetIDs == parts[0].assetIDs })

        let out = Self.last(3, of: parts[1], user)
        try await user.takeOut(out, of: parts[1])
        try await user.undoChange(0)
        trip = try await user.trips()[0]
        #expect(trip.assetIDs.count == 48)
        let snapshot = try await user.snapshot(), match = try #require(snapshot.matches[trip.id]?.best)
        #expect(match.albumID == album.id)
        let more = OrganizationPlanner().makePlan(from: [ConfirmedProposal(proposal: trip, decision: .extendExisting(album.id))], inventory: albums,
                                                  overrides: OverrideSet(try await user.analysis.store.overrides()))
        #expect(TakenOutCheck.added(by: more) == parts[1].assetIDs.subtracting(out))
    }

    /// A name of the user's and "Nicht jetzt" change nothing about it.
    @Test func namedAndSetAside() async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        try await user.takeOut(Self.last(3, of: trips[1], user), of: trips[1])
        try await user.analysis.store.setValue([trips[0].id: "Meine Reise", trips[1].id: "Toskana"], forKey: AnalysisPipeline.Key.titles)
        try await user.analysis.store.addOverride(UserOverride(scope: .source(trips[0].id), decision: .rejectProposal))
        try await user.merge(trips[0], trips[1])
        #expect(try await user.trips().isEmpty)
        #expect(try await user.snapshot().dismissed.contains { $0.kind == .trip && $0.assetIDs.count == 32 })
        #expect(try await user.differences() == [])
        try await user.undoChange(0)
        #expect(try await user.differences() == [])
        trips = try await user.trips()
        #expect(trips.map(\.assetIDs.count) == [12])
    }

    /// Out of a town's suggestion is not out of the trip there.
    @Test func ofAnotherSuggestion() async throws {
        let user = try await Self.user(Self.twoTrips), trips = try await user.trips(), store = user.analysis.store
        try await store.addOverride(UserOverride(scope: .assetInSource(trips[1].assetIDs.min()!, AlbumistID("town")), decision: .neverAdd))
        try await user.merge(trips[0], trips[1])
        try await Self.expect(user, [32], "merged")
        #expect(try await store.overrides().count == 1)
    }

    /// The workshop offers only days with photos on the page: a split never makes a trip of nothing but photos taken out, which
    /// would stand empty with no way to bring them back.
    @Test func noSplitAtADayTakenOut() async throws {
        var user = try await Self.user(Self.oneTrip), trip = try await user.trips()[0]
        try await user.takeOut(Self.last(16, of: trip, user), of: trip)
        try await Self.expect(user, [32], "the last two days taken out")
        #expect(try await user.days(of: trip).map(\.count) == [8, 8, 8, 8])
        try await user.takeOut(Self.first(9, of: trip, user), of: trip)
        #expect(try await user.days(of: trip).map(\.count) == [7, 8, 8])
        try await user.split(trip, before: 1)
        try await Self.expect(user, [7, 16], "split after the first day left")
        trip = try await user.trips()[1]
        #expect(try await user.days(of: trip).count == 2)
    }

    /// Nothing is said twice, and the next analysis says nothing more.
    @Test func storedOnce() async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        try await user.takeOut(Self.last(3, of: trips[1], user), of: trips[1])
        try await user.merge(trips[0], trips[1])
        let stored = try await user.analysis.store.overrides()
        #expect(stored.count == 6)
        try await user.analyse()
        _ = try await user.analysis.pipeline.rematch()
        #expect(try await user.analysis.store.overrides() == stored)
        trips = try await user.trips()
        #expect(trips.count == 1)
    }
}

/// What the second check of 28.12.2026 found.
extension TakenOutOfTripsTests {
    enum Before: CaseIterable { case nothing, firstPhotoDeleted, merged, split }

    /// S1: a trip deleted as a whole and put back from "Recently Deleted" had another ID when
    /// its own was not the one of its first photo, and what was said of the old one was forgotten.
    @Test(arguments: Before.allCases)
    func theWholeTripGoneAndBack(_ before: Before) async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        switch before {
        case .nothing: break
        case .firstPhotoDeleted:
            let first = Self.first(1, of: trips[1], user), all = await user.analysis.reader.assets
            await user.analysis.reader.set(assets: all.filter { !first.contains($0.id) })
            try await user.analyse()
        case .merged:
            // The second trip is the larger one: the merged trip has its ID, not the one of its first photo.
            let gone = Self.last(12, of: trips[0], user), all = await user.analysis.reader.assets
            await user.analysis.reader.set(assets: all.filter { !gone.contains($0.id) })
            try await user.analyse()
            trips = try await user.trips()
            try await user.merge(trips[0], trips[1])
        case .split: try await user.split(trips[0], before: 1)
        }
        trips = try await user.trips()
        let trip = before == .split ? trips[0] : trips[trips.count - 1]
        try await user.takeOut(Self.last(2, of: trip, user), of: trip)
        let counts = try await user.counts()
        try await user.withoutPhotos(of: trip) {
            try await user.analyse()
            #expect(try await !user.trips().contains { $0.id == trip.id })
        }
        try await user.analyse()
        try await Self.expect(user, counts, "the photos are back, all but the two")
        #expect(try await user.trips().contains { $0.id == trip.id }, "another trip")
        try await user.putBack(user.out, into: trip)
        #expect(try await user.differences() == [])
    }

    /// S2: "Rest anlegen" for a trip merged since put the photos taken out of the merged one into its album.
    @Test func aPlanMadeBeforeTheMerge() async throws {
        var user = try await Self.user(Self.twoTrips)
        let trips = try await user.trips(), new = ConfirmedProposal(proposal: trips[1], decision: .createNew(title: nil, folderPath: nil))
        let plan = OrganizationPlanner().makePlan(from: [new], inventory: CollectionInventory(), overrides: OverrideSet())
        try await user.merge(trips[0], trips[1])
        let one = try await user.trips()[0], out = Self.last(3, of: trips[1], user)
        try await user.takeOut(out, of: one)
        let rest = plan.respecting(try await user.analysis.pipeline.overrides(for: plan))
        #expect(TakenOutCheck.added(by: rest) == trips[1].assetIDs.subtracting(out))
        try await user.putBack(out, into: one)
        #expect(TakenOutCheck.added(by: plan.respecting(try await user.analysis.pipeline.overrides(for: plan))) == trips[1].assetIDs)
        // While it waits, the trip is not split or merged in the first place.
        #expect(PlanGate.holds(trips[1].id, interrupted: plan) && !PlanGate.holds(trips[0].id, interrupted: plan))
        #expect(!PlanGate.holds(trips[1].id, interrupted: nil))
    }

    /// M2: taken out of the trip still shown while the run has stored the merged one: the app knows at once that they are out of that one.
    @Test func whatTheAppShowsWhileTheTripsChange() async throws {
        var user = try await Self.user(Self.twoTrips)
        let old = try await user.trips()
        try await user.takeOut(Self.first(2, of: old[0], user), of: old[0])
        let shown = try await user.derived().removed
        try await user.merge(old[0], old[1])
        let one = try await user.trips()[0], out = Self.last(3, of: old[1], user), before = user.out
        try await user.takeOut(out, of: old[1])
        let stored = try await user.analysis.store.overrides()
        let now = DerivedLibrary.removed(shown, with: out, as: stored)
        // The merged trip goes on under the first one's ID: what was taken out of that one before stays said.
        #expect(one.id == old[0].id && now == [one.id: before.union(out), old[1].id: out], "\(now)")
        let back = try await user.analysis.pipeline.putBack(out, into: one)
        #expect(DerivedLibrary.removed(now, with: out, as: back) == shown)
        user.out.subtract(out)
        try await user.analyse()
        try await Self.expect(user, [30], "put back")
    }
}
