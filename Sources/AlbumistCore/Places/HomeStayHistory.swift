import Foundation

/// The photo days up to the newest day near a place, near it or elsewhere, and the calendar days in between, for
/// "Seit wann wohnst du dort?" (`HomeCandidates.stayStart`). The user moved in on the first day of their first stay
/// near the place, also after a time elsewhere and back (Fuchs 16.12.2026, E30-77): holidays, a busy month of trips and
/// up to a year away (`HabitualArea.maximumSojourn`, as the analysis counts time away) do not end the stay; living
/// elsewhere for longer does, and visits before a move do not start it.
struct HomeStayHistory {
    struct PhotoDay {
        let day: Date
        /// Calendar days since the first photo day, on the wall clock (`LocalTime.days`, Z191).
        let index: Int
        let near: Bool
        /// Where the day's first photo elsewhere was taken.
        let elsewhere: GeoCoordinate?
    }

    /// A stretch of days mostly elsewhere: the windows of `HomeCandidates.moveStretchDays` days starting on the days
    /// `firstWindow...lastWindow` each have more than `HomeCandidates.moveShareElsewhere` of their days elsewhere.
    struct Away {
        let firstWindow: Int
        let lastWindow: Int
        /// The first and the last day elsewhere in these windows.
        let first: Int
        let last: Int
        /// Where the user was most in the last window: days there count against a start after the stretch.
        let place: GeoCoordinate?
    }

    let photoDays: [PhotoDay]
    let radius: Double

    /// The photos of one day: how many near the place and elsewhere, and the first one elsewhere.
    private struct Tally {
        var near = 0
        var elsewhere = 0
        var first: (date: Date, point: GeoCoordinate)?
    }

    init?(near center: GeoCoordinate, assets: some Sequence<AssetSnapshot>, radius: Double, calendar: Calendar) {
        var tallies: [Date: Tally] = [:]
        for asset in assets {
            guard let c = asset.usableLocation, let date = asset.creationDate, !asset.isScreenshotLike else { continue }
            let day = calendar.startOfDay(for: date)
            if GeoMath.distance(c, center) <= radius {
                tallies[day, default: Tally()].near += 1
            } else {
                var tally = tallies[day, default: Tally()]
                tally.elsewhere += 1
                if tally.first.map({ ($0.date, $0.point.latitude, $0.point.longitude) > (date, c.latitude, c.longitude) }) ?? true {
                    tally.first = (date, c)
                }
                tallies[day] = tally
            }
        }
        guard let newest = tallies.filter({ $0.value.near >= $0.value.elsewhere }).keys.max(),
              let oldest = tallies.keys.min() else { return nil }
        photoDays = tallies.filter { $0.key <= newest }.sorted { $0.key < $1.key }.map { day, tally in
            let near = tally.near >= tally.elsewhere
            return PhotoDay(day: day, index: LocalTime.days(from: oldest, to: day, in: calendar.timeZone), near: near,
                            elsewhere: near ? nil : tally.first?.point)
        }
        self.radius = radius
    }

    /// Each calendar day: photos elsewhere that day, or between two days elsewhere at most `HabitualArea.stayGap`
    /// apart at one place (one stay there, as in the analysis: a place photographed every two weeks is lived at).
    func elsewhereDays() -> [Bool] {
        var elsewhere = [Bool](repeating: false, count: (photoDays.last?.index ?? 0) + 1)
        let gap = Int(HabitualArea.stayGap / 86_400)
        for (k, day) in photoDays.enumerated() where !day.near {
            elsewhere[day.index] = true
            guard k > 0, let point = day.elsewhere, let before = photoDays[k - 1].elsewhere,
                  day.index - photoDays[k - 1].index <= gap, GeoMath.distance(point, before) <= radius else { continue }
            for i in (photoDays[k - 1].index + 1)..<day.index { elsewhere[i] = true }
        }
        return elsewhere
    }

