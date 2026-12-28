import Foundation
import Observation
import AlbumistCore
#if canImport(UIKit)
import UIKit
#endif

/// What "Anlegen" on a card did, for the card that asked.
enum QuickCreateOutcome: Equatable {
    /// The album is in Photos; the banner "„Name“ angelegt · Rückgängig" shows.
    case created
    /// The suggestion is looked at first (it adds to an album of the user's, needs a name, is
    /// personal, or its plan has something to point out): its page opens (`AppModel.route`).
    case needsLook
    /// The free albums are used up: the purchase sheet opens, the suggestion stays open.
    case needsPurchase
    /// Nothing ran (something else is busy, an interrupted plan comes first, full access is
    /// missing, the plan could not be made). Said in a message where the user can act.
    case notNow
    /// The run did not make the album; said in a message.
    case failed
}

/// "Anlegen" found the free albums used up: the purchase sheet, for the suggestion `id`. After
/// the purchase its album is made as tapped, from the suggestion as the analysis has it then:
/// the sheet keeps no copy of it, only what the card said it makes.
struct QuickCreatePurchase: Identifiable, Equatable {
    let id: AlbumistID
    var read: QuickCreateRead?
}

/// What the card said before the tap: the new album's name and the new folders. Nothing else is made without a look.
struct QuickCreateRead: Equatable {
    var said: String?
    var folders: [String]
}

/// What one-tap creating keeps between taps: the banner, the suggestion being made, the purchase
/// sheet it asked for, what "Nicht jetzt" had set aside. One per app, like the model; kept apart
/// from `AppModel.swift`.
@MainActor @Observable
final class QuickCreateState {
    static let shared = QuickCreateState()

    var banner: QuickCreateBanner?
    /// The suggestion being made right now: its card's button waits.
    var creating: AlbumistID?
    var purchase: QuickCreatePurchase?
    /// Made, or being made, from "Nicht jetzt" while its banner shows: the list keeps its card
    /// there, and "Rückgängig" sets it aside again.
    var setAside = QuickCreateSetAside()
}

/// "Anlegen" on a suggestion's card makes its album at once, then a banner "„Name“ angelegt ·
/// Rückgängig" (design decision 7B). It is the preview's own way, never a second one: the
/// suggestion's plan (`singlePlan`), the preview's run (`execute`: full access, one plan at a
/// time, the interrupted plan first, the free albums, the journal, the history), and for
/// "Rückgängig" the history's undo of exactly that plan (`undo`). Which suggestions and plans
/// may skip the preview is decided in the core (`QuickCreate`, tested on Linux); a card that
/// adds to an album of the user's goes through the preview (Punkt 5).
extension AppModel {
    /// The banner after "Anlegen", nil when none shows.
    var quickCreateBanner: QuickCreateBanner? { QuickCreateState.shared.banner }

    /// The suggestion whose album is being made right now.
    var quickCreating: AlbumistID? { QuickCreateState.shared.creating }

    /// Whether the list keeps the suggestion's card under "Nicht jetzt" although its decision
    /// says otherwise: made, or being made, from there while its banner shows
    /// (`QuickCreateSetAside`, review B of design wave 1).
    func quickCreateKeepsNotNow(_ id: AlbumistID) -> Bool {
        QuickCreateState.shared.setAside.contains(id)
    }

    /// The purchase sheet "Anlegen" asked for (the free albums are used up).
    var quickCreatePurchase: QuickCreatePurchase? {
        get { QuickCreateState.shared.purchase }
        set { QuickCreateState.shared.purchase = newValue }
    }

