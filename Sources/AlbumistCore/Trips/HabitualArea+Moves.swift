import Foundation

/// Where the days ended, as far as the photos tell. Whoever works in another town, or moved, has photos in two towns on one day, and not the
/// number of photos tells which of them is home, but the evening.
///
/// By the sun at the place of each photo: the clock of the calendar may be the one of another country, and its midnight fall into the evening.
struct Evenings {
    /// Per photo day the place of the last photo taken from five in the afternoon on. None: nobody knows where that day ended.
    private(set) var places: [Date: GeoCoordinate] = [:]

    /// - Precondition: photos are added in time order.
    mutating func add(_ date: Date, at place: GeoCoordinate, in calendar: Calendar) {
        let hour = date.timeIntervalSinceReferenceDate / 3_600 + place.longitude / 15, ofTheDay = hour - 24 * (hour / 24).rounded(.down)
        if ofTheDay >= 17 { places[calendar.startOfDay(for: date.addingTimeInterval((17 - ofTheDay) * 3_600))] = place }
    }
}

// MARK: - 4. From one home to the next, and two at once

extension HabitualArea {
    /// Per home of `seen` (its days with any photo there) the days that count for it. Of the days with photos at more than one home those
    /// where the user was there in the evening. Without a photo in the evening nobody knows, and the day counts for each of them.
    func daysAtHome(_ seen: [Int: [Int]], _ evenings: Evenings) -> [Int: [Int]] {
        var homes = [Int: [Int]]()
        for (home, list) in seen { for index in list { homes[index, default: []].append(home) } }
        return Dictionary(uniqueKeysWithValues: seen.map { home, list in
            (home, list.filter { index in
                guard let others = homes[index], others.count > 1, let evening = evenings.places[days[index].day] else { return true }
                let (distance, nearest) = others.map { (GeoMath.distance(evening, centers[$0]), $0) }.min { $0 < $1 }!
                return distance > homeRadius || nearest == home
            })
        })
    }

    /// The weeks in which the user went to and fro between two places, given by their days (indices of `days`): from the first to the last of
    /// nine, more than two months, in no more than twelve, in which they came there from the other. So a visit from Saturday to Monday is
    /// one week, not two. A week with photos only elsewhere, on a holiday, does not count.
    private func weeksToAndFro(_ one: [Int], _ other: [Int]) -> [ClosedRange<Int>] {
        let (one, other) = (Set(one), Set(other)), both = one.union(other).sorted()
        func arrivals(at place: Set<Int>) -> Set<Int> {
            Set(zip(both, both.dropFirst()).filter { !place.contains($0) && place.contains($1) }.map { week($1) })
        }
        let weeks = [arrivals(at: one), arrivals(at: other)].max { $0.count < $1.count }!.sorted()
        guard weeks.count >= 9 else { return [] }
        let holidays = Set(days.indices.map(week)).subtracting(both.map(week)).sorted()
        var passed = 0, spans: [ClosedRange<Int>] = []
        let counted = weeks.map { week in
            while passed < holidays.count, holidays[passed] < week { passed += 1 }
            return week - passed
        }
        for last in 8..<weeks.count where counted[last] - counted[last - 8] < 12 {
            let span = weeks[last - 8]...weeks[last]
            if let before = spans.last, span.lowerBound <= before.upperBound + 1 {
                spans[spans.count - 1] = before.lowerBound...span.upperBound
            } else { spans.append(span) }
        }
        return spans
    }

    /// From Monday to Sunday, counted from 1 January 2001.
    private func week(_ index: Int) -> Int { Int((Double(days[index].number) / 7).rounded(.down)) }

    /// On how many of the seven weekdays the user was at a place more often than at the `other` in these weeks, both given by their days.
    /// A photo every few days is enough to tell a working week there from a flat for the weekends.
    private func weekdays(at place: [Int], than other: [Int], in weeks: ClosedRange<Int>) -> Int {
        var more = [Int](repeating: 0, count: 7)
        for (list, sign) in [(place, 1), (other, -1)] {
            for index in list where weeks ~= week(index) { more[days[index].number - 7 * week(index)] += sign }
        }
        return more.count { $0 > 0 }
    }

