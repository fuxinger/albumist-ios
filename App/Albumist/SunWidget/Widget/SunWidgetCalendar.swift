#if ALBUMIST_OWNER
import AlbumistSunWidget
import EventKit

/// Today's and tomorrow's appointments, read when the widget draws itself (Fuchs 28.12.2026: on the iPhone only). A widget cannot ask for the
/// permission: Albumist does, in its settings. Nothing of them is kept or handed on.
enum SunWidgetCalendar {
    /// Nil: not allowed.
    static func events(from now: Date, calendar: Calendar) -> [SunWidgetAppointments.Event]? {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        let today = calendar.startOfDay(for: now), store = EKEventStore()
        guard let end = calendar.date(byAdding: .day, value: 2, to: today) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: nil)).map { event in
            let hasDeclined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
            return .init(title: event.title ?? "", starts: event.startDate, ends: event.endDate, isAllDay: event.isAllDay,
                         isOff: event.status == .canceled || hasDeclined)
        }
    }
}
#endif
