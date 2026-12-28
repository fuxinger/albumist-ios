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
        // Nearly every photo has its second to itself.
        var first: [Int: Int] = [:], others: [Int: [Int]] = [:]
        var copies: [AssetID: AssetID] = [:], number: [AssetID: Int] = [:]
        first.reserveCapacity(photos.count)
        for (index, photo) in photos.enumerated() where photo.usableLocation != nil {
            guard let second = photo.creationDate.map(second(of:)) else { continue }
            guard let before = first[second] else {
                first[second] = index
                continue
            }
            let one = ([before] + (others[second] ?? [])).lazy.map { photos[photos.index(photos.startIndex, offsetBy: $0)] }.first { isSame($0, photo) }
            if let one {
                copies[photo.id] = one.id
                if isFullSecond(photo.creationDate ?? .distantPast) { number[one.id, default: 1] += 1 }
            } else { others[second, default: []].append(index) }
        }
        return number.values.contains { $0 > mostInAFullSecond } ? copies.filter { number[$0.value, default: 1] <= mostInAFullSecond } : copies
    }

    /// Its full second, for looking photos up by it.
    static func second(of date: Date) -> Int { Int((date.timeIntervalSinceReferenceDate + timeTolerance / 2).rounded(.down)) }
}
