import Foundation

/// Where the user lived when, from the days with photos alone.
///
/// One rule since 30.12.2026 (A249): at every time the user is at home in one place, and everything else is time away. Before, a
/// place with a quarter of the photo days of four months was home, more than one at a time, and it had needed exception after
/// exception: holidays full of photos beside a home with few made the holiday town the home, a visit to the old town after a move
/// made the months at the new home a journey, and years later the old home came back (BEFUNDE Z608, Z609, Z645, Z664).
///
/// 1. **Which places can be a home** (`canBeHome`): one where the user lived for five weeks, or was again and again all through the
///    year. A place of holidays alone is none, however many photos there are. Without such a place no home is assumed, and every
///    holiday is a trip (Fuchs 28.12.2026, E30-172).
/// 2. **Where home was when** (`residences`): the time between the photo days at these places decides, not how many there are, so few
///    photos at home weigh as much as many on a holiday. A day with photos at two of them counts for the one where it ended
///    (`PlacesPassed`). Home changes where the other place has five weeks more of that time.
/// 3. **Up to a year away with a return is time away**, longer is living there (`withoutTimesAway`; Fuchs 17.12.2026, E30-83), also
///    with a return every weekend (`withoutWeeksAway`), and so is a place the user moved on from within two months (`withoutStops`).
///
/// Beside home there can be a second place of everyday life, a commute or a flat for every weekend (`+Stays`).
struct HabitualArea: Sendable {
    /// `number`: the day counted from 1 January 2001 in the calendar's time zone, for distances in days.
    struct Day { let day: Date; let number: Int; let coordinate: GeoCoordinate; let place: Int }
    /// Home was at `place` (nil: nowhere the photos tell) from `start`, a photo day there, until the next period starts.
    /// `end`: its last photo day there.
    struct Period: Sendable, Hashable { var place: Int?; var start: Date; var end: Date }

    let calendar: Calendar
    let windowDays: Int
    let homeRadius: Double
    let extraHomes: [GeoCoordinate]
    /// The places the user called trips („Nein, das sind Reisen“, or taken back in „Dein Zuhause“, Z219): none of them is a home, but
    /// for the one the user is at most, where they live.
    let tripPlaces: [GeoCoordinate]
    /// The days with photos, each with the place most of them were taken at (`GeoMath.dayPoint`; -1: a place of a day or two).
    let days: [Day]
    let centers: [GeoCoordinate]
    /// Per place its photo days, as indices of `days`.
    let daysAt: [[Int]]
    /// The homes one after another; empty without a sure one.
    private(set) var periods: [Period] = []
    /// The days of the moves, on which both homes are home.
    private(set) var moves: [(days: Range<Date>, homes: [Int])] = []
    /// Per second place of everyday life, from when to when.
    private(set) var everyday: [Int: [ClosedRange<Date>]] = [:]
    /// Instants where a long time away is split: the user moved on from one place they stayed
    /// at for weeks to the next without coming back in between (digital nomad, a long
    /// journey with long stops). Each such stay is its own trip.
    private(set) var movedOn: [Date] = []

    /// Photo days at one place at most this far apart belong to one stay there. Three weeks:
    /// a Christmas visit home does not end a semester abroad, a monthly visit is a new stay.
    static let stayGap: TimeInterval = 21 * 86_400
    static let stayGapDays = Int(stayGap / 86_400)
    /// A stay away that ends with a return counts as time away up to this length; a longer one
    /// is a move (two years abroad, then back).
    static let maximumSojourn: TimeInterval = 365 * 86_400
    static let yearAway = Int(maximumSojourn / 86_400)
    /// A stop of a long journey of this many days is a trip of its own (`movedOn`).
    static let longStop = 21
    /// Five weeks: whoever was at one place for that long can live there, and home moves with that much more time at the other place.
    /// A month in every city is still a journey (E30-106).
    static let livingDays = 35

