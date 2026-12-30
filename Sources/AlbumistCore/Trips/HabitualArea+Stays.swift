import Foundation

/// A stay at one place: its first and last photo day and the indices of the days between.
extension HabitualArea {
    struct Stay { let place: Int; let start: Date; let end: Date; let days: Range<Int> }

    /// The stays at `place`: its photo days split where they lie more than `stayGap` apart. Only
    /// stays in which the place holds at least half the photo days (the user was there then, not
    /// next to another home).
    func stays(at place: Int) -> [Stay] {
        stretches(at: place).filter { stay in stay.days.count { days[$0].place == place } * 2 >= stay.days.count }
    }

    /// The same however many photo days elsewhere are between.
    func stretches(at place: Int) -> [Stay] {
        let list = daysAt[place]
        var result: [Stay] = [], first = 0
        for i in list.indices where i + 1 == list.count || days[list[i + 1]].number - days[list[i]].number > Self.stayGapDays {
            result.append(Stay(place: place, start: days[list[first]].day, end: days[list[i]].day, days: list[first]..<list[i] + 1))
            first = i + 1
        }
        return result
    }

    /// The day after each stay away of at least `minimum` days that is followed by another one elsewhere,
    /// with no day at home (`isHome`) in between.
    func movedOn(after minimum: Int, isHome: (GeoCoordinate, Date) -> Bool) -> [Date] {
        let settled = centers.indices.flatMap { place in
            stays(at: place).filter { daysBetween($0.start, $0.end) >= minimum && !isHome(centers[place], $0.start) }
        }.sorted { ($0.start, $0.place) < ($1.start, $1.place) }
        return zip(settled, settled.dropFirst()).compactMap { a, b in
            guard a.end < b.start, a.place != b.place,
                  !(a.days.upperBound..<b.days.lowerBound).contains(where: { isHome(days[$0].coordinate, days[$0].day) }) else { return nil }
            return calendar.date(byAdding: .day, value: 1, to: a.end)
        }
    }
}

// MARK: - A second place of everyday life

extension HabitualArea {
    /// Beside home the places the user was at week after week, and when: with at least two photo days a week for more than a year
    /// (`maximumSojourn`: whoever is somewhere for longer than that lives there, too), or going there from home and back on three days
    /// a week for two months, a commute (Fuchs 17.12.2026, E30-91 R7: „nur ein Album für den Ort, keine Frage“). Everything less is
    /// trips with the question „Bist du hier öfter?“ (Fuchs 16.12.2026, E30-72: „Immer Reisen, mit Rückfrage“).
    func everydayPlaces(_ passed: PlacesPassed) -> [Int: [ClosedRange<Date>]] {
        let called = places(near: tripPlaces)
        var result: [Int: [ClosedRange<Date>]] = [:]
        for place in centers.indices where !called.contains(place) {
            let spans = stretches(at: place).filter { stay in
                let there = stay.days.filter { days[$0].place == place && home(at: days[$0].day) != place }
                guard let first = there.first, let last = there.last else { return false }
                let length = days[last].number - days[first].number, weeks = Double(length + 1) / 7
                guard length >= Self.livedDays, Self.presence(there.map { days[$0].number }) * 4 >= length * 3 else { return false }
                if length > Self.yearAway { return Double(there.count) >= weeks * 2 }
                let fromHome = (first...last).count { index in
                    guard let home = home(at: days[index].day), home != place else { return false }
                    return passed.isAt(home, on: index) && passed.isAt(place, on: index)
                }
                return Double(fromHome) >= weeks * 3
            }
            if !spans.isEmpty { result[place] = spans.map { $0.start...$0.end } }
        }
        return result
    }
}

// MARK: - Every place of a day

/// A day belongs to the place of most of its photos (`HabitualArea.Day`), but whoever works in another town or moves was at two. This tells
/// on which days there is any photo at a place: within reach of home, and nearer to it than to the place of the day.
struct PlacesPassed {
    let days: [HabitualArea.Day]
    let centers: [GeoCoordinate]
    /// Per day its photos, and how far the last of them is from the place of the day.
    let photos: [[GeoCoordinate]]
    let reach: [Double]
    let homeRadius: Double

    init(days: [HabitualArea.Day], centers: [GeoCoordinate], photos: [Date: [GeoCoordinate]], homeRadius: Double) {
        (self.days, self.centers, self.homeRadius) = (days, centers, homeRadius)
        self.photos = days.map { photos[$0.day] ?? [] }
        reach = zip(days, self.photos).map { day, photos in photos.reduce(0) { max($0, GeoMath.distance($1, day.coordinate)) } }
    }

    func isAt(_ place: Int, on index: Int) -> Bool {
        let day = days[index], center = centers[place]
        if day.place == place { return true }
        guard GeoMath.distance(day.coordinate, center) <= reach[index] + homeRadius else { return false }
        let main = day.place < 0 ? day.coordinate : centers[day.place]
        return photos[index].contains { photo in
            let away = GeoMath.distance(photo, center)
            return away <= homeRadius && away < GeoMath.distance(photo, main)
        }
    }

    /// The days with a photo at `place`, as indices of `days`.
    func days(at place: Int) -> [Int] { days.indices.filter { isAt(place, on: $0) } }

    /// Of the days with photos at more than one home (`anyPhoto`: per home its days) only those where the user slept there: the last photo of
    /// the evening tells. Without a photo in the evening nobody knows, and the day counts for each of them.
    func nights(_ anyPhoto: [Int: [Int]], evenings: [Date: GeoCoordinate]) -> [Int: [Int]] {
        var homes = [Int: [Int]]()
        for (home, list) in anyPhoto { for index in list { homes[index, default: []].append(home) } }
        return Dictionary(uniqueKeysWithValues: anyPhoto.map { home, list in
            (home, list.filter { index in
                guard let others = homes[index], others.count > 1, let evening = evenings[days[index].day] else { return true }
                let away = others.map { (home: $0, distance: GeoMath.distance(evening, centers[$0])) }.min { ($0.distance, $0.home) < ($1.distance, $1.home) }!
                return away.distance > homeRadius || away.home == home
            })
        })
    }

    /// From five in the afternoon by the sun at `place`: the clock of the calendar may be the one of another country.
    static func isEvening(_ date: Date, at place: GeoCoordinate) -> Bool {
        let hour = (date.timeIntervalSinceReferenceDate / 3_600 + place.longitude / 15).truncatingRemainder(dividingBy: 24)
        return (hour < 0 ? hour + 24 : hour) >= 17
    }
}
