import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// BEFUNDE Z632: Photos named no photo, or only a part of them, for a moment. Albumist deleted the analysis of the others and forgot its
/// albums.
@Suite("Photos missing from Photos' list (Z632)")
struct MissingPhotosTests {
    typealias Setup = AnalysisReliabilityTests.Setup

    static let count = 60

    /// A finished analysis of 60 photos; the next run reads the whole library.
    static func analysed() async throws -> Setup {
        let s = try AnalysisReliabilityTests().setup(photos: count, batchSize: 20)
        #expect(try await s.pipeline.run().isComplete)
        #expect(s.analyzer.contentCalls.withLock { $0.count } == count)
        await s.reader.expireHistory()
        return s
    }

    struct State: Equatable { var inView: Int, stored: Int, analysed: Int }

    static func state(_ s: Setup) async throws -> State {
        State(inView: try await s.store.assetCount(), stored: try await s.store.assetCount(includingOutOfView: true),
              analysed: s.analyzer.contentCalls.withLock { $0.count })
    }

    /// All of them, or more than a quarter: the answer is not whole, because Photos knows them by name. Nothing changes.
    @Test(arguments: [60, 30, 20]) func anIncompleteListChangesNothing(_ missing: Int) async throws {
        let s = try await Self.analysed()
        await s.reader.set(missingFromWholeRead: Set(s.photos.prefix(missing)))
        await #expect(throws: PhotosNotResponding.self) { _ = try await s.pipeline.run() }
        #expect(try await Self.state(s) == State(inView: Self.count, stored: Self.count, analysed: Self.count))
        await s.reader.set(missingFromWholeRead: [])
        #expect(try await s.pipeline.run().isComplete)
        #expect(try await Self.state(s) == State(inView: Self.count, stored: Self.count, analysed: Self.count), "looked at again")
    }

    /// Photos does not know them by name either: out of view, with everything known about them. Back a night later, none is looked at again.
    @Test(arguments: [60, 30, 20]) func photosNobodyKnowsAreKeptForADay(_ missing: Int) async throws {
        let s = try await Self.analysed(), away = Set(s.photos.prefix(missing))
        await s.reader.set(missingFromWholeRead: away)
        await s.reader.set(missingFromFetchByID: away)
        let report = try await s.pipeline.run()
        #expect(report.removed == 0 && report.setAside == missing)
        #expect(try await Self.state(s) == State(inView: Self.count - missing, stored: Self.count, analysed: Self.count))
        // Also in the runs that follow it at once.
        s.clock.advance(8 * 3_600)
        #expect(try await s.pipeline.run().removed == 0)
        await s.reader.set(missingFromWholeRead: [])
        await s.reader.set(missingFromFetchByID: [])
        s.clock.advance(3_600)
        #expect(try await s.pipeline.run().isComplete)
        #expect(try await Self.state(s) == State(inView: Self.count, stored: Self.count, analysed: Self.count), "looked at again")
        #expect(try await s.store.value(Date.self, forKey: AnalysisPipeline.Key.photosMissingSince) == nil)
    }

    /// A third was really deleted yesterday, and now Photos names none for a moment: only yesterday's go, and not before the others are back.
    @Test func thoseMissingSinceNowDoNotGoWithYesterdays() async throws {
        let s = try await Self.analysed(), gone = Set(s.photos.prefix(20))
        await s.reader.set(assets: await s.reader.assets.filter { !gone.contains($0.id) })
        #expect(try await s.pipeline.run().setAside == 20)
        s.clock.advance(25 * 3_600)
        await s.reader.set(missingFromWholeRead: Set(s.photos))
        await s.reader.set(missingFromFetchByID: Set(s.photos))
        #expect(try await s.pipeline.run().removed <= 20)
        await s.reader.set(missingFromWholeRead: [])
        await s.reader.set(missingFromFetchByID: [])
        s.clock.advance(3_600)
        _ = try await s.pipeline.run()
        #expect(try await Self.state(s).analysed == Self.count, "looked at again")
        // A day after that they are gone.
        s.clock.advance(25 * 3_600)
        await s.reader.expireHistory()
        _ = try await s.pipeline.run()
        #expect(try await Self.state(s) == State(inView: Self.count - 20, stored: Self.count - 20, analysed: Self.count))
    }