    /// - Precondition: `assets` are in time order (`TripDetector.analyse` sorts them by date and
    ///   id). The point of a day with more than `GeoMath.daySample` photos is taken from photos
    ///   spread over the day in this order; out of order, the sample would not cover the day.
    init(assets: [AssetSnapshot], calendar: Calendar, windowDays: Int, homeRadius: Double = 30_000, extraHomes: [GeoCoordinate] = [],
         tripPlaces: [GeoCoordinate] = []) {
        self.calendar = calendar
        self.windowDays = windowDays
        self.homeRadius = homeRadius
        self.extraHomes = extraHomes
        self.tripPlaces = tripPlaces
        var perDay: [Date: [GeoCoordinate]] = [:], evenings: [Date: GeoCoordinate] = [:]
        for asset in assets {
            guard let c = asset.usableLocation, let d = asset.creationDate else { continue }
            let day = calendar.startOfDay(for: d)
            perDay[day, default: []].append(c)
            if PlacesPassed.isEvening(d, at: c) { evenings[day] = c }
        }
        // One representative point per day (`GeoMath.dayPoint`): of up to 15 photos spread over
        // the whole day in time order, the one with the most others within 1 km, the most
        // central among equals. The place of most of the day's photos wins, not the first 15
        // (review 18.11.2026, G1-02).
        let points = perDay.map { ($0, GeoMath.dayPoint($1) ?? $1[0]) }.sorted { $0.0 < $1.0 }
        let clusters = GeoClusterer(epsilonMeters: 15_000, minPoints: 3).cluster(points.map(\.1)).clusters
        var labels = [Int](repeating: -1, count: points.count)
        for (place, cluster) in clusters.enumerated() { for member in cluster.memberIndices { labels[member] = place } }
        let days = points.enumerated().map { Day(day: $1.0, number: Self.dayNumber($1.0, in: calendar), coordinate: $1.1, place: labels[$0]) }
        var daysAt = [[Int]](repeating: [], count: clusters.count)
        for (index, day) in days.enumerated() where day.place >= 0 { daysAt[day.place].append(index) }
        (self.days, self.daysAt, centers) = (days, daysAt, clusters.map(\.centroid))

        let passed = PlacesPassed(days: days, centers: centers, photos: perDay, homeRadius: homeRadius)
        let anyPhoto = Dictionary(uniqueKeysWithValues: homes().map { ($0, passed.days(at: $0)) })
        let atHome = passed.nights(anyPhoto, evenings: evenings)
        periods = withoutTimesAway(residences(atHome), atHome)
        moves = movingDays(anyPhoto)
        everyday = everydayPlaces(passed)
        movedOn = movedOn(after: Self.longStop) { distanceToHome($0, at: $1) <= homeRadius }
    }

    /// Calendar days from `start` to `end`, whatever the clock did on the way.
    func daysBetween(_ start: Date, _ end: Date) -> Int { Self.dayNumber(end, in: calendar) - Self.dayNumber(start, in: calendar) }

    /// The day of `date` counted from 1 January 2001 in the time zone of `calendar` (`Day.number`).
    private static func dayNumber(_ date: Date, in calendar: Calendar) -> Int {
        let offset = Double(calendar.timeZone.secondsFromGMT(for: date))
        return Int(((date.timeIntervalSinceReferenceDate + offset) / 86_400).rounded(.down))
    }
}

// MARK: - 1. Which places can be a home

extension HabitualArea {
    /// The places that can be a home. Of those the user called trips only the one they are at most of all places, and where they lived
    /// (Z219): visits to the old town after a move are trips, the years there are none.
    private func homes() -> [Int] {
        let homes = daysAt.indices.filter(canBeHome), called = places(near: tripPlaces), main = mostlyAt(Array(daysAt.indices))
        return homes.filter { $0 == main || !called.contains($0) || lived(at: $0, among: Set(homes)) }
    }

    /// Whether there was a time in which the user was `livingDays` more at `place` than at the other `homes` together (`presence`).
    private func lived(at place: Int, among homes: Set<Int>) -> Bool {
        var more = 0, until = [Int: Int]()
        for day in days where homes.contains(day.place) {
            let around = min(day.number + 3 - (until[day.place] ?? day.number - 4), 7)
            until[day.place] = day.number + 3
            more = day.place == place ? more + around : max(0, more - around)
            if more - 6 >= Self.livingDays { return true }
        }
        return false
    }

    /// The one of `places` the user is at most (`presence`; of two alike, the one with more photo days).
    private func mostlyAt(_ places: [Int]) -> Int? {
        places.max { (presence(at: $0), daysAt[$0].count, -$0) < (presence(at: $1), daysAt[$1].count, -$1) }
    }