    /// "Anlegen" on a card: makes the suggestion's album now, with the banner to take it back.
    /// What it cannot make at once opens the suggestion's page, the purchase sheet or a message;
    /// it never does nothing without a word. `read`: what the card said, where the tap was before the purchase sheet.
    @discardableResult
    func createNow(_ proposal: AlbumProposal, read: QuickCreateRead? = nil) async -> QuickCreateOutcome {
        // Design W2 H7: current suggestion. Made from the suggestion as the analysis has it now,
        // found by its id, never from the copy a card or its long press's menu was drawn with;
        // one that went meanwhile makes nothing and says so (review C of design wave 2, H1).
        guard let proposal = currentSuggestion(proposal) else { return .notNow }
        let state = QuickCreateState.shared
        // One at a time: a second tap meanwhile is no second album.
        guard state.creating == nil else { return .notNow }
        // "Rückgängig" is finding out whether the album is deleted, or taking it back: it holds
        // the turn, and its banner, until it is done (review B of design wave 1).
        if let banner = state.banner, !banner.canUndo {
            message = .busy
            return .notNow
        }
        // Something else changes Photos or the suggestions right now: said, not dropped.
        guard !isExecutionClaimed, !execution.isRunning, !homeChangeRunning, !analysisResetting else {
            message = .busy
            return .notNow
        }
        // What the suggestion's page would make: the user's choice for it, else its
        // recommendation (with the name the user gave it). Set aside with "Nicht jetzt" is noted
        // before the pick takes the decision's place.
        let chosen = decision(for: proposal)
        let setAside = chosen == .reject
        let pick = chosen.isAccepted ? chosen : recommendedDecision(for: proposal)
        // A suggestion whose photos its card hides (every one a sensitive document) is looked
        // at first, as a sensitive one is: the user has not seen what would go into Photos.
        guard QuickCreate.mayCreateAtOnce(proposal, decision: pick, hidesPreview: previewHidden(for: proposal)) else {
            route = .suggestion(proposal.id)
            return .needsLook
        }
        // The new album's name as the user sees it now, before the plan reads the albums in Photos again, and the new folders its card
        // named beside it. After the purchase sheet: what was read before it (second check of A229, K2).
        let card = read ?? QuickCreateRead(
            said: ProposalOutcome(proposal: proposal, decision: pick, userTitle: userTitles[proposal.id], match: match(for: proposal),
                                  inventory: inventory, overrides: userOverrides).newAlbumName,
            folders: ProposalOutcome.newFolders(of: proposal, decision: pick, inventory: inventory, rootFolderTitle: settings.rootFolderTitle,
                                                knownFolders: knownFolders))
        state.creating = proposal.id
        state.setAside.begin(proposal, setAside: setAside)
        var created = false
        defer {
            state.creating = nil
            // Nothing made: the pick is given back (`endPreview`), and the decision says again
            // where its card is.
            if !created { state.setAside.notMade(proposal.id) }
        }
        // Selected for this plan only, as "Album anlegen" on its page does, and given back
        // afterwards whatever happened: never left selected without the user's choice. A made
        // suggestion has left the open list by then (`finalize`), and stays made.
        let selection = selectForPreview([(proposal, pick)])
        defer { endPreview(selection) }
        guard let made = await singlePlan(for: proposal) else {
            // Nothing to make (the album was deleted by the user before), or Photos could not
            // be read (said by `singlePlan`): its page says what there is.
            if message == nil { route = .suggestion(proposal.id) }
            return .notNow
        }
        // The free albums are decided on both counts and the purchase read, as before a plan's
        // run (audit 9.12.2026, N-01, KAUF-02).
        await Purchases.shared.ready()
        if let held = quickCreateHold(made, for: proposal, card: card) { return held }
        // A preview open on another tab keeps its own plan (`PlanReviewView`).
        await execute(made)
        let outcome = await finishQuickCreate(made, proposal: proposal, setAside: setAside)
        created = outcome == .created
        return outcome
    }

    /// What keeps the plan made from a card from running now, after it is shown or said: its
    /// page, a message or the purchase sheet. Nil when it runs. `card`: what it said before the tap.
    private func quickCreateHold(_ made: ChangePlan, for proposal: AlbumProposal, card: QuickCreateRead) -> QuickCreateOutcome? {
        guard QuickCreate.mayRunWithoutPreview(made, said: card.said, folders: card.folders) else {
            route = .suggestion(proposal.id)
            return .needsLook
        }
        // A plan that was cut off is settled first (plugin review K2), as in the preview.
        if PlanGate.refusal(for: made, interrupted: interruptedPlan) != nil {
            message = quickCreateInterruptedFirst
            return .notNow
        }
        // The free albums, counted per album (KAUF-03: adding to an album already counted costs
        // nothing): used up, the purchase sheet instead of the album; with the purchase still
        // not read, a message, never the sheet (KAUF-02). The suggestion stays open.
        switch Purchases.shared.decide(made.freeAlbums(applied: false)) {
        case .runs:
            return nil
        case .unlock:
            QuickCreateState.shared.purchase = QuickCreatePurchase(id: proposal.id, read: card)
            return .needsPurchase
        case .waitForPurchase:
            message = .purchaseNotRead
            return .notNow
        }
    }

