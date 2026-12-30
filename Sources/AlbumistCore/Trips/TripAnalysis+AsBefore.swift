import Foundation

extension Trip {
    /// From its first photo to its last.
    public var span: DateInterval { DateInterval(start: start, end: max(start, end)) }
}

extension TripAnalysis {
    /// This analysis with the trips of `other` around `spans`: the two found the home another way (`HomeRule`), and there the trips stay as
    /// that way finds them. Where trips of the two overlap in time, all of them are those of `other`: no photo is in two trips, and no trip
    /// next to them loses its other photos. Where `other` finds no trip at a span any more, nothing changes.
    ///
    /// The photos at home and the stays follow the trips. The homes of today, the places often visited and the rule stay those of this one.
    /// - Returns: with the times taken from `other` in `asBefore`.
    public func keeping(_ spans: [DateInterval], as other: TripAnalysis, assets: [AssetSnapshot]) -> TripAnalysis {
        let wanted = spans.filter { span in other.trips.contains { $0.span.intersects(span) } }
        guard !wanted.isEmpty else { return self }
        var result = self
        result.asBefore = Self.joined((trips + other.trips).map(\.span) + wanted).filter { time in wanted.contains(where: time.intersects) }
        func isKept(_ span: DateInterval) -> Bool { result.asBefore.contains { $0.intersects(span) } }

        struct Part { var trip: Trip, index: Int, isOther: Bool }
        let parts = (trips.enumerated().filter { !isKept($0.element.span) }.map { Part(trip: $0.element, index: $0.offset, isOther: false) }
            + other.trips.enumerated().filter { isKept($0.element.span) }.map { Part(trip: $0.element, index: $0.offset, isOther: true) })
            .sorted { ($0.trip.start, $0.trip.end) < ($1.trip.start, $1.trip.end) }
        result.trips = parts.map(\.trip)
        var mine: [Int: Int] = [:], theirs: [Int: Int] = [:]
        for (place, part) in parts.enumerated() { if part.isOther { theirs[part.index] = place } else { mine[part.index] = place } }

        // The visits of the two are counted apart.
        let visits = (stays.map(\.visit).max() ?? -1) + 1
        result.stays = (stays.filter { !isKept($0.span) }.map { $0.at(trip: $0.tripIndex.flatMap { mine[$0] }) }
            + other.stays.filter { isKept($0.span) }.map { $0.at(trip: $0.tripIndex.flatMap { theirs[$0] }, visit: visits + $0.visit) })
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        for asset in assets where atHome.contains(asset.id) != other.atHome.contains(asset.id) {
            guard let date = asset.creationDate, isKept(DateInterval(start: date, end: date)) else { continue }
            if other.atHome.contains(asset.id) { result.atHome.insert(asset.id) } else { result.atHome.remove(asset.id) }
        }
        return result
    }

    /// `spans` with those that overlap as one.
    private static func joined(_ spans: [DateInterval]) -> [DateInterval] {
        spans.sorted().reduce(into: []) { joined, span in
            if let last = joined.last, span.start <= last.end {
                joined[joined.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end))
            } else {
                joined.append(span)
            }
        }
    }
}

extension AwayStay {
    fileprivate var span: DateInterval { DateInterval(start: start, end: max(start, end)) }

    fileprivate func at(trip: Int?, visit: Int? = nil) -> AwayStay {
        var stay = self
        (stay.tripIndex, stay.visit) = (trip, visit ?? self.visit)
        return stay
    }
}