    /// Whether the user can live at `place`: for `livingDays` in one stretch, however many photos are elsewhere in between, or coming
    /// back to it all through the year (`isSpread`). In a stretch each photo day stands for the week around it (`presence`): two
    /// holidays in one town within five weeks are no month there. Which of these places is home when, the time there decides
    /// (`residences`), so a flat for the weekends is none.
    private func canBeHome(_ place: Int) -> Bool {
        func numbers(in range: Range<Int>) -> [Int] { range.filter { days[$0].place == place }.map { days[$0].number } }
        // Three days before the first and after the last are no days there.
        return stretches(at: place).contains { Self.presence(numbers(in: $0.days)) - 6 >= Self.livingDays } || Self.isSpread(numbers(in: days.indices))
    }

    /// Whether photo days, given by their numbers in ascending order, are what is left of everyday life at a place: at least five times
    /// with two weeks between, for four days at most or else every two months, and with two weeks around each day a third of the
    /// calendar, whatever the year. A town for the holidays is none, with Easter, summer and autumn there every year either (Fuchs
    /// 28.12.2026, E30-172), nor the same two weeks every August; a photo at home every few months is spread.
    private static func isSpread(_ numbers: [Int]) -> Bool {
        var visits: [ClosedRange<Int>] = [], year = Set<Int>()
        for number in numbers {
            if let last = visits.last, number - last.upperBound <= 14 {
                visits[visits.count - 1] = last.lowerBound...number
            } else {
                visits.append(number...number)
            }
            for day in number - 15...number + 15 { year.insert((day % 365 + 365) % 365) }
        }
        guard visits.count >= 5, year.count >= 120, let first = numbers.first, let last = numbers.last else { return false }
        return visits.count { $0.count <= 4 } >= 5 || visits.count * 60 >= last - first
    }

    /// The places within `RecurringPlaceAnswers.matchRadiusMeters` of one of `answered`.
    func places(near answered: [GeoCoordinate]) -> Set<Int> {
        Set(centers.indices.filter { place in answered.contains { GeoMath.distance($0, centers[place]) <= RecurringPlaceAnswers.matchRadiusMeters } })
    }

    /// The days the user was at `place`: each photo day stands for the week around it, photo days of one week share it. Eight days of
    /// holiday are 14 days, a photo every week at home is every day (Z218).
    private func presence(at place: Int) -> Int { Self.presence(daysAt[place].map { days[$0].number }) }

    /// The same for photo days given by their numbers, in ascending order.
    static func presence(_ numbers: [Int]) -> Int {
        var around = 0, until = Int.min
        for number in numbers {
            around += number + 3 - max(number - 3, until + 1) + 1
            until = number + 3
        }
        return around
    }
}

// MARK: - 2. Where home was when

extension HabitualArea {
    /// The homes one after another: the sequence that covers the most time at home, where each change costs `livingDays`. Of two
    /// that cover as much, the one with the home where the newest photos are, and the later day of the change (Fuchs 17.12.2026, E30-89).
    /// `atHome`: per home the days there (`PlacesPassed.nights`). Whoever commutes is at home every evening, however many photos the day at
    /// work has, and whoever moved but still works in the old town is at the new home.
    private func residences(_ atHome: [Int: [Int]]) -> [Period] {
        let homes = atHome.keys.sorted()
        var there = [Int: [Int]]()
        for home in homes { for index in atHome[home]! { there[index, default: []].append(home) } }
        let seen = there.keys.sorted(), at = seen.map { there[$0]! }
        guard let newest = seen.last else { return [] }
        let time = timeAtHome(seen, at), indexOf = Dictionary(uniqueKeysWithValues: homes.enumerated().map { ($1, $0) })
        // In half days, from the first to the last of them. Per home the most time with home there now, and per photo day the home
        // before it (Viterbi).
        let change = 2 * (Self.livingDays - 1)
        var best = [Int](repeating: 0, count: homes.count), before: [[Int]] = []
        for n in seen.indices {
            let top = best.indices.max { (best[$0], -$0) < (best[$1], -$1) }!
            before.append(best.indices.map { n > 0 && best[top] - change >= best[$0] ? top : $0 })
            best = best.indices.map { max(best[$0], n > 0 ? best[top] - change : 0) }
            for (place, days) in zip(at[n], time[n]) { best[indexOf[place]!] += days }
        }
        let most = best.max()!, last = indexOf[days[newest].place] ?? indexOf[at[at.count - 1][0]]!
        var home = best[last] == most ? last : best.firstIndex(of: most)!, homeAt = [Int](repeating: 0, count: seen.count)
        for n in seen.indices.reversed() { (homeAt[n], home) = (homes[home], before[n][home]) }
        var result: [Period] = []
        for (n, index) in seen.enumerated() where at[n].contains(homeAt[n]) {
            let day = days[index].day
            if result.last?.place != homeAt[n] { result.append(Period(place: homeAt[n], start: day, end: day)) }
            result[result.count - 1].end = day
        }
        return result
    }

