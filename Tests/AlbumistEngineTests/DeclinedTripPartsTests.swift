import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The user turned down a trip, and photos that come later (from another device, taken at home on a day between) make two of it: one part
/// kept the id and stayed away, the other was suggested, though it holds nothing but photos they had turned down (second check of bug
/// package 3, K2). Split by hand, the other part is suggested as before.
@Suite("Z703: a trip the user did not want stays away as a whole when it falls apart")
struct DeclinedTripPartsTests {
    typealias Base = DeclinedTripTests

    /// Twelve days in Rome without a photo on the sixth: one trip of 220 photos, and at home in Munich on that day: 100 and 120.
    struct Fall {
        var w: Base.World
        var whole: [AssetSnapshot]
        var apart: [AssetSnapshot]
    }

    static func fall() async throws -> Fall {
        let w = try Base.world(), split = DeclinedPhotosTests.split(w), day = Fixture.date("2026-05-17 00:00")
        let whole = split.home + split.trip.filter { !DateInterval(start: day, duration: 86_400).contains($0.creationDate!) }
        #expect(whole.count == split.home.count + 220)
        let atHome = [8, 12, 16, 20].map { hour in
            AssetSnapshot(id: AssetID("home\(hour)"), kind: .image, creationDate: day.addingTimeInterval(Double(hour) * 3_600),
                          location: Fixture.Places.munichHome)
        }
        await w.reader.set(assets: whole)
        return Fall(w: w, whole: whole, apart: whole + atHome)
    }

    /// One trip on screen, which the user does not want.
    static func declined(_ f: Fall) async throws -> AlbumProposal {
        let trip = try #require(try await Base.trips(f.w).open.first)
        #expect(trip.assetIDs.count == 220)
        try await f.w.store.addOverride(.notNow(trip))
        return trip
    }

    static func trips(_ w: Base.World, runs: Int = 1) async throws -> (open: [Int], dismissed: [Int]) {
        for _ in 0..<runs { _ = try await w.pipeline.run() }
        return try await DeclinedPhotosTests.trips(w)
    }

