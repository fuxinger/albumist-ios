import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A suggestion of the early set the user chose, which the whole analysis does not make any more (`AnalysisPipeline.makeProposals`): which
/// photos it has then, and which the album would get (Z523). Real runs over a library with a trip to Rome.
@Suite("Früher gewählter Vorschlag nach der ganzen Analyse")
struct EarlyChoiceTests {
    private typealias Selected = SelectedPhotosTests
    private static let create = ProposalDecision.createNew(title: nil, folderPath: nil)

    /// The library after its early set, with the trip to Rome chosen.
    private struct Chosen {
        let library: Selected.Library
        let world: Selected.World
        let trip: AlbumProposal

        init() async throws {
            library = Selected.library()
            world = try Selected.world(library.assets)
            let control = AnalysisRunControl()
            let report = try await world.pipeline.run(control: control) { if $0.stage == .content { control.pause() } }
            #expect(report.pausedBecause == .userPaused && report.earlyProposals)
            let early = try #require(try await world.pipeline.latestProposals()), rome = library.rome
            #expect(early.isEarly)
            trip = try #require(early.proposals.first { $0.kind == .trip && !$0.assetIDs.isDisjoint(with: rome) })
            try await choose(trip.id)
        }

        func choose(_ id: AlbumistID) async throws {
            try await world.store.setValue([id: EarlyChoiceTests.create], forKey: AnalysisPipeline.Key.decisions)
        }

        func run() async throws { #expect(try await world.pipeline.run().isComplete) }

        func photos(_ id: AlbumistID) async throws -> Set<AssetID>? {
            try await world.pipeline.latestProposals()?.proposals.first { $0.id == id }?.assetIDs
        }

        /// What an album made of it now would get.
        func added(_ id: AlbumistID) async throws -> Set<AssetID> {
            let shown = try #require(try await world.pipeline.latestProposals()?.proposals.first { $0.id == id })
            let plan = OrganizationPlanner().makePlan(from: [ConfirmedProposal(proposal: shown, decision: EarlyChoiceTests.create)],
                                                      inventory: try await world.store.loadInventory(),
                                                      overrides: OverrideSet(try await world.store.overrides()))
            return plan.steps.reduce(into: []) { if case .addAssets(_, let assets) = $1.operation { $0.formUnion(assets) } }
        }
    }

    @Test("Photos deleted before the whole analysis leave it, its cover too; the album gets only what is there")
    func deletedPhotosLeave() async throws {
        let chosen = try await Chosen(), rome = chosen.library.rome
        let left = Set(rome.suffix(3)), gone = Set(rome).subtracting(left)
        await chosen.world.reader.set(assets: chosen.library.assets.filter { !gone.contains($0.id) })
        try await chosen.run()
        let shown = try #require(try await chosen.world.pipeline.latestProposals()), kept = try #require(shown.proposals.first { $0.id == chosen.trip.id })
        #expect(kept.assetIDs == left && kept.coverAssetID.map(left.contains) == true)
        #expect(shown.matches[chosen.trip.id] != nil)
        #expect(try await chosen.added(chosen.trip.id) == left)
    }

    /// Check of Z523, S1: cut like deleted ones, the photos not shared would have been gone for good once the towns came or the home changed,
    /// and an album with 3 of 32 photos made.
    @Test("Photos not shared for a while stay in it, also when the towns come or the home changes meanwhile", arguments: [true, false])
    func photosNotSharedStay(townsCome: Bool) async throws {
        let chosen = try await Chosen(), library = chosen.library, pipeline = chosen.world.pipeline
        await chosen.world.reader.set(selection: Set(library.home + library.basel).union(library.rome.prefix(3)))
        await chosen.world.reader.set(access: .limited)
        try await chosen.run()
        #expect(try await chosen.photos(chosen.trip.id) == chosen.trip.assetIDs)
        if townsCome {
            _ = try await pipeline.resuggest(always: true, onlyTowns: true)
        } else {
            try await pipeline.setHomeSettings(HomeSettings().withoutHome(date: Fixture.date("2026-07-01 12:00")))
            _ = try await pipeline.resuggest()
        }
        await chosen.world.reader.set(access: .full)
        for _ in 1...2 {
            try await chosen.run()
            #expect(try await chosen.photos(chosen.trip.id) == chosen.trip.assetIDs)
        }
        #expect(try await chosen.added(chosen.trip.id) == chosen.trip.assetIDs)
    }

    @Test("One of whose photos none is shared stays too, though no analysis makes it again")
    func noneShared() async throws {
        let chosen = try await Chosen(), library = chosen.library, pipeline = chosen.world.pipeline
        var early = try #require(try await pipeline.latestProposals()), alone = chosen.trip
        alone.id = AlbumistID("gone-decided")
        early.proposals.append(alone)
        try await chosen.world.store.setValue(early, forKey: "analysis.proposals")
        try await chosen.choose(alone.id)
        await chosen.world.reader.set(selection: Set(library.home + library.basel))
        await chosen.world.reader.set(access: .limited)
        try await chosen.run()
        _ = try await pipeline.resuggest(always: true, onlyTowns: true)
        await chosen.world.reader.set(access: .full)
        try await chosen.run()
        #expect(try await chosen.photos(alone.id) == alone.assetIDs)
    }

    @Test("With no photo left at all there is no suggestion left either")
    func emptyLibrary() async throws {
        let chosen = try await Chosen()
        await chosen.world.reader.set(assets: [])
        try await chosen.run()
        #expect(try await chosen.world.pipeline.latestProposals()?.proposals.isEmpty == true)
    }
}
