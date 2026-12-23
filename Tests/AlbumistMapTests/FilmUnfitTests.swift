import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// E30-117 (Fuchs 22. and 23.12.2026): blurred photos and mistakes never play in the film. They stay in the trip, and the film's
/// route and its counts stay as they were.
@Suite("Trip film: blurred photos and mistakes")
struct FilmUnfitTests {
    typealias Facts = FilmJourneyTests
    static let places = FilmJourneyTests.tuscany

    /// `facts` with every photo's score below the limit but the `kept` last ones, of which the best has 0.4.
    static func blurred(_ facts: [AssetFacts], kept: Int = 0, score: Double = -0.8) -> [AssetFacts] {
        facts.enumerated().map { index, fact in
            var fact = fact
            fact.aestheticsScore = index < facts.count - kept ? score - Double(index) * 0.001 : 0.4 - Double(index) * 0.001
            return fact
        }
    }

    static func film(_ geometry: TripGeometry, _ facts: [AssetFacts]) -> (photos: TripPhotos, journey: FilmJourney) {
        let photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true)
        return (photos, FilmJourney(geometry: geometry, photos: photos, choices: 3))
    }

    @Test("Every photo the film shows is a fit one; its stops, its route and its counts do not change")
    func neverShown() {
        let geometry = PlaybackFixture.geometry((0..<4).map { (Self.places[$0], $0) }), id = geometry.id
        let facts = (0..<4).map { Facts.facts("p\($0)", 12, at: Self.places[$0], day: $0, trip: id, beauty: 0.4) }
        let plain = Self.film(geometry, facts.flatMap { $0 })
        // At every place the first nine of twelve are blurred, among them the ones the film showed before.
        let (photos, journey) = Self.film(geometry, facts.flatMap { Self.blurred($0, kept: 3) })
        #expect(photos.film.count == 12 && photos.unfit.count == 36)
        #expect(!journey.shownPhotos.isEmpty && Set(journey.shownPhotos).isDisjoint(with: photos.unfit))
        #expect(!Set(plain.journey.shownPhotos).isDisjoint(with: photos.unfit))
        #expect(journey.direction.stops == plain.journey.direction.stops && journey.direction.placeCount == plain.journey.direction.placeCount)
        #expect(journey.best.map(\.count) == plain.journey.best.map(\.count))
        // The trip keeps them all.
        #expect(photos.all.count == 48 && photos.byPlace == plain.photos.byPlace && Set(photos.preview) == Set(plain.photos.preview))
        // Today's film and the story too.
        #expect(photos.best(ofPlaces: [1], limit: 3).map(\.rawValue) == ["p1-9", "p1-10", "p1-11"])
        #expect(photos.story(ofPlaces: nil).count == 12 && photos.story(ofPlaces: [2]).map(\.rawValue) == ["p2-9", "p2-10", "p2-11"])
    }

    @Test("A stop with only blurred photos still lands and shows the best of them, only there: not in the opening, not at the end")
    func onlyBlurred() throws {
        try #require(TripPhotos.showsUnfitAlone)
        let geometry = PlaybackFixture.geometry((0..<4).map { (Self.places[$0], $0) }), id = geometry.id
        let facts = (0..<4).flatMap { place in
            let own = Facts.facts("p\(place)", 12, at: Self.places[place], day: place, trip: id, beauty: 0.4)
            return place == 1 ? Self.blurred(own) : own
        }
        let (photos, journey) = Self.film(geometry, facts)
        #expect(journey.direction.stops == [0, 1, 2, 3])
        #expect(journey.best[1] == ["p1-0"] && journey.fanPhotos[1] == ["p1-0"], "one photo, the best of the blurred")
        #expect(journey.pairs[1] == nil && journey.seconds[1] == nil)
        #expect(!journey.coldOpenPhotos.contains("p1-0") && !journey.finalePhotos.values.contains("p1-0"))
        #expect(Set(journey.shownPhotos).intersection(photos.unfit) == ["p1-0"])
        #expect(photos.best(ofPlaces: [1], limit: 3) == ["p1-0"] && photos.story(ofPlaces: [1]) == ["p1-0"])
        #expect(photos.best(ofPlaces: [1], limit: 0).isEmpty)
        #expect(!photos.story(ofPlaces: nil).contains("p1-0"))
    }

    @Test("A trip of only blurred photos still plays, with the best of them at each stop")
    func wholeTripBlurred() {
        let geometry = PlaybackFixture.geometry((0..<3).map { (Self.places[$0], $0) }), id = geometry.id
        let facts = (0..<3).flatMap { Self.blurred(Facts.facts("p\($0)", 6, at: Self.places[$0], day: $0, trip: id)) }
        let (photos, journey) = Self.film(geometry, facts)
        #expect(photos.film.isEmpty && journey.direction.stops == [0, 1, 2])
        #expect(journey.best == [["p0-0"], ["p1-0"], ["p2-0"]])
        #expect(photos.story(ofPlaces: nil).count == 1)
    }

    @Test("Photos not analysed yet and a blurred favourite play")
    func unknownAndFavourite() {
        let geometry = PlaybackFixture.geometry((0..<2).map { (Self.places[$0], $0) }), id = geometry.id
        var facts = Facts.facts("new", 3, at: Self.places[0], day: 0, trip: id, beauty: nil)
        for index in facts.indices { facts[index].contentKnown = false }
        facts += Self.blurred(Facts.facts("own", 4, at: Self.places[1], day: 1, trip: id, favorites: 1))
        let (photos, journey) = Self.film(geometry, facts)
        #expect(photos.unfit.map(\.rawValue) == ["own-1", "own-2", "own-3"])
        #expect(journey.best[0].count == 3 && journey.best[1] == ["own-0"])
    }

    @Test("Back at a place where only blurred photos were taken the second time: it shows the good ones of the first")
    func secondVisitBlurred() {
        var geometry = PlaybackFixture.geometry([(Self.places[0], 0), (Self.places[3], 1)])
        let back = LocalDay(dayNumber: PlaybackFixture.firstDay.dayNumber + 2)
        let arrival = Date(timeIntervalSince1970: Double(back.dayNumber) * 86_400 + 9 * 3_600)
        geometry.route.append(RoutePoint(placeIndex: 0, arrival: arrival, departure: arrival.addingTimeInterval(36_000), day: back))
        geometry.places[0].days.append(back)
        let id = geometry.id
        let facts = Facts.facts("a", 10, at: Self.places[0], day: 0, trip: id) + Facts.facts("b", 12, at: Self.places[3], day: 1, trip: id)
            + Self.blurred(Facts.facts("a2", 8, at: Self.places[0], day: 2, trip: id))
        let journey = Self.film(geometry, facts).journey
        #expect(journey.direction.stops == [0, 1, 2])
        #expect(journey.best[2].count == 3 && journey.best[2].allSatisfy { $0.rawValue.hasPrefix("a-") })
    }

    @Test("A pin's picture and a country's are never a blurred photo")
    func pins() {
        let geometry = PlaybackFixture.geometry((0..<2).map { (Self.places[$0], $0) })
        let facts = Self.blurred(Facts.facts("p", 6, at: Self.places[0], day: 0, trip: geometry.id), kept: 1)
        #expect(TripPhotos.showingOrder(facts).first == "p-5")
        let ranks = PreviewRank.ranks(of: facts)
        #expect(ranks.count == 5 && ranks["p-5"] == nil)
    }

    @Test("The album around the film (A185): no page shows a blurred photo, its own page none the film leaves out as nearly the same")
    func travelBook() throws {
        try #require(TripPhotos.showsUnfitAlone)
        let id = AlbumistID("trip"), facts = Self.blurred(Facts.facts("p", 8, at: Self.places[0], day: 0, trip: id), kept: 5)
        func page(_ facts: [AssetFacts], alike: Set<AssetID>?) -> TravelBookTrip {
            TravelBookTrip(id: id, title: "Siena", start: .distantPast, end: .distantFuture, facts: facts, alike: alike)
        }
        #expect(page(facts, alike: nil).photos == ["p-3", "p-4", "p-5", "p-6", "p-7"])
        let own = page(facts, alike: ["p-3", "p-6"])
        #expect(own.photos == ["p-4", "p-5", "p-7"] && Set(own.looks.keys) == Set(own.photos))
        // Nothing but blurred ones: the page of the film's own trip shows the best of them, as its stop does; another trip gets no page.
        let blurred = Self.blurred(facts)
        #expect(page(blurred, alike: []).photos == ["p-0"] && page(blurred, alike: nil).photos.isEmpty)
        #expect(page([], alike: []).photos.isEmpty)
    }

    @Test("50,000 photos, every third blurred: the direction takes no longer than with none")
    func longTripQuickly() {
        let (geometry, fit) = FilmJourneyWorkTests.longTrip(places: 300, photos: 50_000, atOnePlace: 3_000)
        var mixed = fit
        mixed.film = fit.film.enumerated().filter { $0.offset % 3 != 0 }.map(\.element)
        mixed.unfit = fit.film.enumerated().filter { $0.offset % 3 == 0 }.map(\.element)
        let clock = ContinuousClock()
        let shares: [Double] = (0..<5).map { _ in
            let plain = clock.measure { _ = FilmJourney(geometry: geometry, photos: fit, choices: 3) }
            return clock.measure { _ = FilmJourney(geometry: geometry, photos: mixed, choices: 3) } / plain
        }
        #expect(shares.min() ?? 9 < 2, "\(shares)")
    }
}
