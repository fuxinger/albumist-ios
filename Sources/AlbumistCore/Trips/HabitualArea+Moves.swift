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

    /// The weeks in which the user was at two homes, given by their days (indices of `days`): from the first to the last of nine, more than
    /// two months, in no more than twelve, if those are `enough`.
    private func weeksWithBoth(_ one: [Int], _ other: [Int], if enough: (ClosedRange<Int>) -> Bool = { _ in true }) -> [ClosedRange<Int>] {
        let weeks = Set(one.map(week)).intersection(other.map(week)).sorted()
        var spans: [ClosedRange<Int>] = []
        for (first, last) in zip(weeks, weeks.dropFirst(8)) where last - first < 12 && enough(first...last) {
            if let before = spans.last, first <= before.upperBound + 1 { spans[spans.count - 1] = before.lowerBound...last } else { spans.append(first...last) }
        }
        return spans
    }

    /// From Monday to Sunday, counted from 1 January 2001.
    private func week(_ index: Int) -> Int { Int((Double(days[index].number) / 7).rounded(.down)) }

    /// Whether the user was at a place, given by its days, as long as at the `other` in these weeks (`timeAtHome`).
    private func isHalf(_ there: [Int], of other: [Int], in weeks: ClosedRange<Int>) -> Bool {
        let there = Set(there.filter { weeks ~= week($0) }), other = Set(other.filter { weeks ~= week($0) }), seen = there.union(other).sorted()
        let at: [[Int]] = seen.map { (there.contains($0) ? [1] : []) + (other.contains($0) ? [-1] : []) }
        return zip(at, timeAtHome(seen, at)).reduce(0) { sum, day in zip(day.0, day.1).reduce(sum) { $0 + $1.0 * $1.1 } } >= 0
    }

    /// Per place the time in which it was one of two homes: weeks with photos at both, where home was at one of them once (`named`), and the
    /// user was at the other for half of that time at least, or lived there, too. Whoever moved and is in the old town every week, for
    /// work or friends, leaves the same photos as someone who works away and comes home at weekends, so neither place is time away. A flat
    /// for the weekends is, and so are the first visits after a move: both stay trips (E30-72). So do the days at a place the user called
    /// trips (Z219). Only the weeks around decide: whatever comes later, these days are no trips again.
    func weeksAtBoth(_ named: Set<Int>, _ seen: [Int: [Int]], _ atHome: [Int: [Int]]) -> [Int: [ClosedRange<Date>]] {
        func day(_ number: Int) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: number - days[0].number, to: days[0].day) ?? days[0].day)
        }
        let called = places(near: tripPlaces)
        var result: [Int: [ClosedRange<Date>]] = [:]
        for home in named {
            for (place, there) in seen where place > home || !named.contains(place) {
                let spans = weeksWithBoth(seen[home]!, there) { named.contains(place) || isHalf(atHome[place]!, of: atHome[home]!, in: $0) }
                for place in [home, place] where !spans.isEmpty && !called.contains(place) {
                    result[place, default: []] += spans.map { day($0.lowerBound * 7)...day($0.upperBound * 7 + 6) }
                }
            }
        }
        return result
    }

    /// `homes` without the weeks at the next one that ended at the one before nearly every week: a time away with a return, up to the last
    /// of these weeks (E30-83). Home moves after them, if the user was more at the next one from then on; whoever works in one town and
    /// then in another, and is back every weekend, lives where they come back to. `named` tells which weeks were the move.
    func withoutWeeksAway(_ homes: [Period], _ named: [Named], _ atHome: [Int: [Int]]) -> [Period] {
        var result: [Period] = []
        for (number, home) in homes.enumerated() {
            if let old = result.last?.place, let new = home.place, let move = named.first(where: { $0.home == new && days[$0.on].day >= home.start }),
               let weeks = weeksWithBoth(atHome[old]!, atHome[new]!).last(where: { $0.overlaps(week(move.since)...week(move.on)) }) {
                let last = atHome[old]!.last { week($0) <= weeks.upperBound }!, next = number + 1 < homes.count ? homes[number + 1].start : .distantFuture
                func after(_ list: [Int]) -> [Int] { list.filter { $0 > last && days[$0].day < next } }
                let there = after(atHome[new]!), back = after(atHome[old]!), moved = there.count > back.count
                result[result.count - 1].end = days[moved ? last : back.last ?? last].day
                if moved { result.append(Period(place: new, start: days[there[0]].day, end: home.end)) }
            } else if result.last?.place == home.place, !result.isEmpty {
                result[result.count - 1].end = home.end
            } else {
                result.append(home)
            }
        }
        return result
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
