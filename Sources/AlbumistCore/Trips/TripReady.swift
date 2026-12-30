import Foundation

/// "Deine Reise ist fertig" (A277, E30-236, Fuchs 30.12.2026, „Ja passt aber vorher nochmal gegenprüfen lassen. Dann machen“): once per
/// trip, on a morning after the user is home again. One of the reminders of trips (`TripReminders`): the same question and switch, the same list at
/// iOS, at most one of them in a week, and an anniversary keeps its week.
///
/// Told only on what shows that the trip is over. Measured on all 547 trips that count of 57 real libraries, asked every night (30.12.2026,
/// with the home detection of A249): 101 told, 99 of them with the right first and last day; 2 of 396 while they went on (photos from home
/// in the middle of the trip). The price: about one trip in five is told, as the others have no photo at home in time. The first idea,
/// "any later photo elsewhere", took a holiday flat for the end of the trip.
public enum TripReady {
    /// How many days ago the trip's last day is on that morning. Not sooner: a day without a photo, or one photo sent from home, looks like
    /// the end. Not later: then it is no news.
    public static let age = 3...14
    /// The photo at home after the trip was taken this near (metres) to one at home from before the trip. In some nights of a long trip the
    /// analysis takes the place of the trip for the home: that home was none before.
    public static let sameHome = 30_000.0

    /// A photo taken at home, with its day on its own clock.
    public struct HomePhoto: Hashable, Sendable {
        public var day: Int
        public var place: GeoCoordinate

        public init(day: Int, place: GeoCoordinate) {
            self.day = day
            self.place = place
        }
    }

    /// The trip to tell of and its morning; nil as long as nothing says that a trip is over. `taken`: the weeks that have a reminder.
    static func reminder(_ trips: [TripReminders.Trip], home: [HomePhoto], log: TripReminderLog, today: Int, minute: Int,
                         taken: Set<Int>) -> TripReminders.Reminder? {
        let next = minute < TripReminders.hour * 60 ? today : today + 1
        // The newest one only: an older one had its time.
        let newest = trips.filter { $0.counts && age.contains(next - $0.days.upperBound) }.max { a, b in
            (a.days.upperBound, a.days.lowerBound, a.id.rawValue) < (b.days.upperBound, b.days.lowerBound, b.id.rawValue)
        }
        guard let trip = newest, !trip.isOftenHere, log.mayTell(trip, today: today, minute: minute), isHomeAgain(after: trip.days, home, today: today),
              let day = (next...trip.days.upperBound + age.upperBound).first(where: { !taken.contains(TripReminders.week(of: $0)) }) else { return nil }
        return TripReminders.Reminder(trip: trip.id, days: trip.days, day: day)
    }

    /// A photo dated later than today says nothing: a camera with a wrong year would end every trip on its second day.
    static func isHomeAgain(after trip: ClosedRange<Int>, _ home: [HomePhoto], today: Int) -> Bool {
        let after = home.filter { $0.day > trip.upperBound && $0.day <= today }
        guard !after.isEmpty else { return false }
        // Thousands of photos at home stand in a few places: each about a kilometre once.
        struct Cell: Hashable { var latitude: Int, longitude: Int }
        func cell(_ place: GeoCoordinate) -> Cell {
            Cell(latitude: Int((place.latitude * 100).rounded()), longitude: Int((place.longitude * 100).rounded()))
        }
        var before: [Cell: GeoCoordinate] = [:], later: [Cell: GeoCoordinate] = [:]
        for photo in home where photo.day < trip.lowerBound { before[cell(photo.place)] = photo.place }
        for photo in after { later[cell(photo.place)] = photo.place }
        return later.values.contains { now in before.values.contains { GeoMath.distance(now, $0) <= sameHome } }
    }
}
