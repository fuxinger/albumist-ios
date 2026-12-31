import Foundation

/// What Albumist prepares for the sun widget (A254, E30-203): the sun's times of the next weeks and the scenes of the next days. The app
/// writes it into the folder it shares with its widget, the widget only reads it. No appointment stands in it: those the widget asks the
/// iPhone's calendar for itself, each time anew.
public struct SunWidgetPlan: Codable, Hashable, Sendable {
    /// A plan of another version is none: the widget waits until the app has written its own.
    public static let version = 1
    public var version = Self.version

    /// The sun's times of the coming days, in order.
    public var days: [Day]
    /// The scenes of each size, in the order of the days from `firstDay` on. Once they are used up they come again from the first.
    public var scenes: [String: [Scene]]
    /// The day of the first scene.
    public var firstDay: Date
    /// Whether its user wants the next appointment from the iPhone's calendar in it, and whether Albumist speaks German to them.
    public var showsAppointments: Bool
    public var isGerman: Bool

    public init(days: [Day], scenes: [SunWidgetSize: [Scene]], firstDay: Date, showsAppointments: Bool, isGerman: Bool) {
        self.days = days
        self.scenes = Dictionary(uniqueKeysWithValues: scenes.map { ($0.key.rawValue, $0.value) })
        (self.firstDay, self.showsAppointments, self.isGerman) = (firstDay, showsAppointments, isGerman)
    }

    /// One day of the sun at home.
    public struct Day: Codable, Hashable, Sendable {
        public var starts: Date
        public var ends: Date
        /// Nil where nothing is said about the sun (`SunWidgetDay`), and the next day's sunrise.
        public var sunrise: Date?
        public var sunset: Date?
        public var next: Date?
        public var steps: [Step]

        public init(starts: Date, ends: Date, sunrise: Date?, sunset: Date?, next: Date?, steps: [Step]) {
            (self.starts, self.ends, self.sunrise, self.sunset, self.next, self.steps) = (starts, ends, sunrise, sunset, next, steps)
        }
    }

    /// From when on which picture shows.
    public struct Step: Codable, Hashable, Sendable {
        public var starts: Date
        public var picture: Int

        public init(starts: Date, picture: Int) { (self.starts, self.picture) = (starts, picture) }
    }

    /// From which share of the day on the pictures 1 to 7 show.
    private static let begins = [0, 0.11, 0.26, 0.42, 0.58, 0.74, 0.90]

    /// The pictures of a day that begins at `start`: night, the sun's way from `rise` to `set`, night.
    public static func steps(from start: Date, rise: Date, set: Date) -> [Step] {
        let long = set.timeIntervalSince(rise)
        let day = begins.enumerated().map { Step(starts: rise + long * $0.element, picture: $0.offset + 1) }
        return (rise > start ? [Step(starts: start, picture: 0)] : []) + day + [Step(starts: set, picture: 0)]
    }

