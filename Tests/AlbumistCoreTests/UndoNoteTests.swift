import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import AlbumistCore

/// The notes with "Rückgängig" stay until the next tap elsewhere (A159 point 20, Fuchs 17.12.2026, E30-90: „„Rückgängig“
/// bleibt sichtbar bis zum nächsten Tipp“): which touch takes which note away (`UndoNote.gone`). Before, a note went by
/// itself after 8 s (20 s with VoiceOver), and afterwards the way back was hidden (A159 point 7).
@Suite("Undo notes")
struct UndoNoteTests {
    typealias Touch = UndoNote.Touch<String>

    @Test func aTapElsewhereTakesAwayEveryNoteShownWhenItBegan() {
        let touch = Touch(shownAtDown: ["quickCreate:a", "ignore:b"], moved: 2)
        #expect(UndoNote.gone(after: touch) == ["quickCreate:a", "ignore:b"])
    }

    /// "Anlegen" brings its note during its own tap: that tap is not "the next tap". A second "Anlegen" ends the first
    /// note only (the model keeps a note whose key the touch did not see at its finger down).
    @Test func theTapThatBringsANoteKeepsIt() {
        #expect(UndoNote.gone(after: Touch(shownAtDown: [])).isEmpty)
        #expect(UndoNote.gone(after: Touch(shownAtDown: ["quickCreate:first"])) == ["quickCreate:first"])
    }

    /// Scrolling the list to look at what changed keeps the note; a finger at rest moves a few points and still taps.
    @Test func aScrollOrADragIsNoTap() {
        #expect(UndoNote.gone(after: Touch(shownAtDown: ["change:x"], moved: UndoNote.tapSlop + 0.5)).isEmpty)
        #expect(UndoNote.gone(after: Touch(shownAtDown: ["change:x"], moved: 240)).isEmpty)
        #expect(UndoNote.gone(after: Touch(shownAtDown: ["change:x"], moved: UndoNote.tapSlop)) == ["change:x"])
    }

    /// A tap on a note (its words or its "Rückgängig") keeps every note: "Rückgängig" ends its own.
    @Test func aTapOnANoteKeepsEveryNote() {
        #expect(UndoNote.gone(after: Touch(shownAtDown: ["quickCreate:a", "change:x"], liftedOnNote: true)).isEmpty)
    }

    /// A long press opens something (a menu): the note was there long enough, it goes like after a tap.
    @Test func aLongPressCountsAsATap() {
        #expect(UndoNote.gone(after: Touch(shownAtDown: ["ignore:b"], moved: 0)) == ["ignore:b"])
    }

    /// A finger that came down on "Rückgängig" and lifted a little beside the note still taps the button: the note must
    /// stay until its button ran (second review of A159 D1, B-M2: only the lift counted, and the note went first).
    @Test func aTapThatCameDownOnANoteKeepsEveryNote() {
        #expect(UndoNote.gone(after: Touch(shownAtDown: ["change:x"], moved: 6, downOnNote: true)).isEmpty)
        #expect(UndoNote.gone(after: Touch(shownAtDown: ["change:x"], moved: 6, downOnNote: false)) == ["change:x"])
    }

    /// The same note on several screens at once (a tab and the photo viewer, a sheet's stack): each copy keeps its own
    /// frame, so the copy that goes takes only its own along (second review of A159 D1, S1: one frame per kind of note,
    /// and a sheet that went took the viewer's frame along; "Rückgängig" there then did nothing).
    @Test func eachCopyOfANoteKeepsItsOwnFrame() {
        var frames = UndoNote.Frames<String>()
        frames.set(CGRect(x: 16, y: 700, width: 360, height: 56), for: "viewer")
        frames.set(CGRect(x: 16, y: 600, width: 360, height: 56), for: "sheet")
        frames.set(nil, for: "sheet")
        #expect(frames.contains(CGPoint(x: 300, y: 720)), "the viewer's copy lost its frame when the sheet's went")
        #expect(!frames.contains(CGPoint(x: 300, y: 620)))
        // A copy that moves (the keyboard, a bar) replaces only its own frame.
        frames.set(CGRect(x: 16, y: 650, width: 360, height: 56), for: "tab")
        frames.set(CGRect(x: 16, y: 400, width: 360, height: 56), for: "tab")
        #expect(frames.contains(CGPoint(x: 300, y: 720)) && frames.contains(CGPoint(x: 300, y: 420)))
        #expect(!frames.contains(CGPoint(x: 300, y: 670)))
        frames.set(nil, for: "viewer")
        frames.set(nil, for: "tab")
        #expect(!frames.contains(CGPoint(x: 300, y: 720)))
    }

    /// "Rückgängig" after "Nicht jetzt" starts an analysis only where one may have set the suggestion aside: one that ran
    /// at the tap or started after it, also while its list is not shown yet (Fable review of A159 D1, K7), one running
    /// now, or a suggestion no longer listed. Otherwise it is still in the list, and nothing needs to run.
    @Test func undoAfterNichtJetztRunsWhereAnAnalysisMayHaveSetItAside() {
        let idle = UndoNote.NotNowRuns(started: 4, running: false)
        #expect(!idle.runNeeded(started: 4, running: false, listed: true), "no analysis since the tap")
        #expect(idle.runNeeded(started: 5, running: false, listed: true), "one started and ended, its list not shown yet")
        #expect(idle.runNeeded(started: 5, running: true, listed: true), "one runs now")
        #expect(idle.runNeeded(started: 4, running: false, listed: false), "gone from the list")
        let atTheTap = UndoNote.NotNowRuns(started: 4, running: true)
        #expect(atTheTap.runNeeded(started: 4, running: false, listed: true), "the run at the tap ended, its list not shown yet")
        #expect(atTheTap.runNeeded(started: 4, running: true, listed: true))
    }
}

/// "Anlegen" only where it makes the album at once (A159 point 20): on a stack without the note after "Anlegen" (a sheet's
/// own), a card that would create says "Ansehen …" and opens its suggestion first.
@Suite("Card word on a stack")
struct ProposalCardStackTests {
    @Test func aCardThatWouldCreateSaysAnsehenWhereItCannotCreateAtOnce() {
        let card = ProposalCardTextTests.card(ProposalCardTextTests.trip())
        #expect(card.action == .create)
        #expect(card.onStack(createsAtOnce: true).action == .create)
        let sheet = card.onStack(createsAtOnce: false)
        #expect(sheet.action == .look)
        // Only the word changes: the album, its count and what VoiceOver reads of the card stay.
        #expect(sheet.title == card.title && sheet.subtitle == card.subtitle && sheet.outcome == card.outcome)
        #expect(sheet.accessibilityLabel == card.accessibilityLabel)
    }

    @Test func everyOtherWordStaysOnEveryStack() {
        let personal = ProposalCardTextTests.card(ProposalCardTextTests.trip(sensitive: true))
        #expect(personal.action == .look)
        #expect(personal.onStack(createsAtOnce: false).action == .look)
        let empty = ProposalCardTextTests.card(ProposalCardTextTests.trip(2), removed: ["k0", "k1"])
        #expect(empty.onStack(createsAtOnce: false).action == empty.action)
    }
}
