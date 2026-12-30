import Foundation

/// The same picture loaded into the library more than once, from a cloud folder or by a second import (BEFUNDE Z711): one shot where a
/// minimum counts shots, as a burst is (E30-58), however many of its copies an album holds (E30-117).
public enum SameShot {
    /// The time passes through a file as thousandths of a second, the place as hundredths of an arc second.
    static let timeTolerance = 0.001
    static let degreeTolerance = 0.000_01
    /// A picture is not loaded again more often than this. More of one full second are what a tool gave a day's scans: one time, one place.
    static let mostInAFullSecond = 5

    /// Surely the same picture: taken at the same moment, fraction of a second included, at the same place, of the same kind and with the
    /// same aspect ratio (a copy may be smaller). Two pictures of one second are two shots, and so are any two without a place: what a
    /// messenger or a scanner stored within one second has the same time as well.
    public static func isSame(_ a: AssetSnapshot, _ b: AssetSnapshot) -> Bool {
        guard let one = a.creationDate, let other = b.creationDate, abs(one.timeIntervalSince(other)) < timeTolerance,
              let here = a.usableLocation, let there = b.usableLocation, abs(here.latitude - there.latitude) <= degreeTolerance,
              abs(here.longitude - there.longitude) <= degreeTolerance else { return false }
        return a.kind == b.kind && hasSameAspectRatio(a, b)
    }

    /// Whether `copy`, which has no place, surely is `original`. Of a copy whose time lost the fraction the full second says enough.
    public static func isCopyWithoutPlace(_ copy: AssetSnapshot, of original: AssetSnapshot) -> Bool {
        guard copy.location == nil, copy.kind == original.kind, let one = copy.creationDate, let other = original.creationDate,
              hasSameAspectRatio(copy, original) else { return false }
        return abs(one.timeIntervalSince(other)) < timeTolerance || isFullSecond(one) && second(of: one) == second(of: other)
    }

    static func isFullSecond(_ date: Date) -> Bool { abs(date.timeIntervalSinceReferenceDate - Double(second(of: date))) < timeTolerance }

    /// One is the other made smaller, to the pixel. Unknown sizes are not the same.
    static func hasSameAspectRatio(_ a: AssetSnapshot, _ b: AssetSnapshot) -> Bool {
        let (small, large) = a.pixelWidth <= b.pixelWidth ? (a, b) : (b, a)
        guard small.pixelWidth > 0, small.pixelHeight > 0, large.pixelHeight > 0 else { return false }
        let scale = Double(small.pixelWidth) / Double(large.pixelWidth)
        return abs(Double(large.pixelHeight) * scale - Double(small.pixelHeight)) <= 1
    }

    /// Of the photos that are there more than once, each with the first of them in `photos`; that one is not among the keys. Of a full
    /// second only up to `mostInAFullSecond`: any more are shots of their own.
    public static func copies(in photos: some RandomAccessCollection<AssetSnapshot>) -> [AssetID: AssetID] {
        // Nearly every photo has its second to itself. Where many share one (a tool gave all of them the same time), each is compared only with
        // those of its spot: with 8,000 at places of their own the count took 10.6 instead of 0.4 seconds (BEFUNDE Z801, a debug build).
        var first: [Int: Int] = [:], others: [Spot: [Int]] = [:]
        var copies: [AssetID: AssetID] = [:], number: [AssetID: Int] = [:]
        first.reserveCapacity(photos.count)
        for (index, photo) in photos.enumerated() where photo.usableLocation != nil {
            guard let second = photo.creationDate.map(second(of:)) else { continue }
            guard let before = first[second] else {
                first[second] = index
                continue
            }
            func at(_ index: Int) -> AssetSnapshot { photos[photos.index(photos.startIndex, offsetBy: index)] }
            let spots = Spot.around(photo, second: second)
            // The first photo of the second lies in no spot; of the others the earliest one that is the same picture.
            let one = isSame(at(before), photo) ? at(before)
                : spots.compactMap { others[$0]?.first { isSame(at($0), photo) } }.min().map(at)
            if let one {
                copies[photo.id] = one.id
                if isFullSecond(photo.creationDate ?? .distantPast) { number[one.id, default: 1] += 1 }
            } else if let spot = Spot(photo, second: second) { others[spot, default: []].append(index) }
        }
        return number.values.contains { $0 > mostInAFullSecond } ? copies.filter { number[$0.value, default: 1] <= mostInAFullSecond } : copies
    }

    /// A second and a square of about ten meters, for looking photos up by both.
    private struct Spot: Hashable {
        var second: Int, latitude: Int, longitude: Int
        static let degrees = 10 * degreeTolerance

        init?(_ photo: AssetSnapshot, second: Int, north: Double = 0, east: Double = 0) {
            guard let place = photo.usableLocation else { return nil }
            (self.second, latitude) = (second, Int(((place.latitude + north) / Self.degrees).rounded(.down)))
            longitude = Int(((place.longitude + east) / Self.degrees).rounded(.down))
        }

        /// The squares a place within `degreeTolerance` may lie in: its own and, close to an edge, the next one.
        static func around(_ photo: AssetSnapshot, second: Int) -> Set<Spot> {
            let reach = [-1.5 * degreeTolerance, 1.5 * degreeTolerance]
            return Set(reach.flatMap { north in reach.compactMap { Spot(photo, second: second, north: north, east: $0) } })
        }
    }

    /// Its full second, for looking photos up by it.
    static func second(of date: Date) -> Int { Int((date.timeIntervalSinceReferenceDate + timeTolerance / 2).rounded(.down)) }
}
