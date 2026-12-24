import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The first analysis with the learned album rule (E30-149) on an iPhone that already has albums and decisions of the rule before it:
/// suggestion, plan, Photos, undo, and the next analysis. What lies in an album stays there; what fits now is only suggested.
@Suite("Albums from before the learned rule")
struct AlbumRuleLifecycleTests {
    typealias World = DecisionLifecycleTests.World
    let lifecycle = DecisionLifecycleTests()
    let library: AlbumRuleLibrary

    init() throws { library = try AlbumRuleLibrary.stored() }

    /// The albums Albumist made of `motifs` by the rule until E30-149, then the first analysis with the learned one.
    private func updated(_ motifs: [String], _ w: World, between: (World) async throws -> Void = { _ in }) async throws -> ProposalSnapshot {
        let made = motifs.map { ConfirmedProposal(proposal: library.suggestionBefore($0), decision: .createNew(title: nil, folderPath: nil)) }
        try await lifecycle.apply(made, in: w)
        try await between(w)
        return try await analysed(w)
    }

    private func analysed(_ w: World) async throws -> ProposalSnapshot {
        let report = try await w.pipeline.run()
        #expect(report.isComplete)
        return try #require(try await w.pipeline.latestProposals())
    }

    /// The motif albums of a snapshot as "Empfohlene auswählen" takes them.
    private func chosenMotifs(_ snapshot: ProposalSnapshot) -> [ConfirmedProposal] {
        lifecycle.acceptSafe(snapshot).filter { if case .imageCategory = $0.proposal.kind { true } else { false } }
    }

    private func plan(_ items: [ConfirmedProposal], _ w: World) async throws -> ChangePlan {
        lifecycle.planner.makePlan(from: items, inventory: try await w.library.currentInventory(), overrides: OverrideSet(try await w.store.overrides()))
    }

    /// Every photo a plan adds, and whether it does anything else to an album than fill it.
    private struct Effects {
        var added: [AssetID] = []
        var creates = false, takesAway = false

        init(_ plan: ChangePlan) {
            for step in plan.steps {
                switch step.operation {
                case .addAssets(_, let assets): added += assets
                case .createAlbum: creates = true
                case .createFolder: continue
                default: takesAway = true
                }
            }
        }
    }

    private func albums(_ w: World) async throws -> [String: Set<AssetID>] {
        Dictionary(try await w.library.currentInventory().albums.map { ($0.title, $0.assetIDs) }, uniquingKeysWith: { $0.union($1) })
    }

    private func title(_ motif: String) -> String { library.suggestionBefore(motif).title }

    // MARK: Albums Albumist made

    /// All 16 at once, with the numbers of the reference: an album of each motif is offered its new photos, loses none, and an undo
    /// takes out exactly the new ones.
    @Test("Every album Albumist made gets its new photos offered, keeps all it has, and an undo takes out the new ones only")
    func everyAlbumIsExtended() async throws {
        let w = try library.world(), motifs = Array(library.file.existingAlbums.keys).sorted()
        let snapshot = try await updated(motifs, w)
        let before = try await albums(w)
        #expect(before.count == 16)
        #expect(snapshot.motifs == Set(motifs))
        for motif in motifs {
            let proposal = try #require(snapshot.motif(motif)), expected = try #require(library.file.existingAlbums[motif])
            let match = try #require(snapshot.matches[proposal.id])
            #expect(match.status == .extendable && match.best?.albumTitle == title(motif), "\(motif): \(match.status)")
            #expect(before[title(motif)]?.count == expected.had && proposal.assetIDs.count == expected.suggested, "\(motif)")
        }

        let items = chosenMotifs(snapshot), change = try await plan(items, w), does = Effects(change)
        #expect(items.count == 16 && !does.creates && !does.takesAway)
        #expect(does.added.count == library.file.existingAlbums.values.map(\.added).reduce(0, +))
        let executed = try await lifecycle.apply(items, in: w)
        #expect(executed.status == .completed)
        let after = try await albums(w)
        #expect(Set(after.keys) == Set(before.keys))
        for motif in motifs {
            let expected = try #require(library.file.existingAlbums[motif]), name = title(motif)
            #expect(after[name]?.count == expected.after, "\(motif)")
            #expect(before[name]?.isSubset(of: after[name] ?? []) == true, "\(motif)")
        }

        // The next analysis has nothing more to add.
        let next = try await analysed(w)
        #expect(next.motifs == Set(motifs))
        #expect(next.proposals.allSatisfy { next.matches[$0.id]?.status == .alreadyComplete })
        #expect(try await plan(chosenMotifs(next), w).steps.isEmpty)

        let undo = lifecycle.confirmed(UndoPlanner().undoPlan(for: executed, current: try await w.library.currentInventory()))
        #expect(try await ChangeExecutor(library: w.library, store: InMemoryPlanStore()).execute(undo).status == .completed)
        #expect(try await albums(w) == before)
        #expect(await w.library.assets == w.all)
    }

