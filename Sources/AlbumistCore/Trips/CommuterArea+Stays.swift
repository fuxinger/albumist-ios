import Foundation

// MARK: - Long stays

extension CommuterArea {
    /// Indices of the days from `lower` to `upper` (both included).
    func dayIndices(from lower: Date, to upper: Date) -> Range<Int> {
        var lo = 0, hi = days.count
        while lo < hi { let mid = (lo + hi) / 2; if days[mid].day < lower { lo = mid + 1 } else { hi = mid } }
        let first = lo
        hi = days.count
        while lo < hi { let mid = (lo + hi) / 2; if days[mid].day <= upper { lo = mid + 1 } else { hi = mid } }
        return first..<lo
    }

    /// The stays at one place of three weeks or more (the user lived there then).
    func longStays(of cluster: Int, in list: [Date]) -> [Stay] {
        stays(of: cluster, in: list) { $0 >= Self.minimumHomeSpread }
    }

    /// The stays at one place: its photo days split where they lie more than `stayGap` apart.
    /// Only stays whose length passes `length` and in which the place holds at least half the
    /// photo days (the user was there then, not next to another home).
    func stays(of cluster: Int, in list: [Date], length: (TimeInterval) -> Bool) -> [Stay] {
        var result: [Stay] = []
        var first = 0
        for i in list.indices where i + 1 == list.count || list[i + 1].timeIntervalSince(list[i]) > Self.stayGap {
            let start = list[first], end = list[i]
            first = i + 1
            guard length(end.timeIntervalSince(start)) else { continue }
            let inside = dayIndices(from: start, to: end)
            let here = inside.filter { days[$0].cluster == cluster }.count
            if here * 2 >= inside.count { result.append(Stay(start: start, end: end, days: inside)) }
        }
        return result
    }

    /// The place the user was at in the most different months between `lower` and `upper`,
    /// apart from `excluded`. Months, not photo days: a week of holiday photos must not
    /// outweigh a few photos every month at home (people who mostly photograph on trips).
    func mostPresent(from lower: Date, to upper: Date, excluding excluded: Int) -> Int? {
        var months: [Int: Set<Int>] = [:]
        for i in dayIndices(from: lower, to: upper) where days[i].cluster >= 0 && days[i].cluster != excluded {
            let c = calendar.dateComponents([.year, .month], from: days[i].day)
            months[days[i].cluster, default: []].insert((c.year ?? 0) * 12 + (c.month ?? 0))
        }
        return months.max { ($0.value.count, -$0.key) < ($1.value.count, -$1.key) }?.key
    }

    /// Long stays away that the user came back from: three weeks to a year at one place,
    /// where the place they mostly were at in the year before is the same as in the year
    /// after, they were hardly there during the stay (at most one photo day in five), and it is
    /// their place for longer (more months with photos) than the stay's place (`whole`). Where
    /// they were back there more often, the stay can be several stays away joined by `stayGap`:
    /// its visits (`visits`, `visits(in:at:from:)`), judged by `visitsAway`.
    func findSojourns(_ allClusterDays: [[Date]]) -> (whole: [Sojourn], visits: [Sojourn]) {
        guard allClusterDays.count > 1 else { return ([], []) }
        let months = allClusterDays.map { list in
            Set(list.map { day -> Int in
                let c = calendar.dateComponents([.year, .month], from: day)
                return (c.year ?? 0) * 12 + (c.month ?? 0)
            }).count
        }
        var whole: [Sojourn] = [], visits: [Sojourn] = []
        for (cluster, list) in allClusterDays.enumerated() {
            for stay in longStays(of: cluster, in: list) where stay.end.timeIntervalSince(stay.start) <= Self.maximumSojourn {
                guard let before = mostPresent(from: stay.start.addingTimeInterval(-Self.returnHorizon), to: stay.start.addingTimeInterval(-1),
                                               excluding: cluster),
                      let after = mostPresent(from: stay.end.addingTimeInterval(1), to: stay.end.addingTimeInterval(Self.returnHorizon), excluding: cluster),
                      before == after,
                      GeoMath.distance(clusterCentroids[before], clusterCentroids[cluster]) > homeRadius,
                      months[before] > months[cluster] else { continue }
                let atHome = stay.days.filter { days[$0].cluster == before }.count
                if atHome * 5 <= stay.days.count {
                    whole.append(Sojourn(cluster: cluster, start: stay.start, end: stay.end, home: before))
                } else {
                    visits += self.visits(in: stay, at: cluster, from: before).map { Sojourn(cluster: cluster, start: $0.start, end: $0.end, home: before) }
                }
            }
        }
        return (whole, visits)
    }

