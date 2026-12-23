import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// BEFUNDE Z236 (Fuchs' iPhone, 16.12.2026): "Anlegen" on a suggestion's card on the start page
/// made its album, the card said "Angelegt" and still opened the suggestion, and its page showed
/// "Schon in Fotos" and "Schon vollständig vorhanden" and asked "Nicht jetzt" / "Album so lassen".
/// The run clears the pick and matches the suggestions again (`AppModel.finalize`): the
/// suggestion stays among the analysis' suggestions, matched as complete to the album Albumist
/// just made, and its page read that as an album of the user's that holds every photo. The same
/// after the page's own "Album anlegen", after a restart or the next analysis, and for an album of
/// the user's that Albumist extended. Done is only what Albumist made or extended for the
/// suggestion (`ProposalOutcome.isMade`): an album of the user's that held everything before
/// still asks, and so does a made album that lacks photos.
@Suite("Made suggestion (BEFUNDE Z236)")
struct MadeSuggestionTests {
    let lifecycle = DecisionLifecycleTests()

    /// The card of `proposal` as its page shows it after a run: the run cleared its pick
    /// (`AppModel.finalize`), so it shows what Albumist recommends with the new match.
    func card(_ proposal: AlbumProposal, _ snapshot: ProposalSnapshot, _ inventory: CollectionInventory) -> ProposalCardText {
        ProposalCardText(proposal: proposal, decision: nil, userTitle: nil, match: snapshot.matches[proposal.id], inventory: inventory)
    }

    /// Runs `items` as the app does (plan, run, Albumist's albums recorded), stores the album list
    /// and matches the suggestions again, as `AppModel.finalize` does.
    @discardableResult
    func run(_ items: [ConfirmedProposal], in w: DecisionLifecycleTests.World) async throws -> ChangePlan {
        let executed = try await lifecycle.apply(items, in: w)
        try await w.store.saveInventory(try await w.library.currentInventory())
        return executed
    }

    /// The library after "Anlegen" on the card of the trip to Paris.
    struct Made {
        var world: DecisionLifecycleTests.World
        var trip: AlbumProposal
        var plan: ChangePlan
    }

    /// The trip to Paris, a new album its card makes at once ("Anlegen"), made.
    func madeParis() async throws -> Made {
        let w = try await lifecycle.world()
        _ = try await w.pipeline.run()
        let first = try #require(try await w.pipeline.latestProposals())
        let paris = try #require(first.proposals.first { $0.kind == .trip && $0.assetIDs == Set(w.paris) })
        let open = card(paris, first, w.initial)
        #expect(open.action == .create)
        let pick = ProposalDecision.recommended(for: paris, match: first.matches[paris.id])
        #expect(QuickCreate.mayCreateAtOnce(paris, decision: pick))
        let plan = try await run([ConfirmedProposal(proposal: paris, decision: pick)], in: w)
        #expect(plan.status == .completed)
        return Made(world: w, trip: paris, plan: plan)
    }

    @Test func aSuggestionMadeAtOnceIsDoneOnItsPage() async throws {
        let made = try await madeParis()
        let w = made.world, paris = made.trip
        let after = try #require(try await w.pipeline.rematch())
        let inventory = try await w.library.currentInventory()
        let records = try await w.store.managedAlbums()
        let album = try #require(records.first { $0.sourceID == paris.id && $0.createdByAlbumist })
        // The cause: still among the suggestions with the same photos (the page's `isCurrent`
        // found it), matched as complete to the album Albumist just made ...
        #expect(after.proposals.contains { $0.id == paris.id && $0.assetIDs == paris.assetIDs })
        #expect(after.matches[paris.id]?.status == .alreadyComplete)
        #expect(after.matches[paris.id]?.best?.albumID == album.albumID)
        // ... so the page read it as an album of the user's that holds everything: "Schon in
        // Fotos", "Schon in deinem Album", and its main button "Album so lassen" (`.alreadyIn`).
        let shown = card(paris, after, inventory)
        #expect(shown.outcome == .alreadyIn(album: album.albumID, title: inventory[album.albumID]?.title ?? "-"))
        #expect(ProposalDetailText(card: shown, days: []).pill == "Schon in Fotos")
        // Albumist made it: nothing is left to do, the page asks nothing.
        #expect(shown.outcome.isMade(for: paris.id, records: records))
    }

