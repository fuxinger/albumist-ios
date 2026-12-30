import AlbumistCore
import AlbumistSunWidget
import Foundation

/// A day of the sun widget (A254, E30-203): when the sun rises and sets at home, and which picture the widget shows from when on. Between
/// two pictures the sun stands still; that few pictures a day are enough was seen in the draft, and iOS lets a widget change only a few
/// dozen times a day.
public struct SunWidgetDay: Hashable, Sendable {
    public typealias Step = SunWidgetPlan.Step

    /// What one picture shows: a mix of two looks, and how much of the sun's way is done.
    public struct Picture: Hashable, Sendable {
        public var from: SunWidgetLight.Look
        public var to: SunWidgetLight.Look
        public var share: Double
        public var way: Double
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
        guard let home, abs((zone - home.longitude / 15).remainder(dividingBy: 24)) < SunWidgetPlan.farthest else {
            (sunrise, sunset, next) = (nil, nil, nil)
            steps = SunWidgetPlan.plainSteps(from: start, calendar: calendar)
            return
        }
        let today = Self.sun(at: home, from: start, to: end)
        next = Self.sun(at: home, from: end, to: after).rise
        guard let rise = today.rise, let set = today.set, rise < set else {
            // North of the Arctic Circle the sun stays up or down for weeks.
            (sunrise, sunset) = (nil, nil)
            let isUp = Self.above(home, start + end.timeIntervalSince(start) / 2)
            steps = isUp ? SunWidgetPlan.steps(from: start, rise: start, set: end) : [Step(starts: start, picture: 0)]
            return
        }
        (sunrise, sunset) = (rise, set)
        steps = SunWidgetPlan.steps(from: start, rise: rise, set: set)
    }

    /// The day as the widget reads it.
    public var plan: SunWidgetPlan.Day { SunWidgetPlan.Day(starts: start, ends: end, sunrise: sunrise, sunset: sunset, next: next, steps: steps) }

    /// The sun's upper edge meets the horizon at this height of its middle, as the air bends its light.
    private static let edge = -0.833

    private static func above(_ home: GeoCoordinate, _ date: Date) -> Bool { FilmSolar.position(at: home, taken: date).elevation > edge }

    /// When the sun rises and sets between two times, to the minute: these times lie in the folder shared with the widget, and from times to the
    /// second home could be worked out to 51 metres (BEFUNDE Z791).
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
                let minute = Date(timeIntervalSinceReferenceDate: (high.timeIntervalSinceReferenceDate / 60).rounded() * 60)
                if now { rise = rise ?? minute } else { set = minute }
            }
            (last, up) = (next, now)
        }
        return (rise, set)
    }
}
