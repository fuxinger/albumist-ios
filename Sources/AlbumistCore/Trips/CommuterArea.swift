import Foundation

/// The habitual area ("gewöhnlicher Aufenthaltsbereich") as every library had it until 30.12.2026, now only for whoever goes to and fro
/// between two places week after week (`WeeklyReturns`): moved here as it was, so for them nothing changes until the user says whether both
/// places are home (E30-226). Every rule tried in its place made trips of the weekends at home in some other life (reviews of PR 314).
/// Of the home of today it knows what `HabitualArea` knows, but no place to ask about (`likely`), as before.
///
/// A place is habitual around a date when it holds a quarter of the photo days of the
/// surrounding months, spread over three weeks or more. This refines it:
/// - A long stay away that the user comes back from (semester, sabbatical, Work & Travel, a
///   month on a long journey) is time away, not a new home: its days do not make its place
///   habitual, and the place the user came from stays habitual meanwhile. Moving house is
///   told apart by the missing return; a stay longer than a year is a move even with one.
/// - A short stay away (a holiday) that made its place habitual only through its own days is
///   time away too, when the user was at home right before and after it (Z193).
/// - A town of holidays that is habitual on none of its own photo days is so on no other day (Z327).
/// - Places the user said they are often at count at every time.
struct CommuterArea: HomeDetection {
    /// `number`: the day counted from 1 January 2001 in the calendar's time zone, for distances in days.
    struct Day { let day: Date; let number: Int; let coordinate: GeoCoordinate; var cluster: Int }
    /// A stay at one place: its first and last photo day and the indices of the days between.
    struct Stay { let start: Date; let end: Date; let days: Range<Int> }
    /// The user lived at `cluster` from `start` to `end` (photo days) and came back to `home`.
    struct Sojourn: Sendable, Hashable { var cluster: Int; var start: Date; var end: Date; var home: Int }

    var days: [Day] = []
    /// Per day: it counts toward its place being habitual (days of a sojourn do not).
    var counts: [Bool] = []
    var clusterCentroids: [GeoCoordinate] = []
    let windowDays: Int
    let calendar: Calendar
    let homeRadius: Double
    let extraHomes: [OftenPlace]
    /// The places the user called trips („Nein, das sind Reisen“, or taken back in „Dein Zuhause“, Z219);
    /// `answeredTripClusters` leaves out the place the user is at most.
    var tripClusters: Set<Int> = []
    var homesByDay: [Date: [Int]] = [:]
    var globalHome: Int?
    /// Counting photo days per cluster, ascending, and their day numbers (`Day.number`).
    var clusterDays: [[Date]] = []
    var clusterDayNumbers: [[Int]] = []
    var requireSpread = false
    private(set) var sojourns: [Sojourn] = []
    /// Instants where a long time away is split: the user moved on from one place they stayed
    /// at for weeks to the next without coming back in between (digital nomad, a long
    /// journey with long stops). Each such stay is its own trip.
    private(set) var movedOn: [Date] = []
    /// The home at the end of the library, for the settings.
    var today: DetectedHome? { days.last.flatMap { mainHome(at: $0.day) } }
    /// Per place of the area its photo days (`stays`), those of a stay away too.
    var allClusterDays: [[Date]] = []

    /// A place only counts as home when its photo days inside the window lie at least this
    /// far apart. A burst of holiday days (one trip, even a long one) never makes a place
    /// "home", which matters for people who mostly take photos while travelling.
    static let minimumHomeSpread: TimeInterval = 21 * 86_400
    /// Photo days at one place at most this far apart belong to one stay there. Three weeks:
    /// a Christmas visit home does not end a semester abroad, a monthly visit is a new stay.
    static let stayGap: TimeInterval = 21 * 86_400
    /// A stay away that ends with a return counts as time away up to this length; a longer one
    /// is a move (two years abroad, then back).
    static let maximumSojourn: TimeInterval = 365 * 86_400
    /// How far before and after a stay the place the user came from and went back to is looked for.
    static let returnHorizon: TimeInterval = 365 * 86_400

