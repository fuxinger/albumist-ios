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

// MARK: - 4. From one home to the next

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