    @Test func bothPartsStayAway() async throws {
        let f = try await Self.fall(), trip = try await Self.declined(f)
        await f.w.reader.set(assets: f.apart)
        for _ in 1...3 { #expect(try await Self.trips(f.w) == ([], [100, 120])) }
        // Said once, of the part's own photos.
        let words = try await f.w.store.overrides()
        #expect(words.count == 2 && words.compactMap(\.photos?.count).sorted() == [100, 220] && words.allSatisfy { $0.decision == .rejectProposal })
        // One trip again when the photos at home go, and two once more.
        await f.w.reader.set(assets: f.whole)
        #expect(try await Base.trips(f.w).dismissed.map(\.id) == [trip.id])
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w) == ([], [100, 120]))
        #expect(try await f.w.store.overrides().count == 2)
    }

    /// Each part is taken back by itself, and stays when the analysis runs again.
    @Test(arguments: [100, 120]) func onePartTakenBack(_ photos: Int) async throws {
        let f = try await Self.fall()
        _ = try await Self.declined(f)
        await f.w.reader.set(assets: f.apart)
        let part = try #require(try await Base.trips(f.w).dismissed.first { $0.assetIDs.count == photos })
        try await f.w.store.changeOverrides(removing: try await f.w.store.overrides().filter { $0.scope == .source(part.id) }.map(\.id))
        for _ in 1...3 { #expect(try await Self.trips(f.w) == ([photos], [220 - photos])) }
    }

    /// The user split it by hand: the other part is suggested, now and later, as before.
    @Test func splitByHand() async throws {
        let f = try await Self.fall()
        _ = try await Self.declined(f)
        try await f.w.pipeline.setTripCorrections(TripCorrections().splitting(at: Fixture.date("2026-05-18 00:00")))
        for _ in 1...3 { #expect(try await Self.trips(f.w) == ([100], [120])) }
        // Photos at home between them change nothing of it.
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w, runs: 2) == ([100], [120]))
    }

    /// The run stored two trips and was paused before the suggestions: the user turns down the one still on screen.
    @Test func notNowOnTheWholeTripAfterAPausedRun() async throws {
        let f = try await Self.fall(), w = f.w
        let trip = try #require(try await Base.trips(w).open.first)
        await w.reader.set(assets: f.apart)
        let control = AnalysisRunControl()
        await w.pipeline.setStopPointProbe { if $0 == .suggestionsBeforeSaving { control.pause() } }
        #expect(try await w.pipeline.run(control: control).pausedBecause == .userPaused)
        await w.pipeline.setStopPointProbe(nil)
        #expect(try await DeclinedPhotosTests.trips(w) == ([220], []))
        try await w.store.addOverride(.notNow(trip))
        #expect(try await Self.trips(w, runs: 2) == ([], [100, 120]))
    }

    /// The same while the run that found two trips looks at the pictures.
    @Test func notNowOnTheWholeTripWhileTheRunLooksAtPhotos() async throws {
        let f = try await Self.fall(), store = f.w.store
        let trip = try #require(try await Base.trips(f.w).open.first)
        await f.w.reader.set(assets: f.apart)
        let tapped = Locked<Task<Void, any Error>?>(nil)
        _ = try await f.w.pipeline.run(onProgress: { progress in
            guard progress.stage == .content else { return }
            tapped.withLock { task in if task == nil { task = Task { try await store.addOverride(.notNow(trip)) } } }
        })
        try await tapped.withLock { $0 }?.value
        #expect(try await DeclinedPhotosTests.trips(f.w) == ([], [100, 120]))
    }

    /// „Rückgängig“ just before the suggestions are stored: nothing is kept of the word for the other part, and the next run suggests both.
    @Test func takenBackWhileTheSuggestionsAreMade() async throws {
        let f = try await Self.fall()
        _ = try await Self.declined(f)
        await f.w.reader.set(assets: f.apart)
        let word = try #require(try await f.w.store.overrides().first), store = f.w.store
        let taken = Locked(false)
        await f.w.pipeline.setStopPointProbe { point in
            guard point == .suggestionsBeforeSaving, taken.withLock({ defer { $0 = true }; return !$0 }) else { return }
            let done = DispatchSemaphore(value: 0)
            Task.detached { try? await store.changeOverrides(removing: [word.id]); done.signal() }
            done.wait()
        }
        _ = try await f.w.pipeline.run()
        #expect(taken.withLock { $0 })
        #expect(try await store.overrides().isEmpty)
        #expect(try await Self.trips(f.w) == ([100, 120], []))
    }

    /// The album was deleted in Photos: the other part is „Nicht jetzt“, which the user can take back.
    @Test func anAlbumDeletedInPhotos() async throws {
        let f = try await Self.fall()
        let trip = try #require(try await Base.trips(f.w).open.first)
        try await f.w.store.saveManagedAlbums([DeclinedPhotosTests.album(of: trip)])
        try await DeclinedPhotosTests.checkAlbums(f.w)
        #expect(try await f.w.store.overrides().map(\.decision) == [.doNotRecreateAlbum])
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w, runs: 2) == ([], [100, 120]))
        #expect(try await f.w.store.overrides().map(\.decision).sorted { $0.rawValue < $1.rawValue } == [.doNotRecreateAlbum, .rejectProposal])
    }

    /// Without a word, or with an album, nothing is said of a part.
    @Test func aTripTheUserDidNotTurnDown() async throws {
        let f = try await Self.fall()
        _ = try await f.w.pipeline.run()
        await f.w.reader.set(assets: f.apart)
        #expect(try await Self.trips(f.w, runs: 2) == ([100, 120], []))
        #expect(try await f.w.store.overrides().isEmpty)
    }

    /// Which trips count as a part: at least half photos of a trip on screen that is not wanted.
    @Test func whatIsAPart() {
        typealias Reference = TripIdentityReferenceTests
        let whole = Reference.trip(Array(1..<101)), other = Reference.trip(Array(200..<220))
        let first = Reference.trip(Array(1..<61)), second = Reference.trip(Array(61..<101))
        let word = UserOverride(id: AlbumistID("word"), scope: .source(whole.id), decision: .rejectProposal, createdAt: Date(timeIntervalSince1970: 7),
                                photos: whole.geotaggedAssetIDs)
        func proposal(_ trip: Trip) -> AlbumProposal {
            AlbumProposal(id: trip.id, kind: .trip, title: "Reise", assetIDs: Set(trip.geotaggedAssetIDs))
        }
        func parts(_ trips: [Trip], shown: [Trip] = [whole, other], overrides: [UserOverride] = [word],
                   albums: Set<AlbumistID> = []) -> [TripIdentity.PartDeclined] {
            TripIdentity.otherPartsDeclined(trips, shown: shown.map(proposal), known: [whole, other].map { TripIdentity($0) }, overrides, albums: albums)
        }
        // `first` begins with the photo the whole trip began with: it has its id.
        #expect(first.id == whole.id)
        let found = parts([first, second, other])
        #expect(found.map(\.of) == [word.id] && found.map(\.override.scope) == [.source(second.id)])
        #expect(found[0].override.photos == second.geotaggedAssetIDs.sorted() && found[0].override.createdAt == word.createdAt)
        // As many photos the user never saw are still that trip, more are another one.
        #expect(parts([first, Reference.trip(Array(61..<141))]).first?.override.photos == second.geotaggedAssetIDs.sorted())
        #expect(parts([first, Reference.trip(Array(61..<142))]).isEmpty)
        #expect(parts([first, second], overrides: []).isEmpty)
        // An album of the part, or of the whole trip, which then is not unwanted whatever was said.
        #expect(parts([first, second], albums: [second.id]).isEmpty && parts([first, second], albums: [whole.id]).isEmpty)
        // The user saw the part by itself, and took it back.
        #expect(parts([first, second], shown: [first, second]).isEmpty)
        #expect(parts([first, second], shown: []).isEmpty)
    }
}