    /// What each of the photo days `seen` says for each of the homes the user was `at` then, in half days: all the time since the one
    /// before if they were there, too, but no more than four months; between two homes half of it each, but no more than a week. Nobody
    /// knows then where the user was.
    private func timeAtHome(_ seen: [Int], _ at: [[Int]]) -> [[Int]] {
        var time = at.map { [Int](repeating: 0, count: $0.count) }
        for n in seen.indices.dropFirst() {
            let between = days[seen[n]].number - days[seen[n - 1]].number
            for (index, place) in at[n].enumerated() { time[n][index] += at[n - 1].contains(place) ? 2 * min(between, 120) : min(between, 14) }
            for (index, place) in at[n - 1].enumerated() where !at[n].contains(place) { time[n - 1][index] += min(between, 14) }
        }
        return time
    }

    // MARK: 3. Time away

    /// Without the times away of up to a year (`maximumSojourn`) that ended with a return, the shortest first: a semester abroad with
    /// Christmas at home is one, and two months back at the old home in the first year after a move are one from the new home.
    private func withoutTimesAway(_ homes: [Period], _ atHome: [Int: [Int]]) -> [Period] {
        var homes = homes
        while true {
            var shortest: (between: Range<Int>, length: Int)?
            for first in homes.indices {
                for back in homes.indices.dropFirst(first + 2) where homes[back].place == homes[first].place {
                    let length = daysBetween(homes[first + 1].start, homes[back - 1].end)
                    guard length <= Self.yearAway else { break }
                    if length < shortest?.length ?? .max { shortest = (first..<back, length) }
                }
            }
            guard let between = shortest?.between else { return withoutStops(withoutWeeksAway(homes, atHome)) }
            homes[between.lowerBound].end = homes[between.upperBound].end
            homes.removeSubrange(between.lowerBound + 1...between.upperBound)
        }
    }

    /// Without the weeks at a new home in which the user was still at the one before for two days in three weeks of four, up to a year:
    /// whoever works away and comes home at weekends has not moved yet, as with every time away that ends with a return.
    private func withoutWeeksAway(_ homes: [Period], _ atHome: [Int: [Int]]) -> [Period] {
        var result: [Period] = []
        for var home in homes {
            if let before = result.last, let place = before.place {
                var weeks = [Int: [Date]]()
                for index in atHome[place]! where days[index].day >= home.start && days[index].day <= home.end {
                    weeks[daysBetween(home.start, days[index].day) / 7, default: []].append(days[index].day)
                }
                let back = weeks.filter { $0.value.count > 1 }.keys.sorted()
                let last = back.indices.last { ($0 + 1) * 4 >= (back[$0] + 1) * 3 }.map { back[$0] }
                if let last, let end = weeks[last]?.last, Self.livedDays...Self.yearAway ~= (last + 1) * 7 {
                    result[result.count - 1].end = end
                    guard let start = atHome[home.place!]!.first(where: { days[$0].day > end }).map({ days[$0].day }), start <= home.end,
                          daysBetween(start, home.end) + 1 >= Self.livingDays else { continue }
                    home.start = start
                }
            }
            result.append(home)
        }
        return result
    }

    /// Without the places the user moved on from within two months (`livedDays`): six weeks in each city are a journey, before the
    /// return as after it (E30-106). Not the first and the last: nobody knows how long before the photos or after them.
    private func withoutStops(_ homes: [Period]) -> [Period] {
        var result: [Period] = []
        for (index, home) in homes.enumerated() where index == 0 || index == homes.count - 1
            || daysBetween(home.start, homes[index + 1].start) >= Self.livedDays {
            if result.last?.place == home.place { result[result.count - 1].end = home.end } else { result.append(home) }
        }
        return result
    }

    /// The day of a move is at both homes: the last morning at the old one, or the first evening at the new one after a holiday, is no time
    /// away (random libraries move 20055, 30332). So both are home on the first day at the new one, and before it from the first photo there
    /// after the last day only at the old one, three weeks (`stayGap`) at most: days in both flats are all days of the move.
    /// `anyPhoto`: per home the days with any photo there.
    private func movingDays(_ anyPhoto: [Int: [Int]]) -> [(days: Range<Date>, homes: [Int])] {
        zip(periods, periods.dropFirst()).compactMap { old, new in
            guard let left = old.place, let home = new.place, let end = calendar.date(byAdding: .day, value: 1, to: new.start) else { return nil }
            let there = anyPhoto[home]!.filter { days[$0].day <= new.start && daysBetween(days[$0].day, new.start) <= Self.stayGapDays }
            let both = Set(there), onlyOld = anyPhoto[left]!.last { days[$0].day < new.start && !both.contains($0) } ?? -1
            return ((there.first { $0 > onlyOld }.map { days[$0].day } ?? new.start)..<end, [left, home])
        }
    }