    /// - Precondition: `assets` are in time order (`TripDetector.analyse` sorts them by date and
    ///   id). The point of a day with more than `GeoMath.daySample` photos is taken from photos
    ///   spread over the day in this order; out of order, the sample would not cover the day.
    /// `tripPlaces`: the centers of the places whose short stays stay trips (`tripClusters`).
    init(assets: [AssetSnapshot], calendar: Calendar, windowDays: Int, homeRadius: Double = 30_000, extraHomes: [OftenPlace] = [],
         tripPlaces: [GeoCoordinate] = []) {
        self.calendar = calendar
        self.windowDays = windowDays
        self.homeRadius = homeRadius
        self.extraHomes = extraHomes
        var perDay: [Date: [GeoCoordinate]] = [:]
        for asset in assets {
            guard let c = asset.usableLocation, let d = asset.creationDate else { continue }
            perDay[calendar.startOfDay(for: d), default: []].append(c)
        }
        // One representative point per day (`GeoMath.dayPoint`): of up to 15 photos spread over
        // the whole day in time order, the one with the most others within 1 km, the most
        // central among equals. The place of most of the day's photos wins, not the first 15
        // (review 18.11.2026, G1-02).
        let dayPoints = perDay.map { day, coordinates -> (Date, GeoCoordinate) in
            (day, GeoMath.dayPoint(coordinates) ?? coordinates[0])
        }.sorted { $0.0 < $1.0 }

        let clusterer = GeoClusterer(epsilonMeters: 15_000, minPoints: 3)
        let result = clusterer.cluster(dayPoints.map(\.1))
        var labels = [Int](repeating: -1, count: dayPoints.count)
        for (ci, cluster) in result.clusters.enumerated() {
            for m in cluster.memberIndices { labels[m] = ci }
        }
        clusterCentroids = result.clusters.map(\.centroid)
        tripClusters = Self.clusters(of: clusterCentroids, near: tripPlaces)
        days = dayPoints.enumerated().map { Day(day: $1.0, number: Self.dayNumber($1.0, in: calendar), coordinate: $1.1, cluster: labels[$0]) }
        allClusterDays = [[Date]](repeating: [], count: result.clusters.count)
        for d in days where d.cluster >= 0 { allClusterDays[d.cluster].append(d.day) }
        // Spread is only demanded once some place shows it; a library of a few weeks keeps
        // the plain majority rule (otherwise its home would turn into one long trip).
        requireSpread = allClusterDays.contains { ($0.last ?? .distantPast).timeIntervalSince($0.first ?? .distantPast) >= Self.minimumHomeSpread }

        let longStaysAway = findSojourns(allClusterDays)
        sojourns = longStaysAway.whole
        findHabitualDays()
        // Second pass only when a holiday made its own place habitual (Z193), also as part of a
        // long stay there with days at home between (Z255).
        let away = findShortStaysAway(allClusterDays) + visitsAway(longStaysAway.visits)
        if !away.isEmpty {
            sojourns += away
            findHabitualDays()
        }
        makeLongStaysWhole(allClusterDays)
        makeVisitsWhole()
        leaveOutHolidayTowns(allClusterDays, photos: perDay)
        movedOn = movedOn(after: Self.minimumHomeSpread) { distanceToHome($0, at: $1) <= homeRadius }
    }

