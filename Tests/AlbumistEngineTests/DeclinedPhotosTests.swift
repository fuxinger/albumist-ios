import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// What the user did not want are the photos they saw: those of the suggestion they said „Nicht jetzt“ to, or of the album they deleted.
/// A run stores the trips long before their suggestions, and an album does not grow with its trip, so the trip under that id can hold a
/// whole holiday by then (second check of bug package 3, M1 and M2, on Z648).
@Suite("Z648: „Nicht jetzt“ and a deleted album are said of the photos the user saw")
struct DeclinedPhotosTests {
    typealias Base = DeclinedTripTests

    /// The trips suggested now, and those set aside, by their number of photos.
    static func trips(_ w: Base.World) async throws -> (open: [Int], dismissed: [Int]) {
        let latest = try #require(try await w.pipeline.latestProposals())
        let count = { (proposals: [AlbumProposal]) in proposals.filter { $0.kind == .trip }.map(\.assetIDs.count).sorted() }
        return (count(latest.proposals), count(latest.dismissed))
    }

    /// The trip's photos (Rome), and the others.
    static func split(_ w: Base.World) -> (home: [AssetSnapshot], trip: [AssetSnapshot]) {
        let rome = Fixture.Places.rome
        let trip = w.all.filter { ($0.usableLocation.map { abs($0.latitude - rome.latitude) < 1 && abs($0.longitude - rome.longitude) < 1 } ?? false) }
        let ids = Set(trip.map(\.id))
        return (w.all.filter { !ids.contains($0.id) }, trip)
    }

    static func album(of proposal: AlbumProposal) -> ManagedAlbumState {
        ManagedAlbumState(albumID: "a", sourceID: proposal.id, lastKnownTitle: proposal.title, lastKnownParentID: nil, lastKnownMembers: proposal.assetIDs,
                          addedByAlbumist: proposal.assetIDs, createdByAlbumist: true)
    }

    /// The run stored the trips with the new photos and was paused before the suggestions: on screen is still the excursion of 6 photos.
    @Test func notNowOnTheOldSuggestionAfterAPausedRun() async throws {
        let w = try Base.world()
        let excursion = try #require(try await Base.trips(w).open.first)
        await w.reader.set(assets: w.all)
        let control = AnalysisRunControl()
        await w.pipeline.setStopPointProbe { if $0 == .suggestionsBeforeSaving { control.pause() } }
        #expect(try await w.pipeline.run(control: control).pausedBecause == .userPaused)
        await w.pipeline.setStopPointProbe(nil)
        #expect(try await Self.trips(w).open == [6])
        try await w.store.addOverride(.notNow(excursion))
        for _ in 1...2 {
            _ = try await w.pipeline.run()
            #expect(try await Self.trips(w) == ([240], []))
        }
    }

    /// The same while the run looks at the pictures: its own suggestions already have the holiday.
    @Test func notNowOnTheOldSuggestionWhileTheRunLooksAtPhotos() async throws {
        let w = try Base.world()
        let excursion = try #require(try await Base.trips(w).open.first)
        await w.reader.set(assets: w.all)
        let store = w.store
        let tapped = Locked<Task<Void, any Error>?>(nil)
        _ = try await w.pipeline.run(onProgress: { progress in
            guard progress.stage == .content else { return }
            tapped.withLock { task in if task == nil { task = Task { try await store.addOverride(.notNow(excursion)) } } }
        })
        try await tapped.withLock { $0 }?.value
        #expect(try await Self.trips(w) == ([240], []))
        let holiday = try #require(try await w.pipeline.latestProposals()?.proposals.first { $0.kind == .trip })
        #expect(holiday.id != excursion.id)
        _ = try await w.pipeline.run()
        #expect(try await w.pipeline.latestProposals()?.proposals.filter { $0.kind == .trip }.map(\.id) == [holiday.id])
        // Its photos go again: the excursion alone is what the user did not want.
        await w.reader.set(assets: Self.split(w).home + w.excursion)
        _ = try await w.pipeline.run()
        #expect(try await Self.trips(w) == ([], [6]))
    }

