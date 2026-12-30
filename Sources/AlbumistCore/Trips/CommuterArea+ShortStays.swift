import Foundation

// MARK: - Short stays away (Z193)

extension CommuterArea {
    /// Short stays away that the user came back from (Z193): under three weeks at a place that
    /// was habitual during the stay. The spread rule keeps one holiday from making its place
    /// habitual, but two holidays in one town a few months apart can be a quarter of the photo
    /// days of someone with few photos at home, over three weeks apart. Such a stay is time away
    /// when the nearest photo days before and after it at a then habitual place are at the same
    /// other place, and the user was at that place more in the year before and after: more days
    /// around its photo days, with as many, more photo days (`Presence`, Z218). Not the photo days
    /// alone, for the reason long stays compare months: eight days of holiday photos must not
    /// outweigh a photo day every week or two at home. Where these photo days find no such place, as
    /// at a home with few photo days or photographed in a few blocks (Z223, Z228), the place the
    /// user was at most in the year before and in the year after counts, when it is the same and the
    /// user was there at least as much as at the stay's place on each side, more on one
    /// (`placeBeforeAndAfter`). This holds however often the user comes back (Fuchs 15.12.2026,
    /// E30-53: „Nie ausblenden, nachfragen“, Z207). A place one goes to again and again can be a
    /// second home, or with few photos at home even the home; the photos cannot tell. From four
    /// arrivals within a year on, „Bist du hier öfter?“ asks about it (`RecurringPlaces`): the answer
    /// „Ja“ makes its stays no trips, the answer „Nein, das sind Reisen“ makes them time away without
    /// the comparison, also when the user is there more than at home in the year around them (Z219).
    /// It still needs the same other place before and after, and it never counts at the place the
    /// user is at most over the whole library (`answeredTripClusters`). Where the stay's place wins
    /// the comparison and nobody answered, its stays are no trips and Albumist does not ask about the
    /// place (docs/KNOWN_LIMITATIONS.md).
    func findShortStaysAway(_ allClusterDays: [[Date]]) -> [Sojourn] {
        let habitual = Set(homesByDay.values.joined()), answeredTrips = answeredTripClusters()
        var result: [Sojourn] = []
        for (cluster, list) in allClusterDays.enumerated() where habitual.contains(cluster) {
            for stay in stays(of: cluster, in: list, length: { $0 < Self.minimumHomeSpread })
            where stay.days.contains(where: { homesByDay[days[$0].day]?.contains(cluster) == true }) {
                guard let home = homeAround(stay, at: cluster, answeredTrips: answeredTrips) else { continue }
                result.append(Sojourn(cluster: cluster, start: stay.start, end: stay.end, home: home))
            }
        }
        return result
    }

    /// A town of holidays is no home on other days either (Z327). Its photo days made it habitual on days spent elsewhere,
    /// months later too: a holiday in the next town, within the home radius of it, was in no trip, and a journey that went on
    /// from there was cut in two. It leaves the lists of those days where another place is habitual. Where it is the only one,
    /// the day stays as it is: every place put in instead made other trips go wrong, the place with the most photo days for one
    /// is the old home after a move (second check of 22.12.2026). So no day away ever becomes one at home here.
    mutating func leaveOutHolidayTowns(_ allClusterDays: [[Date]], photos: [Date: [GeoCoordinate]]) {
        let towns = holidayTowns(allClusterDays).filter { isOnlyVisited($0, allClusterDays, photos: photos) }
        guard !towns.isEmpty else { return }
        for d in days {
            let others = homesByDay[d.day]?.filter { !towns.contains($0) } ?? []
            if !others.isEmpty { homesByDay[d.day] = others }
        }
    }

    /// Whether every day with a photo within a day trip of `town` (`photos`: per day) was one of a visit, or one at another habitual
    /// place over the home radius away. Whoever moves next to a town of former holidays has no other habitual place there at first, so
    /// the town stands for the new home. Without it the first weeks there became trips, so did photos at home on the day of a journey
    /// or of the move, and two journeys in a row became one (checks 3 to 5, 23.12.2026). Then nothing changes for this town on any day.
    func isOnlyVisited(_ town: Int, _ allClusterDays: [[Date]], photos: [Date: [GeoCoordinate]]) -> Bool {
        func isNear(_ place: GeoCoordinate, within reach: Double) -> Bool { GeoMath.distance(clusterCentroids[town], place) <= reach }
        let near = Set(clusterCentroids.indices.filter { isNear(clusterCentroids[$0], within: homeRadius) })
        let visits = visitDays(at: near, allClusterDays)
        return days.indices.allSatisfy { index in
            let d = days[index]
            if homesByDay[d.day]?.contains(d.cluster) == true { return !near.contains(d.cluster) }
            return (visits[index] ?? isVisit(index, near: town))
                || photos[d.day]?.contains(where: { isNear($0, within: TripDetector.dayTripReachMeters) }) != true
        }
    }

