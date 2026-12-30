import Foundation

/// Where the user slept, as far as the photos tell. Whoever works in another town, or moved, has photos in two towns on one day, or in one
/// week. Not the number of photos tells which of them is home, but the nights.
///
/// By the sun at the place of each photo: the clock of the calendar may be the one of another country, and its midnight fall into the evening.
struct Nights {
    /// Per photo day the place of the last photo taken from five in the afternoon on. None: nobody knows where that day ended.
    private(set) var evenings: [Date: GeoCoordinate] = [:]
    /// Two photos one after the other with a night or two between them, and the day of the first: at the same town, the user slept there.
    private(set) var between: [(day: Date, places: [GeoCoordinate])] = []
    private var last: (date: Date, place: GeoCoordinate)?

    /// - Precondition: photos are added in time order.
    mutating func add(_ date: Date, at place: GeoCoordinate, in calendar: Calendar) {
        let hour = Self.hours(date, at: place), ofTheDay = hour - 24 * (hour / 24).rounded(.down)
        if ofTheDay >= 17 { evenings[calendar.startOfDay(for: date.addingTimeInterval((17 - ofTheDay) * 3_600))] = place }
        // A night is over at four: a photo at one o'clock belongs to the evening before.
        if let last, 1...2 ~= ((hour - 4) / 24).rounded(.down) - ((Self.hours(last.date, at: last.place) - 4) / 24).rounded(.down) {
            between.append((calendar.startOfDay(for: last.date), [last.place, place]))
        }
        last = (date, place)
    }

    private static func hours(_ date: Date, at place: GeoCoordinate) -> Double { date.timeIntervalSinceReferenceDate / 3_600 + place.longitude / 15 }
}

// MARK: - 4. From one home to the next

extension HabitualArea {
    /// Per home of `seen` (its days with any photo there) the days that count for it. Of the days with photos at more than one home those
    /// where the user was there in the evening. Without a photo in the evening nobody knows, and the day counts for each of them.
    func daysAtHome(_ seen: [Int: [Int]], _ nights: Nights) -> [Int: [Int]] {
        var homes = [Int: [Int]]()
        for (home, list) in seen { for index in list { homes[index, default: []].append(home) } }
        return Dictionary(uniqueKeysWithValues: seen.map { home, list in
            (home, list.filter { index in
                guard let others = homes[index], others.count > 1, let evening = nights.evenings[days[index].day] else { return true }
                let (distance, nearest) = others.map { (GeoMath.distance(evening, centers[$0]), $0) }.min { $0 < $1 }!
                return distance > homeRadius || nearest == home
            })
        })
    }

    /// `homes` without the weeks at a new home in which the user still came back to the one before, from five weeks (`livingDays`) up to
    /// a year. With a night there in three weeks of four they work away and come home at weekends: they have not moved yet, as with every
    /// time away that ends with a return (E30-83), and the weeks away are trips with the question „Bist du hier öfter?“ (E30-72).
    /// `both`: with two days there in three weeks of four, but no nights, they live in one town and go to the other for work. The photos do
    /// not tell more, and no day at either is time away, as with every daily commute (E30-91 R7).
    func withoutWeeksAway(_ homes: [Period], _ seen: [Int: [Int]], _ nights: Nights) -> (homes: [Period], both: [(days: Range<Date>, homes: [Int])]) {
        var result: [Period] = [], both: [(days: Range<Date>, homes: [Int])] = []
        for var home in homes {
            guard let place = result.last?.place, let new = home.place else { result.append(home); continue }
            func week(_ day: Date) -> Int { daysBetween(home.start, day) / 7 }
            let back = seen[place]!.map { days[$0].day }.filter { home.start...home.end ~= $0 }
            let slept = Set(nights.between.lazy.filter { night in
                home.start..<home.end ~= night.day && night.places.allSatisfy {
                    let away = GeoMath.distance($0, centers[place])
                    return away <= homeRadius && away < GeoMath.distance($0, centers[new])
                }
            }.map { week($0.day) })
            if let last = Self.mostWeeks(slept), last + 1 >= Self.livingDays / 7, let end = back.last(where: { week($0) <= last }) {
                result[result.count - 1].end = end
                guard let start = seen[new]!.first(where: { days[$0].day > end }).map({ days[$0].day }), start <= home.end,
                      daysBetween(start, home.end) + 1 >= Self.livingDays else { continue }
                home.start = start
            } else if let last = Self.mostWeeks(Set(Dictionary(grouping: back, by: week).filter { $1.count > 1 }.keys)),
                      let end = calendar.date(byAdding: .day, value: (last + 1) * 7, to: home.start) {
                both.append((home.start..<end, [place, new]))
            }
            result.append(home)
        }
        return (result, both)
    }

    /// The last week up to which three of four are in `weeks`, counted from 0; nil without one or after more than a year.
    private static func mostWeeks(_ weeks: Set<Int>) -> Int? {
        let list = weeks.sorted()
        return list.indices.last { ($0 + 1) * 4 >= (list[$0] + 1) * 3 }.map { list[$0] }.flatMap { ($0 + 1) * 7 <= yearAway ? $0 : nil }
    }

    /// The day of a move is at both homes: the last morning at the old one, or the first evening at the new one after a holiday, is no time
    /// away (random libraries move 20055, 30332). So both are home on the first day at the new one, and on the days right before it, three
    /// weeks (`stayGap`) at most: those there since the last one at the old home, and those with photos in both flats. Days there before
    /// the user was at the old home again are a visit. `seen`: per home the days with any photo there.
    func movingDays(_ seen: [Int: [Int]]) -> [(days: Range<Date>, homes: [Int])] {
        zip(periods, periods.dropFirst()).compactMap { old, new in
            guard let left = old.place, let home = new.place, let end = calendar.date(byAdding: .day, value: 1, to: new.start) else { return nil }
            let atOld = Set(seen[left]!), atNew = Set(seen[home]!)
            var first = new.start, wasBack = false
            for index in days.indices.reversed() where days[index].day < new.start {
                let (wasThere, isBack) = (atNew.contains(index), atOld.contains(index))
                if daysBetween(days[index].day, new.start) > Self.stayGapDays || isBack && !wasThere || wasBack && wasThere && !isBack { break }
                if wasThere { (first, wasBack) = (days[index].day, isBack) }
            }
            return (first..<end, [left, home])
        }
    }
}
