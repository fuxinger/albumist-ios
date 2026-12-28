import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistTestSupport

/// The ring while „Themen“ counts as sorted, for motifs that have no suggestion of their own any more: the learned rule (E30-149)
/// finds fewer photos of some motifs and more of others, and a photo in its album stays sorted (second check of A183, M1).
@Suite("The ring and motif albums whose motif is not shown")
struct AlbumRuleRingTests {
    let lifecycle = DecisionLifecycleTests()
    let library: AlbumRuleLibrary

    init() throws { library = try AlbumRuleLibrary.stored() }

    private static func settings(minPhotos: Int = 15) -> OrganizationSettings {
        var settings = AlbumRuleLibrary.german
        settings.primaryAreas = [.imageCategories]
        settings.imageCategories.minPhotos = minPhotos
        return settings
    }

    /// The photos of `album` the ring counts as sorted after the analysis, and the suggestions.
    private func sorted(of title: String, _ w: DecisionLifecycleTests.World,
                        _ settings: OrganizationSettings) async throws -> (Set<AssetID>, ProposalSnapshot) {
        #expect(try await w.pipeline.run().isComplete)
        let snapshot = try #require(try await w.pipeline.latestProposals()), facts = try await w.pipeline.currentFacts()
        let inventory = try await w.store.loadInventory(), managed = try await w.store.managedAlbums()
        let album = try #require(inventory.albums.first { $0.title == title })
        let states = LibraryStatus.compute(
            facts: facts, snapshot: snapshot, settings: settings, contentAnalyzed: Set(facts.map(\.id)),
            organizedByAlbumist: LibraryStatus.organizedByAlbumist(managed, inventory: inventory, snapshot: snapshot), calendar: Fixture.calendar)
        let resolver = OrganizationStatusResolver(primaryAreas: settings.primaryAreas)
        return (album.assetIDs.filter { id in states[id].map { resolver.ringPart($0) } == .sorted }, snapshot)
    }

    @Test("An album Albumist made keeps its photos sorted when its motif has too few photos now")
    func tooFewPhotosNow() async throws {
        // 46 bicycles by the rule until E30-149, 33 by the learned one.
        let settings = Self.settings(minPhotos: 40), w = try library.world(settings: settings), made = library.suggestionBefore("vehicle.bicycle")
        try await lifecycle.apply([ConfirmedProposal(proposal: made, decision: .createNew(title: nil, folderPath: nil))], in: w)
        let (sorted, snapshot) = try await sorted(of: "Fahrräder", w, settings)
        #expect(snapshot.motif("vehicle.bicycle") == nil && !snapshot.withheld.contains { $0.id == made.id })
        #expect(sorted == made.assetIDs && sorted.count == 46)
    }

    @Test("The user's own album of a motif beyond the eight keeps the photos of the motif sorted")
    func ownAlbumBeyondTheEight() async throws {
        let before = library.photos(of: "vehicle.bicycle", before: true), settings = Self.settings()
        let w = try library.world(albums: [CollectionSnapshot(id: "own", title: "Fahrräder", assetIDs: before)], settings: settings)
        let (sorted, snapshot) = try await sorted(of: "Fahrräder", w, settings)
        #expect(snapshot.motifs == Set(library.file.new.suggested) && !snapshot.motifs.contains("vehicle.bicycle"))
        #expect(sorted.isSuperset(of: before.intersection(library.photos(of: "vehicle.bicycle"))) && !sorted.isEmpty)
        // Nothing is offered for it, and no plan touches it.
        #expect(!lifecycle.acceptSafe(snapshot).contains { $0.proposal.id == AlbumRuleLibrary.id("vehicle.bicycle") })
    }

    @Test("Motifs beyond the eight are kept back with their photos, never shown or dismissed")
    func theOthersAreKeptBack() {
        let engine = ProposalEngine(settings: AlbumRuleLibrary.german, calendar: Fixture.calendar)
        let suggestions = engine.suggestions(for: AnalysisSnapshot(facts: library.facts())), new = library.file.new
        let keptBack = Dictionary(uniqueKeysWithValues: suggestions.withheld.map { ($0.id, $0.assetIDs.count) })
        let expected = new.enough.filter { !new.suggested.contains($0.key) }
        #expect(keptBack == Dictionary(uniqueKeysWithValues: expected.map { (AlbumRuleLibrary.id($0.key), $0.value) }) && keptBack.count == 9)
        #expect(Set(suggestions.open.map(\.id)).isDisjoint(with: keptBack.keys) && suggestions.dismissed.isEmpty)
    }
}
