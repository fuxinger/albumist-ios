import Foundation
import AlbumistCore

/// Which of a stop's photos the film shows first, and so where it lands (Fuchs 22.12.2026: „Kann man immer exakt dort landen, wo ein
/// Foto entstanden ist? Vorzugsweise bei einer Sehenswürdigkeit oder einem Mittelpunkt?“): a good one of a sight, without one the
/// best one. Where the map draws none of the best, the film lands in the middle of the place (`FilmJourney.leadCoordinates`).
enum FilmLead {
    /// What the image analysis calls a sight: the search's „Sehenswürdigkeiten“ and „Architektur“, and a lighthouse.
    static let sights = Set(["misc.landmark", "misc.architecture"].flatMap { ImageTaxonomy.byID[$0]?.visionIdentifiers ?? [] } + ["lighthouse"])
    /// Looked for among so many of the stop's best photos: what lies farther down is no photo to begin a place with.
    static let among = 24

    /// Whether it is a good photo of a sight, taken near enough to the stop to land there.
    static func isSight(_ id: AssetID, at stop: GeoCoordinate, photos: TripPhotos) -> Bool {
        guard let look = photos.looks[id], look.favorite || (look.beauty ?? -.infinity) >= FilmDirection.goodFrom,
              !sights.isDisjoint(with: look.keywords), let place = photos.locations[id] else { return false }
        return GeoMath.distance(place, stop) <= FilmJourney.leadReach
    }

    /// `ids` (a stop's photos, best first) with the one to begin with in front; the others keep their order.
    static func ordered(_ ids: [AssetID], at stop: GeoCoordinate, photos: TripPhotos) -> [AssetID] {
        let sight = ids.prefix(among).firstIndex { isSight($0, at: stop, photos: photos) }
        guard let sight, sight > 0 else { return ids }
        var ordered = ids
        ordered.insert(ordered.remove(at: sight), at: 0)
        return ordered
    }
}