    /// After the purchase the sheet asked for: the suggestion is made as tapped, in its state
    /// now. One the analysis no longer has (it made its suggestions anew meanwhile) is not made
    /// from what it was when "Anlegen" was tapped: said instead (review B of design wave 1).
    func continueQuickCreate(after purchase: QuickCreatePurchase) async {
        guard let current = proposals.first(where: { $0.id == purchase.id }) else {
            message = AppMessage(title: String(localized: "Der Vorschlag hat sich geändert"),
                                 text: String(localized: """
                                     Während des Kaufs hat Albumist die Vorschläge aktualisiert. Angelegt wurde nichts; \
                                     den neuen Stand siehst du auf der Seite „Reisen“.
                                     """))
            return
        }
        await createNow(current, read: purchase.read)
    }

    /// "Rückgängig" in the banner: takes back exactly the plan that made the album, through the
    /// history's undo (free album, suggestion and album records come back with it). It finds
    /// out first whether the album is deleted, so the banner can say that iOS asks once more
    /// (P3-07). Something left or refused is said, and the banner stays for another try.
    func undoQuickCreate() async {
        let state = QuickCreateState.shared
        guard let banner = state.banner, banner.canUndo else { return }
        guard !isExecutionClaimed, !execution.isRunning, !homeChangeRunning, !analysisResetting else {
            message = .busy
            return
        }
        state.banner?.phase = .checking
        let deletes = await undoDeletesCollections(banner.plan)
        // Gone meanwhile (no "Anlegen" replaces a banner while it is checked: `createNow` says
        // busy): said, never ended without a word.
        guard state.banner?.id == banner.id else {
            message = .busy
            return
        }
        state.banner?.phase = .undoing(deletesAlbum: deletes)
        let before = execution
        await undo(banner.plan)
        let undoRan = execution.planID != before.planID
        if undonePlans.contains(banner.plan.id) {
            // Made from "Nicht jetzt": set aside there again, as before "Anlegen", only by this undo. A plan taken back in
            // the history meanwhile keeps the choices made since (Fable review of A159 D1, K6).
            let setAside = state.setAside.undone(banner.proposalID)
            if undoRan, let setAside { setDecision(.reject, for: setAside) }
            if state.banner?.id == banner.id { state.banner = nil }
            #if canImport(UIKit)
            UIAccessibility.post(notification: .announcement, argument: String(localized: "„\(banner.title)“ rückgängig gemacht"))
            #endif
        } else {
            if message == nil { message = quickCreateUndoMessage(banner, undoRan: undoRan) }
            // It stays for another try until the next tap elsewhere (`UndoNote`).
            if state.banner?.id == banner.id { state.banner?.phase = .shown }
        }
        // The undo's result belongs to the banner, not to a preview opened later.
        if undoRan, !execution.isRunning { execution = ExecutionState() }
    }

    /// How the removal behind one album's undo ended (`undoAlbum`), and what is said about it. Done
    /// once nothing of Albumist's is left in the album: every step was done, or the album stays only
    /// for photos the user put there meanwhile (Z204), or its folder stays. Otherwise it does not count as taken back
    /// ("Nicht erlauben" in the iOS question).
    func albumUndoEnd(_ ended: ExecutionState, of removal: ChangePlan, album: ManagedAlbumState) -> AlbumUndoEnd {
        guard ended.planID == removal.id, let finished = ended.finished, finished.id == removal.id else {
            return albumUndoRefused(ended.planID == removal.id ? ended.failure : nil)
        }
        let receipt = PlanReceipt(plan: finished, inventory: inventory)
        // Its folder may stay without it, as something of the user's came into it meanwhile (Z644).
        let isGone = finished.steps.contains { step in
            if case .deleteCollection(album.albumID, _) = step.operation, case .succeeded = step.state { true } else { false }
        }
        let isDone = isGone || finished.status == .completed && receipt.isSettled
        if isDone && receipt.isComplete {
            #if canImport(UIKit)
            UIAccessibility.post(notification: .announcement, argument: String(localized: "„\(album.lastKnownTitle)“ rückgängig gemacht"))
            #endif
        } else {
            let why = StepProblemText.texts(receipt.problems + receipt.keptReasons)
            message = AppMessage(title: isDone ? String(localized: "Etwas bleibt in Fotos") : String(localized: "Nicht vollständig rückgängig gemacht"),
                                 text: why.isEmpty ? String(localized: "Was Albumist nicht rückgängig machen konnte, bleibt, wie es ist.")
                                                   : why.joined(separator: "\n"))
        }
        return isDone ? .done(sources: album.allSourceIDs) : .notDone
    }

    /// One album's undo did not run, or did not come to an end: why, unless it was said already.
    func albumUndoRefused(_ failure: String? = nil) -> AlbumUndoEnd {
        if message == nil { message = failure.map(AppMessage.failure) ?? .busy }
        return .notDone
    }

