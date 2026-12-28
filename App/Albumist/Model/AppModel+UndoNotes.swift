import Foundation
import Observation
import AlbumistCore
#if canImport(UIKit)
import UIKit
#endif

/// The note with "Rückgängig" after a choice that changes no photo (A159 points 7, 13 and 15, Fuchs 17.12.2026, E30-90:
/// „nach „Nicht jetzt“, „Ignorieren“, „Namen vorschlagen“ kurze Meldung mit „Widerrufen““; one word, "Rückgängig", point
/// 7). Before, these taps showed nothing of where the suggestion, the name or the place went (Fuchs 17.12.2026, A160 F6:
/// „Unklar auch was passiert wenn ich auf nicht jezt klicke“). It says what happened in a few words, with the action's
/// symbol, and takes back exactly that choice; it stays until the next tap elsewhere (`UndoNote`).
struct ChangeNote: Identifiable, Equatable {
    enum Undo: Equatable {
        /// "Nicht jetzt": the suggestion's decision before it as stored (nil: none), and which analyses may set it aside.
        case notNow(AlbumProposal, before: ProposalDecision?, runs: UndoNote.NotNowRuns)
        /// "Namen vorschlagen": the name before it ("" for none: the suggestion's own) and the name it gave, as stored.
        case name(AlbumProposal, before: String, given: String?)
        /// "Keine Reise, hier bin ich öfter": the answer it gave and the place's answer before it (nil: none).
        case notATrip(PlaceAnswer, before: PlaceAnswer?)
        /// "Aus Vorschlag entfernen": the photos go back into the suggestion.
        case takenOut(Set<AssetID>, from: AlbumProposal)
        /// „Stimmt“ in the self-check: the answers it gave.
        case confirmed(SelfCheckSummary.Confirmed)
    }

    let id = UUID()
    let text: String
    let symbol: String
    private(set) var undo: Undo
    /// The IDs its suggestion had when the choice was made and since, until its place got the name of its town (`goOn`).
    private(set) var earlier: Set<AlbumistID> = []

    init(text: String, symbol: String, undo: Undo) { (self.text, self.symbol, self.undo) = (text, symbol, undo) }

    /// The suggestion it is about is `now`, with the name of its town (Z508): "Rückgängig" takes the choice back of that one.
    mutating func goOn(_ place: RenamedPlace, as now: AlbumProposal) {
        switch undo {
        case .notNow(let proposal, let before, let runs) where proposal.id == place.before: undo = .notNow(now, before: before, runs: runs)
        case .name(let proposal, let before, let given) where proposal.id == place.before: undo = .name(now, before: before, given: given)
        case .takenOut(let assets, let proposal) where proposal.id == place.before: undo = .takenOut(assets, from: now)
        default: return
        }
        earlier.insert(place.before)
    }
}

extension AppModel {
    /// The notes with "Rückgängig" on the screen now, as `NextTapRecognizer` keeps them at a finger down: the banner after
    /// "Anlegen" (not while it is taken back), the note after "Ignorieren", the note after another choice. None while the
    /// app's alert shows: its "OK", after a "Rückgängig" that could not run, is no tap elsewhere, and the note stays for
    /// another try (second review of A159 D1, M4).
    var undoNotesShown: Set<String> {
        guard message == nil else { return [] }
        var shown: Set<String> = []
        if let banner = quickCreateBanner, banner.canUndo { shown.insert("quickCreate:" + banner.id.rawValue) }
        if let ignored = lastIgnored { shown.insert("ignore:" + ignored.id.uuidString) }
        if let note = changeNote, !changeNoteUndoing { shown.insert("change:" + note.id.uuidString) }
        return shown
    }

    /// The next tap elsewhere ends these notes (`UndoNote.gone`); what they offered stays done, and the history and the
    /// lists keep the way back.
    func undoNotesGone(_ gone: Set<String>) {
        guard !gone.isEmpty else { return }
        if let banner = quickCreateBanner, gone.contains("quickCreate:" + banner.id.rawValue) { quickCreateBannerGone(banner.id) }
        if let ignored = lastIgnored, gone.contains("ignore:" + ignored.id.uuidString) { lastIgnored = nil }
        if let note = changeNote, gone.contains("change:" + note.id.uuidString), !changeNoteUndoing { changeNote = nil }
    }

    /// Another tab was chosen: no note follows to it. With VoiceOver a tab is chosen without a touch, which
    /// `NextTapRecognizer` never sees.
    func undoNotesLeft() {
        if let banner = quickCreateBanner { quickCreateBannerGone(banner.id) }
        lastIgnored = nil
        if !changeNoteUndoing { changeNote = nil }
    }

    /// Whether the note's "Rückgängig" is running (it waits, and no tap ends the note meanwhile).
    var changeNoteUndoing: Bool { ChangeNoteState.shared.undoing }

    // MARK: The choices

    /// "Nicht jetzt" on a suggestion: set aside (it waits at the end of "Alle Vorschläge" under "Nicht jetzt"), with the
    /// note that says so. Everywhere the same: the card's menu, the suggestion's page, its menu. `says`: VoiceOver hears
    /// the note (the card's menu says it in its own words instead, `SuggestionMenuItems.setAside`).
    func notNow(_ proposal: AlbumProposal, says: Bool = true) {
        let before = storedDecision(of: proposal)
        let runs = UndoNote.NotNowRuns(started: analysisGeneration, running: analysis.isRunning)
        setDecision(.reject, for: proposal)
        let title = name(of: proposal)
        changeNote = ChangeNote(text: String(localized: "„\(title)“ liegt jetzt unter „Nicht jetzt“"), symbol: "clock",
                                undo: .notNow(proposal, before: before, runs: runs))
        if says { announce(changeNote) }
    }

