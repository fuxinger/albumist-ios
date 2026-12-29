import AlbumistCore
import Foundation

/// A day of the sun widget (A254, E30-203): when the sun rises and sets at home, and which picture the widget shows from when on. Between
/// two pictures the sun stands still; that few pictures a day are enough was seen in the draft, and iOS lets a widget change only a few
/// dozen times a day.
public struct SunWidgetDay: Hashable, Sendable {
    /// One picture of the day and the time it shows.
    public struct Step: Hashable, Sendable {
        public var starts: Date
        /// The picture's number in `pictures`.
        public var picture: Int
    }

    /// What one picture shows: a mix of two looks, and how much of the sun's way is done.
    public struct Picture: Hashable, Sendable {
        public var from: SunWidgetLight.Look
        public var to: SunWidgetLight.Look
        public var share: Double
        public var way: Double
    }

    /// The words under the date.
    public enum Words: Hashable, Sendable {
        case until(Date), from(Date)
    }

    /// The pictures of every day, night first. The sun's own place and light at a time in the middle of what each shows.
    public static let pictures: [Picture] = [
        Picture(from: .night, to: .night, share: 0, way: 0.5),
        Picture(from: .dawn, to: .dawn, share: 0, way: 0),
        Picture(from: .dawn, to: .day, share: 0.78, way: 3.0 / 16),
        Picture(from: .day, to: .day, share: 0, way: 5.0 / 16),
        Picture(from: .day, to: .day, share: 0, way: 0.5),
        Picture(from: .day, to: .day, share: 0, way: 11.0 / 16),
        Picture(from: .day, to: .dusk, share: 0.25, way: 13.0 / 16),
        Picture(from: .dusk, to: .dusk, share: 0, way: 1)
    ]
    /// From which share of the day on the pictures 1 to 7 show.
    private static let begins = [0, 0.11, 0.26, 0.42, 0.58, 0.74, 0.90]

    public let start: Date, end: Date
    /// Nil where the sun does not rise or set that day, or nobody knows where home is.
    public let sunrise: Date?, sunset: Date?
    private let next: Date?
    public let steps: [Step]

    /// `home`: the place the app knows as home. Nil, or far from where the iPhone's clock belongs (on a trip around the world the times of
    /// home would be wrong): then the sun shines from seven to seven, and nothing is said about it.
    public init(holding date: Date, home: GeoCoordinate?, calendar: Calendar) {
        let start = calendar.startOfDay(for: date), end = calendar.date(byAdding: .day, value: 1, to: start) ?? start + 86_400
        let after = calendar.date(byAdding: .day, value: 2, to: start) ?? end + 86_400
        (self.start, self.end) = (start, end)
        let zone = Double(calendar.timeZone.secondsFromGMT(for: start)) / 3600
        guard let home, abs((zone - home.longitude / 15).remainder(dividingBy: 24)) < 3.5 else {
            (sunrise, sunset, next) = (nil, nil, nil)
            let rise = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: start) ?? start + 25_200
            steps = Self.steps(start, rise, calendar.date(bySettingHour: 19, minute: 0, second: 0, of: start) ?? start + 68_400)
            return
        }
        let today = Self.sun(at: home, from: start, to: end)
        next = Self.sun(at: home, from: end, to: after).rise
        guard let rise = today.rise, let set = today.set, rise < set else {
            // North of the Arctic Circle the sun stays up or down for weeks.
            (sunrise, sunset) = (nil, nil)
            steps = Self.above(home, start + end.timeIntervalSince(start) / 2) ? Self.steps(start, start, end) : [Step(starts: start, picture: 0)]
            return
        }
        (sunrise, sunset) = (rise, set)
        steps = Self.steps(start, rise, set)
    }

    /// Which picture shows at `date`.
    public func step(at date: Date) -> Step { steps.last { $0.starts <= date } ?? steps[0] }

    /// What is said about the sun at `date`.
    public func words(at date: Date) -> Words? {
        if let sunrise, date < sunrise { return .from(sunrise) }
        if let sunset, date < sunset { return .until(sunset) }
        return sunset == nil ? nil : next.map { .from($0) }
    }

    private static func steps(_ start: Date, _ rise: Date, _ set: Date) -> [Step] {
        let long = set.timeIntervalSince(rise)
        let day = begins.enumerated().map { Step(starts: rise + long * $0.element, picture: $0.offset + 1) }
        return (rise > start ? [Step(starts: start, picture: 0)] : []) + day + [Step(starts: set, picture: 0)]
    }

    /// The sun's upper edge meets the horizon at this height of its middle, as the air bends its light.
    private static let edge = -0.833

    private static func above(_ home: GeoCoordinate, _ date: Date) -> Bool { FilmSolar.position(at: home, taken: date).elevation > edge }

    /// When the sun rises and sets between two times, to the second.
    private static func sun(at home: GeoCoordinate, from start: Date, to end: Date) -> (rise: Date?, set: Date?) {
        var rise: Date?, set: Date?, last = start, up = above(home, start)
        while last < end {
            let next = min(last + 600, end), now = above(home, next)
            if now != up {
                var low = last, high = next
                while high.timeIntervalSince(low) > 1 {
                    let middle = low + high.timeIntervalSince(low) / 2
                    if above(home, middle) == up { low = middle } else { high = middle }
                }
                if now { rise = rise ?? high } else { set = high }
            }
            (last, up) = (next, now)
        }
        return (rise, set)
    }
}
