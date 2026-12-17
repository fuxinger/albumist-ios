import Foundation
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
        /// "Nicht jetzt": the suggestion's decision before it (nil: none).
        case notNow(AlbumProposal, before: ProposalDecision?)
        /// "Namen vorschlagen": the name before it ("" for none: the suggestion's own).
        case name(AlbumProposal, before: String)
        /// "Keine Reise, hier bin ich öfter": the place's answer, taken back as "Als Reisen zeigen" in "Dein Zuhause" does.
        case notATrip(PlaceAnswer)
        /// "Aus Vorschlag entfernen": the photos go back into the suggestion.
        case takenOut(Set<AssetID>, from: AlbumProposal)
    }

    let id = UUID()
    let text: String
    let symbol: String
    let undo: Undo
}

extension AppModel {
    /// The notes with "Rückgängig" on the screen now, as `NextTapRecognizer` keeps them at a finger down: the banner after
    /// "Anlegen" (not while it is taken back), the note after "Ignorieren", the note after another choice.
    var undoNotesShown: Set<String> {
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
        let before = decisions[proposal.id]
        setDecision(.reject, for: proposal)
        let title = userTitles[proposal.id] ?? proposal.title
        changeNote = ChangeNote(text: String(localized: "„\(title)“ liegt jetzt unter „Nicht jetzt“"), symbol: "clock",
                                undo: .notNow(proposal, before: before))
        if says { announce(changeNote) }
    }

    /// "Namen vorschlagen" gave the suggestion `title`: the note names it, and "Rückgängig" gives back the name before.
    func suggestedName(_ title: String, for proposal: AlbumProposal) {
        let before = userTitles[proposal.id] ?? ""
        setUserTitle(title, for: proposal)
        changeNote = ChangeNote(text: String(localized: "Neuer Name: „\(title)“"), symbol: "apple.intelligence",
                                undo: .name(proposal, before: before))
        announce(changeNote)
    }

    /// "Keine Reise, hier bin ich öfter" for the place of `proposal`: stored as before (`answerRecurringPlace`), then the
    /// note that says the place is a frequent place now, with "Rückgängig" (A159 point 13: before, the way back was only in
    /// "Dein Zuhause › Andere Orte", which a sentence named). False: not stored.
    func notATrip(_ proposal: AlbumProposal) async -> Bool {
        guard await answerRecurringPlace(true, for: proposal) else { return false }
        // The answer just given: the newest "Ja" (an earlier answer for the place keeps its id, `answering`).
        guard let answer = recurringPlaces.oftenHere.max(by: { $0.answeredAt < $1.answeredAt }) else { return true }
        let text = answer.name.map { String(localized: "„\($0)“ ist jetzt ein häufiger Ort") }
            ?? String(localized: "Jetzt ein häufiger Ort")
        changeNote = ChangeNote(text: text, symbol: "mappin.and.ellipse", undo: .notATrip(answer))
        announce(changeNote)
        return true
    }

    /// "Aus Vorschlag entfernen": the photos leave the suggestion (they stay in the library and in other suggestions), not
    /// red and without a question, with the note that puts them back in (A159 point 7).
    func takeOut(_ assets: Set<AssetID>, of proposal: AlbumProposal) async {
        guard !assets.isEmpty else { return }
        await removeFromProposal(assets, proposal: proposal)
        let title = userTitles[proposal.id] ?? proposal.title
        let count = assets.count
        let text = String(localized: "\(count) \(count.formatted()) Fotos aus „\(title)“ entfernt")
        changeNote = ChangeNote(text: text, symbol: "minus.circle", undo: .takenOut(assets, from: proposal))
        announce(changeNote)
    }

    /// "Rückgängig" in the note: exactly the choice it names, taken back. Once.
    func undoChangeNote() async {
        let state = ChangeNoteState.shared
        guard let note = changeNote, !state.undoing else { return }
        state.undoing = true
        defer { state.undoing = false }
        switch note.undo {
        case .notNow(let proposal, let before):
            await reopenAfterNotNow(proposal, before: before)
        case .name(let proposal, let before):
            setUserTitle(before, for: proposal)
        case .notATrip(let answer):
            // As "Als Reisen zeigen" in "Dein Zuhause": the stays there are trips again; it says why when it cannot now.
            guard await withdrawRecurringPlace(answer) else { return }
        case .takenOut(let assets, let proposal):
            await putBack(assets, into: proposal)
        }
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
}