    /// The day after each stay away of at least `minimum` that is followed by another one elsewhere,
    /// with no day at home (`isHome`) in between.
    func movedOn(after minimum: TimeInterval, isHome: (GeoCoordinate, Date) -> Bool) -> [Date] {
        struct Settled { let cluster: Int, start: Date, end: Date }
        var settled: [Settled] = []
        for (cluster, list) in allClusterDays.enumerated() {
            for stay in stays(of: cluster, in: list, length: { $0 >= minimum }) where !isHome(clusterCentroids[cluster], stay.start) {
                settled.append(Settled(cluster: cluster, start: stay.start, end: stay.end))
            }
        }
        settled.sort { ($0.start, $0.cluster) < ($1.start, $1.cluster) }
        var result: [Date] = []
        for (a, b) in zip(settled, settled.dropFirst()) where a.end < b.start && a.cluster != b.cluster {
            let between = dayIndices(from: a.end.addingTimeInterval(1), to: b.start.addingTimeInterval(-1))
            guard !between.contains(where: { isHome(days[$0].coordinate, days[$0].day) }),
                  let next = calendar.date(byAdding: .day, value: 1, to: a.end) else { continue }
            result.append(next)
        }
        return result
    }
}

// MARK: - Stays and visits as a whole

extension CommuterArea {
    /// A long stay is either where the user lived or time away, never half of each. The window
    /// is cut off at the ends of the library, so the last weeks of the nomad's last city looked
    /// habitual while the weeks before did not. The majority of the stay's days decides.
    mutating func makeLongStaysWhole(_ allClusterDays: [[Date]]) {
        for (cluster, list) in allClusterDays.enumerated() {
            for stay in longStays(of: cluster, in: list) {
                makeWhole(stay.days.map { days[$0].day }, at: cluster)
            }
        }
    }

    /// The same for every visit, photo days at one place with none elsewhere between them: whether a second home counts
    /// was decided day by day, so of a weekend there without an answer to „Bist du hier öfter?“ Friday and Saturday could
    /// be a trip and Sunday not (3 of 5,009 stays in 100 random libraries, BEFUNDE Z379).
    mutating func makeVisitsWhole() {
        var start = 0
        while start < days.count {
            let cluster = days[start].cluster
            var end = start
            while end + 1 < days.count, days[end + 1].cluster == cluster,
                  days[end + 1].day.timeIntervalSince(days[end].day) <= Self.stayGap { end += 1 }
            if cluster >= 0, end > start { makeWhole(days[start...end].map(\.day), at: cluster) }
            start = end + 1
        }
    }

    /// `cluster` is habitual on all of `stayDays` or on none of them, as on most of them.
    mutating func makeWhole(_ stayDays: [Date], at cluster: Int) {
        let habitual = stayDays.filter { homesByDay[$0]?.contains(cluster) == true }.count
        guard habitual > 0, habitual < stayDays.count else { return }
        let keep = habitual * 2 >= stayDays.count
        for day in stayDays {
            var homes = homesByDay[day] ?? []
            if keep, !homes.contains(cluster) { homes.append(cluster) }
            if !keep { homes.removeAll { $0 == cluster } }
            if homes.isEmpty, let globalHome { homes = [globalHome] }
            homesByDay[day] = homes.sorted()
        }
    }
}

// MARK: - Visits away within a long stay (Z255, Z231)

extension CommuterArea {
    /// The visits to `cluster` within one of its long stays (`stays`: photo days under three weeks
    /// apart) that the user came back to `home` from in between: from a first to a last photo day
    /// there, split at the photo days at home. However long the user was back between them: a rule
    /// by how long they were there or back left a gap to the stays away (`findSojourns`, one photo
    /// day in five at home), where holidays at the same place close together vanished without a
    /// question, and an hour more or less on the clock decided it (second check of Z255, Fable F1,
    /// F2; Fuchs 15.12.2026, E30-53: „Nie ausblenden, nachfragen“; Fuchs 16.12.2026, E30-72: „Immer
    /// Reisen, mit Rückfrage“).
    func visits(in stay: Stay, at cluster: Int, from home: Int) -> [Stay] {
        var visits: [Stay] = []
        var first: Int?, last: Int?
        for index in stay.days {
            if days[index].cluster == home, let start = first, let end = last {
                visits.append(Stay(start: days[start].day, end: days[end].day, days: start..<(end + 1)))
                first = nil
            } else if days[index].cluster == cluster {
                first = first ?? index
                last = index
            }
        }
        if let start = first, let end = last { visits.append(Stay(start: days[start].day, end: days[end].day, days: start..<(end + 1))) }
        return visits
    }