    @Test func stillDoneAfterTheNextAnalysis() async throws {
        let made = try await madeParis()
        let w = made.world, paris = made.trip
        // The next analysis, or the app opened again: everything is read from the store.
        _ = try await w.pipeline.run()
        let after = try #require(try await w.pipeline.latestProposals())
        let shown = card(paris, after, try await w.library.currentInventory())
        #expect(shown.outcome.isMade(for: paris.id, records: try await w.store.managedAlbums()))
    }

    @Test func undoneItIsOpenAgain() async throws {
        let made = try await madeParis()
        let w = made.world, paris = made.trip
        let undo = lifecycle.confirmed(UndoPlanner().undoPlan(for: made.plan, current: try await w.library.currentInventory()))
        let undone = try await ChangeExecutor(library: w.library, store: InMemoryPlanStore()).execute(undo)
        #expect(undone.status == .completed)
        let inventory = try await w.library.currentInventory()
        let records = ManagedAlbumTracker().record(undone, into: try await w.store.managedAlbums(), inventory: inventory)
        try await w.store.saveManagedAlbums(records)
        try await w.store.saveInventory(inventory)
        let after = try #require(try await w.pipeline.rematch())
        let shown = card(paris, after, inventory)
        #expect(!shown.outcome.isMade(for: paris.id, records: records))
        #expect(shown.action == .create)
    }

    @Test func anAlbumAlbumistExtendedIsDoneToo() async throws {
        let w = try await lifecycle.world()
        _ = try await w.pipeline.run()
        let first = try #require(try await w.pipeline.latestProposals())
        // "Sommer in Rom" holds part of the trip: "Ergänzen …", through the preview.
        let rome = try #require(first.proposals.first { $0.kind == .trip && $0.assetIDs == Set(w.rome) })
        #expect(!card(rome, first, w.initial).outcome.isMade(for: rome.id, records: []))
        try await run([ConfirmedProposal(proposal: rome, decision: .extendExisting("sommer-rom"))], in: w)
        let after = try #require(try await w.pipeline.rematch())
        let shown = card(rome, after, try await w.library.currentInventory())
        #expect(shown.outcome == .alreadyIn(album: "sommer-rom", title: "Sommer in Rom"))
        #expect(shown.outcome.isMade(for: rome.id, records: try await w.store.managedAlbums()))
    }

    // MARK: What is not made

    static func record(_ album: CollectionID, for source: AlbumistID, others: Set<AlbumistID> = []) -> ManagedAlbumState {
        var state = ManagedAlbumState(albumID: album, sourceID: source, lastKnownTitle: "Album", lastKnownParentID: nil,
                                      lastKnownMembers: [], addedByAlbumist: [], createdByAlbumist: true)
        state.otherSourceIDs = others
        return state
    }

    @Test func theUsersOwnCompleteAlbumStillAsks() {
        let trip = AlbumistID(), other = AlbumistID()
        let complete = ProposalOutcome.alreadyIn(album: "own", title: "Italien")
        // The user's album held every photo before: "Album so lassen" is the user's choice.
        #expect(!complete.isMade(for: trip, records: []))
        // Albumist made it for another suggestion: not this one's.
        #expect(!complete.isMade(for: trip, records: [Self.record("own", for: other)]))
        // Two suggestions in one album: done for both.
        #expect(complete.isMade(for: trip, records: [Self.record("own", for: other, others: [trip])]))
    }

    @Test func aMadeAlbumThatLacksPhotosStillAsks() {
        let trip = AlbumistID()
        let records = [Self.record("made", for: trip)]
        // New photos of the trip, or a run with gaps: "12 Fotos ergänzen" is left to do.
        #expect(!ProposalOutcome.addsTo(album: "made", title: "Paris", newPhotos: 12).isMade(for: trip, records: records))
        #expect(!ProposalOutcome.newAlbum(title: "Paris", folderPath: []).isMade(for: trip, records: records))
    }
}

