import Foundation
import UserNotifications
import AlbumistCore

/// Answers taps on Albumist's notifications: "Analyse fertig" and the reminders of trips (`TripReminderNotifications`). Set as the
/// notification center's delegate at launch (`AlbumistApp.init`), before iOS hands over the tap that opened the app.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationRouter()
    static let finishedIdentifier = "analysis.finished"
    static let finishedCategory = "analysis.finished"
    static let reviewAction = "analysis.review"

    /// The category with "Vorschläge prüfen", which opens the app (foreground), and the reminders'. All in one call: a second one would
    /// take the first ones' buttons away.
    static func register() {
        let center = UNUserNotificationCenter.current()
        let review = UNNotificationAction(identifier: reviewAction, title: String(localized: "Vorschläge prüfen"), options: [.foreground])
        let finished = UNNotificationCategory(identifier: finishedCategory, actions: [review], intentIdentifiers: [], options: [])
        center.setNotificationCategories([finished, TripReminderNotifications.notificationCategory])
        center.delegate = shared
    }

    /// The button and a tap on the notification itself both open the suggestions.
    ///
    /// With iOS's completion handler, called on the main thread. The `async` form ended on a thread of Swift's pool, where UIKit may end
    /// the app ("Call must be made on main thread", Z606).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content, action = response.actionIdentifier
        let target = content.categoryIdentifier == TripReminderNotifications.category ? TripReminderNotifications.target(of: content) : nil
        let opensSuggestions = content.categoryIdentifier == Self.finishedCategory
            && (action == Self.reviewAction || action == UNNotificationDefaultActionIdentifier)
        let answered = Answered(call: completionHandler)
        Task { @MainActor in
            if let target { await Self.reminderTapped(target, action: action) }
            if opensSuggestions { AppModel.shared.arrival = .page(.proposals) }
            answered.call()
        }
    }

    /// iOS's completion handler on its way to the main thread, where it is called once.
    private struct Answered: @unchecked Sendable { let call: () -> Void }

    /// A trip's reminder: a tap opens the trip; "Nicht an diese Reise erinnern" leaves it out without opening Albumist.
    @MainActor private static func reminderTapped(_ target: TripReminderTarget, action: String) async {
        switch action {
        case UNNotificationDefaultActionIdentifier:
            AppModel.shared.arrival = .trip(target)
        case TripReminderNotifications.muteAction:
            AppModel.shared.leaveOut(target)
            await TripReminderNotifications.remove(of: target.trip)
        default:
            break
        }
    }

    /// While Albumist is open nothing is shown (the card says it); `notifyFinished` posts only
    /// outside the app anyway. Answered on the main thread too, as a tap is (Z665).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let answered = Answered { completionHandler([]) }
        Task { @MainActor in answered.call() }
    }
}
