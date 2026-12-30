import Foundation
import Observation
import AlbumistCore

/// What this iPhone remembers of the reminders of trips (A158), beside the user's choice, which is in the settings (`ReminderSettings`):
/// the days iOS was given last, the trips left out on a notification until the settings have them, and that a film was played. In the user
/// defaults, so neither "Analyse neu aufbauen" nor a start error brings the question back early or a second reminder in one week.
@MainActor @Observable
final class TripReminderStore {
    static let shared = TripReminderStore()

    private static let logKey = "reminders.log", inboxKey = "reminders.inbox", filmKey = "reminders.filmPlayed"

    /// A trip's film was played here: the question may come (`TripReminderQuestion`).
    private(set) var filmPlayed: Bool
    /// "Ja, erinnern" was tapped on the card in this visit of the start page: the card says what came of it, then goes.
    private(set) var answer: Answer?

    enum Answer: Equatable {
        /// iOS asks right now.
        case asking
        case promised
        /// iOS allows Albumist no notifications.
        case denied
    }

    @ObservationIgnored private var log: TripReminderLog
    @ObservationIgnored private var inbox: TripReminderInbox
    /// One after the other: two at once could leave iOS with a reminder neither of them wanted.
    @ObservationIgnored private var last: Task<Void, Never>?

    private init() {
        let defaults = UserDefaults.standard
        filmPlayed = defaults.bool(forKey: Self.filmKey)
        log = Self.read(TripReminderLog.self, Self.logKey) ?? TripReminderLog()
        inbox = Self.read(TripReminderInbox.self, Self.inboxKey) ?? TripReminderInbox()
    }

    private static func read<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private static func write(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// UI runs only, at every launch (`UITestSupport.prepareLaunch`): one test does not change what the next one finds.
    static func forgetForUITests() {
        guard UITestSupport.isRunning else { return }
        for key in [logKey, inboxKey, filmKey] { UserDefaults.standard.removeObject(forKey: key) }
    }

    // MARK: The question

    func playedAFilm() {
        guard !filmPlayed else { return }
        filmPlayed = true
        UserDefaults.standard.set(true, forKey: Self.filmKey)
    }

    func answered(_ answer: Answer) { self.answer = answer }

    /// The start page was left: what the card said was read. Not while iOS asks.
    func startPageLeft() {
        if answer != .asking { answer = nil }
    }

    // MARK: Left out on the notification

    func leftOut(_ target: TripReminderTarget) {
        inbox.add(target)
        Self.write(inbox, Self.inboxKey)
    }

    /// The settings were read as they are stored: what they have waits no more.
    func areStored(_ settings: ReminderSettings) {
        inbox.isStored(in: settings)
        Self.write(inbox, Self.inboxKey)
    }

    func wantedAgain(_ trip: AlbumistID, days: ClosedRange<Int>) {
        inbox.unmute(trip, days: days)
        Self.write(inbox, Self.inboxKey)
    }

    func withThoseLeftOut(_ settings: ReminderSettings, days: [AlbumistID: ClosedRange<Int>]) -> ReminderSettings { inbox.added(to: settings, days: days) }

    // MARK: What iOS has

    /// iOS has exactly the reminders `notices` makes of what it had before. Nothing of it is cancelled half way: the next one waits.
    func bring(today: Int, minute: Int, _ notices: @escaping @MainActor (_ log: TripReminderLog) async -> [TripReminderNotice]) async {
        let previous = last
        let task = Task {
            await previous?.value
            let wanted = await notices(log)
            let has = await TripReminderUpkeep.bring(wanted, to: TripReminderNotifications())
            log.planned(has.map(\.reminder), today: today, minute: minute)
            Self.write(log, Self.logKey)
        }
        last = task
        await task.value
    }

    /// For the diagnosis: how many iOS has, and in how many days the next one comes. Never which trip or when.
    func summary(today: Int) -> String {
        let coming = log.days.filter { $0 >= today }.sorted()
        let told = log.ready.count { $0.isOver || $0.day < today }
        return "planned \(coming.count), next in \(coming.first.map { "\($0 - today) days" } ?? "none"), "
            + "ready trips told \(told), to be told \(log.ready.count - told), asked since \(log.since.map { "\(today - $0) days" } ?? "never")"
    }
}
