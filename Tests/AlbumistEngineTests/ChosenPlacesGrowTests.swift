import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A suggestion the user has chosen, and then more towns come. It was held as it was chosen whenever its photos changed, also where it
/// only gained some: the album was made without them, and the self-check reported it after every run (BEFUNDE Z650).
@Suite("Z650: what is chosen gets the photos the towns bring")
struct ChosenPlacesGrowTests {
    typealias Decided = DecidedPlacesRunTests
    typealias Key = AnalysisPipeline.Key

    /// Every suggestion chosen while few towns are known, then the others come beside the app, and two more runs. `choosing` none: how
    /// it ends for a user who chose nothing.
    static func ended(_ seed: Int, choosing: Bool) async throws -> (Decided.Setup, shown: (chosen: [AlbumProposal], end: ProposalSnapshot)) {
        var random = RandomLibraryTests.Seeded(state: UInt64(seed))
        let geocoder = Decided.manyTowns(&random), s = try Decided.setup(Decided.library(&random, moves: seed % 2 == 0), geocoder)
        geocoder.limit.withLock { $0 = [0, 3, 20][seed % 3] }
        _ = try await s.pipeline.run()
        let first = choosing ? try await Decided.latest(s).proposals : []
        try await s.store.setValue(Dictionary(uniqueKeysWithValues: first.map { ($0.id, Decided.made) }), forKey: Key.decisions)
        geocoder.limit.withLock { $0 = nil }
        await Decided.catchUp(s)
        for _ in 0..<2 { #expect(try await s.pipeline.run().isComplete) }
        return (s, (first, try await Decided.latest(s)))
    }

    @Test(arguments: 1...9) func inRandomLibraries(_ seed: Int) async throws {
        let (s, (chosen, end)) = try await Self.ended(seed, choosing: true)
        #expect(try await SelfCheckProbe.faults(s.pipeline, settings: await s.pipeline.settings) == nil)
        // The suggestions as they are for a user who chose nothing: what is chosen has all of these photos, or is held for one it had.
        let other = try await Self.ended(seed, choosing: false).shown.end
        let without = Dictionary(uniqueKeysWithValues: other.proposals.map { ($0.id, $0) }), held = Set(try await s.pipeline.heldSuggestions().map(\.id))
        for before in chosen {
            guard let now = end.proposals.first(where: { $0.id == before.id }), let same = without[before.id] else { continue }
            #expect(now.assetIDs.isSuperset(of: before.assetIDs), "\(before.title) lost a photo")
            #expect(now.assetIDs.isSuperset(of: same.assetIDs) || held.contains(now.id) && !same.assetIDs.isSuperset(of: before.assetIDs),
                    "\(before.title): \(now.assetIDs.count) of \(same.assetIDs.count) photos")
        }
    }

    /// A chosen trip, twelve new photos of it, and a run that ends before the suggestions: the towns that came after it made them with
    /// the new photos, but the trip was held without.
    @Test func aRunThatEndedEarlyHoldsNoTrip() async throws {
        var library = LibraryBuilder()
        for day in 0..<40 { _ = library.photo(at: Fixture.date("2024-01-01 12:00").addingTimeInterval(Double(day) * 86_400), Decided.spot(2, 2)) }
        let start = Fixture.date("2024-03-01 10:00")
        for n in 0..<32 { _ = library.photo(at: start.addingTimeInterval(Double(n) * 3_600), Decided.spot(14, 14)) }
        let earlier = library.assets
        for n in 0..<12 { _ = library.photo(at: start.addingTimeInterval(Double(32 + n) * 3_600), Decided.spot(15, 15)) }
        var random = RandomLibraryTests.Seeded(state: 1)
        let geocoder = Decided.manyTowns(&random), reader = InMemoryLibraryReader(assets: earlier)
        let s = try Decided.setup(earlier, geocoder, reader: reader)
        geocoder.limit.withLock { $0 = nil }
        _ = try await s.pipeline.run()
        let trip = try #require(try await Decided.latest(s).proposals.first { $0.kind == .trip && $0.assetIDs.count == 32 })
        try await s.store.setValue([trip.id: Decided.made], forKey: Key.decisions)
        // Offline, and the user presses Pause as the places come: the new photos are read, their town is open.
        geocoder.limit.withLock { $0 = 0 }
        await reader.set(assets: library.assets)
        let control = AnalysisRunControl()
        #expect(!(try await s.pipeline.run(control: control, onProgress: { if $0.stage == .places { control.pause() } }).isComplete))
        geocoder.limit.withLock { $0 = nil }
        await Decided.catchUp(s)
        for _ in 0..<2 { #expect(try await s.pipeline.run().isComplete) }
        #expect(try await Decided.latest(s).proposals.first { $0.id == trip.id }?.assetIDs.count == 44)
        #expect(try await s.pipeline.heldSuggestions().isEmpty)
    }

    /// Held is only what loses a photo by the towns: not one the user took out of it, nor one deleted in Photos.
    @Test func onlyWhatLosesAPhotoIsHeld() {
        func place(_ photos: Set<AssetID>, _ title: String) -> AlbumProposal {
            AlbumProposal(id: AlbumistID("place"), kind: .placeCollection(.locality), title: title, assetIDs: photos, reasons: [], coverAssetID: photos.min())
        }
        let chosen = place(["a", "b", "c"], "Hessen"), decisions = [chosen.id: Decided.made]
        func held(_ new: Set<AssetID>?, gone: Set<AssetID> = []) -> Bool {
            !HeldSuggestions.adding([chosen], to: [], decisions: decisions, new: Suggestions(open: new.map { [place($0, "Fulda")] } ?? [], dismissed: []),
                                    onlyTowns: true, mayLeave: { gone.contains($0) }).isEmpty
        }
        #expect(!held(["a", "b", "c"]) && !held(["a", "b", "c", "d"]))
        #expect(held(["a", "b"]) && held(["a", "b", "d", "e"]) && held(nil))
        #expect(!held(["a", "b"], gone: ["c"]) && !held(["a", "b", "d"], gone: ["c"]) && held(["a"], gone: ["c"]))
    }
}
