import Foundation

/// The big trip on the start page "Reisen" (draft 1 of A95, approved by Fuchs on 4.12.2026): while the film offer
/// shows (`FilmOffer`), the trip that plays as a film with the most favourites ("Deine Reise mit den meisten
/// Lieblingsfotos"), or with the most photos when none of them has a favourite; afterwards the newest trip ("Neueste
/// Reise"). The big trip is one of the shelf's trips, never one of its own. Decided here and tested on Linux.
public struct TravelHero: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// The offer: the trip with the most favourites.
        case mostFavorites
        /// The offer, when no trip that plays has a favourite: the trip with the most photos.
        case mostPhotos
        /// No offer: the newest trip.
        case newest

        /// The big trip is the film offer.
        public var isOffer: Bool { self != .newest }
    }

    /// One trip of the shelf as the choice sees it.
    public struct Candidate: Hashable, Sendable {
        public var id: AlbumistID
        /// When the trip began: the newest trip began last.
        public var start: Date
        public var photos: Int
        public var favorites: Int
        /// The trip plays as a film (not as a story of photos at one place, and the map is on).
        public var playsAsFilm: Bool

        public init(id: AlbumistID, start: Date, photos: Int, favorites: Int, playsAsFilm: Bool) {
            self.id = id
            self.start = start
            self.photos = photos
            self.favorites = favorites
            self.playsAsFilm = playsAsFilm
        }
    }

    public var trip: AlbumistID
    public var reason: Reason

    public init(trip: AlbumistID, reason: Reason) {
        self.trip = trip
        self.reason = reason
    }

    /// The big trip, if there is a trip. `offering`: the film offer shows (`FilmOffer.isShowing`); without a trip that
    /// plays as a film there is none. `kept`: the big trip shown in this visit, which stays while it is still a
    /// candidate of the same kind (nothing moves under the user's finger, `StartVisit`); once the offer is over the
    /// newest trip takes its place.
    public static func choose(_ candidates: [Candidate], offering: Bool, keeping kept: TravelHero? = nil) -> TravelHero? {
        let playing = candidates.filter(\.playsAsFilm)
        if offering, !playing.isEmpty {
            if let kept, kept.reason.isOffer, playing.contains(where: { $0.id == kept.trip }) { return kept }
            let favourite = playing.max { before($0, $1, by: \.favorites) }
            if let favourite, favourite.favorites > 0 { return TravelHero(trip: favourite.id, reason: .mostFavorites) }
            return playing.max { before($0, $1, by: \.photos) }.map { TravelHero(trip: $0.id, reason: .mostPhotos) }
        }
        if let kept, kept.reason == .newest, candidates.contains(where: { $0.id == kept.trip }) { return kept }
        return candidates.max { newer($1, than: $0) }.map { TravelHero(trip: $0.id, reason: .newest) }
    }

    /// `a` ranks below `b`: fewer of `count`, else the older one (ties: the smaller id).
    private static func before(_ a: Candidate, _ b: Candidate, by count: KeyPath<Candidate, Int>) -> Bool {
        if a[keyPath: count] != b[keyPath: count] { return a[keyPath: count] < b[keyPath: count] }
        return newer(b, than: a)
    }

    /// `a` began after `b`; on the same moment the larger id counts as newer, so the choice never depends on the order.
    private static func newer(_ a: Candidate, than b: Candidate) -> Bool {
        if a.start != b.start { return a.start > b.start }
        return a.id.rawValue > b.id.rawValue
    }
}
