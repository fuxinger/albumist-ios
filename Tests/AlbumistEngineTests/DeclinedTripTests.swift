import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// „Nicht jetzt“ to an excursion with six photos hid the whole holiday whose other photos came later, from another device
/// (BEFUNDE Z648): what the user said hung on the trip's id, and the holiday had taken it over. What they did not want is now
/// said only of a trip that is at least half those photos.
@Suite("Z648: „Nicht jetzt“ is said of the photos the user saw")
struct DeclinedTripTests {
    typealias Reference = TripIdentityReferenceTests

    /// The ids of a trip that was `history[0]`, was declined, and then was each of the others, one analysis after the other.
    static func ids(_ history: [Range<Int>], declinedAfter first: Int = 0) -> [AlbumistID] {
        let library = Set(history.joined().map(Reference.photo))
        var known: [TripIdentity] = [], ids: [AlbumistID] = [], declined: Set<AlbumistID> = []
        for (number, photos) in history.enumerated() {
            known = known.map { $0.declined(in: declined) }
            let trips = TripIdentity.carryOver([Reference.trip(Array(photos))], from: known)
            known = AnalysisPipeline.mergedIdentities(known, trips, library: library)
            ids.append(trips[0].id)
            if number == first { declined.insert(trips[0].id) }
        }
        return ids
    }

    @Test func aHolidayIsNotTheExcursionTheUserDidNotWant() {
        // The photos that came later are after the excursion's, before them, or on both sides.
        for holiday in [1..<367, -359..<7, -100..<267] {
            let ids = Self.ids([1..<7, holiday, holiday, holiday])
            #expect(ids[1] != ids[0], "\(holiday)")
            #expect(Set(ids[1...]).count == 1, "the holiday keeps its id from then on: \(ids)")
        }
    }

    /// Half of the trip or more: it is the one they did not want.
    @Test func aFewMorePhotosAreStillTheTripTheUserDidNotWant() {
        for (photos, same) in [(1..<8, true), (1..<13, true), (1..<14, false), (3..<7, true)] {
            let ids = Self.ids([1..<7, photos])
            #expect((ids[1] == ids[0]) == same, "\(photos)")
        }
    }

    /// The photos come bit by bit, each time fewer than there were: what counts are those the user saw.
    @Test func photosThatComeBitByBitAreCountedFromWhatTheUserSaw() {
        let ids = Self.ids([1..<21, 1..<31, 1..<41, 1..<61, 1..<91])
        #expect(ids[0] == ids[1] && ids[1] == ids[2])
        #expect(ids[3] != ids[0] && ids[4] == ids[3])
    }

    /// The other photos go again (their device is no longer synced): the excursion is the one the user did not want.
    @Test func theExcursionAloneIsStillNotWanted() {
        let ids = Self.ids([1..<7, 1..<367, 1..<7])
        #expect(ids[2] == ids[0] && ids[1] != ids[0])
    }

    @Test func withoutAWordOfTheUserTheTripKeepsItsID() {
        let ids = Self.ids([1..<7, 1..<367], declinedAfter: 9)
        #expect(ids[1] == ids[0])
        let identity = TripIdentity(id: AlbumistID("a"), members: [AssetID("1")])
        let declined = identity.declined(in: [identity.id])
        #expect(declined.declined == [AssetID("1")] && declined.declined(in: []).declined == nil)
    }

    /// Two trips the user did not want become one, with a photo from between: they saw 40 of its 41 photos (K1 of the second check).
    /// With as many photos they never saw it is another trip.
    @Test func twoTripsTheUserDidNotWantThatBecomeOne() {
        let one = Reference.trip(Array(1..<21)), two = Reference.trip(Array(22..<42)), library = Set((1..<200).map(Reference.photo))
        let known = AnalysisPipeline.mergedIdentities([], [one, two], library: library).map { $0.declined(in: [one.id, two.id]) }
        #expect([one.id, two.id].contains(TripIdentity.carryOver([Reference.trip(Array(1..<42))], from: known)[0].id))
        #expect(![one.id, two.id].contains(TripIdentity.carryOver([Reference.trip(Array(1..<101))], from: known)[0].id))
    }

    /// 20 photos not wanted, 61 a trip of its own with an album; then the user deletes photos until 40 are left. Album and trip stay
    /// together (K3 of the second check). Without the album it is again the one they did not want: half of it is.
    @Test func aTripWithAnAlbumKeepsItsID() {
        let library = Set((1..<62).map(Reference.photo)), history = [1..<21, 1..<41, 1..<62]
        var known: [TripIdentity] = [], ids: [AlbumistID] = []
        for photos in history {
            let trips = TripIdentity.carryOver([Reference.trip(Array(photos))], from: known)
            known = AnalysisPipeline.mergedIdentities(known, trips, library: library).map { ids.isEmpty ? $0.declined(in: [$0.id]) : $0 }
            ids.append(trips[0].id)
        }
        #expect(ids[1] == ids[0] && ids[2] != ids[0])
        let left = Reference.trip(Array(1..<41)), few = Reference.trip(Array(1..<21))
        for trip in [left, few] {
            #expect(TripIdentity.carryOver([trip], from: known, albums: [ids[2]])[0].id == ids[2])
            #expect(TripIdentity.carryOver([trip], from: known)[0].id == ids[0])
        }
        // Split by hand: the part with the album's most photos keeps it, the part the user did not want is that one again.
        let parts = TripIdentity.carryOver([few, Reference.trip(Array(21..<62))], from: known, albums: [ids[2]])
        #expect(parts.map(\.id) == [ids[0], ids[2]])
    }

