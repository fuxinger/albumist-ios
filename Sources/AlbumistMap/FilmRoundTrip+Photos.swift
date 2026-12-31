import Foundation
import AlbumistCore

extension FilmRoundTrip {
    /// Filters each revisited station's photos to its own visit time window so Day 9 does not repeat Day 1's photos: six hours before and
    /// after it, but only half way to another visit of the same place. Back after an outing of less than six hours, both visits had the
    /// photos of both, and the first of them showed the later ones where these are better (Z820).
    public static func scopedPhotos(
        visits: [StationVisit],
        baseShown: [[AssetID]],
        looks: [AssetID: PhotoPair.Look]
    ) -> [[AssetID]] {
        var visitsOfPlace: [Int: [Int]] = [:]
        for (idx, visit) in visits.enumerated() {
            for p in visit.station.placeIndices { visitsOfPlace[p, default: []].append(idx) }
        }
        let slack: TimeInterval = 6 * 3_600
        return visits.indices.map { idx in
            let pool = baseShown.indices.contains(idx) ? baseShown[idx] : []
            let others = visits[idx].station.placeIndices.flatMap { visitsOfPlace[$0] ?? [] }.filter { $0 != idx }
            guard !others.isEmpty, let window = visits[idx].window else { return pool }
            var from = window.lowerBound.addingTimeInterval(-slack), to = window.upperBound.addingTimeInterval(slack)
            for other in others.compactMap({ visits[$0].window }) {
                if other.upperBound < window.lowerBound {
                    from = max(from, window.lowerBound.addingTimeInterval(other.upperBound.timeIntervalSince(window.lowerBound) / 2))
                } else if other.lowerBound > window.upperBound {
                    to = min(to, window.upperBound.addingTimeInterval(other.lowerBound.timeIntervalSince(window.upperBound) / 2))
                }
            }
            let expanded = from...to
            let inWindow = pool.filter { id in
                guard let taken = looks[id]?.taken else { return false }
                return expanded.contains(taken)
            }
            return inWindow.isEmpty ? pool : inWindow
        }
    }
}
