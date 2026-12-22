import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Which photo a stop begins with and where the film lands for it (`FilmLead`, `FilmJourney.leadCoordinates`; Fuchs 22.12.2026:
/// „Vorzugsweise bei einer Sehenswürdigkeit oder einem Mittelpunkt?“).
@Suite("Trip film: it lands where a good photo of a sight was taken, else at the best photo, else in the middle of the place")
struct FilmLeadTests {
    /// One of the second stop's photos of a sight, how good it is and where it was taken.
    struct Sight {
        var beauty: Double? = 0.2
        var favorite = false
        /// Degrees of latitude from the stop (0.01 = 1.1 km); nil: the map draws it nowhere (out of a plane, near home).
        var aside: Double? = 0.006
        var label = "castle"
        /// How many better photos the stop has.
        var better = 6

        var place: GeoCoordinate? { aside.map { FilmJourneyTests.tuscany[1].moved(-$0) } }
    }

    static func journey(_ sight: Sight, drawn: Bool = true) -> (journey: FilmJourney, geometry: TripGeometry) {
        let geometry = PlaybackFixture.geometry((0..<3).map { (FilmJourneyTests.tuscany[$0], $0) }), stop = FilmJourneyTests.tuscany[1]
        var facts = [0, 2].flatMap { FilmJourneyTests.facts("\($0)", 10, at: FilmJourneyTests.tuscany[$0], day: $0, trip: geometry.id) }
        // The stop's own photos: beautiful, some of them taken 700 m from its middle, none of a sight.
        facts += FilmJourneyTests.facts("best", sight.better, at: stop.moved(0.0063), day: 1, trip: geometry.id).map { fact in
            var fact = fact
            fact.aestheticsScore = 0.8
            return fact
        }
        var fact = FilmJourneyTests.facts("sight", 1, at: sight.place ?? stop, day: 1, trip: geometry.id, beauty: sight.beauty,
                                          favorites: sight.favorite ? 1 : 0)[0]
        fact.keywords = [sight.label, "blue_sky"]
        facts.append(fact)
        var photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true)
        if drawn {
            for fact in facts where fact.asset.id != AssetID("sight-0") || sight.place != nil { photos.locations[fact.asset.id] = fact.asset.location }
        }
        return (FilmJourney(geometry: geometry, photos: photos, choices: 3), geometry)
    }

    @Test("A good photo of a sight comes first and is landed at, however many better ones there are", arguments: [
        Sight(), Sight(label: "monument"), Sight(label: "bridge", better: 20), Sight(beauty: -0.5, favorite: true), Sight(label: "lighthouse", better: 1),
    ])
    func sightFirst(sight: Sight) throws {
        let journey = Self.journey(sight).journey
        #expect(journey.best[1].first == AssetID("sight-0") && journey.leadCoordinates[1] == sight.place)
        // Everything else stays: the best photos follow, none twice, and the other stops begin as before.
        #expect(journey.best[1].dropFirst().first == AssetID("best-0") && Set(journey.best.joined()).count == journey.best.joined().count)
        #expect(journey.fanPhotos[1].first == AssetID("sight-0") && journey.best[0].first == AssetID("0-0") && journey.best[2].first == AssetID("2-0"))
        if let second = journey.seconds[1] { #expect(second != AssetID("sight-0") && journey.best[1].contains(second)) }
    }

    @Test("A poor photo, one the map does not draw or taken in another town, and a photo of anything else change nothing", arguments: [
        Sight(beauty: -0.2), Sight(beauty: nil), Sight(aside: nil), Sight(aside: 0.2), Sight(label: "food"), Sight(better: 30),
    ])
    func bestFirst(sight: Sight) {
        let journey = Self.journey(sight).journey
        #expect(journey.best[1].first == AssetID("best-0"))
        #expect(abs(journey.leadCoordinates[1].latitude - FilmJourneyTests.tuscany[1].latitude - 0.0063) < 1e-9)
    }

    @Test("Without a photo the map draws the film lands in the middle of the place")
    func middle() {
        let (journey, geometry) = Self.journey(Sight(), drawn: false)
        let stops = TripFlight.stops(of: journey.stations, geometry: geometry, leadCoordinates: journey.leadCoordinates)
        #expect(journey.leadCoordinates[1] == stops[1].coordinate && stops[1].focusCoordinate == stops[1].coordinate)
        #expect(journey.best[1].first == AssetID("best-0"))
    }

    @Test("The labels it looks for are the image analysis' own")
    func labels() {
        #expect(FilmLead.sights.isSuperset(of: ["castle", "bridge", "tower", "monument", "statue", "ruins", "fountain", "lighthouse"]))
        #expect(!FilmLead.sights.contains("blue_sky") && !FilmLead.sights.contains("building"))
    }
}

private extension GeoCoordinate {
    func moved(_ degrees: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude + degrees, longitude: longitude) }
}
