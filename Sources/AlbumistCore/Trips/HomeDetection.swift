import Foundation

/// Where the user lived when, found from the photos alone: what trips and the ring ask (`HomeReference`).
protocol HomeDetection: Sendable {
    /// Instants where a long time away is split: the user moved on from one place they stayed at for weeks to the next.
    var movedOn: [Date] { get }
    /// The home at the end of the library.
    var today: DetectedHome? { get }
    /// Without one, the place to ask „Dein Zuhause?“ about.
    var likely: DetectedHome? { get }
    /// The one home at `date`: where the user lived, without a second place of everyday life.
    func main(at date: Date) -> GeoCoordinate?
    /// The centres of the homes at `date`, and the distance to the nearest of them.
    func centers(at date: Date) -> [GeoCoordinate]
    func distanceToUsualHome(_ coordinate: GeoCoordinate, at date: Date) -> Double
    /// Where the user lived all the same who said „Kein Zuhause“ (Z360), and the homes at `date` that are such a place.
    func lived() -> LivedPlaces
    func centers(at date: Date, of lived: LivedPlaces) -> [GeoCoordinate]
    /// The same life once the user said that they live at `chosen` since `day`.
    func visits(at chosen: GeoCoordinate, before day: Date) -> any HomeDetection
}

extension HomeDetection {
    var likely: DetectedHome? { nil }
    func visits(at chosen: GeoCoordinate, before day: Date) -> any HomeDetection { self }
}

/// Where the user lived all the same who said „Kein Zuhause“, and when.
struct LivedPlaces: Sendable {
    var spans: [Int: [ClosedRange<Date>]] = [:]
    /// `HomeDetection.movedOn` for them: from one place they lived at to the next.
    var movedOn: [Date] = []
}

/// How the home is found in a library. Stored with the trips and the suggestions: when it changes, the trips the user chose or named go on
/// being found the way they were (`TripsAsBefore`).
public enum HomeRule: String, Sendable, Codable {
    /// Where the user spent the time (`HabitualArea`).
    case time
    /// Where a quarter of the photo days are (`CommuterArea`), for whoever goes to and fro every week. Every library until 30.12.2026.
    case photoDays

    /// The other of the two.
    public var other: HomeRule { self == .time ? .photoDays : .time }

    /// The rule for these photos, in time order.
    init(for assets: [AssetSnapshot], calendar: Calendar) { self = WeeklyReturns.areShown(by: assets, calendar: calendar) ? .photoDays : .time }

    /// Where the user lived when. A place the user is often at counts like the habitual area, at every time: its stays are not trips, and an
    /// excursion from there starts there. A place the user called trips keeps its short stays away (Z219).
    /// - Precondition: `assets` are in time order (`TripDetector.located`).
    func detection(assets: [AssetSnapshot], calendar: Calendar, configuration: TripDetector.Configuration,
                   places: RecurringPlaceAnswers) -> any HomeDetection {
        let (window, radius) = (configuration.homeWindowDays, configuration.homeRadiusMeters)
        let (often, trips) = (places.oftenHere.map(\.center), places.staysAreTrips.map(\.center))
        return switch self {
        case .time: HabitualArea(assets: assets, calendar: calendar, windowDays: window, homeRadius: radius, extraHomes: often, tripPlaces: trips)
        case .photoDays: CommuterArea(assets: assets, calendar: calendar, windowDays: window, homeRadius: radius, extraHomes: often, tripPlaces: trips)
        }
    }
}

/// Whether the photos show someone who goes to and fro between two places week after week: work in another town, a partner or a flat for the
/// weekends, the old town after a move. The photos do not tell which of the two is home, so for them the detection stays as it was
/// (`CommuterArea`).
///
/// Four weeks of thirteen in which they came to the one place from the other are enough, at any time of the library: also whoever is home
/// every second or third weekend only. With four of six those were not seen, and their weekends at home became trips (round 10 of the check).
/// Once shown it stays: the photos of the past do not change, and newer ones change no place here (each photo is at the place of the one
/// before, at the first within `reach` or at a new one). So a few photos more do not switch the detection back and forth.
enum WeeklyReturns {
    static let weeks = 4, within = 13
    /// Photos this close to the first one of a place are at it: a town and its suburbs.
    static let reach = 20_000.0

    static func areShown(by assets: [AssetSnapshot], calendar: Calendar) -> Bool {
        let days = photoDays(assets, calendar)
        // Only a place with photos in that many weeks can be one of the two.
        var weeksAt = [Int: Set<Int>]()
        for day in days { for place in day.places { weeksAt[place, default: []].insert(day.week) } }
        let often = weeksAt.filter { hasEnough($0.value) }.keys.sorted()
        for one in often {
            for other in often where other != one {
                let both = days.filter { $0.places.contains(one) || $0.places.contains(other) }
                let arrivals = zip(both, both.dropFirst()).filter { !$0.places.contains(one) && $1.places.contains(one) }.map { $1.week }
                if hasEnough(Set(arrivals)) { return true }
            }
        }
        return false
    }

    /// Whether `weeks` of these weeks are `within` weeks.
    private static func hasEnough(_ list: Set<Int>) -> Bool {
        let list = list.sorted()
        return list.indices.dropFirst(weeks - 1).contains { list[$0] - list[$0 - weeks + 1] < within }
    }

    /// Per day with photos its week, from Monday to Sunday, and the places of its photos.
    private static func photoDays(_ assets: [AssetSnapshot], _ calendar: Calendar) -> [(week: Int, places: Set<Int>)] {
        var firsts: [GeoCoordinate] = [], days: [(week: Int, places: Set<Int>)] = [], nextDay = Date.distantPast, last = 0
        for asset in assets {
            guard let place = asset.usableLocation, let date = asset.creationDate else { continue }
            // A photo within reach of the place of the one before is still there.
            if firsts.isEmpty || GeoMath.distance(firsts[last], place) > reach {
                // The latitude alone (111 km a degree) tells most places apart, and faster.
                last = firsts.firstIndex { abs($0.latitude - place.latitude) * 110_000 <= reach && GeoMath.distance($0, place) <= reach } ?? firsts.count
                if last == firsts.count { firsts.append(place) }
            }
            if date >= nextDay {
                let start = calendar.startOfDay(for: date)
                nextDay = calendar.date(byAdding: .day, value: 1, to: start) ?? date
                days.append((Int((Double(HabitualArea.dayNumber(start, in: calendar)) / 7).rounded(.down)), []))
            }
            days[days.count - 1].places.insert(last)
        }
        return days
    }
}