    /// The same life once the user said that they live at `chosen` since `day` (Fuchs 17.12.2026, E30-91 R9): what the photos show
    /// there before that day are visits, from the home before (or from nowhere, where the photos tell none). Not the days that lead
    /// on to it, with no photo at the home before and no `stayGap` without any (a holiday right after the move), nor where the user
    /// had lived there for `livingDays` already: a day chosen too late makes no trip of everyday life.
    func visits(at chosen: GeoCoordinate, before day: Date) -> HabitualArea {
        guard let index = periods.lastIndex(where: { $0.start < day }), let place = periods[index].place,
              GeoMath.distance(centers[place], chosen) <= homeRadius else { return self }
        let start = periods[index].start, homeBefore = index > 0 ? periods[index - 1].place : nil
        var moved = day, next = days.firstIndex { $0.day >= day } ?? days.count
        while next > 0, days[next - 1].day >= start, homeBefore == nil || days[next - 1].place != homeBefore,
              daysBetween(days[next - 1].day, next < days.count ? days[next].day : day) <= Self.stayGapDays {
            next -= 1
            if days[next].place == place { moved = days[next].day }
        }
        guard let last = days[..<next].last(where: { $0.place == place && $0.day >= start })?.day,
              daysBetween(start, last) + 1 < Self.livingDays else { return self }
        var area = self
        if index == 0 { area.periods.insert(Period(place: nil, start: start, end: last), at: 0) } else { area.periods[index - 1].end = last }
        area.periods[index == 0 ? 1 : index].start = moved
        area.moves.removeAll { $0.days.contains(start) }
        area.movedOn = area.movedOn(after: Self.longStop) { area.distanceToHome($0, at: $1) <= homeRadius }
        return area
    }
}

// MARK: - What the trips ask

extension HabitualArea {
    /// The home at `date` (nil: none the photos tell). Periods start with a day, so the time of `date` does not matter.
    func home(at date: Date) -> Int? { (periods.last { $0.start <= date } ?? periods.first)?.place }

    /// The home at `date`, on the day of a move both, and the second places of everyday life then.
    func homes(at date: Date) -> [Int] {
        let homes = moves.first { $0.days.contains(date) }?.homes ?? home(at: date).map { [$0] } ?? []
        guard !everyday.isEmpty else { return homes }
        let day = calendar.startOfDay(for: date)
        return homes + everyday.filter { $1.contains { $0.contains(day) } }.map(\.key).sorted()
    }

    /// Their centres.
    func centers(at date: Date) -> [GeoCoordinate] { homes(at: date).map { centers[$0] } }

    /// Distance to them, without the places the user is often at.
    func distanceToUsualHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        centers(at: date).map { GeoMath.distance($0, coordinate) }.min() ?? .infinity
    }

    /// Distance to them or to a place the user is often at, whichever is closer.
    func distanceToHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        extraHomes.reduce(distanceToUsualHome(coordinate, at: date)) { min($0, GeoMath.distance($1, coordinate)) }
    }

    /// The home at the end of the library as the settings show it, and since when (nil: as long as the photos go back). A photo or
    /// two with a wrong date, years ahead, changes nothing: it is no month at another place.
    var today: DetectedHome? {
        guard let last = periods.last, let place = last.place else { return nil }
        return DetectedHome(center: centers[place], since: periods.count > 1 ? last.start : nil, photoDays: daysAt[place].count)
    }

    /// The place to ask „Dein Zuhause?“ about where the photos tell no home (`today` is nil): the one the user is at most, without
    /// those they called trips. Only the question knows it; until the answer every photo there counts as taken on the way (Fuchs
    /// 28.12.2026, E30-172).
    var likely: DetectedHome? {
        guard periods.isEmpty else { return nil }
        let called = places(near: tripPlaces)
        return mostlyAt(daysAt.indices.filter { !called.contains($0) }).map { DetectedHome(center: centers[$0], since: nil, photoDays: daysAt[$0].count) }
    }
}
