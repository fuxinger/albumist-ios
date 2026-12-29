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

    public func day(at date: Date) -> Day? { days.last { $0.starts <= date && date < $0.ends } }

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

    // MARK: Going on from day to day

    /// The scenes for `count` days from `date` on, as far as they are there: nil where one is to be made. None is taken twice, so a day
    /// that only borrowed another's scene (`filled`) gets its own.
    public func ahead(_ size: SunWidgetSize, from date: Date, days count: Int, calendar: Calendar, isGood: (Scene) -> Bool) -> [Scene?] {
        let scenes = scenes[size.rawValue] ?? []
        let gone = days(to: date, calendar)
        var seen = Set<String>()
        return (0..<count).map { day in
            guard scenes.indices.contains(gone + day) else { return nil }
            let scene = scenes[gone + day]
            guard scene.pictures.count == Self.allPictures, isGood(scene), seen.insert(scene.name).inserted else { return nil }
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