    /// Per day of a stay at one of `places`, the days elsewhere in between too: whether the stay is time away from home (`homeAround`).
    func visitDays(at places: Set<Int>, _ allClusterDays: [[Date]]) -> [Int: Bool] {
        let answeredTrips = answeredTripClusters()
        var result: [Int: Bool] = [:]
        for place in places {
            for stay in stays(of: place, in: allClusterDays[place], length: { _ in true }) {
                let isAway = homeAround(stay, at: place, answeredTrips: answeredTrips) != nil
                for index in stay.days { result[index] = isAway && result[index] != false }
            }
        }
        return result
    }

    /// A day near `town` in no stay there, at a place without enough photo days for one or on a journey: a visit when the nearest
    /// habitual places before and after it are the same, over the home radius from the town.
    func isVisit(_ index: Int, near town: Int) -> Bool {
        let day = days[index].day
        guard let before = nearestHabitualPlace(from: index - 1, step: -1, until: day.addingTimeInterval(-Self.returnHorizon)),
              before == nearestHabitualPlace(from: index + 1, step: 1, until: day.addingTimeInterval(Self.returnHorizon)) else { return false }
        return GeoMath.distance(clusterCentroids[before], clusterCentroids[town]) > homeRadius
    }

    /// The places habitual on some days and on none of their own photo days, all of them time away from home (`homeAround`).
    func holidayTowns(_ allClusterDays: [[Date]]) -> Set<Int> {
        var towns = Set(homesByDay.values.joined())
        for d in days where homesByDay[d.day]?.contains(d.cluster) == true { towns.remove(d.cluster) }
        guard !towns.isEmpty else { return [] }
        let answeredTrips = answeredTripClusters()
        return towns.filter { town in
            let visits = stays(of: town, in: allClusterDays[town], length: { _ in true })
            let there = visits.reduce(0) { sum, visit in sum + visit.days.filter { days[$0].cluster == town }.count }
            return there == allClusterDays[town].count && visits.allSatisfy { homeAround($0, at: town, answeredTrips: answeredTrips) != nil }
        }
    }

    /// The place the user came from and went back to (`placeBeforeAndAfter`) where `stay` is time away from it: over the
    /// home radius away, and theirs more than the stay's place in the year around, or the user called that place trips.
    func homeAround(_ stay: Stay, at cluster: Int, answeredTrips: Set<Int>) -> Int? {
        guard let found = placeBeforeAndAfter(stay, at: cluster),
              GeoMath.distance(clusterCentroids[found.place], clusterCentroids[cluster]) > homeRadius else { return nil }
        let lower = stay.start.addingTimeInterval(-Self.returnHorizon), upper = stay.end.addingTimeInterval(Self.returnHorizon)
        let away = answeredTrips.contains(cluster)
            || (found.returned ? cameBack(to: found.place, from: cluster, stay: stay)
                         : presence(of: found.place, from: lower, to: upper) > presence(of: cluster, from: lower, to: upper))
        return away ? found.place : nil
    }

    /// The same other place before and after `stay`: the nearest habitual one on both sides as before Z223, otherwise
    /// (`returned`) the place the user was at most in the year before the stay and in the year after it, habitual then
    /// or not. A home with few photo days is not habitual around many holidays at one place (Z223), a home photographed
    /// in a few blocks a year never is (Z228): the holidays stayed habitual, without a trip and without a question
    /// (E30-53). Not the nearest photo day elsewhere: a stop on the way, a day trip after coming home or a town next to
    /// the holiday place stood for home (Fable, round 1). Within the home radius of the stay's place, that place makes
    /// the stay one at home: days at a second place 20 km from home are no trips (Fable, round 2).
    func placeBeforeAndAfter(_ stay: Stay, at cluster: Int) -> (place: Int, returned: Bool)? {
        let lower = stay.start.addingTimeInterval(-Self.returnHorizon), upper = stay.end.addingTimeInterval(Self.returnHorizon)
        if let before = nearestHabitualPlace(from: stay.days.lowerBound - 1, step: -1, until: lower),
           before == nearestHabitualPlace(from: stay.days.upperBound, step: 1, until: upper), before != cluster {
            return (before, false)
        }
        guard let before = mostPresentPlace(from: lower, to: stay.start.addingTimeInterval(-1), besides: cluster),
              before == mostPresentPlace(from: stay.end.addingTimeInterval(1), to: upper, besides: cluster) else { return nil }
        return (before, true)
    }

