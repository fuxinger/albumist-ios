import Foundation
import AlbumistCore

/// When which country gets its colour in „Deine Welt“ (E30-111): at once on opening (`bloom`), or year by year over the button
/// „2011 bis heute“ (`steps`). Built from the one count (`Passport`, so `TravelCount`): the same countries in the same order as
/// in the passport.
public struct EarthStory: Hashable, Sendable {
    /// A country's first visit.
    public struct Visit: Hashable, Sendable {
        public var code: String
        /// Which country it was: the passport's number.
        public var number: Int
        public var year: Int
        /// Where the colour starts: where the first trip there was.
        public var place: GeoCoordinate

        public init(code: String, number: Int, year: Int, place: GeoCoordinate) {
            self.code = code
            self.number = number
            self.year = year
            self.place = place
        }
    }

    /// One stop of the story: the countries that get their colour there, and what stands above the cards.
    public struct Step: Hashable, Sendable {
        public var year: Int
        public var visits: [Visit]

        public var words: Words {
            switch visits.count {
            case 1: .country(code: visits[0].code, number: visits[0].number)
            case 2: .two(visits[0].code, visits[1].code)
            default: .several(visits.count)
            }
        }
    }

    public enum Words: Hashable, Sendable {
        /// „Italien · 2. Land“
        case country(code: String, number: Int)
        /// „Italien und Island“
        case two(String, String)
        /// „5 neue Länder“
        case several(Int)
    }

    /// By number.
    public var visits: [Visit]
    /// More countries than this: one stop for each year, or nobody watches to the end.
    public static let longest = 12

    public init(visits: [Visit]) {
        self.visits = visits.sorted { ($0.number, $0.code) < ($1.number, $1.code) }
    }

    /// The stops of „2011 bis heute“: each country one, and with many countries each year one.
    public var steps: [Step] {
        guard visits.count > Self.longest else { return visits.map { Step(year: $0.year, visits: [$0]) } }
        return visits.reduce(into: []) { steps, visit in
            if steps.last?.year == visit.year { steps[steps.count - 1].visits.append(visit) } else { steps.append(Step(year: visit.year, visits: [visit])) }
        }
    }

    /// There is a story to tell: two countries at least. With one, opening tells it all.
    public var isWorthTelling: Bool { visits.count >= 2 }

    // MARK: Opening

    /// The countries that get their colour on opening, each with the seconds it waits: those `seen` does not hold. The first time
    /// that is every country, all of them on their way within half a second.
    public func bloom(seen: Set<String>) -> [(visit: Visit, after: Double)] {
        let new = visits.filter { !seen.contains($0.code) }
        return new.enumerated().map { ($0.element, 0.5 * Double($0.offset) / Double(new.count)) }
    }

    // MARK: Colour

    /// How far the colour has come `seconds` after it started, as an angle round the place it starts from: fast first, then slower.
    /// Nil once the whole country has it.
    public static func reach(after seconds: Double, whole: Double) -> Double? {
        guard seconds < duration(whole: whole) else { return nil }
        let t = max(0, seconds / duration(whole: whole))
        return whole * 1.25 * (1 - pow(1 - t, 3)) + 0.004
    }

    /// Large countries take a little longer.
    public static func duration(whole: Double) -> Double { whole > 0.6 ? 1.25 : 0.85 }

    /// Half a country's width as an angle, from its area: near enough to frame it (Italy 0.086, Iceland 0.05, Denmark 0.033).
    public static func halfWidth(squareKilometers: Double?) -> Double {
        guard let squareKilometers, squareKilometers > 0 else { return 0.02 }
        return min(0.36, max(0.01, squareKilometers.squareRoot() / 6_371))
    }

    /// The farthest a country's land lies from `place`, as an angle: when the colour has come that far, all of it has it.
    /// Overseas land far away gets it with the rest (at most a quarter of the way round the earth).
    public static func whole(from place: GeoCoordinate, rings: [[GeoCoordinate]]) -> Double {
        let from = GlobeVector(place)
        let farthest = rings.lazy.flatMap { $0 }.map { from.angle(to: GlobeVector($0)) }.max() ?? 0.3
        return min(.pi / 2, max(0.02, farthest))
    }
}