    /// The stretches mostly elsewhere, oldest first.
    func stretchesAway() -> [Away] {
        let elsewhere = elsewhereDays()
        let window = HomeCandidates.moveStretchDays
        guard elsewhere.count >= window else { return [] }
        var sum = [0]
        for day in elsewhere { sum.append(sum[sum.count - 1] + (day ? 1 : 0)) }
        let isAway = (0...(elsewhere.count - window)).map { Double(sum[$0 + window] - sum[$0]) > Double(window) * HomeCandidates.moveShareElsewhere }
        var stretches: [Away] = []
        var t = 0
        while t < isAway.count {
            guard isAway[t] else { t += 1; continue }
            var end = t
            while end + 1 < isAway.count, isAway[end + 1] { end += 1 }
            let days = t..<(end + window)
            stretches.append(Away(firstWindow: t, lastWindow: end, first: days.first { elsewhere[$0] } ?? t,
                                  last: days.last { elsewhere[$0] } ?? end, place: mostVisited(from: end, to: end + window - 1)))
            t = end + 1
        }
        return stretches
    }

    /// "Seit wann wohnst du dort?": the start of the newest stay near the place, then back over each time away to the
    /// stay before it while that was the user's home: the time away lasted at most `HabitualArea.maximumSojourn`; if
    /// it was longer than `HomeCandidates.shortTimeAwayDays`, the stay before it lasted at least as long; and that stay
    /// was no stay away itself (at most a year, after a longer time elsewhere: a semester, a summer at the new place).
    func firstMoveIn() -> Date? {
        let stretches = stretchesAway()
        guard let newest = photoDays.last, var answer = start(after: stretches.last, upTo: newest.index) else { return nil }
        let year = Int(HabitualArea.maximumSojourn / 86_400), short = HomeCandidates.shortTimeAwayDays
        var k = stretches.count - 1
        while k >= 0 {
            let away = timeAway(endingWith: k, in: stretches)
            let previous = away.first > 0 ? stretches[away.first - 1] : nil
            guard away.days <= year,
                  let lastNear = photoDays.last(where: { $0.near && $0.index > (previous?.last ?? -1) && $0.index < stretches[away.first].first }),
                  let stay = start(after: previous, upTo: lastNear.index) else { break }
            let length = lastNear.index - stay.index
            guard away.days <= short || length >= short else { break }
            if away.first > 0, length <= year, timeAway(endingWith: away.first - 1, in: stretches).days > length { break }
            answer = stay
            k = away.first - 1
        }
        return answer.day
    }

    /// The stretches up to `k` with no day near the place between them, as one time away: the first of them and the
    /// days from its first day elsewhere to the last one of `k`.
    func timeAway(endingWith k: Int, in stretches: [Away]) -> (first: Int, days: Int) {
        var j = k
        while j > 0, !photoDays.contains(where: { $0.near && $0.index > stretches[j - 1].last && $0.index < stretches[j].first }) { j -= 1 }
        return (j, stretches[k].last - stretches[j].first)
    }

    /// The place elsewhere with the most photo days within `radius` from `from` to `to` (the newest on a tie).
    func mostVisited(from: Int, to: Int) -> GeoCoordinate? {
        let points = photoDays.filter { $0.index >= from && $0.index <= to }.compactMap(\.elsewhere)
        return points.indices.max { a, b in
            let (na, nb) = (points.filter { GeoMath.distance($0, points[a]) <= radius }.count,
                            points.filter { GeoMath.distance($0, points[b]) <= radius }.count)
            return (na, a) < (nb, b)
        }.map { points[$0] }
    }

    /// The first day of the stay near the place that goes on to day `upTo`, after `away` (from the library's first
    /// photo without one). Of the days near the place from the last window of `away` on, the one from which on the
    /// days near it lead the most over the days at the place the user was at before, one there counting as two: a
    /// visit just before a move does not pull the date back, a trip elsewhere in the first weeks does not push it past
    /// the move (round 4). The newest on a tie.
    func start(after away: Away?, upTo: Int) -> PhotoDay? {
        let days = photoDays.filter { $0.index <= upTo && $0.index >= (away?.lastWindow ?? 0) }
        guard let away else { return days.first(where: \.near) }
        var lead = 0, best = Int.min, start: PhotoDay?
        for day in days.reversed() {
            if day.near {
                lead += 1
            } else if let point = day.elsewhere, let place = away.place, GeoMath.distance(point, place) <= radius {
                lead -= 2
            }
            if day.near, lead > best { best = lead; start = day }
        }
        return start
    }
}
