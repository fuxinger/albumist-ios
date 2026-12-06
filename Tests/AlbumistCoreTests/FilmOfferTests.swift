import Foundation
import Testing
@testable import AlbumistCore

/// The film offer on the start page "Reisen" and the big trip (draft 1 of A95 with A92, Fuchs 4.12.2026): shown once
/// and never locked; the first film played ends it, whichever trip; without a film it ends at the third opening of
/// the app; not before the first analysis went through and a trip plays as a film. While it shows, the big trip is the
/// trip that plays with the most favourites (or photos), afterwards the newest trip.
@Suite("Film offer and the big trip")
struct FilmOfferTests {
    // MARK: When the offer shows

    @Test func theOfferWaitsUntilATripPlays() {
        var offer = FilmOffer()
        #expect(offer.phase == .notYet)
        // Openings before the offer was possible do not count.
        offer.appOpened()
        offer.appOpened()
        offer.begin(possible: false)
        #expect(!offer.isShowing)
        #expect(offer.openings == 0)
        // "Orte online genauer bestimmen" turned on later: it begins now, this opening is its first.
        offer.begin(possible: true)
        #expect(offer.isShowing)
        #expect(offer.openings == 1)
        // Asked again in the same opening: nothing changes.
        offer.begin(possible: true)
        #expect(offer.openings == 1)
    }

    @Test func theOfferEndsAtTheThirdOpening() {
        var offer = FilmOffer()
        offer.begin(possible: true)
        offer.appOpened()
        #expect(offer.isShowing, "the second opening still shows it")
        #expect(offer.openings == 2)
        offer.appOpened()
        #expect(offer.phase == .over, "the third opening ends it")
        // Over for good.
        offer.begin(possible: true)
        offer.appOpened()
        #expect(offer.phase == .over)
    }

    @Test func theFirstFilmPlayedEndsTheOffer() {
        var shown = FilmOffer()
        shown.begin(possible: true)
        shown.filmPlayed()
        #expect(shown.phase == .over)
        // A film played on the map before the offer was ever shown: it never shows.
        var never = FilmOffer()
        never.filmPlayed()
        never.begin(possible: true)
        #expect(!never.isShowing)
        #expect(never.phase == .over)
    }

    /// Without a trip that plays now (the switch turned off again), the offer stays where it was: it is the page that
    /// shows no film then (`TravelHero`), and the openings go on counting.
    @Test func theOfferCountsOpeningsWhileNothingPlays() {
        var offer = FilmOffer()
        offer.begin(possible: true)
        offer.begin(possible: false)
        #expect(offer.isShowing)
        offer.appOpened()
        offer.appOpened()
        #expect(offer.phase == .over)
    }

    @Test func theOfferIsStoredAndALaterVersionIsNotRead() throws {
        var offer = FilmOffer()
        offer.begin(possible: true)
        offer.appOpened()
        let data = try #require(offer.encoded())
        #expect(FilmOffer.decode(data) == offer)
        var later = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        later["formatVersion"] = FilmOffer.version + 1
        let laterData = try JSONSerialization.data(withJSONObject: later)
        #expect(FilmOffer.decode(laterData) == nil)
        #expect(FilmOffer.decode(Data("kaputt".utf8)) == nil)
    }

    // MARK: The big trip

    static let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

    static func trip(_ name: String, daysAgo: Double, photos: Int = 20, favorites: Int = 0, plays: Bool = true) -> TravelHero.Candidate {
        TravelHero.Candidate(id: AlbumistID(name), start: base.addingTimeInterval(-daysAgo * 86_400), photos: photos,
                             favorites: favorites, playsAsFilm: plays)
    }