    /// The same, and the app ends in the middle of it: the time is written before the photos are set aside. The other way round all of
    /// them went with yesterday's time at the next read (second check, round 2).
    @Test func cutOffTheyDoNotGoWithYesterdaysEither() async throws {
        let s = try await Self.analysed(), gone = Set(s.photos.prefix(20))
        await s.reader.set(assets: await s.reader.assets.filter { !gone.contains($0.id) })
        #expect(try await s.pipeline.run().setAside == 20)
        s.clock.advance(25 * 3_600)
        await s.reader.set(missingFromWholeRead: Set(s.photos))
        await s.reader.set(missingFromFetchByID: Set(s.photos))
        try await s.store.setValue(s.clock.value.withLock { $0 }, forKey: AnalysisPipeline.Key.photosMissingSince)
        #expect(try await s.pipeline.run().removed == 0)
        #expect(try await s.store.outOfViewCount() == Self.count)

        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/AlbumistEngine/AnalysisPipeline+MissingPhotos.swift")
        let parts = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "func setAsideOutsideTheSelection(")
        #expect(parts.count == 2)
        for (part, first) in zip(parts, ["store.setValue(keptSince", "store.removeValue(forKey"]) {
            let time = try #require(part.range(of: first)), aside = try #require(part.range(of: "store.setAside(notIn: seen)"))
            #expect(time.lowerBound < aside.lowerBound)
        }
    }

    /// Photos' list fills again bit by bit: none, an hour later three quarters. That few are missing then takes none of them away.
    @Test func aListThatFillsAgainRemovesNothingBeforeADay() async throws {
        let s = try await Self.analysed()
        await s.reader.set(missingFromWholeRead: Set(s.photos))
        await s.reader.set(missingFromFetchByID: Set(s.photos))
        #expect(try await s.pipeline.run().setAside == Self.count)
        s.clock.advance(3_600)
        let still = Set(s.photos.prefix(14))
        await s.reader.set(missingFromWholeRead: still)
        await s.reader.set(missingFromFetchByID: still)
        #expect(try await s.pipeline.run().removed == 0)
        #expect(try await Self.state(s) == State(inView: Self.count - 14, stored: Self.count, analysed: Self.count))
        await s.reader.set(missingFromWholeRead: [])
        await s.reader.set(missingFromFetchByID: [])
        s.clock.advance(3_600)
        await s.reader.expireHistory()
        #expect(try await s.pipeline.run().isComplete)
        #expect(try await Self.state(s) == State(inView: Self.count, stored: Self.count, analysed: Self.count), "looked at again")
        #expect(try await s.store.value(Date.self, forKey: AnalysisPipeline.Key.photosMissingSince) == nil)
    }

    /// A day later still not in the list, but Photos knows them by name again: none of them is removed.
    @Test func whatPhotosKnowsByNameIsNotRemovedAfterADay() async throws {
        let s = try await Self.analysed(), away = Set(s.photos.prefix(30))
        await s.reader.set(missingFromWholeRead: away)
        await s.reader.set(missingFromFetchByID: away)
        #expect(try await s.pipeline.run().setAside == 30)
        await s.reader.set(missingFromFetchByID: [])
        s.clock.advance(25 * 3_600)
        await s.reader.expireHistory()
        #expect(try await s.pipeline.run().removed == 0)
        #expect(try await Self.state(s).stored == Self.count)
    }

    /// The photos asked for by name are spread over all of them, however many are missing.
    @Test(arguments: [1, 3, 199, 200, 299, 5_000]) func theSampleReachesTheEnd(_ count: Int) {
        let photos = (0..<count).map { AssetID(String(format: "%05d", $0)) }, sample = MissingPhotos.sample(of: Set(photos)).sorted()
        #expect(sample.count == min(count, MissingPhotos.sample) && sample.first == photos.first)
        let gaps = zip(sample.compactMap(photos.firstIndex(of:)), sample.dropFirst().compactMap(photos.firstIndex(of:))).map { $1 - $0 }
        #expect((gaps.max() ?? 0) <= count / MissingPhotos.sample + 1)
    }

    /// Really deleted: gone from view at once, and from the store once another read a day later says the same.
    @Test func manyDeletedPhotosAreRemovedADayLater() async throws {
        let s = try await Self.analysed(), kept = Array(s.photos.suffix(20))
        await s.reader.set(assets: await s.reader.assets.filter { kept.contains($0.id) })
        await s.reader.expireHistory()
        #expect(try await s.pipeline.run().setAside == 40)
        #expect(try await Self.state(s) == State(inView: 20, stored: 60, analysed: 60))
        s.clock.advance(25 * 3_600)
        #expect(try await s.pipeline.run().removed == 40)
        #expect(try await Self.state(s) == State(inView: 20, stored: 20, analysed: 60))
        // And then everything is as after any whole read: the next run reads only what changed.
        let reads = await s.reader.wholeReads
        #expect(try await s.pipeline.run().isComplete)
        #expect(await s.reader.wholeReads == reads)
    }

    /// A few, or photos the change history names as deleted: as before, at once.
    @Test func aFewDeletedPhotosAreRemovedAtOnce() async throws {
        let s = try await Self.analysed()
        await s.reader.set(assets: await s.reader.assets.filter { !s.photos.prefix(14).contains($0.id) })
        await s.reader.expireHistory()
        #expect(try await s.pipeline.run().removed == 14)
        await s.reader.set(assets: await s.reader.assets.filter { s.photos.suffix(5).contains($0.id) })
        #expect(try await s.pipeline.run().removed == 41)
        #expect(try await Self.state(s).stored == 5)
    }

    /// Hidden photos the user no longer lets Albumist see go at once, however many.
    @Test func hiddenPhotosGoAtOnce() async throws {
        let s = try AnalysisReliabilityTests().setup(photos: Self.count, batchSize: 20)
        await s.reader.set(hidden: Set(s.photos.prefix(40)))
        var settings = await s.pipeline.settings
        settings.privacy.includeHiddenAssets = true
        _ = await s.pipeline.update(settings: settings)
        _ = try await s.pipeline.run()
        #expect(try await Self.state(s).stored == 60)
        settings.privacy.includeHiddenAssets = false
        _ = await s.pipeline.update(settings: settings)
        #expect(try await s.pipeline.run().removed == 40)
        #expect(try await Self.state(s).stored == 20)
    }

    @Test func whatIsDoubtful() {
        #expect(MissingPhotos.isDoubtful(1, of: 1) && MissingPhotos.isDoubtful(20, of: 80) && MissingPhotos.isDoubtful(12_500, of: 50_000))
        #expect(!MissingPhotos.isDoubtful(0, of: 0) && !MissingPhotos.isDoubtful(19, of: 40) && !MissingPhotos.isDoubtful(300, of: 5_000))
        let many = Set((0..<12_345).map { AssetID("p\($0)") }), sample = MissingPhotos.sample(of: many)
        #expect(sample.count == MissingPhotos.sample && sample.isSubset(of: many))
        #expect(MissingPhotos.sample(of: ["a", "b"]) == ["a", "b"] && MissingPhotos.sample(of: []).isEmpty)
    }
}