    @Test("An album the user renamed is still the motif's, under the user's name")
    func renamedAlbum() async throws {
        let w = try library.world()
        let snapshot = try await updated(["nature.sea"], w) { w in
            let album = try #require(try await w.library.currentInventory().albums.first { $0.title == "Meer" })
            await w.library.userEdit { inventory in
                var renamed = album
                renamed.title = "Am Strand"
                inventory.upsert(renamed)
            }
            try await lifecycle.reconcile(w)
        }
        let sea = try #require(snapshot.motif("nature.sea"))
        #expect(snapshot.matches[sea.id]?.best?.albumTitle == "Am Strand")
        try await lifecycle.apply(chosenMotifs(snapshot).filter { $0.proposal.id == sea.id }, in: w)
        let after = try await albums(w)
        #expect(after.keys.sorted() == ["Am Strand"] && after["Am Strand"]?.count == 47)
    }

    @Test("Photos the user took out of the album do not come back")
    func takenOutPhotosStayOut() async throws {
        let w = try library.world(), both = library.photos(of: "nature.sea").intersection(library.photos(of: "nature.sea", before: true))
        let taken = Set(both.sorted { $0.rawValue < $1.rawValue }.prefix(3))
        #expect(taken.count == 3)
        let snapshot = try await updated(["nature.sea"], w) { w in
            let album = try #require(try await w.library.currentInventory().albums.first { $0.title == "Meer" })
            await w.library.userEdit { inventory in
                var smaller = album
                smaller.assetIDs.subtract(taken)
                inventory.upsert(smaller)
            }
            try await lifecycle.reconcile(w)
        }
        let items = chosenMotifs(snapshot).filter { $0.proposal.kind == .imageCategory("nature.sea") }
        #expect(items.count == 1)
        try await lifecycle.apply(items, in: w)
        let sea = try #require(try await albums(w)["Meer"])
        #expect(sea.isDisjoint(with: taken) && sea.count == 47 - 3)
    }

    @Test("A motif whose album the user deleted is not made again")
    func deletedAlbum() async throws {
        let w = try library.world()
        let snapshot = try await updated(["nature.sea"], w) { w in
            let album = try #require(try await w.library.currentInventory().albums.first { $0.title == "Meer" })
            await w.library.userEdit { $0.remove(album.id) }
            try await lifecycle.reconcile(w)
        }
        #expect(snapshot.motif("nature.sea") == nil)
        try await lifecycle.apply(chosenMotifs(snapshot), in: w)
        #expect(try await albums(w)["Meer"] == nil)
    }

    @Test("A motif the user turned down before stays turned down")
    func turnedDownMotif() async throws {
        let w = try library.world()
        try await w.store.addOverride(UserOverride(scope: .source(AlbumRuleLibrary.id("misc.architecture")), decision: .rejectProposal))
        let snapshot = try await analysed(w)
        #expect(snapshot.motif("misc.architecture") == nil)
        #expect(snapshot.dismissed.contains { $0.kind == .imageCategory("misc.architecture") })
    }

    // MARK: Albums of the user

    @Test("The user's own album of the same name is filled up, never a second „Meer“", arguments: [17, 1])
    func ownAlbumOfTheSameName(photos: Int) async throws {
        let sure = library.photos(of: "nature.sea", before: true).intersection(library.photos(of: "nature.sea"))
        let had = Set(sure.sorted { $0.rawValue < $1.rawValue }.prefix(photos))
        let w = try library.world(albums: [CollectionSnapshot(id: "own-sea", title: "Meer", assetIDs: had)])
        let snapshot = try await analysed(w), items = chosenMotifs(snapshot)
        let sea = try #require(items.first { $0.proposal.kind == .imageCategory("nature.sea") })
        #expect(sea.decision == .extendExisting("own-sea"))
        let executed = try await lifecycle.apply(items, in: w), after = try await w.library.currentInventory()
        #expect(after.albums.filter { $0.title == "Meer" }.map(\.id) == ["own-sea"])
        #expect(after["own-sea"]?.assetIDs == had.union(library.photos(of: "nature.sea")))
        let undo = lifecycle.confirmed(UndoPlanner().undoPlan(for: executed, current: after))
        #expect(try await ChangeExecutor(library: w.library, store: InMemoryPlanStore()).execute(undo).status == .completed)
        #expect(try await albums(w) == ["Meer": had])
    }

    // MARK: The update itself

    /// The suggestions of the build before, as an iPhone has them stored at the update.
    private func storedBefore(_ w: World, decisions: [AlbumistID: ProposalDecision] = [:]) async throws -> ProposalSnapshot {
        let now = try await analysed(w), engine = ProposalEngine(settings: AlbumRuleLibrary.german, calendar: Fixture.calendar)
        let facts = library.facts(before: true)
        var before = now
        before.proposals = now.proposals.filter { if case .imageCategory = $0.kind { false } else { true } }
            + engine.themeProposals(facts, profile: LibraryProfile(facts: facts, trips: []), users: [], overrides: OverrideSet(), more: &before.withheld)
        before.matches = before.matches.filter { id, _ in before.proposals.contains { $0.id == id } }
        #expect(before.motifs == Set(library.file.today.suggested))
        try await w.store.setValue(before, forKey: AnalysisPipeline.Key.proposals)
        try await w.store.setValue(decisions, forKey: AnalysisPipeline.Key.decisions)
        return before
    }