    @Test func theOfferShowsTheTripWithTheMostFavourites() {
        let trips = [Self.trip("island", daysAgo: 100, favorites: 12), Self.trip("kyoto", daysAgo: 10, favorites: 3),
                     Self.trip("rom", daysAgo: 400, favorites: 30, plays: false)]
        #expect(TravelHero.choose(trips, offering: true) == TravelHero(trip: AlbumistID("island"), reason: .mostFavorites),
                "only a trip that plays as a film")
        // The same number of favourites: the newer trip.
        let tie = [Self.trip("alt", daysAgo: 300, favorites: 5), Self.trip("neu", daysAgo: 30, favorites: 5)]
        #expect(TravelHero.choose(tie, offering: true)?.trip == AlbumistID("neu"))
    }

    @Test func withoutFavouritesTheOfferShowsTheTripWithTheMostPhotos() {
        let trips = [Self.trip("island", daysAgo: 100, photos: 80), Self.trip("kyoto", daysAgo: 10, photos: 40),
                     Self.trip("rom", daysAgo: 400, photos: 300, favorites: 9, plays: false)]
        #expect(TravelHero.choose(trips, offering: true) == TravelHero(trip: AlbumistID("island"), reason: .mostPhotos))
        let tie = [Self.trip("alt", daysAgo: 300, photos: 50), Self.trip("neu", daysAgo: 30, photos: 50)]
        #expect(TravelHero.choose(tie, offering: true)?.trip == AlbumistID("neu"))
    }

    @Test func withoutTheOfferTheNewestTrip() {
        let trips = [Self.trip("island", daysAgo: 100, favorites: 12), Self.trip("kyoto", daysAgo: 10),
                     Self.trip("rom", daysAgo: 1, plays: false)]
        #expect(TravelHero.choose(trips, offering: false) == TravelHero(trip: AlbumistID("rom"), reason: .newest),
                "a trip without a film too")
        // The offer shows, but no trip plays (the map is off): the newest trip, no offer.
        let still = trips.map { var trip = $0; trip.playsAsFilm = false; return trip }
        #expect(TravelHero.choose(still, offering: true) == TravelHero(trip: AlbumistID("rom"), reason: .newest))
        #expect(TravelHero.choose([], offering: true) == nil)
        // The same start: the order of the trips does not decide.
        let same = [Self.trip("a", daysAgo: 5), Self.trip("b", daysAgo: 5)]
        #expect(TravelHero.choose(same, offering: false) == TravelHero.choose(same.reversed(), offering: false))
    }

    /// Nothing moves under the finger: the big trip of this visit stays while it is a candidate of the same kind; once
    /// the offer is over the newest trip takes its place, and a trip that went is replaced.
    @Test func theBigTripOfTheVisitStays() {
        let island = Self.trip("island", daysAgo: 100, favorites: 12)
        let kyoto = Self.trip("kyoto", daysAgo: 10, favorites: 2)
        let offer = TravelHero(trip: island.id, reason: .mostFavorites)
        // A trip with more favourites found meanwhile: the offer keeps its trip.
        let more = Self.trip("neu", daysAgo: 5, favorites: 40)
        #expect(TravelHero.choose([island, kyoto, more], offering: true, keeping: offer) == offer)
        // Over: the newest trip.
        #expect(TravelHero.choose([island, kyoto, more], offering: false, keeping: offer) == TravelHero(trip: more.id, reason: .newest))
        // The newest trip of the visit stays when a newer one is found.
        let newest = TravelHero(trip: kyoto.id, reason: .newest)
        #expect(TravelHero.choose([island, kyoto, more], offering: false, keeping: newest) == newest)
        // Gone: replaced.
        #expect(TravelHero.choose([island, more], offering: false, keeping: newest) == TravelHero(trip: more.id, reason: .newest))
        // Kept from before the offer began: the offer takes its place.
        #expect(TravelHero.choose([island, kyoto], offering: true, keeping: newest) == offer)
    }

    /// Damaged defaults never crash the app: a count of openings the app could not have written is not read
    /// (second check 4.12.2026, K1), and the app counts the offer as over then (`FilmOfferStore`).
    @Test func aCountOfOpeningsTheAppNeverWroteIsNotRead() {
        for openings in [Int.max, -5, FilmOffer.openingsShown + 2] {
            let data = Data(#"{"phase":"showing","openings":\#(openings),"formatVersion":1}"#.utf8)
            #expect(FilmOffer.decode(data) == nil, "\(openings)")
        }
        let fine = Data(#"{"phase":"showing","openings":2,"formatVersion":1}"#.utf8)
        #expect(FilmOffer.decode(fine)?.isShowing == true)
    }
}