    /// The days that count for their place, the global home and the habitual places of every
    /// photo day, from the sojourns found so far.
    mutating func findHabitualDays() {
        counts = days.map { d in !sojourns.contains { $0.cluster == d.cluster && $0.start <= d.day && d.day <= $0.end } }
        clusterDays = Array(repeating: [], count: clusterCentroids.count)
        clusterDayNumbers = Array(repeating: [], count: clusterCentroids.count)
        for (i, d) in days.enumerated() where d.cluster >= 0 && counts[i] {
            clusterDays[d.cluster].append(d.day)
            clusterDayNumbers[d.cluster].append(d.number)
        }

        var global: [Int: Int] = [:]
        for (i, d) in days.enumerated() where d.cluster >= 0 && counts[i] && isSpread(d.cluster, from: .distantPast, to: .distantFuture) {
            global[d.cluster, default: 0] += 1
        }
        globalHome = nil
        if let best = global.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }), best.value >= 5 { globalHome = best.key }

        // Sliding window over the sorted days: O(days) instead of O(days²). Every photo day
        // counts in the total, only counting days count for their place.
        homesByDay = [:]
        let window = Double(windowDays) * 86_400
        var lo = 0, hi = 0
        var perCluster: [Int: Int] = [:]
        for d in days {
            while hi < days.count && days[hi].day <= d.day.addingTimeInterval(window) {
                if days[hi].cluster >= 0 && counts[hi] { perCluster[days[hi].cluster, default: 0] += 1 }
                hi += 1
            }
            while lo < hi && days[lo].day < d.day.addingTimeInterval(-window) {
                if days[lo].cluster >= 0 && counts[lo] { perCluster[days[lo].cluster, default: 0] -= 1 }
                lo += 1
            }
            let lower = d.day.addingTimeInterval(-window), upper = d.day.addingTimeInterval(window)
            let candidates = perCluster.filter { $0.value > 0 && isSpread($0.key, from: lower, to: upper) }
            homesByDay[d.day] = Self.select(counts: candidates, total: hi - lo, returnedTo: returnHomes(at: d.day), fallback: globalHome)
        }
    }

    /// Home clusters around `date`: clusters holding ≥ 25 % of the photo days in the window.
    func homeClusters(at date: Date) -> [Int] {
        let center = calendar.startOfDay(for: date)
        if let cached = homesByDay[center] { return cached }
        return computeHomeClusters(center: center)
    }

    func computeHomeClusters(center: Date) -> [Int] {
        guard !days.isEmpty else { return [] }
        let lower = center.addingTimeInterval(-Double(windowDays) * 86_400)
        let upper = center.addingTimeInterval(Double(windowDays) * 86_400)
        var perCluster: [Int: Int] = [:]
        var total = 0
        for (i, d) in days.enumerated() where d.day >= lower && d.day <= upper {
            total += 1
            if d.cluster >= 0 && counts[i] { perCluster[d.cluster, default: 0] += 1 }
        }
        return Self.select(counts: perCluster.filter { isSpread($0.key, from: lower, to: upper) }, total: total,
                           returnedTo: returnHomes(at: center), fallback: globalHome)
    }

    /// The places the user came from and went back to, during their sojourns at `day`.
    func returnHomes(at day: Date) -> [Int] {
        sojourns.filter { $0.start <= day && day <= $0.end }.map(\.home)
    }

    /// True if the cluster's photo days between `lower` and `upper` span at least `minimumHomeSpread`.
    func isSpread(_ cluster: Int, from lower: Date, to upper: Date) -> Bool {
        guard requireSpread else { return true }
        let list = clusterDays[cluster]
        var lo = 0, hi = list.count
        while lo < hi { let mid = (lo + hi) / 2; if list[mid] < lower { lo = mid + 1 } else { hi = mid } }
        let first = lo
        lo = first; hi = list.count
        while lo < hi { let mid = (lo + hi) / 2; if list[mid] <= upper { lo = mid + 1 } else { hi = mid } }
        let last = lo - 1
        guard first < list.count, last >= first else { return false }
        return list[last].timeIntervalSince(list[first]) >= Self.minimumHomeSpread
    }

    static func select(counts: [Int: Int], total: Int, returnedTo: [Int], fallback: Int?) -> [Int] {
        let threshold = max(3, Int(Double(total) * 0.25))
        let homes = Set(counts.filter { $0.value >= threshold }.map(\.key)).union(returnedTo).sorted()
        if homes.isEmpty, let fallback { return [fallback] }
        return homes
    }

    /// Distance to the habitual area or to a place the user is often at, whichever is closer.
    func distanceToHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        let usual = distanceToUsualHome(coordinate, at: date)
        return extraHomes.nearest(usual, to: coordinate, at: date, radius: homeRadius, homes: centers(at: date))
    }

    /// The centres of the habitual area at `date` (several near a border or during a long stay away).
    func centers(at date: Date) -> [GeoCoordinate] {
        homeClusters(at: date).map { clusterCentroids[$0] }
    }

    /// The home at `date` as the settings show it: the habitual place with the most photo days,
    /// and since when it has been habitual without a break (the move there).
    func mainHome(at date: Date) -> DetectedHome? {
        guard let best = mainCluster(at: date) else { return nil }
        let end = calendar.startOfDay(for: date)
        var since: Date?
        var always = true
        for d in days.reversed() where d.day <= end {
            guard homesByDay[d.day]?.contains(best) == true else { always = false; break }
            since = d.day
        }
        return DetectedHome(center: clusterCentroids[best], since: always ? nil : since, photoDays: clusterDays[best].count)
    }

    private func mainCluster(at date: Date) -> Int? {
        homeClusters(at: date).max { (clusterDays[$0].count, -$0) < (clusterDays[$1].count, -$1) }
    }

    func main(at date: Date) -> GeoCoordinate? { mainCluster(at: date).map { clusterCentroids[$0] } }

    /// Distance to the habitual area alone, without the places the user is often at.
    func distanceToUsualHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        let homes = homeClusters(at: date)
        guard !homes.isEmpty else { return .infinity }
        return homes.map { GeoMath.distance(clusterCentroids[$0], coordinate) }.min() ?? .infinity
    }
}
