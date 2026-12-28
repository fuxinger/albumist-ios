import Foundation
import Testing
import UserNotifications
import AlbumistCore
@testable import Albumist

/// The reminders of trips (A158, E30-126) as iOS gets them. Which trips and when: `TripRemindersTests` on Linux.
@MainActor
@Suite("Reminders of trips for iOS")
struct TripReminderNotificationsTests {
    /// Of a trip that began 300 days ago: its reminder is still to come.
    private static func notice() throws -> TripReminderNotice {
        let today = LocalTime.day(LocalTime.wallClock(.now, in: .current))
        let trip = TripReminders.Trip(id: AlbumistID("reminder-test"), days: (today - 300)...(today - 294), photos: 40, favorites: 3)
        let plan = TripReminders.plan([trip], today: today, minute: 600, spent: [])
        let reminder = try #require(plan.first)
        return TripReminderNotice(reminder, title: TripReminderWords.title(years: reminder.years), body: TripReminderWords.body, calendar: "gregorian")
    }

    /// Silent, once, at nine on the clock the iPhone has then, with nothing but the years.
    @Test func theRequestIsQuietAndSaysOnlyTheYears() throws {
        let notice = try Self.notice()
        let request = try #require(TripReminderNotifications.request(for: notice))
        #expect(request.identifier == notice.identifier)
        #expect(request.content.sound == nil && request.content.badge == nil && request.content.attachments.isEmpty)
        #expect(request.content.interruptionLevel == .passive)
        #expect(request.content.subtitle.isEmpty && request.content.categoryIdentifier == TripReminderNotifications.category)
        #expect(request.content.title == TravelStageWords.anniversary(1))
        #expect(TripReminderNotifications.target(of: request.content) == notice.target)
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
        #expect(!trigger.repeats && trigger.dateComponents.timeZone == nil)
        #expect(trigger.dateComponents.hour == TripReminders.hour && trigger.dateComponents.minute == 0)
        let next = try #require(trigger.nextTriggerDate()), day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: next)
        #expect(day == DateComponents(year: notice.year, month: notice.month, day: notice.day))
    }

    /// Over a trip's name, and the number in words up to twelve; in the language the app speaks here.
    @Test func theLineOverATripSaysHowLongAgo() {
        let isGerman = Bundle.main.preferredLocalizations.first?.hasPrefix("de") ?? true
        let expected = isGerman
            ? ["Heute vor einem Jahr ging es los", "Vor einem Jahr ging es los", "Heute vor drei Jahren ging es los", "Vor 13 Jahren ging es los"]
            : ["One year ago today, you set off", "One year ago, you set off", "Three years ago today, you set off", "13 years ago, you set off"]
        let lines = [TripReminderWords.line(years: 1, isToday: true), TripReminderWords.line(years: 1, isToday: false),
                     TripReminderWords.line(years: 3, isToday: true), TripReminderWords.line(years: 13, isToday: false)]
        #expect(lines == expected)
    }

    @Test func theButtonLeavesTheTripOutWithoutOpeningTheApp() {
        let category = TripReminderNotifications.notificationCategory
        #expect(category.actions.map(\.identifier) == [TripReminderNotifications.muteAction])
        #expect(!category.actions.contains { $0.options.contains(.foreground) })
        #expect(category.options.contains(.hiddenPreviewsShowTitle) && !category.hiddenPreviewsBodyPlaceholder.isEmpty)
    }

    /// Z606, Z665: iOS looks for the methods by name. One written a little differently would compile, and no tap would arrive.
    @Test(arguments: ["didReceiveNotificationResponse", "willPresentNotification"]) func iOSFindsTheMethodThatAnswersATap(_ part: String) {
        #expect(NotificationRouter.shared.responds(to: Selector(("userNotificationCenter:\(part):withCompletionHandler:"))))
    }
}
