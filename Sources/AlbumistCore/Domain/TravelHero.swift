import Foundation

/// The big trip on the start page "Reisen" (draft 1 of A95, approved by Fuchs on 4.12.2026): while the film offer
/// shows (`FilmOffer`), the trip that plays as a film with the most favourites ("Deine Reise mit den meisten
/// Lieblingsfotos"), or with the most photos when none of them has a favourite; afterwards the trip that began on this day
/// a year or more ago ("Heute vor einem Jahr", `TripAnniversary`; A204, Fuchs 23.12.2026, E30-142), and on all other days the
/// newest trip ("Neueste Reise"). The big trip is one of the shelf's trips, never one of its own. Decided here and tested on
/// Linux.
///
/// The day decides, and nothing is kept: the reason changes at most once a day, and never while the page is open
/// (`StartVisit.hero`).
public struct TravelHero: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// The offer: the trip with the most favourites.
        case mostFavorites
        /// The offer, when no trip that plays has a favourite: the trip with the most photos.
        case mostPhotos
        /// No offer: the trip that began on this day so many years ago.
        case anniversary(years: Int)
        /// None of them: the newest trip.
        case newest

        /// The big trip is the film offer.
        public var isOffer: Bool {
            switch self {
            case .mostFavorites, .mostPhotos: true
            case .anniversary, .newest: false
            }
        }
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
        /// It began on this day so many years ago (`TripAnniversary`), nil on every other day.
        public var anniversary: Int?

        public init(id: AlbumistID, start: Date, photos: Int, favorites: Int, playsAsFilm: Bool, anniversary: Int? = nil) {
            self.id = id
            self.start = start
            self.photos = photos
            self.favorites = favorites
            self.playsAsFilm = playsAsFilm
            self.anniversary = anniversary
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
    /// candidate (nothing moves under the user's finger, `StartVisit`): only the offer, when it begins, takes the place of
    /// another. Its trip stays too once a film was played and the offer is over: the photo the film began from is the one it
    /// comes back to (A204), and the next visit has the trip of the day.
    public static func choose(_ candidates: [Candidate], offering: Bool, keeping kept: TravelHero? = nil) -> TravelHero? {
        let playing = candidates.filter(\.playsAsFilm)
        if offering, !playing.isEmpty {
            if let kept, kept.reason.isOffer, playing.contains(where: { $0.id == kept.trip }) { return kept }
            let favourite = playing.max { before($0, $1, by: \.favorites) }
            if let favourite, favourite.favorites > 0 { return TravelHero(trip: favourite.id, reason: .mostFavorites) }
            return playing.max { before($0, $1, by: \.photos) }.map { TravelHero(trip: $0.id, reason: .mostPhotos) }
        }
        if let kept, candidates.contains(where: { $0.id == kept.trip }) { return kept }
        // Several on one day: the one with the most favourites, then the newer one, as the reminder of A158 has it.
        if let today = candidates.filter({ $0.anniversary != nil }).max(by: { before($0, $1, by: \.favorites) }),
           let years = today.anniversary {
            return TravelHero(trip: today.id, reason: .anniversary(years: years))
        }
        return candidates.max { newer($1, than: $0) }.map { TravelHero(trip: $0.id, reason: .newest) }
    }

    /// One stop of the dark veil over the big trip's photo: how dark, and where, as a fraction of the card's height.
    public struct VeilStop: Hashable, Sendable {
        public var opacity: Double
        public var location: Double
    }

    /// The veil over the big trip's photo (draft 1 of A95) for words whose first line begins at `wordsTop` (a fraction of
    /// the card's height from its top, without the words' padding): at full strength from that line on, since it is the
    /// small golden line of the time (4.5:1 on a white photo; the veil reached its strength only a sixth of the card below,
    /// and the line read 2.3 to 4:1: second check 22.12.2026, M9), clear down to `veilRise` of the card above it, a
    /// little darker to the bottom; darker with Increase Contrast (`stronger`). Words that begin low keep draft 1's veil
    /// (clear to 0.28, full at 0.62): it is never lighter than that. A taller block of words takes the veil up with it
    /// (second check of the purchase screens 9.12.2026, K5).
    public static func veil(wordsTop: Double, stronger: Bool) -> [VeilStop] {
        let top = wordsTop.isFinite ? min(max(wordsTop, 0), 1) : 0.5
        let full = min(max(top, 0.02), 0.62)
        let clear = min(max(full - veilRise, 0), 0.28)
        return [VeilStop(opacity: 0, location: clear), VeilStop(opacity: stronger ? 0.82 : 0.68, location: full),
                VeilStop(opacity: stronger ? 0.9 : 0.8, location: 1)]
    }

    /// How far above the words the veil begins, as a fraction of the card's height.
    static let veilRise = 0.3

    /// The shape of the big trip's photo (its width by its height): 4:3 (D-16), higher where the words on it need more, which
    /// is at large text on a small iPhone. `words`: their height with their padding, 0 before they are measured. Nothing
    /// stands over them any more: "Neueste Reise", which the golden line ran into (second check 22.12.2026, M8), is a part of
    /// that line since 23.12.2026 (E30-137).
    public static func posterAspect(width: Double, words: Double) -> Double {
        guard width.isFinite, width > 0, words.isFinite else { return 4.0 / 3.0 }
        return width / max(width * 3 / 4, words)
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
