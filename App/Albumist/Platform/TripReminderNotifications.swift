import Foundation
import UserNotifications
import AlbumistCore

/// The reminders of trips as iOS gets them (A158, Fuchs 23.12.2026, E30-126; A277; which and when: `TripReminders`): at nine in the morning on the
/// clock the iPhone has then, without a sound and without lighting up the screen, and never with where the trip was, its photo or an
/// album's name (`docs/PRIVACY.md`).
struct TripReminderNotifications: TripReminderCenter {
    static let category = "trip.anniversary"
    static let muteAction = "trip.anniversary.mute"

    /// "Nicht an diese Reise erinnern" on the notification, without opening Albumist. With previews hidden the title stays, as it gives
    /// nothing away.
    static var notificationCategory: UNNotificationCategory {
        let mute = UNNotificationAction(identifier: muteAction, title: String(localized: "Nicht an diese Reise erinnern"), options: [],
                                        icon: UNNotificationActionIcon(systemImageName: "bell.slash"))
        return UNNotificationCategory(identifier: category, actions: [mute], intentIdentifiers: [],
                                      hiddenPreviewsBodyPlaceholder: String(localized: "Eine deiner Reisen"), options: [.hiddenPreviewsShowTitle])
    }

    func pending() async -> [TripReminderNotice.Pending] {
        await UNUserNotificationCenter.current().pendingNotificationRequests().map {
            TripReminderNotice.Pending(identifier: $0.identifier, userInfo: Self.words($0.content.userInfo))
        }
    }

    func remove(_ identifiers: [String]) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func add(_ notice: TripReminderNotice) async throws {
        guard let request = Self.request(for: notice) else { return }
        try await UNUserNotificationCenter.current().add(request)
    }

    static func request(for notice: TripReminderNotice) -> UNNotificationRequest? {
        guard let day = day(of: notice) else { return nil }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.categoryIdentifier = category
        content.interruptionLevel = .passive
        content.userInfo = notice.userInfo
        // No time zone in it: nine o'clock where the iPhone is then.
        let trigger = UNCalendarNotificationTrigger(dateMatching: day, repeats: false)
        return UNNotificationRequest(identifier: notice.identifier, content: content, trigger: trigger)
    }

    /// The notice's day in the iPhone's own calendar, in whose years iOS reads it (2027 is 2570 in the Buddhist one).
    private static func day(of notice: TripReminderNotice) -> DateComponents? {
        var known = DateComponents(year: notice.year, month: notice.month, day: notice.day, hour: TripReminders.hour, minute: 0)
        guard Calendar.current.identifier != .gregorian else { return known }
        known.hour = 12
        guard let date = Calendar(identifier: .gregorian).date(from: known) else { return nil }
        let day = Calendar.current.dateComponents([.era, .year, .month, .day], from: date)
        return DateComponents(era: day.era, year: day.year, month: day.month, day: day.day, hour: TripReminders.hour, minute: 0)
    }

    /// Those still to be seen in Notification Centre go when Albumist is opened: they were read, or the page says it now.
    static func removeShown() async {
        let center = UNUserNotificationCenter.current()
        let shown = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(TripReminderNotice.prefix) }
        if !shown.isEmpty { center.removeDeliveredNotifications(withIdentifiers: shown) }
    }

    /// No reminder of this trip any more, before the settings know it (`TripReminderInbox`).
    static func remove(of trip: AlbumistID) async {
        let center = UNUserNotificationCenter.current(), start = TripReminderNotice.start(of: trip)
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(start) }
        if !pending.isEmpty { center.removePendingNotificationRequests(withIdentifiers: pending) }
    }

    static func target(of content: UNNotificationContent) -> TripReminderTarget? { TripReminderTarget(userInfo: words(content.userInfo)) }

    private static func words(_ info: [AnyHashable: Any]) -> [String: String] {
        info.reduce(into: [:]) { words, entry in
            if let key = entry.key as? String, let value = entry.value as? String { words[key] = value }
        }
    }
}

/// What a reminder and a trip's page say of the day the trip began.
@MainActor
enum TripReminderWords {
    /// "Heute vor einem Jahr", as over the start page's big photo, or that a trip is over and can be relived (`TripReady`).
    static func title(of reminder: TripReminders.Reminder) -> String {
        reminder.isReady ? String(localized: "Deine Reise ist fertig") : TravelStageWords.anniversary(reminder.years)
    }

    static func body(of reminder: TripReminders.Reminder) -> String {
        reminder.isReady ? String(localized: "Deine Fotos sind geordnet. Erlebe die Reise noch einmal.")
            : String(localized: "Da ging deine Reise los. Weißt du noch, wohin?")
    }

    /// Over the trip's name on its page, on the day and the days after it (`TripAnniversary.recent`), as the reminder is often read later:
    /// "Heute vor einem Jahr ging es los", "Vor drei Jahren ging es los".
    static func line(years: Int, isToday: Bool) -> String {
        if years == 1 {
            return isToday ? String(localized: "Heute vor einem Jahr ging es los") : String(localized: "Vor einem Jahr ging es los")
        }
        let number = spelled(years)
        let line = isToday ? String(localized: "Heute vor \(number) Jahren ging es los") : String(localized: "Vor \(number) Jahren ging es los")
        // In English the number stands first.
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    /// Up to twelve in words, then in figures, as `TravelStageWords.anniversary` has it.
    private static func spelled(_ years: Int) -> String {
        guard years <= 12 else { return years.formatted() }
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "de")
        return formatter.string(from: NSNumber(value: years)) ?? years.formatted()
    }
}