    /// A day about whose sun nothing is known: light from seven to seven.
    public static func plainSteps(from start: Date, calendar: Calendar) -> [Step] {
        func hour(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start) ?? start + Double(hour) * 3_600 }
        return steps(from: start, rise: hour(7), set: hour(19))
    }

    /// How many hours the clock may be off the sun of home: on a trip around the world the times of home would be wrong. Nobody lives with
    /// more, and three are already Dubai, where the sun of Germany only rises at noon in January.
    public static let farthest = 3.0

    /// A photo's pictures for a day: their files lie in the folder of this name (`SunWidgetFolder`).
    public struct Scene: Codable, Hashable, Sendable {
        public var name: String
        /// Whose pictures they are: the photo's identifier, or the name of a landscape of the app. The widget has no use for it; Albumist
        /// takes the scene away when the photo goes.
        public var source: String
        /// Nil: a landscape of the app.
        public var trip: Trip?
        /// The day's pictures in the order of their numbers, then the one of the evening and the one of the night after a tap.
        public var pictures: [Picture]

        public init(name: String, source: String, trip: Trip?, pictures: [Picture]) {
            (self.name, self.source, self.trip, self.pictures) = (name, source, trip, pictures)
        }
    }

    /// The trip a photo belongs to, as the app says it.
    public struct Trip: Codable, Hashable, Sendable {
        public var id: String
        public var firstDay: Int
        public var title: String
        /// A time within the photo's month, on the clock of `calendar` UTC.
        public var month: Date

        public init(id: String, firstDay: Int, title: String, month: Date) {
            (self.id, self.firstDay, self.title, self.month) = (id, firstDay, title, month)
        }
    }

    /// Where the sun stands in a picture, and where its layers lie: all in shares of the widget's width and height.
    public struct Picture: Codable, Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var sun: Box
        public var front: Box
        /// The moon carries the date: dark on its lit side, light on its dark one.
        public var isNight: Bool

        public init(x: Double, y: Double, sun: Box, front: Box, isNight: Bool) {
            (self.x, self.y, self.sun, self.front, self.isNight) = (x, y, sun, front, isNight)
        }
    }

    public struct Box: Codable, Hashable, Sendable {
        public var x: Double, y: Double, width: Double, height: Double

        public init(x: Double, y: Double, width: Double, height: Double) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }
    }

    /// How many pictures a day has, and which one follows a tap by day and by night.
    public static let dayPictures = 8
    public static let sunkByDay = 8, sunkByNight = 9, allPictures = 10

    // MARK: Reading

    /// The day `date` lies in, from midnight to midnight on the iPhone's clock. Where that has another midnight than when Albumist was last
    /// open (a trip into another time zone), the days were made for the wrong clock: yesterday's date stood there for hours (BEFUNDE Z781).
    /// Then the day is put together anew, as Albumist itself does there (`SunWidgetDay`): with the sun of home where it suits that clock,
    /// otherwise light from seven to seven, and nothing is said about the sun.
    public func day(at date: Date, calendar: Calendar) -> Day? {
        guard let day = days.last(where: { $0.starts <= date && date < $0.ends }) else { return nil }
        let start = calendar.startOfDay(for: date), end = calendar.date(byAdding: .day, value: 1, to: start) ?? start + 86_400
        guard day.starts != start else { return day }
        for home in days {
            guard let rise = home.sunrise, let set = home.sunset, rise >= start, set <= end else { continue }
            let noon = rise.timeIntervalSince(start) + set.timeIntervalSince(rise) / 2
            guard abs(noon / 3_600 - 12) < Self.farthest else { break }
            return Day(starts: start, ends: end, sunrise: rise, sunset: set, next: days.lazy.compactMap(\.sunrise).first { $0 >= end },
                       steps: Self.steps(from: start, rise: rise, set: set))
        }
        return Day(starts: start, ends: end, sunrise: nil, sunset: nil, next: nil, steps: Self.plainSteps(from: start, calendar: calendar))
    }

    /// The scene of the day `date` lies in; the same one again after the last.
    public func scene(_ size: SunWidgetSize, at date: Date, calendar: Calendar) -> Scene? {
        guard let scenes = scenes[size.rawValue], !scenes.isEmpty else { return nil }
        let number = days(to: date, calendar)
        let scene = scenes[((number % scenes.count) + scenes.count) % scenes.count]
        return scene.pictures.count == Self.allPictures ? scene : nil
    }

    /// Counted on the wall clock: where a day begins at one o'clock as the clocks go forward, from its beginning to the next day's are 23 hours,
    /// and a calendar would call that no day.
    private func days(to date: Date, _ calendar: Calendar) -> Int {
        func day(_ date: Date) -> Int {
            Int(((date.timeIntervalSinceReferenceDate + Double(calendar.timeZone.secondsFromGMT(for: date))) / 86_400).rounded(.down))
        }
        return day(date) - day(firstDay)
    }

    public var sceneNames: Set<String> { Set(scenes.values.joined().map(\.name)) }
    /// The photos whose pictures they are, by their identifiers.
    public var photos: Set<String> { Set(scenes.values.joined().filter { $0.trip != nil }.map(\.source)) }

    // MARK: Taking away

    /// The same plan without the scenes that may not show any more: a day whose photo goes borrows its neighbour's until it gets its own.
    public func tidied(showsAppointments: Bool, mayShow: (Scene) -> Bool) -> SunWidgetPlan {
        let gone = Set(scenes.values.joined().filter { !mayShow($0) }.map(\.name))
        var plan = self
        plan.showsAppointments = showsAppointments
        guard !gone.isEmpty else { return plan }
        plan.scenes = scenes.mapValues { Self.filled($0.map { gone.contains($0.name) ? nil : $0 }) }.filter { !$0.value.isEmpty }
        return plan
    }

    // MARK: Going on from day to day

    /// The scenes for `count` days from `date` on, as far as they are there: nil where one is to be made. None is taken twice, so a day
    /// that only borrowed another's scene (`filled`) gets its own.
    public func ahead(_ size: SunWidgetSize, from date: Date, days count: Int, calendar: Calendar) -> [Scene?] {
        let scenes = scenes[size.rawValue] ?? []
        let gone = days(to: date, calendar)
        var seen = Set<String>()
        return (0..<count).map { day in
            guard scenes.indices.contains(gone + day) else { return nil }
            let scene = scenes[gone + day]
            guard scene.pictures.count == Self.allPictures, seen.insert(scene.name).inserted else { return nil }
            return scene
        }
    }

    /// The days without a scene of their own borrow the one before, the first ones the next there is: no day is without a picture.
    public static func filled(_ days: [Scene?]) -> [Scene] {
        guard var last = days.lazy.compactMap({ $0 }).first else { return [] }
        return days.map { scene in
            last = scene ?? last
            return last
        }
    }
}
