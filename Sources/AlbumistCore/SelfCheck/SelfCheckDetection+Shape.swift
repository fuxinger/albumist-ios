import Foundation

/// A trip that a change moves although it must not (N1, N2), in numbers for the big self-test: enough to make the case again with
/// made-up photos, and nothing that says where or when it was.
extension SelfCheckDetection {
    /// The time between two photos one after the other, and how far apart they are.
    public struct Gap: Hashable, Sendable, CustomStringConvertible {
        public var hours = 0, photoFreeDays = 0, kilometers = 0
        public var description: String { "\(hours) h, \(photoFreeDays) days without a photo, \(kilometers) km" }
    }

    public struct Shape: Hashable, Sendable, CustomStringConvertible {
        public var photos = 0
        /// The days with a photo, by the sun over it as the detection counts them.
        public var days = 0
        public var hours = 0
        /// The nearest and the farthest photo from home; nil without a home.
        public var kilometersFromHome: ClosedRange<Int>?
        public var longestGap: Gap?
        /// From the photo before the trip to its first one, and from its last one to the next.
        public var before: Gap?
        public var after: Gap?

        public var description: String {
            let home = kilometersFromHome.map { "\($0.lowerBound) to \($0.upperBound) km from home" } ?? "no home"
            let gaps = [("longest gap", longestGap), ("before it", before), ("after it", after)].compactMap { name, gap in gap.map { "; \(name) \($0)" } }
            return "\(photos) photos on \(days) days, \(hours) h, \(home)" + gaps.joined()
        }
    }

    /// nil when none of the photos counts for the detection.
    public func shape(of trip: Set<AssetID>) -> Shape? {
        let all = located, homes = homes(all)
        let photos = all.map { (at: $0.creationDate!, place: $0.usableLocation!) }
        let indices = all.indices.filter { trip.contains(all[$0].id) }
        guard let first = indices.first, let last = indices.last else { return nil }
        func whole(_ value: Double) -> Int { value.isFinite ? Int(min(abs(value), 1e9).rounded()) : 0 }
        func gap(_ from: Int, _ to: Int) -> Gap? {
            guard photos.indices.contains(from), photos.indices.contains(to) else { return nil }
            let (a, b) = (photos[from], photos[to])
            return .init(hours: whole(b.at.timeIntervalSince(a.at) / 3_600),
                         photoFreeDays: TripDetector.photoFreeDays(from: a.at, at: a.place, to: b.at, at: b.place),
                         kilometers: whole(GeoMath.distance(a.place, b.place) / 1_000))
        }
        let away = indices.map { homes.distanceToHome(photos[$0].place, at: photos[$0].at) }.filter(\.isFinite).map { whole($0 / 1_000) }
        return Shape(photos: indices.count, days: Set(indices.map { TripDetector.solarDay(photos[$0].at, at: photos[$0].place) }).count,
                     hours: whole(photos[last].at.timeIntervalSince(photos[first].at) / 3_600),
                     kilometersFromHome: away.min().flatMap { least in away.max().map { least...$0 } },
                     longestGap: zip(indices, indices.dropFirst()).compactMap { gap($0, $1) }.max { $0.hours < $1.hours },
                     before: gap(first - 1, first), after: gap(last, last + 1))
    }
}
