import Foundation
import AlbumistCore

/// The new film of one trip (E30-42, `FilmEdition.journey`, behind Fuchs' hidden switch): the trip's places at its own
/// radius (`TripFilm.journeyStations`, never merged to 14), what the iPhone knows of the photos at each (`TripPhotos.looks`:
/// only for this film, only in its memory, never stored or sent) and the direction for them (`FilmDirection`). The app
/// makes its film from it (`FilmRequest(journey:)`); a pure function, tested on Linux (`FilmJourneyTests`).
public struct FilmJourney: Hashable, Sendable {
    /// Every place of the trip, in the trip's order (`TripFilm.journeyStations`).
    public var places: [TripFilmStation]
    public var direction: FilmDirection
    /// Each stop's best photos, best first, as many as the film loads (`TripPhotos.best`, `choices`).
    public var best: [[AssetID]]
    /// The stops that show two photos (`FilmDirection.seconds`): both photos' shapes, and the second photo.
    public var pairs: [Int: PhotoPair]
    public var seconds: [Int: AssetID]

    /// `choices`: how many of a stop's best photos the film loads (`FilmPictures.choices` in the app).
    public init(geometry: TripGeometry, photos: TripPhotos, choices: Int) {
        let places = TripFilm.journeyStations(of: geometry)
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        // Every photo of a place the film may show (A70: never a screenshot or a document), best first: all places in one
        // pass over the trip's photos (second check of #120, S3).
        let shown = photos.best(ofStations: places.map(\.placeIndices))
        let directed = places.indices.map { index in
            let looks = shown[index].map { photos.looks[$0] }
            let dates = looks.compactMap { $0?.taken }
            let stay = dates.max().map { last in dates.min().map { last.timeIntervalSince($0) } ?? 0 } ?? 0
            return FilmDirection.Place(coordinate: points[index], looks: looks, stay: stay)
        }
        let days = geometry.dayCounts.map { FilmDirection.Day(photos: $0.photoCount, place: Self.onlyPlace(of: $0, in: places)) }
        let direction = FilmDirection(places: directed, days: days, choices: choices)
        self.places = places
        self.direction = direction
        best = direction.stops.map { Array(shown[$0].prefix(choices)) }
        var pairs: [Int: PhotoPair] = [:], seconds: [Int: AssetID] = [:]
        for (stop, second) in direction.seconds {
            let looks = directed[direction.stops[stop]].looks, ids = shown[direction.stops[stop]]
            guard let first = looks.first ?? nil, looks.indices.contains(second), let other = looks[second], ids.indices.contains(second)
            else { continue }
            pairs[stop] = PhotoPair(first: first.aspect, second: other.aspect)
            seconds[stop] = ids[second]
        }
        self.pairs = pairs
        self.seconds = seconds
    }

    /// The film's stops: the places that land or are passed, in order.
    public var stations: [TripFilmStation] { direction.stops.map { places[$0] } }

    /// For each leg (by the stop it leaves) where the places on its line lie (`TripFlight.vias`), as the stops lie: at
    /// their main place.
    public func vias(geometry: TripGeometry) -> [[GeoCoordinate]] {
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        return direction.vias.map { $0.map { points[$0] } }
    }

    /// The place `day` was at (`TripDay.placeIndex`), by its index in `places`: only where exactly one place holds it.
    /// A place the trip came back to (there and back) leaves the day without a place: which visit it was is not sure,
    /// so the film says „Dein längster Tag“ nowhere.
    static func onlyPlace(of day: TripDay, in places: [TripFilmStation]) -> Int? {
        guard let index = day.placeIndex else { return nil }
        let holding = places.indices.filter { places[$0].placeIndices.contains(index) }
        return holding.count == 1 ? holding[0] : nil
    }
}
