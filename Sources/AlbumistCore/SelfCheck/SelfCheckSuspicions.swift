import Foundation

/// The suspicious cases of the self-check (A157, V1 to V4). V1 to V3 are the cases in which somebody else may have taken
/// the photos of a trip (target values of A156, research `handoffs/claude-20261216-A156-SOLLWERTE.md` @61de91f5, F1 to F3,
/// Fuchs 16.12.2026, E30-76); that question is not asked yet, here they are only counted. V4 are photos whose date or
/// place cannot be right or leads nowhere.
public struct SelfCheckSuspicions: Sendable {
    /// Farther than this from home a day trip is far (A156 „Fern“, the limit of P1-14).
    static let farMeters = TripDetector.Configuration().farAwayMeters

    private struct Shot {
        let id: AssetID
        let date: Date
        let place: GeoCoordinate
        /// The day on the clock where it was taken (`LocalTime`).
        let day: Int
    }

    private let shots: [AssetID: Shot]
    /// The photos at home that are on no trip, in time order.
    private let home: [Shot]

    /// - Parameters:
    ///   - trips: the trips Albumist suggests; their photos at the airport near home are part of the trip, not photos at home.
    ///   - zone: the home time zone, for photos whose place tells none.
    public init(facts: [AssetFacts], trips: [Trip], zone: TimeZone) {
        let onTrips = trips.reduce(into: Set<AssetID>()) { $0.formUnion($1.albumAssetIDs) }
        var shots: [AssetID: Shot] = [:], home: [Shot] = []
        for f in facts {
            let onTrip = onTrips.contains(f.id)
            guard onTrip || f.atHome, let date = f.asset.creationDate, let place = f.asset.usableLocation else { continue }
            let shot = Shot(id: f.id, date: date, place: place, day: LocalTime.day(LocalTime.wallClock(date, in: f.timeZone ?? zone)))
            if onTrip { shots[f.id] = shot } else { home.append(shot) }
        }
        self.shots = shots
        self.home = home.sorted { $0.date < $1.date }
    }

    /// The kinds V1, V2 and V3 this trip has; a day trip can have both V1 and V2.
    public func kinds(of trip: Trip) -> [SelfCheckKind] { evidence(of: trip).kinds }

    /// The photos at home that make this trip suspicious, in time order: of a day trip those of its day, of a longer one
    /// those taken during it. Empty for a trip without a kind.
    public func photosAtHome(during trip: Trip) -> [AssetID] { evidence(of: trip).home.map(\.id) }

    private func evidence(of trip: Trip) -> (kinds: [SelfCheckKind], home: [Shot]) {
        let taken = trip.albumAssetIDs.compactMap { shots[$0] }.sorted { $0.date < $1.date }
        guard let first = taken.first, let last = taken.last, !home.isEmpty else { return ([], []) }
        let days = last.day - first.day + 1
        if days <= 1 {
            // Two days around are enough: no clock is more than a day from another.
            let sameDay = homeShots(from: first.date - 2 * 86_400, to: last.date + 2 * 86_400).filter { $0.day == first.day }
            var found: [SelfCheckKind] = []
            if sameDay.contains(where: { !Self.isReachable($0, in: taken) }) { found.append(.jumpOnOneDay) }
            let before = sameDay.last { $0.date < first.date }, after = sameDay.first { $0.date > last.date }
            if let before, after != nil, GeoMath.distance(trip.centroid, before.place) > Self.farMeters {
                found.append(.farDayTripBetweenPhotosAtHome)
            }
            return (found, found.isEmpty ? [] : sameDay)
        }
        let between = homeShots(from: first.date, to: last.date).filter { $0.date > first.date && $0.date < last.date }
        let daysAtHome = Set(between.map(\.day)).count
        return daysAtHome >= 2 && daysAtHome * 3 >= days ? ([.photosAtHomeDuringTrip], between) : ([], [])
    }

    /// Whether the user can have got from the last photo of the trip before `shot` to it and on to the next one
    /// (`TripDetector.minimumTravelTime`). `taken`: the photos of the trip in time order.
    private static func isReachable(_ shot: Shot, in taken: [Shot]) -> Bool {
        let next = taken.partitioningIndex { $0.date > shot.date }
        if next > 0, !reaches(taken[next - 1], shot) { return false }
        return next == taken.count || reaches(shot, taken[next])
    }

    private static func reaches(_ from: Shot, _ to: Shot) -> Bool {
        to.date.timeIntervalSince(from.date) >= TripDetector.minimumTravelTime(meters: GeoMath.distance(from.place, to.place))
    }

    private func homeShots(from start: Date, to end: Date) -> ArraySlice<Shot> {
        let lower = home.partitioningIndex { $0.date >= start }, upper = home.partitioningIndex { $0.date > end }
        return home[lower..<max(lower, upper)]
    }
}

private extension Array {
    /// The first index whose element satisfies `belongs`, in an array whose elements that do all come last.
    func partitioningIndex(where belongs: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if belongs(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