    /// Photos taken out of the suggestion before „Nicht jetzt“ are not wanted either: it does not come back with them.
    @Test func whatWasTakenOutBeforeIsNotWantedEither() async throws {
        let w = try Base.world()
        let excursion = try #require(try await Base.trips(w).open.first)
        for photo in excursion.assetIDs.sorted().prefix(4) {
            try await w.store.addOverride(UserOverride(scope: .assetInSource(photo, excursion.id), decision: .neverAdd))
        }
        try await w.store.addOverride(.notNow(HeldSuggestions.only(Set(excursion.assetIDs.sorted().suffix(2)), of: excursion)))
        _ = try await w.pipeline.run()
        #expect(try await Self.trips(w) == ([], [6]))
    }

    /// An album of 6 photos, and the trip has 240 since (album and trip stay together); then the user deletes the album in Photos.
    @Test func anAlbumOfSixPhotosDeletedAfterTheHolidayCame() async throws {
        let w = try Base.world()
        let excursion = try #require(try await Base.trips(w).open.first)
        try await w.store.saveManagedAlbums([Self.album(of: excursion)])
        await w.reader.set(assets: w.all)
        _ = try await w.pipeline.run()
        let holiday = try #require(try await w.pipeline.latestProposals()?.proposals.first { $0.kind == .trip })
        #expect(holiday.id == excursion.id && holiday.assetIDs.count == 240)
        try await Self.checkAlbums(w)
        #expect(try await w.store.overrides().map(\.photos) == [excursion.assetIDs.sorted()])
        for _ in 1...2 {
            _ = try await w.pipeline.run()
            #expect(try await Self.trips(w) == ([240], []))
        }
    }

    /// Deleted before the photos came, and Albumist sees it only after the run.
    @Test func theAlbumWasDeletedBeforeThePhotosCame() async throws {
        let w = try Base.world()
        let excursion = try #require(try await Base.trips(w).open.first)
        try await w.store.saveManagedAlbums([Self.album(of: excursion)])
        _ = try await w.pipeline.run()
        await w.reader.set(assets: w.all)
        _ = try await w.pipeline.run()
        try await Self.checkAlbums(w)
        _ = try await w.pipeline.run()
        #expect(try await Self.trips(w) == ([240], []))
    }

    /// The user took most photos out of the album by hand and then deleted it: that is the whole trip they do not want.
    @Test func anAlbumEmptiedByHandAndDeletedStaysAway() async throws {
        let w = try Base.world()
        await w.reader.set(assets: w.all)
        let holiday = try #require(try await Base.trips(w).open.first)
        try await w.store.saveManagedAlbums([Self.album(of: holiday)])
        try await Self.checkAlbums(w, showing: [CollectionSnapshot(id: "a", title: holiday.title, assetIDs: Set(holiday.assetIDs.sorted().prefix(20)))])
        try await Self.checkAlbums(w)
        _ = try await w.pipeline.run()
        #expect(try await Self.trips(w) == ([], [240]))
    }

    /// An album removed in Albumist: the same, and the photos of a theme are not noted.
    @Test func anAlbumRemovedInAlbumist() async throws {
        let w = try Base.world()
        let excursion = try #require(try await Base.trips(w).open.first)
        await w.reader.set(assets: w.all)
        _ = try await w.pipeline.run()
        let theme = AlbumistID("theme-food")
        try await w.store.forget([excursion.id, theme], of: Self.album(of: excursion))
        let words = try await w.store.overrides()
        #expect(words.count == 2 && words.first { $0.scope == .source(theme) }?.photos == nil)
        _ = try await w.pipeline.run()
        #expect(try await Self.trips(w) == ([240], []))
    }

    /// The album check as the app runs it (`ManagedAlbumCheck`), with these albums in Photos.
    static func checkAlbums(_ w: Base.World, showing albums: [CollectionSnapshot] = []) async throws {
        let library = InMemoryPhotoLibrary(assets: Set(w.all.map(\.id)), collections: albums)
        _ = try await ManagedAlbumCheck(store: w.store, library: library, pause: .zero).run(access: .full)
    }
}
