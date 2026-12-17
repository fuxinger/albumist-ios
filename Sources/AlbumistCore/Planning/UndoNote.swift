import Foundation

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
        /// Whether the last finger lifted on one of the notes (its "Rückgängig" or its text).
        public var liftedOnNote: Bool

        public init(shownAtDown: Set<ID>, moved: Double = 0, liftedOnNote: Bool = false) {
            self.shownAtDown = shownAtDown
            self.moved = moved
            self.liftedOnNote = liftedOnNote
        }

        /// Whether the touch was a tap: it lifted where it came down (a long press counts, it opens something too).
        public var isTap: Bool { moved <= UndoNote.tapSlop }
    }

    /// The notes a touch takes away: every note that was on the screen when the finger came down, once the touch was a
    /// tap that did not lift on a note. A note that came during the touch (the one the tap itself brought, such as
    /// "angelegt" after "Anlegen") stays: the tap that brought it is not "the next tap". A tap on a note keeps every note;
    /// its "Rückgängig" ends its own note.
    public static func gone<ID: Hashable & Sendable>(after touch: Touch<ID>) -> Set<ID> {
        guard touch.isTap, !touch.liftedOnNote else { return [] }
        return touch.shownAtDown
    }
}
