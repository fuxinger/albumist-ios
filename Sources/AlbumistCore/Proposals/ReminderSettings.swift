import Foundation

/// What the user decided about the reminders of trips (A158, Fuchs 23.12.2026, E30-126), kept with the settings, so the copy in the
/// iPhone's backup has it too.
public struct ReminderSettings: Hashable, Sendable, Codable {
    /// "An deine Reisen erinnern". Nil: not asked yet, and no reminder comes. The one question on the start page (`TripReminderQuestion`)
    /// and the switch in the settings answer it.
    public var isOn: Bool?
    /// "Nicht an diese Reise erinnern": trips that neither a reminder nor the start page's day of a trip brings up, with their days.
    public private(set) var muted: [AlbumistID: ClosedRange<Int>] = [:]

    public init(isOn: Bool? = nil) { self.isOn = isOn }

    /// No reminder of this trip is wanted. Also of what became of one: a trip split, put together with another or found again under a new id
    /// (a new iPhone) shares days with it. A trip that only ends or begins on the day the other one begins or ends is another trip.
    public func isMuted(_ trip: AlbumistID, days: ClosedRange<Int>) -> Bool {
        muted[trip] != nil || muted.values.contains { Self.areOne($0, days) }
    }

    public mutating func mute(_ trip: AlbumistID, days: ClosedRange<Int>) { muted[trip] = days }

    /// The days of the trips now. One left out on its notification while Albumist was not running is known by its first day only
    /// (`TripReminderInbox`): with all its days, both parts of it stay left out when it is split later (BEFUNDE Z621, E2).
    public mutating func know(_ days: [AlbumistID: ClosedRange<Int>]) {
        for (trip, kept) in muted where kept.count == 1 {
            if let now = days[trip], now.count > 1 { muted[trip] = now }
        }
    }

    /// "Wieder an diese Reise erinnern". A word about this trip only: of a trip left out and split later the other part stays left out, now
    /// on its own (BEFUNDE Z792). `others`: the days of the trips there are.
    public mutating func unmute(_ trip: AlbumistID, days: ClosedRange<Int>, others: [AlbumistID: ClosedRange<Int>] = [:]) {
        let gone = muted.filter { $0.key == trip || Self.areOne($0.value, days) }
        for name in gone.keys { muted[name] = nil }
        for (other, its) in others where other != trip && !Self.areOne(its, days) {
            if gone[other] != nil || gone.values.contains(where: { Self.areOne($0, its) }) { muted[other] = its }
        }
    }

    /// These choices, with those of `meanwhile` (made while the copy was not in yet) that ask for less: a "no", a trip left out. Where
    /// the copy was never asked, the answer given meanwhile.
    public func keepingQuieterChoices(of meanwhile: ReminderSettings) -> ReminderSettings {
        var kept = self
        if isOn == nil || meanwhile.isOn == false { kept.isOn = meanwhile.isOn }
        kept.muted.merge(meanwhile.muted) { own, _ in own }
        return kept
    }

    /// What the menus of a trip with these days and so many photos offer; nil for one that is never reminded of (`TripAnniversary`).
    public func choice(for trip: AlbumistID, days: ClosedRange<Int>, photos: Int) -> TripReminderChoice? {
        guard days.count >= TripAnniversary.minimumDays, photos >= TripAnniversary.minimumPhotos else { return nil }
        return isMuted(trip, days: days) ? .unmute : .mute
    }

    /// These are days of one trip.
    static func areOne(_ a: ClosedRange<Int>, _ b: ClosedRange<Int>) -> Bool {
        func begins(_ inner: ClosedRange<Int>, in outer: ClosedRange<Int>) -> Bool {
            inner.lowerBound == outer.lowerBound || (inner.lowerBound > outer.lowerBound && inner.lowerBound < outer.upperBound)
        }
        return begins(a, in: b) || begins(b, in: a)
    }

    /// The choices that stored settings this build cannot read as a whole still hold; nil when they cannot be read either.
    static func readable(in settings: Data) -> ReminderSettings? {
        struct Stored: Decodable { var reminders: ReminderSettings }
        return (try? JSONDecoder().decode(Stored.self, from: settings))?.reminders
    }
}

/// What a trip's menus offer about its reminder: the other of what holds now.
public enum TripReminderChoice: Equatable, Sendable {
    /// "Nicht an diese Reise erinnern".
    case mute
    /// "Wieder an diese Reise erinnern".
    case unmute
}

/// The one question on the start page (E30-126): "Soll Albumist dich an deine Reisen erinnern?". After the first film of a trip, or on the
/// first day a trip has its anniversary, whichever comes first, and only while the page has nothing else to ask. A "no" is for good; the
/// switch stays in the settings.
public enum TripReminderQuestion {
    public struct Input: Sendable {
        public var isOn: Bool?
        /// What iOS says about Albumist's notifications; nil until it answered.
        public var permission: FinishNotice.Permission?
        /// There is a trip to remind of, now or later.
        public var hasTrip: Bool
        public var filmPlayed: Bool
        /// The page's big photo is the trip of this day.
        public var isAnniversary: Bool
        /// Something else on the page needs the user first.
        public var isBusy: Bool

        public init(isOn: Bool?, permission: FinishNotice.Permission?, hasTrip: Bool, filmPlayed: Bool, isAnniversary: Bool, isBusy: Bool) {
            self.isOn = isOn
            self.permission = permission
            self.hasTrip = hasTrip
            self.filmPlayed = filmPlayed
            self.isAnniversary = isAnniversary
            self.isBusy = isBusy
        }
    }

    public static func asks(_ input: Input) -> Bool {
        guard input.hasTrip, !input.isBusy else { return false }
        switch (input.isOn, input.permission) {
        case (nil, .notAsked?), (nil, .allowed?): return input.filmPlayed || input.isAnniversary
        // Said yes on another iPhone: this one's iOS was never asked, and without it nothing comes.
        case (true?, .notAsked?): return true
        // Turned off in iOS, a "yes" would bring nothing: the switch in the settings says so and leads there.
        case (_, .denied?), (_, nil), (true?, _), (false?, _): return false
        }
    }
}