/// The albums while Photos shows nothing, or not all of their photos.
@Suite("Albumist's albums while Photos shows no photos (Z632)")
struct MissingPhotosAlbumTests {
    struct World { let store: AlbumistStore, library: InMemoryPhotoLibrary, check: ManagedAlbumCheck }

    /// Two albums of ten photos each, made by Albumist and recorded, whose photos it has analysed.
    static func made() async throws -> World {
        let base = ManagedAlbumCheckTests(), store = try AlbumistStore(url: nil), photos = base.photos(0..<40)
        let library = InMemoryPhotoLibrary(assets: photos)
        _ = try await store.upsertAssets(photos.sorted().map { AssetSnapshot(id: $0, creationDate: Fixture.date("2026-05-01 12:00")) })
        _ = try await base.parisAndRomeRecorded(store, library)
        return World(store: store, library: library, check: ManagedAlbumCheck(store: store, library: library, pause: .milliseconds(1)))
    }

    @Test func noAlbumIsForgotten() async throws {
        let world = try await Self.made(), (store, library, check) = (world.store, world.library, world.check), before = try await store.managedAlbums()
        #expect(before.count == 2)
        await library.setUnseen(photos: await library.assets, albums: Set(before.map(\.albumID)))
        let outcome = try await check.run(access: .full)
        #expect(outcome.managedAlbums == before && !outcome.foundChanges)
        await library.setUnseen(photos: [])
        #expect(try await check.run(access: .full).managedAlbums == before)
        #expect(try await store.overrides().isEmpty, "never to be made again")
    }

    /// Photos missing from an album for a moment were not taken out of it by the user.
    @Test func noPhotoCountsAsTakenOut() async throws {
        let world = try await Self.made(), (store, library, check) = (world.store, world.library, world.check), before = try await store.managedAlbums()
        await library.setUnseen(photos: Set(before[0].lastKnownMembers.sorted().prefix(6)))
        #expect(try await check.run(access: .full).managedAlbums == before)
        await library.setUnseen(photos: [])
        #expect(try await check.run(access: .full).managedAlbums == before)
        #expect(try await store.overrides().isEmpty)
    }

    /// Deleted by the user while the photos stay, or taken out of the album: recorded at once, as before.
    @Test func whatTheUserDidCounts() async throws {
        let world = try await Self.made(), (store, library, check) = (world.store, world.library, world.check), before = try await store.managedAlbums()
        let taken = before[1].lastKnownMembers.sorted()[0]
        await library.userEdit { inventory in
            inventory.remove(before[0].albumID)
            var album = inventory[before[1].albumID]!
            album.assetIDs.remove(taken)
            inventory.upsert(album)
        }
        #expect(try await check.run(access: .full).managedAlbums.map(\.albumID) == [before[1].albumID])
        let overrides = OverrideSet(try await store.overrides())
        #expect(overrides.mustNotRecreate(before[0].sourceID))
        #expect(try await store.overrides().count == 2)
    }

    /// Deleted with all its photos: counts once the photos are gone from the library Albumist has read.
    @Test func anAlbumDeletedWithItsPhotosCountsAfterTheNextRead() async throws {
        let world = try await Self.made(), (store, library, check) = (world.store, world.library, world.check), album = try await store.managedAlbums()[0]
        await library.userDeletesAssets(album.lastKnownMembers)
        await library.userEdit { $0.remove(album.albumID) }
        #expect(try await check.run(access: .full).managedAlbums.count == 2)
        _ = try await store.removeAssets(album.lastKnownMembers)
        #expect(try await check.run(access: .full).managedAlbums.count == 1)
        #expect(OverrideSet(try await store.overrides()).mustNotRecreate(album.sourceID))
    }
}
