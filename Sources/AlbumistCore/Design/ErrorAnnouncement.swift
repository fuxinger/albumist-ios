import Foundation

/// When VoiceOver hears an error (senior review 4, V-04; second check by Fable, round 1, M2): once
/// for each time the error happened, and only on a screen that shows it. Not each time a screen
/// with an old error opens again (the purchase sheet, Settings, the card of an interrupted plan),
/// and not never because the same words came again (a second "Kauf wiederherstellen" that finds
/// nothing). Each time an error is set counts one event (`Purchases.errorEvents`,
/// `AppModel.executionFailures`); every screen that shows that source asks here and records what
/// it said, so two screens never say the same event twice.
public enum ErrorAnnouncement {
    /// Whether a screen says the error now: it is on screen, and this event of the source has not
    /// been said (`lastSaid`: the source's event said last, by any screen; nil: none yet). Event 0
    /// is "nothing happened since launch".
    public static func says(event: Int, lastSaid: Int?, onScreen: Bool) -> Bool {
        onScreen && event > 0 && event != lastSaid
    }

    /// The next count of a source's events after its error was set to `new`: one more for each
    /// error set, the same words again too (a second "Kauf wiederherstellen" that finds nothing);
    /// none for clearing. For a property that holds only the error (`Purchases.lastError`).
    public static func afterSet(_ count: Int, new: String?) -> Int {
        new == nil ? count : count &+ 1
    }

    /// The next count after a state that holds the error among other things changed (`old` →
    /// `new`, `AppModel.execution`): one more only when another error came, not when the rest of
    /// the state changed around the same error.
    public static func afterChange(_ count: Int, old: String?, new: String?) -> Int {
        guard let new, new != old else { return count }
        return count &+ 1
    }
}
