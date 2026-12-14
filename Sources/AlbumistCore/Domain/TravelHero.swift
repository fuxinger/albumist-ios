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

    /// The big trip, if there is a trip. `offering`: the film offer may show (`StartPage.Input.offering`); without a
    /// trip that plays as a film there is none. `kept`: the big trip shown in this visit, which stays while it is still a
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

    /// One stop of the dark veil over the big trip's photo: how dark, and where, as a fraction of the card's height.
    public struct VeilStop: Hashable, Sendable {
        public var opacity: Double
        public var location: Double
    }

    /// The veil over the big trip's photo (draft 1 of A95) for words whose top stands at `wordsTop` (a fraction of the
    /// card's height from its top, the words' padding included): clear down to a sixth of the card above the words, at
    /// full strength a sixth below their top, a little darker to the bottom; darker with Increase Contrast (`stronger`).
    /// Draft 1 drew it for words near the middle (clear to 0.28, full at 0.62), and it is never lighter than that. A
    /// taller block of words, the free films' line under "Film abspielen" or larger text, takes the veil up with it: the
    /// line put the title on the clear part, about 1.8:1 on a bright photo (second check of the purchase screens
    /// 9.12.2026, K5, Mac proof 48258193589).
    public static func veil(wordsTop: Double, stronger: Bool) -> [VeilStop] {
        let top = wordsTop.isFinite ? min(max(wordsTop, 0), 1) : 0.45
        let clear = min(max(top - 0.17, 0), 0.28)
        let full = min(max(top + 0.17, clear + 0.1), 0.62)
        return [VeilStop(opacity: 0, location: clear), VeilStop(opacity: stronger ? 0.82 : 0.68, location: full),
                VeilStop(opacity: stronger ? 0.9 : 0.8, location: 1)]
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