    /// For a place before and after a stay that was not habitual then: the user was at `home` at least as much as at
    /// `cluster` in the year before the stay and in the year after it, each on its own, and more in one of them (as
    /// `findSojourns` asks for long stays). The two years together would let the year at the old home before a move
    /// make the first months at a new home with few photos visits away, and the year at the new home after it everyday
    /// life at the old one.
    func cameBack(to home: Int, from cluster: Int, stay: Stay) -> Bool {
        let sides = [(stay.start.addingTimeInterval(-Self.returnHorizon), stay.start.addingTimeInterval(-1)),
                     (stay.end.addingTimeInterval(1), stay.end.addingTimeInterval(Self.returnHorizon))]
            .map { lower, upper in (presence(of: home, from: lower, to: upper), presence(of: cluster, from: lower, to: upper)) }
        // At home at least as much on each side, and more on one: a tie in the year before (three days at home in
        // December, three in Rome in January) does not hide the visit (Z228, seed 967).
        return sides.allSatisfy { $0.0 >= $0.1 } && sides.contains { $0.0 > $0.1 }
    }

    /// The place other than `cluster` the user was at most from `lower` to `upper` (`Presence`, from the counting photo
    /// days); the lowest index on a tie.
    func mostPresentPlace(from lower: Date, to upper: Date, besides cluster: Int) -> Int? {
        let places = Set(dayIndices(from: lower, to: upper).filter { days[$0].cluster >= 0 && days[$0].cluster != cluster && counts[$0] }
            .map { days[$0].cluster })
        return places.map { ($0, presence(of: $0, from: lower, to: upper)) }.max { ($0.1, -$0.0) < ($1.1, -$1.0) }?.0
    }

    /// The place of the nearest photo day from index `start` on, in the direction of `step`, at a
    /// place habitual on that day (days elsewhere, a stop on the way, are passed over), up to `until`.
    func nearestHabitualPlace(from start: Int, step: Int, until limit: Date) -> Int? {
        var i = start
        while days.indices.contains(i), step < 0 ? days[i].day >= limit : days[i].day <= limit {
            if days[i].cluster >= 0, homesByDay[days[i].day]?.contains(days[i].cluster) == true { return days[i].cluster }
            i += step
        }
        return nil
    }

    /// How much of a time the user was at a place, for comparing two places (Z218): first the days
    /// around its photo days, every day at most `reach` days from one of them, so a photo day stands
    /// for the week around it and photo days in the same week share it; then the photo days. Eight
    /// days of holiday are 14 days, a photo day every week at home is every day.
    struct Presence: Comparable {
        static let reach = 3
        var daysAround: Int
        var days: Int

        static func < (lhs: Presence, rhs: Presence) -> Bool {
            (lhs.daysAround, lhs.days) < (rhs.daysAround, rhs.days)
        }
    }

    /// The clusters within `RecurringPlaceAnswers.matchRadiusMeters` of one of `places`.
    static func clusters(of centroids: [GeoCoordinate], near places: [GeoCoordinate]) -> Set<Int> {
        Set(centroids.indices.filter { index in
            places.contains { GeoMath.distance($0, centroids[index]) <= RecurringPlaceAnswers.matchRadiusMeters }
        })
    }

    /// The day of `date` counted from 1 January 2001 in the time zone of `calendar` (`Day.number`).
    static func dayNumber(_ date: Date, in calendar: Calendar) -> Int {
        let offset = Double(calendar.timeZone.secondsFromGMT(for: date))
        return Int(((date.timeIntervalSinceReferenceDate + offset) / 86_400).rounded(.down))
    }

    /// The `Presence` of `cluster` from `lower` to `upper` (both included), from its counting photo days.
    func presence(of cluster: Int, from lower: Date, to upper: Date) -> Presence {
        let list = clusterDays[cluster]
        var lo = 0, hi = list.count
        while lo < hi { let mid = (lo + hi) / 2; if list[mid] < lower { lo = mid + 1 } else { hi = mid } }
        var end = lo
        while end < list.count, list[end] <= upper { end += 1 }
        return Presence(dayNumbers: clusterDayNumbers[cluster][lo..<end])
    }

    /// The places the user called trips (`tripClusters`), but never the place the user is at most
    /// over the whole library, by the days around its photo days: that is where they live. An answer
    /// there, given by mistake or for a place in the home town taken back in „Dein Zuhause“, must not
    /// turn the stretches at home into trips (Z219).
    func answeredTripClusters() -> Set<Int> {
        guard !tripClusters.isEmpty else { return [] }
        guard let main = mostPresentPlace() else { return tripClusters }
        return tripClusters.subtracting([main])
    }

    /// The place the user is at most over the whole library, by the days around its photo days.
    func mostPresentPlace() -> Int? {
        let all = clusterDays.indices.map { presence(of: $0, from: .distantPast, to: .distantFuture) }
        return all.indices.max(by: { (all[$0], -$0) < (all[$1], -$1) })
    }
}

extension CommuterArea.Presence {
    /// The presence of photo days, given by their day numbers (`Day.number`) in ascending order.
    init(dayNumbers: some Collection<Int>) {
        var around = 0, aroundUntil = Int.min
        for number in dayNumbers {
            let first = max(number - Self.reach, aroundUntil + 1), last = number + Self.reach
            if last >= first { around += last - first + 1 }
            aroundUntil = last
        }
        self.init(daysAround: around, days: dayNumbers.count)
    }
}
