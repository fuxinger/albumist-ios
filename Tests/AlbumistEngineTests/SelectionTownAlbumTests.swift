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
        let geocoder = FakeGeocoder(answers: FakeGeocoder.defaultAnswers.filter { $0.1.locality == "München" }
            + [(Towns.west, Towns.town("Westdorf")), (Towns.east, Towns.town("Ostdorf"))])
        let store: AlbumistStore
        let analysis: LibraryPropertyTests.Analysis

        init() throws {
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

    @Test(arguments: Decision.allCases)
    func whatTheUserDidStays(_ decision: Decision) async throws {
        let phone = try Phone(), (all, selection) = Self.library
        try await phone.run(.limited, selection)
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

    /// Refined overnight between the two: in the end the towns are those of a library seen whole from the start.
    @Test func refinedInBetweenEndsTheSame() async throws {
        let once = try Phone(), steps = try Phone(), (all, western) = Towns.library()
        let selection = all.filter { western.contains($0.id) }
        try await once.run(.full, all)
        try await once.run(.full, all, mode: .refinement)
        try await steps.run(.limited, selection)
        try await steps.run(.limited, selection, mode: .refinement)
        try await steps.run(.full, all)
        try await steps.run(.full, all, mode: .refinement)
        #expect(try await steps.names() == once.names())
        #expect(try await steps.trips() == once.trips())
    }
}
