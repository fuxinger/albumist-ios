import Foundation
#if canImport(CoreGraphics)
// `CGRect.contains` comes only with CoreGraphics' own module on Apple platforms; Foundation alone does not make it
// visible there (CI 50101441683, as in ScreenChecks).
import CoreGraphics
#endif

/// The notes with "Rückgängig" at the bottom of the screen right after a change that can be taken back: "„Rom, Mai 2024“
/// angelegt" (decision 7B), "12 Fotos ignoriert", "„Kyoto“ auf später gelegt" (A159 points 7, 13, 15 and 20, Fuchs
/// 17.12.2026, E30-90: „„Rückgängig“ bleibt sichtbar bis zum nächsten Tipp“). A note no longer goes by itself after a few
/// seconds: it stays until the next tap anywhere else, so the way back is there as long as the user still looks at what
/// the tap did. One word everywhere, "Rückgängig" (point 7: before, the notes said "Widerrufen", which laypeople read as
/// the word of contracts and purchases, while the history said "Rückgängig machen").
public enum UndoNote {
    /// How far a finger may move between down and up for its touch still to be a tap, in points: a drag or a scroll is no
    /// tap and keeps the note (a finger at rest moves a few points; Apple's own tap recognisers allow about ten).
    public static let tapSlop: Double = 10

    /// One touch of the screen, from the first finger down to the last finger up.
    public struct Touch<ID: Hashable & Sendable>: Sendable {
        /// The notes on the screen when the first finger came down.
        public var shownAtDown: Set<ID>
        /// The farthest any finger moved from where it came down, in points.
        public var moved: Double
        /// Whether the first finger came down on one of the notes (its "Rückgängig" or its text).
        public var downOnNote: Bool
        /// Whether the last finger lifted on one of the notes.
        public var liftedOnNote: Bool

        public init(shownAtDown: Set<ID>, moved: Double = 0, downOnNote: Bool = false, liftedOnNote: Bool = false) {
            self.shownAtDown = shownAtDown
            self.moved = moved
            self.downOnNote = downOnNote
            self.liftedOnNote = liftedOnNote
        }

        /// Whether the touch was on a note: it came down or lifted there. A button takes a tap that lifts a little beside
        /// it, so a finger that came down on "Rückgängig" and lifted just above the note still undoes; the note must not
        /// go before its button runs (second review of A159 D1, B-M2).
        public var onNote: Bool { downOnNote || liftedOnNote }

        /// Whether the touch was a tap: it lifted where it came down (a long press counts, it opens something too).
        public var isTap: Bool { moved <= UndoNote.tapSlop }
    }

    /// The notes a touch takes away: every note that was on the screen when the finger came down, once the touch was a
    /// tap that did not lift on a note. A note that came during the touch (the one the tap itself brought, such as
    /// "angelegt" after "Anlegen") stays: the tap that brought it is not "the next tap". A tap on a note keeps every note;
    /// its "Rückgängig" ends its own note.
    public static func gone<ID: Hashable & Sendable>(after touch: Touch<ID>) -> Set<ID> {
        guard touch.isTap, !touch.onNote else { return [] }
        return touch.shownAtDown
    }

    /// Where the notes are on the screen, one frame for each copy shown. The same note stands on several screens at once
    /// (every tab, the stack of a sheet, the photo viewer): a copy that goes takes only its own frame along, and a copy
    /// that moves replaces only its own, so a tap on any copy still on the screen counts as a tap on the note (second
    /// review of A159 D1, S1: one frame per kind of note let a sheet that went take the frame of the viewer's note
    /// along, and "Rückgängig" there then counted as a tap elsewhere and did nothing).
    public struct Frames<Copy: Hashable & Sendable>: Sendable {
        private var frames: [Copy: CGRect] = [:]

        public init() {}

        /// The copy's frame now; nil when it left the screen.
        public mutating func set(_ frame: CGRect?, for copy: Copy) {
            frames[copy] = frame
        }

        /// Whether `point` is on one of the copies.
        public func contains(_ point: CGPoint) -> Bool {
            frames.values.contains { $0.contains(point) }
        }
    }
}

extension UndoNote {
    /// "Rückgängig" after "Nicht jetzt" (A159 point 15): whether the suggestion needs an analysis to come back. An analysis
    /// that ran while "Nicht jetzt" was tapped, or started after it, may have read the stored rejection and left the
    /// suggestion out of its list, also while that list is not shown yet (Fable review of A159 D1, K7: an undo between the
    /// end of a run and its new list started none, and the suggestion stayed away until some later run).
    public struct NotNowRuns: Hashable, Sendable {
        /// The first analysis that may have read the rejection: the one running at the tap, or the next one.
        public let firstThatMayRead: Int

        /// `started`: the analyses started so far, the running one counted; `running`: whether one runs.
        public init(started: Int, running: Bool) {
            firstThatMayRead = running ? started : started + 1
        }

        /// Whether an analysis must run to show the suggestion again: one runs now, one that may have read the rejection
        /// started, or the suggestion is not in the list.
        public func runNeeded(started: Int, running: Bool, listed: Bool) -> Bool {
            running || started >= firstThatMayRead || !listed
        }
    }
}