    /// What the word names counts, not what the trip has by now; a trip that grew under that id is cut back to it.
    @Test func theWordNamesThePhotos() throws {
        let id = AlbumistID("t"), photos = (1..<41).map(Reference.photo)
        let known = [TripIdentity(id: id, members: photos)]
        let word = { (seen: [AssetID]?) in [UserOverride(scope: .source(id), decision: .rejectProposal, photos: seen)] }
        func after(_ overrides: [UserOverride], albums: Set<AlbumistID> = []) throws -> TripIdentity {
            try #require(TripIdentity.withWhatTheUserDeclined(known, overrides, albums: albums).first)
        }
        #expect(try after(word(Array(photos.prefix(6)))) == TripIdentity(id: id, members: Array(photos.prefix(6))).declined(in: [id]))
        #expect(try after(word(Array(photos.prefix(20)))).members == photos)
        #expect(try after(word(nil)) == known[0].declined(in: [id]))
        #expect(try after(word(Array(photos.prefix(6))), albums: [id]) == known[0])
        #expect(try after([]) == known[0])
        let grown = { TripIdentity.isBeyondWhatTheUserDeclined(known, current: $0, word(Array(photos.prefix(6))), albums: []) }
        #expect(grown([id]) && !grown([]))
        // An override of a build before has no photos, and one with them is read back.
        let old = try JSONEncoder().encode(word(nil)[0])
        #expect(try !#require(String(bytes: old, encoding: .utf8)).contains("photos"))
        #expect(try JSONDecoder().decode(UserOverride.self, from: old).photos == nil)
        #expect(try JSONDecoder().decode(UserOverride.self, from: JSONEncoder().encode(word(photos)[0])).photos == photos)
    }

    // MARK: - From the word to the suggestions

    struct World {
        var store: AlbumistStore
        var reader: InMemoryLibraryReader
        var pipeline: AnalysisPipeline
        var excursion: [AssetSnapshot]
        var all: [AssetSnapshot]
    }

    /// Everyday life in Munich and twelve days in Rome, 20 photos a day; six photos of one of the days are there from the start.
    static func world() throws -> World {
        var lib = LibraryBuilder()
        lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-23")])
        let home = lib.assets
        lib.daily(from: "2026-05-12", to: "2026-05-23", at: Fixture.Places.rome, perDay: 20, hour: 8)
        let day = lib.assets[(home.count + 60)..<(home.count + 80)]
        let excursion = [0, 3, 6, 9, 12, 15].map { day[day.startIndex + $0] }
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let store = try AlbumistStore(url: nil), reader = InMemoryLibraryReader(assets: home + excursion)
        let pipeline = AnalysisPipeline(store: store, reader: reader, analyzer: FakeContentAnalyzer(), geocoder: FakeGeocoder(),
                                        map: DecisionLifecycleTests.map, conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar,
                                        time: ManualTime().source, batchSize: 500)
        return World(store: store, reader: reader, pipeline: pipeline, excursion: excursion, all: lib.assets)
    }

    static func trips(_ w: World) async throws -> (open: [AlbumProposal], dismissed: [AlbumProposal]) {
        _ = try await w.pipeline.run()
        let latest = try #require(try await w.pipeline.latestProposals())
        return (latest.proposals.filter { $0.kind == .trip }, latest.dismissed.filter { $0.kind == .trip })
    }

    @Test(arguments: [UserOverride.Decision.rejectProposal, .doNotRecreateAlbum])
    func theHolidayIsSuggested(_ decision: UserOverride.Decision) async throws {
        let w = try Self.world()
        let excursion = try #require(try await Self.trips(w).open.first)
        #expect(excursion.assetIDs == Set(w.excursion.map(\.id)))
        try await w.store.addOverride(UserOverride(scope: .source(excursion.id), decision: decision))
        var now = try await Self.trips(w)
        #expect(now.open.isEmpty && now.dismissed.map(\.id) == [excursion.id])
        await w.reader.set(assets: w.all)
        for _ in 1...2 {
            now = try await Self.trips(w)
            #expect(now.open.map(\.assetIDs.count) == [240] && now.dismissed.isEmpty)
        }
        // And what the user said of the excursion is still stored.
        #expect(try await w.store.overrides().contains { $0.scope == .source(excursion.id) && $0.decision == decision })
    }

    /// Albumist's own album of the excursion is still there: the holiday goes on with it, and what the user said stays with both.
    @Test func aTripWithItsAlbumKeepsBoth() async throws {
        let w = try Self.world()
        let excursion = try #require(try await Self.trips(w).open.first)
        try await w.store.addOverride(UserOverride(scope: .source(excursion.id), decision: .rejectProposal))
        try await w.store.saveManagedAlbums([ManagedAlbumState(albumID: "a", sourceID: excursion.id, lastKnownTitle: "Rom", lastKnownParentID: nil,
                                                               lastKnownMembers: excursion.assetIDs, addedByAlbumist: excursion.assetIDs,
                                                               createdByAlbumist: true)])
        await w.reader.set(assets: w.all)
        #expect(try await Self.trips(w).dismissed.map(\.id) == [excursion.id])
    }
}
