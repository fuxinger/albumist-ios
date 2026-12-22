import Foundation

extension RecurringPlaces {
    /// Going to a place and back on this many days of one week is a commute.
    public static let commuteDays = 3

    /// To work and back day after day: Albumist does not ask „Bist du hier öfter?“ (Fuchs 17.12.2026, E30-91 R7: „nur ein
    /// Album für den Ort, keine Frage“; with five or six photos a day it did). Most stays begin and end on one day in a
    /// week with `commuteDays` such days. Weekends at a flat hold a night; day trips to a lake come once or twice a week,
    /// and one week of holidays with three of them makes no commute of a summer's.
    static func isCommute(_ stays: [(start: Date, end: Date)], at place: GeoCoordinate) -> Bool {
        let outings = stays.compactMap { stay -> Int? in
            let day = TripDetector.solarDay(stay.start, at: place)
            return day == TripDetector.solarDay(stay.end, at: place) ? day : nil
        }
        let days = Set(outings).sorted()
        guard days.count >= commuteDays else { return false }
        var working = Set<Int>()
        for last in days.indices.dropFirst(commuteDays - 1) where days[last] - days[last - commuteDays + 1] < 7 {
            working.formUnion(days[(last - commuteDays + 1)...last])
        }
        return outings.filter(working.contains).count * 2 > stays.count
    }
}
