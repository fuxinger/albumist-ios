import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// What the user did with the suggestion of a town found with only "Ausgewählte Fotos" stays with all photos (second check of Z455,
/// 23.12.2026, M3 and M4): the town is part of what such an album is, so asked for anew under the neighbour's name it was suggested a
/// second time, with the photos of the first.
@Suite("Albums of towns found with a selection, then with all photos (Z455)")
struct SelectionTownAlbumTests {
    typealias Towns = SelectionTownTests

    enum Decision: CaseIterable { case madeWhileAnalysing, madeWhileOffline, rejected, deleted }

    /// Three weekends in one place, so it gets an album of the visits: each Saturday in the western town, each Sunday in the eastern.
    static let library: (all: [AssetSnapshot], selection: [AssetSnapshot]) = {
        var library = LibraryBuilder()
        let weekends = [("2025-02-15", "2025-02-16"), ("2025-04-12", "2025-04-13"), ("2025-06-14", "2025-06-15")]
        library.daily(from: "2025-01-01", to: "2025-06-30", at: RandomLibraryTests.homes[1], perDay: 1, hour: 18, skipping: weekends)
        var eastern = Set<AssetID>()
        for (saturday, sunday) in weekends {
            library.daily(from: saturday, to: saturday, at: Towns.west, perDay: 8, hour: 10)
            eastern.formUnion(library.daily(from: sunday, to: sunday, at: Towns.east, perDay: 12, hour: 8))
        }
        return (library.assets, library.assets.filter { !eastern.contains($0.id) })
    }()

    struct Phone {
        let geocoder: FakeGeocoder
        let store: AlbumistStore
        let analysis: LibraryPropertyTests.Analysis

        init(towns: [(GeoCoordinate, String)] = [(Towns.west, "Westdorf"), (Towns.east, "Ostdorf")]) throws {
            geocoder = FakeGeocoder(answers: FakeGeocoder.defaultAnswers.filter { $0.1.locality == "München" } + towns.map { ($0, Towns.town($1)) })
            store = try AlbumistStore(url: nil)
            analysis = LibraryPropertyTests.Analysis(
                reader: InMemoryLibraryReader(assets: []), store: store, conditions: FakeConditions(pauseAfterChecks: nil),
                time: ManualTime(), clock: LibraryPropertyTests.Clock(Fixture.date("2025-07-15")), calendar: Fixture.calendar, geocoder: geocoder
            )
        }

        /// `pausedAfter`: these checks of heat and battery, in the middle of the pictures.
        func run(_ access: LibraryAccess, _ assets: [AssetSnapshot], albums: [CollectionSnapshot] = [], offline: Bool = false,
                 mode: AnalysisPipeline.Mode = .incremental, pausedAfter checks: Int? = nil) async throws {
            await analysis.reader.set(access: access)
            await analysis.reader.set(assets: assets)
            await analysis.reader.set(inventory: CollectionInventory(albums))
            await analysis.conditions.set(pauseAfterChecks: checks)
            geocoder.failures = offline ? [.offline] : []
            #expect(try await analysis.pipeline.run(mode: mode).isComplete == (checks == nil))
            geocoder.failures = []
        }

        func towns() async throws -> [AlbumProposal] {
            (try await analysis.pipeline.latestProposals()?.proposals ?? []).filter { if case .placeCollection = $0.kind { true } else { false } }
        }

        func trips() async throws -> [String] {
            (try await analysis.pipeline.latestProposals()?.proposals ?? []).filter { $0.kind == .trip }.map(\.title)
        }

        /// The names of the towns, with the size of the cell each was asked for.
        func names() async throws -> Set<String> {
            Set(try await store.places().values.map { "\($0.components.locality ?? "-") \(Int($0.precisionMeters ?? 0))" })
        }

        func make(_ suggestion: AlbumProposal) async throws -> CollectionSnapshot {
            let id = CollectionID("made"), photos = suggestion.assetIDs
            try await store.saveManagedAlbums([ManagedAlbumState(
                albumID: id, sourceID: suggestion.id, lastKnownTitle: suggestion.title, lastKnownParentID: nil,
                lastKnownMembers: photos, addedByAlbumist: photos, createdByAlbumist: true
            )])
            return CollectionSnapshot(id: id, title: suggestion.title, assetIDs: photos)
        }
    }

