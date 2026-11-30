import SwiftUI
import AlbumistCore

/// Says an error to VoiceOver once for each time it happened (senior review 4, V-04; Fable
/// round 1, M2), whichever screen shows it: the purchase sheet and Settings show the same
/// purchase error, the start page and the preview the same failure of a run. The rule is
/// `ErrorAnnouncement`; here is what each source said last.
@MainActor
enum ErrorAnnouncer {
    /// Where an error comes from, with its own count of events.
    enum Source: Hashable {
        /// `Purchases.lastError`, counted by `Purchases.errorEvents`.
        case purchases
        /// `AppModel.execution.failure`, counted by `AppModel.executionFailures`.
        case execution
    }

    private static var lastSaid: [Source: Int] = [:]

    /// Says `text` for `event` of `source`, with high priority (a focus that moves as the screen
    /// changes does not cut it off), when the rule lets it; and remembers it was said.
    static func say(_ text: String, event: Int, of source: Source, onScreen: Bool) {
        guard ErrorAnnouncement.says(event: event, lastSaid: lastSaid[source], onScreen: onScreen) else { return }
        lastSaid[source] = event
        var spoken = AttributedString(text)
        spoken.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(spoken).post()
    }
}
