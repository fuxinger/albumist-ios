import Foundation

/// The photo days up to the newest day near a place, near it or elsewhere, and the calendar days in between, for
/// "Seit wann wohnst du dort?" (`HomeCandidates.stayStart`). The user moved in on the first day of their first stay
/// near the place, also after a time elsewhere and back (Fuchs 16.12.2026, E30-77): holidays, a busy month of trips and
/// up to a year away (`HabitualArea.maximumSojourn`, as the analysis counts time away) do not end the stay; living
/// elsewhere for longer does, and visits before a move do not start it. Whatever the times away say, the stay never
/// starts before the user stopped living at another place (`residenceEnd`).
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
        /// Where the user was most in its first year (`mostPresent`).
        let firstPlace: GeoCoordinate?
        /// Where the user was most in its last year: days there count against a start after the stretch.
        let place: GeoCoordinate?
    }

    /// The stretches `first...last` of `stretchesAway()` as one time away (`timesAway`), `days` from its first day
    /// elsewhere to its last.
    struct TimeAway {
        let first: Int
        let last: Int
        let days: Int
    }

    let photoDays: [PhotoDay]
    let radius: Double
    /// Weeks away: the days elsewhere (`PhotoDay.index`) among photo days only elsewhere for at least
    /// `HomeCandidates.moveStretchDays` days, with the first day of those. Where they include the place the user was at,
    /// all their days count against a start before them (`start(after:upTo:)`): a visit, then months in the old town
    /// and on outings from there, photographed on a few days, then the move (Fable round 1, probe P21). Outings from the
    /// new home do not, however long the user took no photo there.
    let weeksAway: [Int: Int]
    /// The last day (`PhotoDay.index`) at a place elsewhere the user lived at for more than a year (`residenceEnd(of:)`).
    let residenceEnd: Int?
    /// `HabitualArea.maximumSojourn` in days: a longer time elsewhere is a move, as the analysis counts it.
    private static let year = Int(HabitualArea.maximumSojourn / 86_400)
    /// Days at a place elsewhere at most this far apart belong to one time living there (`residenceEnd(of:)`).
    private static let residenceGap = 182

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
        let days = tallies.filter { $0.key <= newest }.sorted { $0.key < $1.key }.map { day, tally in
            let near = tally.near >= tally.elsewhere
            return PhotoDay(day: day, index: LocalTime.days(from: oldest, to: day, in: calendar.timeZone), near: near,
                            elsewhere: near ? nil : tally.first?.point)
        }
        var weeksAway: [Int: Int] = [:], k = 0
        while k < days.count {
            guard !days[k].near else { k += 1; continue }
            var end = k
            while end + 1 < days.count, !days[end + 1].near { end += 1 }
            if days[end].index - days[k].index >= HomeCandidates.moveStretchDays {
                for day in days[k...end] { weeksAway[day.index] = days[k].index }
            }
            k = end + 1
        }
        photoDays = days
        self.weeksAway = weeksAway
        self.radius = radius
        residenceEnd = Self.residenceEnd(of: days)
    }

    /// The last photo day at a place elsewhere the user lived at for more than a year, from the photo days alone: the
    /// days at that place (grouped like the analysis groups places, `GeoClusterer` with 15 km) that lie at most half a
    /// year apart, with no stay near this place of `HomeCandidates.shortTimeAwayDays` or more between them, span more
    /// than `HabitualArea.maximumSojourn`, and in that time the place has photos in at least twice as many months
    /// (blocks of 30 days) as this place. However rarely the user photographed there and however often they came here
    /// for a day or two (Fable round 2, S1: six years in Hamburg photographed every 22 to 60 days, a day in Munich every
    /// Christmas), they lived there, not here. A holiday place does not count (the user is here in at least half as
    /// many months), nor does a year abroad (a year at most, as the analysis counts time away).
    static func residenceEnd(of days: [PhotoDay]) -> Int? {
        let near = days.filter(\.near).map(\.index)
        let elsewhere = days.compactMap { day in day.elsewhere.map { (index: day.index, point: $0) } }
        /// The positions in `near` of the days near the place after `a` and before `b`.
        func nearBetween(_ a: Int, _ b: Int) -> Range<Int> {
            func firstAfter(_ x: Int) -> Int {
                var lo = 0, hi = near.count
                while lo < hi { let mid = (lo + hi) / 2; if near[mid] <= x { lo = mid + 1 } else { hi = mid } }
                return lo
            }
            return firstAfter(a)..<max(firstAfter(a), firstAfter(b - 1))
        }
        var end: Int?
        for cluster in GeoClusterer(epsilonMeters: 15_000, minPoints: 3).cluster(elsewhere.map(\.point)).clusters {
            let there = cluster.memberIndices.map { elsewhere[$0].index }.sorted()
            var first = 0
            for k in there.indices {
                if k + 1 < there.count, there[k + 1] - there[k] <= residenceGap {
                    let between = nearBetween(there[k], there[k + 1])
                    if between.isEmpty || near[between.upperBound - 1] - near[between.lowerBound] < HomeCandidates.shortTimeAwayDays { continue }
                }
                let stay = there[first...k]
                first = k + 1
                guard let a = stay.first, let b = stay.last, b - a > year else { continue }
                let monthsThere = Set(stay.map { $0 / 30 }).count
                let monthsHere = Set(near[nearBetween(a / 30 * 30 - 1, b / 30 * 30 + 30)].map { $0 / 30 }).count
                if monthsThere >= 2 * monthsHere { end = max(end ?? b, b) }
            }
        }
        return end
    }

    /// Each calendar day: photos elsewhere that day, or between two days elsewhere at most `HabitualArea.stayGap`
    /// apart at one place (one stay there, as in the analysis: a place photographed every two weeks is lived at), or
    /// within more than a year of photo days only elsewhere: years in another town, however rarely photographed there
    /// or between outings (Fable round 1, S1).
    func elsewhereDays() -> [Bool] {
        var elsewhere = [Bool](repeating: false, count: (photoDays.last?.index ?? 0) + 1)
        let gap = Int(HabitualArea.stayGap / 86_400)
        for (k, day) in photoDays.enumerated() where !day.near {
            elsewhere[day.index] = true
            guard k > 0, let point = day.elsewhere, let before = photoDays[k - 1].elsewhere,
                  day.index - photoDays[k - 1].index <= gap, GeoMath.distance(point, before) <= radius else { continue }
            for i in (photoDays[k - 1].index + 1)..<day.index { elsewhere[i] = true }
        }
        var k = 0
        while k < photoDays.count {
            guard !photoDays[k].near else { k += 1; continue }
            var end = k
            while end + 1 < photoDays.count, !photoDays[end + 1].near { end += 1 }
            if photoDays[end].index - photoDays[k].index > Self.year {
                for i in photoDays[k].index...photoDays[end].index { elsewhere[i] = true }
            }
            k = end + 1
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
            let first = days.first { elsewhere[$0] } ?? t, last = days.last { elsewhere[$0] } ?? end
            stretches.append(Away(firstWindow: t, lastWindow: end, first: first, last: last,
                                  firstPlace: mostPresent(from: first, to: min(last, first + Self.year)),
                                  place: mostPresent(from: max(first, last - Self.year), to: last)))
            t = end + 1
        }
        return stretches
    }

    /// The stretches away as times away, oldest first: stretches with no day near the place between them are one, and
    /// so are two with only a visit near the place between them (`isVisit`).
    func timesAway(_ stretches: [Away]) -> [TimeAway] {
        var times: [TimeAway] = []
        for (k, stretch) in stretches.enumerated() {
            if let time = times.last, !photoDays.contains(where: { $0.near && $0.index > stretches[time.last].last && $0.index < stretch.first })
                || isVisit(between: time, and: stretch, in: stretches) {
                times[times.count - 1] = TimeAway(first: time.first, last: k, days: stretch.last - stretches[time.first].first)
            } else {
                times.append(TimeAway(first: k, last: k, days: stretch.last - stretch.first))
            }
        }
        return times
    }

    /// Whether the days near the place between a time away and the next stretch away were a visit from where the user
    /// was: the stretch is at the place the time away ended at, and the user was there longer than near the place before
    /// the visit, or before and after it where the library starts with the time away (how long they were there before is
    /// unknown). Weeks in the new town before a move, a semester there, Christmas at home in a year abroad, a fortnight
    /// at home between two holidays at one place (Fable round 1, M1 and M2: the time away before the stay alone, and the
    /// stay counted in photo days, ended the stay at holidays, Christmas at home or the first weeks after a move).
    private func isVisit(between time: TimeAway, and next: Away, in stretches: [Away]) -> Bool {
        let before = stretches[time.last]
        guard let from = before.place, let to = next.firstPlace, GeoMath.distance(from, to) <= radius else { return false }
        let near = next.first - before.last - 1
        let startsLibrary = !photoDays.contains { $0.near && $0.index < stretches[time.first].first }
        return near <= Self.year && (time.days > near || startsLibrary && time.days + next.last - next.first > near)
    }

    /// "Seit wann wohnst du dort?": the start of the newest stay near the place, then back over each time away
    /// (`timesAway`) to the stay before it while that was the user's home: the time away lasted at most
    /// `HabitualArea.maximumSojourn`, and if it, or the time without a photo day near the place around it, was longer than
    /// `HomeCandidates.shortTimeAwayDays`, the stay before it lasted at least as long (a visit of three days, then months
    /// in the old town photographed on a few days, Fable round 1 probe P21). An answer on or before the last day at a place
    /// the user lived at for more than a year (`residenceEnd`) becomes the first day near the place after it.
    func firstMoveIn() -> Date? {
        let stretches = stretchesAway()
        guard let newest = photoDays.last, var answer = start(after: stretches.last, upTo: newest.index) else { return nil }
        let times = timesAway(stretches), short = HomeCandidates.shortTimeAwayDays
        for j in times.indices.reversed() {
            let time = times[j], previous = j > 0 ? stretches[times[j - 1].last] : nil
            guard time.days <= Self.year,
                  let lastNear = photoDays.last(where: { $0.near && $0.index > (previous?.last ?? -1) && $0.index < stretches[time.first].first }),
                  let stay = start(after: previous, upTo: lastNear.index) else { break }
            let nextNear = photoDays.first { $0.near && $0.index > stretches[time.last].last }?.index ?? lastNear.index
            guard max(time.days, nextNear - lastNear.index - 1) <= short || lastNear.index - stay.index >= short else { break }
            answer = stay
        }
        if let end = residenceEnd, answer.index <= end, let back = photoDays.first(where: { $0.near && $0.index > end }) {
            answer = back
        }
        return answer.day
    }

    /// The place elsewhere the user was at in the most months (blocks of 30 days; the analysis also counts months to tell
    /// where the user is, `HabitualArea`), then on the most photo days, of the photo days elsewhere from `from` to `to`,
    /// within `radius`; the newest on a tie. Months first: holidays photographed every day do not outweigh the town the
    /// user lived in, photographed once a month (Fable round 1, probe P1b); photo days next: in a few weeks the town
    /// photographed on five days outweighs an outing on two (P21).
    func mostPresent(from: Int, to: Int) -> GeoCoordinate? {
        let days = photoDays.filter { $0.index >= from && $0.index <= to }.compactMap { day in day.elsewhere.map { (month: day.index / 30, point: $0) } }
        var best: (score: (months: Int, days: Int), point: GeoCoordinate)?
        for candidate in days {
            let there = days.filter { GeoMath.distance($0.point, candidate.point) <= radius }
            let score = (months: Set(there.map(\.month)).count, days: there.count)
            if best.map({ (score.months, score.days) >= ($0.score.months, $0.score.days) }) ?? true { best = (score, candidate.point) }
        }
        return best?.point
    }

    /// The first day of the stay near the place that goes on to day `upTo`, after `away` (from the library's first
    /// photo without one). Of the days near the place from the last window of `away` on, the one from which on the
    /// days near it lead the most over the days at the place the user was at before and the `weeksAway`, one of those
    /// counting as two: a visit just before a move does not pull the date back, a trip elsewhere in the first weeks
    /// does not push it past the move (round 4). The newest on a tie.
    func start(after away: Away?, upTo: Int) -> PhotoDay? {
        let days = photoDays.filter { $0.index <= upTo && $0.index >= (away?.lastWindow ?? 0) }
        guard let away else { return days.first(where: \.near) }
        let back = Set(days.compactMap { isAt(away.place, $0) ? weeksAway[$0.index] : nil })
        var lead = 0, best = Int.min, start: PhotoDay?
        for day in days.reversed() {
            if day.near {
                lead += 1
            } else if isAt(away.place, day) || weeksAway[day.index].map(back.contains) == true {
                lead -= 2
            }
            if day.near, lead > best { best = lead; start = day }
        }
        return start
    }

    /// Whether the day's photos elsewhere were taken within `radius` of `place`.
    func isAt(_ place: GeoCoordinate?, _ day: PhotoDay) -> Bool {
        guard let place, let point = day.elsewhere else { return false }
        return GeoMath.distance(point, place) <= radius
    }
}