    /// "Namen vorschlagen" gave the suggestion `title`: the note names it, and "Rückgängig" gives back the name before.
    func suggestedName(_ title: String, for proposal: AlbumProposal) {
        var before = userTitles[proposal.id] ?? ""
        // A name kept with the choice ("Anpassen") goes before this one: it steps back, or the note would say a name that no view and no
        // album gets (second check of A229, K4). "Rückgängig" gives it back.
        if case .createNew(let own?, let path) = storedDecision(of: proposal) {
            before = own
            setDecision(.createNew(title: nil, folderPath: path), for: proposal)
        }
        setUserTitle(title, for: proposal)
        changeNote = ChangeNote(text: String(localized: "Neuer Name: „\(title)“"), symbol: "apple.intelligence",
                                undo: .name(proposal, before: before, given: userTitles[proposal.id]))
        announce(changeNote)
    }

    /// "Keine Reise, hier bin ich öfter" for the place of `proposal`: stored as before (`answerRecurringPlace`), then the
    /// note that says the place is a frequent place now, with "Rückgängig" (A159 point 13: before, the way back was only in
    /// "Dein Zuhause › Andere Orte", which a sentence named). False: not stored. `question` and `named`: the card's question
    /// about another destination of the trip and its place's name (Z266), passed on to `answerRecurringPlace`.
    func notATrip(_ proposal: AlbumProposal, about question: RecurringPlaceCandidate? = nil, named: String? = nil) async -> Bool {
        let before = recurringPlaces
        let answered = await answerRecurringPlace(true, for: proposal, about: question, named: named)
        // The answer this tap gave, found by what changed: an earlier answer for the place keeps its id (`answering`), and
        // a clock set back cannot make another place's answer the newest (second review of A159 D1, K2). Stored but the
        // suggestions not made again (`changeHome` false): the answer stands, and so does its way back (Fable review of
        // A159 D1, K9).
        guard let given = recurringPlaces.places.first(where: { $0.oftenHere && !before.places.contains($0) }) else { return answered }
        let text = given.name.map { String(localized: "„\($0)“ ist jetzt ein häufiger Ort") }
            ?? String(localized: "Jetzt ein häufiger Ort")
        changeNote = ChangeNote(text: text, symbol: "mappin.and.ellipse",
                                undo: .notATrip(given, before: before.places.first { $0.id == given.id }))
        announce(changeNote)
        return answered
    }

    /// "Aus Vorschlag entfernen": the photos leave the suggestion (they stay in the library and in other suggestions), not
    /// red and without a question, with the note that puts them back in (A159 point 7).
    func takeOut(_ assets: Set<AssetID>, of proposal: AlbumProposal) async {
        // Not stored: nothing changed, no note (the app says why).
        guard !assets.isEmpty, await removeFromProposal(assets, proposal: proposal) else { return }
        let title = name(of: proposal)
        let count = assets.count
        let text = String(localized: "\(count) \(count.formatted()) Fotos aus „\(title)“ entfernt")
        changeNote = ChangeNote(text: text, symbol: "minus.circle", undo: .takenOut(assets, from: proposal))
        announce(changeNote)
    }

    /// Shows `note` and lets VoiceOver say it.
    func show(_ note: ChangeNote) {
        changeNote = note
        announce(note)
    }

    /// "Rückgängig" in the note: exactly the choice it names, taken back, once. `note` is the note its button showed, so the
    /// tap undoes it even when that same tap ended the note (second review of A159 D1, S1: it read the note from the model
    /// afterwards, found none, and did nothing). What changed since stays: a name given by hand, an answer changed in
    /// "Dein Zuhause", a suggestion chosen. When it cannot run, the note stays for another try and the app says why.
    func undoChangeNote(_ note: ChangeNote) async {
        let state = ChangeNoteState.shared
        guard !state.undoing, state.undone != note.id else { return }
        state.undoing = true
        defer { state.undoing = false }
        let done: Bool
        // As it is now: its suggestion may have got another name since the button was drawn.
        let current = changeNote?.id == note.id ? changeNote ?? note : note
        switch current.undo {
        case .notNow(let proposal, let before, let runs):
            done = await reopenAfterNotNow(proposal, before: before, runs: runs, earlier: current.earlier)
        case .name(let proposal, let before, let given):
            if userTitles[proposal.id] == given { setUserTitle(before, for: proposal) }
            done = true
        case .notATrip(let given, let before):
            done = await restoreRecurringPlace(given, to: before)
        case .takenOut(let assets, let proposal):
            done = await putBack(assets, into: proposal, earlier: current.earlier)
        case .confirmed(let given):
            done = await takeBackConfirmed(given)
        }
        guard done else { return }
        state.undone = note.id
        if changeNote?.id == note.id { changeNote = nil }
    }

    /// Said once by VoiceOver, as the note after "Anlegen" is.
    private func announce(_ note: ChangeNote?) {
        #if canImport(UIKit)
        if let note { UIAccessibility.post(notification: .announcement, argument: note.text) }
        #endif
    }
}

/// Whether the note's "Rückgängig" runs: kept apart from `AppModel.swift`, like `QuickCreateState`.
@MainActor @Observable
final class ChangeNoteState {
    static let shared = ChangeNoteState()
    var undoing = false
    /// The last note taken back: a second tap on a copy still on the screen does nothing.
    @ObservationIgnored var undone: UUID?
}