    /// What is said when "Rückgängig" did not take the album back: which steps failed, why it
    /// failed, or, when nothing ran, that another plan took the turn first.
    private func quickCreateUndoMessage(_ banner: QuickCreateBanner, undoRan: Bool) -> AppMessage {
        if undoRan, let finished = execution.finished, finished.reverts == banner.plan.id {
            let failed = PlanReceipt(plan: finished, inventory: inventory).failedSteps
            return AppMessage(title: String(localized: "Teilweise rückgängig gemacht"),
                              text: String(localized: """
                                  \(failed) Schritte konnten nicht ausgeführt werden. \
                                  Was Albumist nicht rückgängig machen konnte, bleibt, wie es ist.
                                  """))
        }
        if undoRan, let failure = execution.failure {
            return .failure(failure)
        }
        // Nothing ran: another plan took the turn first.
        return .busy
    }

    /// What follows the run of a plan made from a card: the banner, or why there is none.
    /// `setAside`: made from "Nicht jetzt".
    private func finishQuickCreate(_ made: ChangePlan, proposal: AlbumProposal, setAside: Bool) async -> QuickCreateOutcome {
        guard execution.planID == made.id else {
            // It did not start: full access missing (said by `execute`), or another plan took
            // the turn first.
            if message == nil { message = .busy }
            return .notNow
        }
        let ended = execution.finished
        let failure = execution.failure
        // The result belongs to the banner, not to a preview opened later or open elsewhere.
        if !execution.isRunning { execution = ExecutionState() }
        guard let finished = ended, finished.id == made.id else {
            message = .failure(failure ?? String(localized: "Das Album konnte nicht angelegt werden. Versuch es gleich noch einmal."))
            return .failed
        }
        switch QuickCreate.ending(of: finished) {
        case .notCreated:
            message = .failure(failure ?? String(localized: "Das Album konnte nicht angelegt werden. Versuch es gleich noch einmal."))
            return .failed
        case .createdWithGaps(let failed):
            message = AppMessage(title: String(localized: "Teilweise fertig"),
                                 text: String(localized: """
                                     \(failed) Schritte konnten nicht ausgeführt werden. \
                                     Die fehlenden Fotos schlägt Albumist bei der nächsten Analyse wieder vor.
                                     """))
        case .created:
            break
        }
        // Made from "Nicht jetzt": its stored rejection goes, as for a suggestion accepted there
        // (`setDecision`), and before the banner shows, so "Rückgängig", which sets it aside
        // again, never runs ahead of it.
        if setAside { await removeRejection(of: [proposal.id]) }
        if let banner = QuickCreateBanner(plan: finished, proposalID: proposal.id) {
            showQuickCreateBanner(banner)
        }
        return .created
    }

    private func showQuickCreateBanner(_ banner: QuickCreateBanner) {
        let state = QuickCreateState.shared
        state.banner = banner
        // The banner it replaces can no longer be taken back: that card follows its decision.
        state.setAside.bannerShown(for: banner.proposalID)
        #if canImport(UIKit)
        let made = String(localized: "„\(banner.title)“ angelegt")
        UIAccessibility.post(notification: .announcement,
                             argument: banner.newFolders.isEmpty ? made : "\(made). \(proposalWords.withNew(banner.newFolders))")
        #endif
    }

    /// The next tap elsewhere took the banner away (A159 point 20, `UndoNote`): the album stays, and so does the lifted
    /// rejection: its card follows its decision. Not while it is being taken back, and not a newer banner.
    func quickCreateBannerGone(_ id: AlbumistID) {
        let state = QuickCreateState.shared
        guard let banner = state.banner, banner.id == id, banner.canUndo else { return }
        state.banner = nil
        state.setAside.bannerGone(for: banner.proposalID)
    }

    /// Why "Anlegen" waits while a plan that was cut off is open, and where to settle it.
    private var quickCreateInterruptedFirst: AppMessage {
        interruptedPlan?.reverts != nil
            ? AppMessage(title: String(localized: "Erst das unterbrochene Rückgängigmachen abschließen"),
                         text: String(localized: """
                             Ein früheres Rückgängigmachen wurde unterbrochen. \
                             Entscheide auf der Seite „Reisen“, wie es weitergeht; danach kannst du dieses Album anlegen.
                             """))
            : AppMessage(title: String(localized: "Erst das unterbrochene Anlegen abschließen"),
                         text: String(localized: """
                             Ein früheres Anlegen wurde unterbrochen. \
                             Entscheide auf der Seite „Reisen“, wie es weitergeht; danach kannst du dieses Album anlegen.
                             """))
    }
}