    /// The visits of long stays (`findSojourns`) that are stays away (Z255, Z231), judged like short
    /// stays away (`findShortStaysAway`): the place the user came back to was theirs more than the
    /// visit's place in the year around the visit (`Presence`, Z218), or the user called the place
    /// trips; and the place was habitual during one of them. Never at the place the user is at most
    /// over the whole library: that is where they live (as for answers, Z219). Two holidays in one
    /// town under three weeks apart with days at home between were one stay of three weeks or more
    /// there, which with the days at home was no stay away (more than one photo day in five at home)
    /// and was too long for a short stay away: four trips to one far place within three months, with
    /// a photo at home every four days, were none, without a question (Z255); two holidays were none
    /// on one clock and two trips on another (Z231). All such visits of a place count, also those at
    /// days it was not habitual: counted for the place, they could make it habitual again at the
    /// others. The photos cannot tell such holidays from a weekly commute of under a year, or from the
    /// stays at a new home while the user is back at the old one after a move: where the place the
    /// user came back to wins the comparison, those are trips too (E30-72), and Albumist asks about
    /// the place from the fourth arrival within a year on (`RecurringPlaces`, E30-58;
    /// docs/KNOWN_LIMITATIONS.md).
    func visitsAway(_ visits: [Sojourn]) -> [Sojourn] {
        guard !visits.isEmpty else { return [] }
        let answeredTrips = answeredTripClusters(), main = mostPresentPlace()
        let away = visits.filter { visit in
            guard visit.cluster != main else { return false }
            let lower = visit.start.addingTimeInterval(-Self.returnHorizon), upper = visit.end.addingTimeInterval(Self.returnHorizon)
            return answeredTrips.contains(visit.cluster)
                || presence(of: visit.home, from: lower, to: upper) > presence(of: visit.cluster, from: lower, to: upper)
        }
        let habitual = Set(away.filter { visit in
            dayIndices(from: visit.start, to: visit.end).contains { homesByDay[days[$0].day]?.contains(visit.cluster) == true }
        }.map(\.cluster))
        return away.filter { habitual.contains($0.cluster) }
    }
}

// MARK: - Where someone without a home lived (Z360)

extension CommuterArea {
    /// Two months: „monatelang an einem Ort“. A shorter stop of a life on the road is part of the journey.
    static let livedDays = 60.0

    /// Life in a camper without a fixed home is one trip (Fuchs 22.12.2026, E30-106 rule 1), but the place with the most
    /// days on it was habitual all the same: 16 of 40 days in Granada were on no trip (BEFUNDE Z360). Everyday life at one
    /// address, by someone who only keeps it to themselves, must not become one long trip either. What tells them apart is
    /// the time at the place: at least half of the months around (`windowDays` on each side), and `livedDays` of them. A
    /// photo day stands for the time to the middle of the way to the next one, so few photos at home weigh as much as many
    /// on a journey. Around such a time the place counts as far as the window reaches, wherever it is habitual then.
    func lived() -> LivedPlaces {
        let time = days.indices.map { i -> Double in
            let before = i > 0 ? Double(days[i].number - days[i - 1].number) / 2 : 0.5
            let after = i + 1 < days.count ? Double(days[i + 1].number - days[i].number) / 2 : 0.5
            return before + after
        }
        var result = LivedPlaces()
        let window = Double(windowDays) * 86_400
        var lo = 0, hi = 0, total = 0.0
        var perCluster: [Int: Double] = [:]
        for d in days {
            while hi < days.count, days[hi].day <= d.day.addingTimeInterval(window) {
                total += time[hi]
                perCluster[days[hi].cluster, default: 0] += time[hi]
                hi += 1
            }
            while lo < hi, days[lo].day < d.day.addingTimeInterval(-window) {
                total -= time[lo]
                perCluster[days[lo].cluster, default: 0] -= time[lo]
                lo += 1
            }
            guard d.cluster >= 0, let here = perCluster[d.cluster], here >= Self.livedDays, here * 2 >= total else { continue }
            let span = d.day.addingTimeInterval(-window)...d.day.addingTimeInterval(window)
            var spans = result.spans[d.cluster] ?? []
            if let last = spans.last, last.upperBound >= span.lowerBound {
                spans[spans.count - 1] = last.lowerBound...span.upperBound
            } else {
                spans.append(span)
            }
            result.spans[d.cluster] = spans
        }
        result.movedOn = movedOn(after: Self.livedDays * 86_400) { coordinate, date in
            centers(at: date, of: result).contains { GeoMath.distance($0, coordinate) <= homeRadius }
        }
        return result
    }

    /// The centres of the habitual area at `date` the user also lived at (`lived`).
    func centers(at date: Date, of lived: LivedPlaces) -> [GeoCoordinate] {
        homeClusters(at: date).filter { cluster in lived.spans[cluster]?.contains { $0.contains(date) } ?? false }.map { clusterCentroids[$0] }
    }
}
