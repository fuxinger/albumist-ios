import Foundation

/// The film offer on the start page "Reisen" (A92 in draft 1 of A95, approved by Fuchs on 4.12.2026: "erstmal so auf
/// Main"): once the first analysis went through and a trip of the page's shelf plays as a film, the big trip is the trip
/// with the most favourites, with its reason and "Film abspielen". It is shown once and is never locked (E30-21): the
/// first film the user plays ends it, whichever trip and wherever (the start page, the map); without a film it ends at
/// the third time the app opens, counted from the opening in which the user first saw it (`saw`). Who turns "Orte
/// online genauer bestimmen" on only later gets it then, once.
///
/// The app keeps it in the user defaults (`FilmOfferStore`), never inside the album count. Films are free as before:
/// the count of free films and the lock after three come with the purchase screen (A98); its PR counts the offer's film
/// as one of the three free ones (E30-21).
public struct FilmOffer: Codable, Hashable, Sendable {
    public enum Phase: String, Codable, Sendable {
        /// Never shown: the user has not seen the start page with the offer yet (`saw`).
        case notYet
        /// Shown since `openings` app openings, the current one counted.
        case showing
        /// Over for good: a film was played, or the app opened for the third time.
        case over
    }

    /// The offer shows in this many openings of the app at most: it ends at the next one.
    public static let openingsShown = 2
    /// The stored form. A value of a later version is never read: the app counts the offer as over then and leaves the
    /// value as it is (`FilmOfferStore`), so it never shows twice.
    public static let version = 1

    public private(set) var phase: Phase
    /// The openings of the app the offer was shown in, the current one counted: 1 or 2 while it shows.
    public private(set) var openings: Int
    public private(set) var formatVersion: Int

    public init() {
        phase = .notYet
        openings = 0
        formatVersion = Self.version
    }

    /// The offer began: the user saw it, and it is not over yet.
    public var isShowing: Bool { phase == .showing }

    /// The start page may show the offer: before it began and while it shows (`StartPage.Input.offering`, together
    /// with `FilmGate.mayOffer`). Over, it never shows again.
    public var mayShow: Bool { phase != .over }

    /// The user saw the start page `page`, on screen and on top of its stack (`FilmOfferSeen` in the app): the first
    /// time its big trip is the offer (`TravelHero.Reason.isOffer`), the offer begins, and this opening of the app is
    /// its first. Afterwards nothing changes. Only what the page shows begins it (second check 4.12.2026, K2; BEFUNDE
    /// Z130): before, any trip that played began it, while the page chooses its big trip among the shelf's trips only;
    /// with that trip set aside ("Nicht jetzt"), kept as the user's own album or the area "Reisen" turned off, the offer
    /// began unseen and was over three openings later. A page without the offer (no trip of its shelf plays, no free
    /// film left on this iPhone, the card for an empty library, no big trip yet) begins nothing.
    public mutating func saw(_ page: StartPage) {
        guard phase == .notYet, page.hero?.reason.isOffer == true else { return }
        phase = .showing
        openings = 1
    }

    /// The app opened again: launched, or back from the background. At the third opening since the offer began it
    /// is over.
    public mutating func appOpened() {
        guard phase == .showing else { return }
        openings += 1
        if openings > Self.openingsShown { phase = .over }
    }

    /// A film played, of any trip, from anywhere: the offer is over, also one never shown (the first film the user
    /// plays ends it).
    public mutating func filmPlayed() {
        phase = .over
    }

    /// A stored value: nil for a later version, which this one does not know, and for a count of openings it could
    /// never have written (damaged defaults; second check 4.12.2026, K1: `openings += 1` would overflow).
    public static func decode(_ data: Data) -> FilmOffer? {
        guard let offer = try? JSONDecoder().decode(FilmOffer.self, from: data), offer.formatVersion <= version,
              (0...openingsShown + 1).contains(offer.openings) else { return nil }
        return offer
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
}