    /// Per place the time in which it was one of two homes: weeks of going to and fro between a home (`lived`) and another one, or a place
    /// where the user was for the most part of these weeks, on four of the seven weekdays. Whoever moved and is in the old town every week,
    /// for work or friends, leaves the same photos as someone who works away and comes home at weekends, so neither place is time away. A
    /// flat for the weekends is, and so are the first visits after a move: both stay trips (E30-72). So do the days at a place the user
    /// called trips (Z219).
    func weeksAtBoth(_ lived: Set<Int>, _ seen: [Int: [Int]], _ atHome: [Int: [Int]]) -> [Int: [ClosedRange<Date>]] {
        func day(_ number: Int) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: number - days[0].number, to: days[0].day) ?? days[0].day)
        }
        let called = places(near: tripPlaces)
        var result: [Int: [ClosedRange<Date>]] = [:]
        for home in lived {
            for (place, there) in seen where place > home || !lived.contains(place) {
                let spans = weeksToAndFro(seen[home]!, there).filter { weeks in
                    lived.contains(place) || weekdays(at: atHome[place]!, than: atHome[home]!, in: weeks) >= 4
                }
                for place in [home, place] where !spans.isEmpty && !called.contains(place) {
                    // From the week before they first came back: they had moved, or begun to work there, then.
                    result[place, default: []] += spans.map { day($0.lowerBound * 7 - 7)...day($0.upperBound * 7 + 6) }
                }
            }
        }
        return result
    }

    /// `homes` without the time at the next one in which the user still came back to the one before nearly every week, in the evening: that is
    /// a time away with a return (E30-83), and whoever works in one town and then in another lives where they come back to. After the last
    /// of these weeks home moves once they were at the next one for five weeks (`livingDays`) more. `undecided`: until then both are home.
    func withoutWeeksAway(_ homes: [Period], _ atHome: [Int: [Int]]) -> (homes: [Period], undecided: [(days: Range<Date>, homes: [Int])]) {
        var result: [Period] = [], undecided: [(days: Range<Date>, homes: [Int])] = []
        for (number, home) in homes.enumerated() {
            guard let old = result.last?.place, let new = home.place, old != new else {
                if result.isEmpty || home.place != result[result.count - 1].place { result.append(home) } else { result[result.count - 1].end = home.end }
                continue
            }
            let next = number + 1 < homes.count ? homes[number + 1].start : .distantFuture
            let there = atHome[new]!.filter { home.start <= days[$0].day && days[$0].day < next }
            let back = atHome[old]!.filter { home.start <= days[$0].day && days[$0].day < next }
            /// Whether the user was `livingDays` more at the new home than at the old one after the day `first` and before `last`.
            func moved(after first: Int, before last: Int) -> Bool {
                let isBetween = { (index: Int) in first < index && index < last }
                return timeMore(there.filter(isBetween), than: back.filter(isBetween)) >= 2 * Self.livingDays
            }
            var last = -1 // the last evening at the old home in such weeks, if any
            for weeks in weeksToAndFro(back, there) {
                let isIn = { (index: Int) in weeks ~= self.week(index) }
                guard let first = back.first(where: isIn), !moved(after: last, before: first) else { break }
                last = back.last(where: isIn)!
            }
            if last < 0 { result.append(home) } else if moved(after: last, before: .max), let start = there.first(where: { $0 > last }) {
                result[result.count - 1].end = days[last].day
                result.append(Period(place: new, start: days[start].day, end: home.end))
            } else {
                result[result.count - 1].end = days[back.last!].day
                if let end = there.last(where: { $0 > last }), let after = calendar.date(byAdding: .day, value: 1, to: days[end].day) {
                    undecided.append((days[last].day..<after, [old, new]))
                }
            }
        }
        return (result, undecided)
    }

    /// How many half days more the user was at a place than at the `other`, both given by their days (`timeAtHome`).
    private func timeMore(_ there: [Int], than other: [Int]) -> Int {
        let there = Set(there), other = Set(other), seen = there.union(other).sorted()
        let at: [[Int]] = seen.map { (there.contains($0) ? [1] : []) + (other.contains($0) ? [-1] : []) }
        return zip(at, timeAtHome(seen, at)).reduce(0) { sum, day in zip(day.0, day.1).reduce(sum) { $0 + $1.0 * $1.1 } }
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