    @Test("The first run after the update makes the suggestions anew without reading a photo again")
    func updateReadsNoPhoto() async throws {
        let contents = library.contents, reads = Locked(0)
        let counting = FakeContentAnalyzer(labels: { asset in
            reads.withLock { $0 += 1 }
            return contents[asset.id]?.labels ?? []
        })
        let w = try library.world(analyzer: counting)
        _ = try await storedBefore(w)
        let read = reads.withLock { $0 }
        #expect(read == 900)
        let snapshot = try await analysed(w)
        #expect(snapshot.motifs == Set(library.file.new.suggested))
        #expect(reads.withLock { $0 } == read)
        // A second run right after it says the same.
        let again = try await analysed(w)
        #expect(again.proposals == snapshot.proposals && again.matches == snapshot.matches)
        #expect(reads.withLock { $0 } == read)
        #expect(try await SelfCheckProbe.faults(w.pipeline, settings: AlbumRuleLibrary.german) == nil)
    }

    @Test("While the analysis is paused the suggestions of before stay, after „Fortsetzen“ come the new ones")
    func pausedAtTheUpdate() async throws {
        let conditions = FakeConditions(), w = try library.world(conditions: conditions)
        let before = try await storedBefore(w)
        conditions.state.withLock { $0 = (0, 0, true) }
        #expect(try await w.pipeline.run().isComplete == false)
        #expect(try await w.pipeline.latestProposals()?.motifs == before.motifs)
        conditions.state.withLock { $0 = (0, nil, true) }
        #expect(try await analysed(w).motifs == Set(library.file.new.suggested))
    }

    /// „Fahrräder“ was one of the eight before and is none of the eight biggest now: the user's choice does not lose its suggestion.
    @Test("What was chosen before the update and not made yet is made with what the preview shows now")
    func chosenBeforeTheUpdate() async throws {
        let w = try library.world(), id = AlbumRuleLibrary.id("vehicle.bicycle")
        let before = try await storedBefore(w, decisions: [id: .createNew(title: nil, folderPath: nil)])
        #expect(before.motif("vehicle.bicycle")?.assetIDs.count == 46)
        let snapshot = try await analysed(w)
        let bicycles = try #require(snapshot.motif("vehicle.bicycle"))
        #expect(bicycles.assetIDs == library.photos(of: "vehicle.bicycle") && bicycles.assetIDs.count == 33)
        #expect(snapshot.motifs.count == ProposalEngine.maximumThemes)
        let item = ConfirmedProposal(proposal: bicycles, decision: .createNew(title: nil, folderPath: nil)), shown = Effects(try await plan([item], w))
        #expect(Set(shown.added) == bicycles.assetIDs && shown.creates && !shown.takesAway)
        try await lifecycle.apply([item], in: w)
        #expect(try await albums(w) == ["Fahrräder": bicycles.assetIDs])
    }

    @Test("The self-check finds nothing beside albums from before and photos in two motifs")
    func selfCheckIsQuiet() async throws {
        let w = try library.world(), snapshot = try await updated(["nature.sea", "nature.mountain", "animal.dog"], w)
        #expect(snapshot.motifs.isSuperset(of: ["nature.sea", "nature.mountain", "animal.dog"]))
        #expect(try await SelfCheckProbe.faults(w.pipeline, settings: AlbumRuleLibrary.german, managed: try await w.store.managedAlbums()) == nil)
        try await lifecycle.apply(chosenMotifs(snapshot), in: w)
        _ = try await analysed(w)
        #expect(try await SelfCheckProbe.faults(w.pipeline, settings: AlbumRuleLibrary.german, managed: try await w.store.managedAlbums()) == nil)
    }

    // MARK: The diagnostic report

    @Test("The report counts the photos the suggestions were made of, and says nothing before there are any")
    func diagnosticReport() async throws {
        let w = try library.world()
        #expect(try await w.pipeline.albumRuleReport(of: []) == nil)
        let ignored = library.photos(of: "misc.landmark").sorted { $0.rawValue < $1.rawValue }.prefix(5)
        for id in ignored { try await w.store.addOverride(UserOverride(scope: .asset(id), decision: .ignoreAsset)) }
        let snapshot = try await analysed(w)
        let report = try #require(try await w.pipeline.albumRuleReport(of: try await w.pipeline.currentFacts()))
        #expect(report.photos == 895 && report.suggested == snapshot.motifs.count)
        let landmarks = try #require(report.counts.first { $0.category == "misc.landmark" })
        #expect(landmarks.now == 79 - 5 && snapshot.motif("misc.landmark")?.assetIDs.count == landmarks.now)
    }
}
