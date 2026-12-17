import Foundation

/// A place a stay away was at, from the first to the last photo of its days there.
public struct StayPlace: Hashable, Sendable, Codable {
    public var center: GeoCoordinate
    public var start: Date
    public var end: Date
}

extension RecurringPlaces {
    /// Where a stay mostly was: one point per day (`GeoMath.dayPoint`: where most of the day's
    /// photos were), then the centre of the day points that have the most other days within
    /// `radius`. A day trip from the holiday flat does not move the place; a road trip gets its
    /// longest stop.
    public static func mainPlace(of photos: [(date: Date, coordinate: GeoCoordinate)], calendar: Calendar,
                                 radius: Double = RecurringPlaceAnswers.matchRadiusMeters) -> GeoCoordinate? {
        places(of: photos, calendar: calendar, radius: radius, apart: .infinity).first?.center
    }

    /// The destinations of a stay: first where it mostly was (`mainPlace`), then, by the days there, each further place
    /// of at least one day (where most of the day's photos were) that is at least `apart` from every destination before
    /// it, as „zwei weit entfernte Ziele“ are (E30-69, `TripDetector.Configuration.farApartMeters`). A place that close
    /// to a destination is part of it, like the day trip from the holiday flat; the days at one place count once,
    /// however often the stay comes back to it (E30-73: no fragments counted up).
    public static func places(of photos: [(date: Date, coordinate: GeoCoordinate)], calendar: Calendar,
                              radius: Double = RecurringPlaceAnswers.matchRadiusMeters, apart: Double) -> [StayPlace] {
        guard !photos.isEmpty else { return [] }
        var perDay: [Date: [(date: Date, coordinate: GeoCoordinate)]] = [:]
        for photo in photos { perDay[calendar.startOfDay(for: photo.date), default: []].append(photo) }
        // The day's point as in the home detection (`GeoMath.dayPoint`): a sample over the whole
        // day in time order, not its first 15 photos (review 18.11.2026, G1-02).
        // Each day: where most of its photos were, from its first to its last photo.
        let days = perDay.keys.sorted().map { day -> StayPlace in
            let inTimeOrder = perDay[day]!.sorted {
                ($0.date, $0.coordinate.latitude, $0.coordinate.longitude) < ($1.date, $1.coordinate.latitude, $1.coordinate.longitude)
            }
            let coordinates = inTimeOrder.map(\.coordinate)
            return StayPlace(center: GeoMath.dayPoint(coordinates) ?? coordinates[0], start: inTimeOrder[0].date,
                             end: inTimeOrder[inTimeOrder.count - 1].date)
        }
        // Long journeys have a few hundred days at most: the square is cheap.
        let near = days.indices.map { day in days.indices.filter { GeoMath.distance(days[$0].center, days[day].center) <= radius } }
        var left = Array(repeating: true, count: days.count)
        var places: [StayPlace] = []
        while left.contains(true) {
            // The day with the most days left around it, the earliest of equals.
            var best: [Int] = []
            for day in days.indices where left[day] {
                let around = near[day].filter { left[$0] }
                if around.count > best.count { best = around }
            }
            for day in best { left[day] = false }
            let center = GeoMath.centroid(best.map { days[$0].center }) ?? days[best[0]].center
            if places.allSatisfy({ GeoMath.distance($0.center, center) >= apart }) {
                places.append(StayPlace(center: center, start: days[best[0]].start, end: days[best[best.count - 1]].end))
            }
            if apart == .infinity { break }
        }
        return places
    }
}