/// The page of a made suggestion in the app (BEFUNDE Z236): it is not current, so it says "schon erledigt" (a trip's page
/// has "Album ansehen" instead: `aTripsPageOpensItsAlbum`) and its two buttons, "Auswählen" and taking photos out wait, as
/// for a suggestion that went meanwhile, and so does "Anpassen"; "passt nicht" and "Stattdessen … ergänzen" go. The app compiles
/// only on the Mac: its code is read here.
@Suite("Made suggestion, its page (source)")
struct MadeSuggestionPageSourceTests {
    static func squeezed(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    static func page() throws -> String {
        AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
    }

    @Test func aMadeSuggestionIsNotCurrentOnItsPage() throws {
        let code = try Self.page()
        let current = try #require(AppSource.body(of: ["struct ProposalDetailView", "private var isCurrent"], in: code))
        #expect(Self.squeezed(current).contains("&&!model.isMade(proposal)"), "\(current)")
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+ProposalCard.swift"), keepStrings: true)
        let made = Self.squeezed(try #require(AppSource.body(of: "func isMade(_ proposal: AlbumProposal)", in: model)))
        // The albums Albumist made or extended for this suggestion, then the card as its page shows it.
        #expect(made.contains("letrecords=managedAlbums.filter{$0.sourceID==proposal.id||$0.otherSourceIDs.contains(proposal.id)}"))
        #expect(made.hasSuffix("returnproposalCard(for:proposal).outcome.isMade(for:proposal.id,records:records)}"))
    }

    @Test func aPageThatIsNotCurrentSaysSoAndAsksNothing() throws {
        let code = try #require(AppSource.body(of: ["struct ProposalDetailView"], in: try Self.page()))
        let page = Self.squeezed(code)
        #expect(page.contains("if!isCurrent&&!left&&!(isTrip&&model.isMade(proposal)){Label(\"DieserVorschlagistschonerledigtodernichtmehraktuell.\""))
        let notNow = Self.squeezed(try #require(AppSource.body(of: "private func notNowButton(", in: code)))
        #expect(notNow.contains(".disabled(busy||!isCurrent)"))
        let primary = Self.squeezed(try #require(AppSource.body(of: "private func primaryButton(", in: code)))
        #expect(primary.contains(".disabled(busy||model.quickCreating!=nil||!canAct(card)||!isCurrent)"))
        // Nor are there ways to another album: a made suggestion's album is its own, "passt nicht" or "Anpassen" would
        // lead to a second album with the same photos. The two buttons in the album's card go: greyed for good, they read
        // as dead ones (BEFUNDE Z235, Fuchs' iPhone 16.12.2026).
        let card = Self.squeezed(try #require(AppSource.body(of: "private var matchContent", in: code)))
        #expect(card.contains("ifisCurrent,letalbum=albumLeftAlone(match){Button{showAdjust=true}"), "\(card)")
        #expect(card.contains("ifisCurrent,letbest=match.best,best.isEditable,"), "\(card)")
        #expect(card.components(separatedBy: "Button{").count == 3, "a third button in the album's card: does it wait on a made suggestion?")
        #expect(!card.contains("!isCurrent"), "\(card)")
        #expect(page.contains(".disabled(busy||!isCurrent).accessibilityIdentifier(\"proposal.adjust\")"))
    }

    /// A trip stays on the start page when it is an album (Entwurf A, E30-100), so its page is still a trip to look at: no
    /// "schon erledigt", its album's button opens the album and asks nothing ("Album so lassen" before); every other button
    /// waits as above, "Nicht jetzt" in its menu too.
    @Test func aTripsPageOpensItsAlbum() throws {
        let code = try Self.page()
        let album = Self.squeezed(try #require(AppSource.body(of: "private func tripAlbum(", in: code)))
        #expect(album.hasPrefix("{ifcase.alreadyIn(letalbum,_)=card.outcome{letlook=Text(\"Albumansehen\")"), "\(album)")
        #expect(album.contains("state:nil){Navigator.push(.album(album),on:navigator)}"), "\(album)")
        #expect(album.contains("enabled:!(busy||model.quickCreating!=nil||!canAct(card)||!isCurrent)"), "\(album)")
        #expect(Self.squeezed(code).contains(".disabled(busy||!isCurrent).accessibilityIdentifier(\"proposal.more.notNow\")"))
    }
}