    /// `refined`: the selection was looked up more closely overnight, so its photos have their town from a smaller cell.
    @Test(arguments: Decision.allCases, [false, true])
    func whatTheUserDidStays(_ decision: Decision, refined: Bool) async throws {
        let phone = try Phone(), (all, selection) = Self.library
        try await phone.run(.limited, selection)
        if refined { try await phone.run(.limited, selection, mode: .refinement) }
        let first = try #require(try await phone.towns().first)
        #expect(first.title == "Westdorf")
        var albums: [CollectionSnapshot] = []
        switch decision {
        case .madeWhileAnalysing:
            // The towns are looked up, the pictures not yet: the suggestions of the selection still stand.
            try await phone.run(.full, all, pausedAfter: 3)
            #expect(try await phone.towns() == [first])
            albums = [try await phone.make(first)]
        case .madeWhileOffline:
            try await phone.run(.full, all, offline: true)
            albums = [try await phone.make(try #require(try await phone.towns().first))]
        case .rejected: try await phone.store.addOverride(UserOverride(scope: .source(first.id), decision: .rejectProposal))
        case .deleted: try await phone.store.addOverride(UserOverride(scope: .source(first.id), decision: .doNotRecreateAlbum))
        }
        try await phone.run(.full, all, albums: albums)
        let snapshot = try #require(try await phone.analysis.pipeline.latestProposals())
        #expect(try await phone.towns().map(\.id) == (albums.isEmpty ? [] : [first.id]))
        #expect(albums.isEmpty || snapshot.matches[first.id]?.status != .newAlbumRequired)
    }

    /// What the user said no to stays also when the last result does not have it any more (third check of Z455): after a smaller
    /// selection with hardly a photo of it (`fewer`) or none (`none`), or with trips and places switched off for a while (`off`).
    enum Meanwhile: CaseIterable { case fewer, none, off }

    @Test(arguments: Meanwhile.allCases, [UserOverride.Decision.rejectProposal, .doNotRecreateAlbum])
    func aNoOutlivesTheResultItWasSaidTo(_ meanwhile: Meanwhile, _ decision: UserOverride.Decision) async throws {
        let phone = try Phone(), (all, selection) = Self.library
        try await phone.run(.limited, selection)
        let first = try #require(try await phone.towns().first)
        try await phone.store.addOverride(UserOverride(scope: .source(first.id), decision: decision))
        switch meanwhile {
        case .fewer, .none:
            let left = Set(first.assetIDs.sorted { $0.rawValue < $1.rawValue }.prefix(meanwhile == .fewer ? 2 : 0))
            try await phone.run(.limited, selection.filter { !first.assetIDs.contains($0.id) || left.contains($0.id) })
        case .off:
            let pipeline = phone.analysis.pipeline, on = await pipeline.settings
            var off = on
            off.places.includesCities = false
            off.enabledAreas.subtract([.trips, .places, .frequentPlaces])
            _ = await pipeline.update(settings: off)
            _ = try await pipeline.resuggest(always: true)
            try await phone.run(.full, all)
            _ = await pipeline.update(settings: on)
        }
        let last = try #require(try await phone.analysis.pipeline.latestProposals())
        #expect(!(last.proposals + last.dismissed).contains { $0.id == first.id })
        try await phone.run(.full, all)
        #expect(try await phone.towns().isEmpty)
    }

    /// Visits where no town prevails are called after the region, and are so only as long as none does: one more photo, and the cell
    /// asked anew for it, made them „Ostdorf“ with the photos the user had said no to.
    @Test(arguments: [UserOverride.Decision.rejectProposal, .doNotRecreateAlbum])
    func visitsCalledAfterTheRegionStayDecided(_ decision: UserOverride.Decision) async throws {
        func east(_ km: Double) -> GeoCoordinate { RandomLibraryTests.offset(Towns.middle, km: abs(km), bearing: km < 0 ? 270 : 90) }
        let west = [east(-0.6), east(1.4)], middle = east(0.4), nextCell = east(3)
        var library = LibraryBuilder()
        let weekends = [("2025-02-15", "2025-02-16"), ("2025-04-12", "2025-04-13"), ("2025-06-14", "2025-06-15")]
        library.daily(from: "2025-01-01", to: "2025-06-30", at: RandomLibraryTests.homes[1], perDay: 1, hour: 18, skipping: weekends)
        for (saturday, sunday) in weekends {
            for (place, hour) in zip(west, [8, 11]) { library.daily(from: saturday, to: saturday, at: place, perDay: 3, hour: hour) }
            library.daily(from: sunday, to: sunday, at: nextCell, perDay: 6, hour: 8)
        }
        let selection = library.assets
        library.daily(from: "2025-06-14", to: "2025-06-14", at: middle, perDay: 1, hour: 15)
        let phone = try Phone(towns: west.map { ($0, "Westdorf") } + [(middle, "Ostdorf"), (nextCell, "Ostdorf")])
        try await phone.run(.limited, selection)
        let region = try #require(try await phone.towns().first)
        #expect(!["Westdorf", "Ostdorf"].contains(region.title))
        try await phone.store.addOverride(UserOverride(scope: .source(region.id), decision: decision))
        try await phone.run(.full, library.assets)
        #expect(try await phone.towns().isEmpty)
    }

    /// Asked anew, a photo has its town all the time: the count of places never goes back from one run to the next, though a run in the
    /// app asks for 40 cells at most, and the cells end up asked for once each.
    @Test func theCountOfPlacesNeverGoesBack() async throws {
        var library = LibraryBuilder()
        library.daily(from: "2025-01-01", to: "2025-02-20", at: RandomLibraryTests.homes[1], perDay: 1, hour: 18)
        let stops = (0..<50).map { RandomLibraryTests.offset(Fixture.Places.rome, km: Double($0) * 9, bearing: 0) }
        for (i, stop) in stops.enumerated() {
            let day = "2025-05-\(String(format: "%02d", i / 5 + 1))"
            library.daily(from: day, to: day, at: stop, perDay: 2, hour: 7 + 2 * (i % 5))
        }
        let selection = library.assets
        for (i, stop) in stops.enumerated() {
            let day = "2025-05-\(String(format: "%02d", i / 5 + 1))"
            library.daily(from: day, to: day, at: RandomLibraryTests.offset(stop, km: 0.4, bearing: 90), perDay: 3, hour: 7 + 2 * (i % 5))
        }
        let phone = try Phone(), counts = Locked<[Int]>([])
        func run(_ access: LibraryAccess, _ assets: [AssetSnapshot]) async throws -> Int {
            phone.analysis.later(by: 7_200)
            await phone.analysis.reader.set(access: access)
            await phone.analysis.reader.set(assets: assets)
            let before = phone.geocoder.calls.count
            _ = try await phone.analysis.pipeline.run(onProgress: { step in
                if step.stage == .places, step.total > 0 { counts.withLock { $0.append(step.completed) } }
            })
            return phone.geocoder.calls.count - before
        }
        while try await run(.limited, selection) > 0 {}
        counts.withLock { $0 = [] }
        var asked: [Int] = []
        repeat { asked.append(try await run(.full, library.assets)) } while asked.last != 0 && asked.count < 6
        let seen = counts.withLock { $0 }
        #expect(seen == seen.sorted())
        #expect(asked.count == 3 && asked[0] == 40, "\(asked)")
        #expect(try await phone.store.value(Set<GeoCell>.self, forKey: AnalysisPipeline.Key.selectionCells) == nil)
    }

    /// BEFUNDE Z695: before a run asks for towns it looks at the map for each photo without one, 5 s for 50,000. The card counts them, never
    /// back, also where the cells of "Ausgewählte Fotos" are noted before.
    @Test(arguments: [LibraryAccess.full, .limited]) func theLookAtTheMapIsCounted(_ access: LibraryAccess) async throws {
        var library = LibraryBuilder()
        library.daily(from: "2025-01-01", to: "2025-06-30", at: RandomLibraryTests.homes[1], perDay: 12, hour: 8)
        let phone = try Phone(), all = library.assets.count, counts = Locked<[Int]>([])
        #expect((2_001..<3_000).contains(all))
        try await phone.run(access, library.assets, offline: true)
        #expect(try await phone.names() == ["- 0"])
        phone.analysis.later(by: 7_200)
        _ = try await phone.analysis.pipeline.run { step in
            guard let pass = step.mapPass else { return }
            #expect(pass.of == all)
            counts.withLock { $0.append(pass.checked) }
        }
        let seen = counts.withLock { $0 }
        #expect(Set(seen).isSuperset(of: [1_000, 2_000, all]) && seen == seen.sorted(), "\(seen)")
        #expect(try await phone.names().contains("- 0") == false)
        let noted = try await phone.store.value(Set<GeoCell>.self, forKey: AnalysisPipeline.Key.selectionCells)
        #expect((noted == nil) == (access == .full))
    }

    /// Without internet the photos that came with full access get the answer there is, and the next run asks.
    @Test func withoutInternetTheAnswerThereIsCounts() async throws {
        let phone = try Phone(), (all, western) = Towns.library()
        try await phone.run(.limited, all.filter { western.contains($0.id) })
        try await phone.run(.full, all, offline: true)
        #expect(try await phone.trips() == ["Westdorf, April 2025"])
        // The home, not in the selection, waits for its first answer.
        #expect(try await phone.names() == ["- 0", "Westdorf 5000"])
        try await phone.run(.full, all)
        #expect(try await phone.trips() == ["Ostdorf, April 2025"])
    }

    /// Refined overnight between the two: the photos that came with full access get an answer of their own at once, not only the
    /// next night, and in the end the towns are those of a library seen whole from the start.
    @Test func refinedInBetweenEndsTheSame() async throws {
        let once = try Phone(), steps = try Phone(), (all, western) = Towns.library()
        let selection = all.filter { western.contains($0.id) }
        try await once.run(.full, all)
        try await once.run(.full, all, mode: .refinement)
        try await steps.run(.limited, selection)
        try await steps.run(.limited, selection, mode: .refinement)
        try await steps.run(.full, all)
        #expect(try await steps.trips() == ["Ostdorf, April 2025"])
        #expect(try await steps.store.value(Set<GeoCell>.self, forKey: AnalysisPipeline.Key.selectionCells)?.contains { $0.sizeMeters > 1_000 } != true)
        try await steps.run(.full, all, mode: .refinement)
        #expect(try await steps.names() == once.names())
        #expect(try await steps.trips() == once.trips())
    }
}
