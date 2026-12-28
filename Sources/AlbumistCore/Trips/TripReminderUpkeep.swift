import Foundation

/// iOS's list of notifications to come, as far as the reminders need it; the app's is `UNUserNotificationCenter`, the tests have their own.
public protocol TripReminderCenter: Sendable {
    /// Everything Albumist gave it, also what is no reminder.
    func pending() async -> [TripReminderNotice.Pending]
    func remove(_ identifiers: [String]) async
    /// Takes the place of one with the same identifier.
    func add(_ notice: TripReminderNotice) async throws
}

/// Keeps iOS's reminders as the trips and the user's choice have them (A158): asked each time the app is open and one of them changed.
public enum TripReminderUpkeep {
    public struct Input: Equatable, Sendable {
        /// "An deine Reisen erinnern".
        public var isOn: Bool?
        /// Nil until iOS answered.
        public var permission: FinishNotice.Permission?
        /// Albumist may see photos.
        public var hasPhotoAccess: Bool
        /// The trips are the ones of now: read, not being made anew, and no copy of the decisions still to come in.
        public var knowsTrips: Bool

        public init(isOn: Bool?, permission: FinishNotice.Permission?, hasPhotoAccess: Bool, knowsTrips: Bool) {
            self.isOn = isOn
            self.permission = permission
            self.hasPhotoAccess = hasPhotoAccess
            self.knowsTrips = knowsTrips
        }
    }

    public enum Step: Equatable, Sendable {
        /// Not known enough: iOS keeps what it has.
        case leave
        /// No reminder may come: all go.
        case clear
        case plan
    }

    public static func step(_ input: Input) -> Step {
        guard input.isOn == true, input.hasPhotoAccess else { return .clear }
        switch input.permission {
        case nil: return .leave
        case .notAsked?, .denied?: return .clear
        case .allowed?: return input.knowsTrips ? .plan : .leave
        }
    }

    /// iOS has exactly `wanted` afterwards; what it really has is returned (one it did not take is not planned, and comes the next time).
    /// Stops between two steps when it is cancelled: another one follows then.
    @discardableResult
    public static func bring(_ wanted: [TripReminderNotice], to center: some TripReminderCenter) async -> [TripReminderNotice] {
        let changes = TripReminderNotice.changes(from: await center.pending(), to: wanted)
        if !changes.remove.isEmpty { await center.remove(changes.remove) }
        for notice in changes.add {
            guard !Task.isCancelled else { break }
            try? await center.add(notice)
        }
        guard !changes.add.isEmpty else { return wanted }
        let missing = Set(TripReminderNotice.changes(from: await center.pending(), to: wanted).add)
        return wanted.filter { !missing.contains($0) }
    }
}

/// "Nicht an diese Reise erinnern" on the notification itself: iOS may run Albumist for it without a screen, before the settings are read,
/// so the choice waits here until the stored settings have it.
public struct TripReminderInbox: Hashable, Sendable, Codable {
    public private(set) var trips: [Muted] = []

    public struct Muted: Hashable, Sendable, Codable {
        public var trip: AlbumistID
        public var firstDay: Int
        /// All that is known of its days without the trips.
        public var days: ClosedRange<Int> { firstDay...firstDay }
    }

    public init() {}

    public mutating func add(_ target: TripReminderTarget) {
        let muted = Muted(trip: target.trip, firstDay: target.firstDay)
        if !trips.contains(muted) { trips.append(muted) }
    }

    /// The settings as they are stored have these.
    public mutating func isStored(in stored: ReminderSettings) {
        trips.removeAll { stored.isMuted($0.trip, days: $0.days) }
    }

    /// "Wieder an diese Reise erinnern", chosen since.
    public mutating func unmute(_ trip: AlbumistID, days: ClosedRange<Int>) {
        var choice = ReminderSettings()
        choice.mute(trip, days: days)
        trips.removeAll { choice.isMuted($0.trip, days: $0.days) }
    }

    /// The settings with these left out too. `days`: the trips' days now, where they are known.
    public func added(to settings: ReminderSettings, days: [AlbumistID: ClosedRange<Int>] = [:]) -> ReminderSettings {
        var settings = settings
        for muted in trips where !settings.isMuted(muted.trip, days: muted.days) {
            settings.mute(muted.trip, days: days[muted.trip] ?? muted.days)
        }
        settings.know(days)
        return settings
    }
}
