import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// A trip has a film exactly when its places make one and the film shows at least one photo (BEFUNDE Z721), and a picture that was
/// loaded again is no second photo of a place (Z711). Written from `sollwerte.md` (A250, 2.1 to 2.15) and `z711-sollwerte.md`.
@Suite("A film needs a photo to show")
struct FilmWithoutPhotosTests {
    static let id = AlbumistID("reise")
    static let towns = [("Florenz", MapFixture.at(43.7696, 11.2558)), ("Bologna", MapFixture.at(44.4949, 11.3426)), ("Venedig", MapFixture.at(45.4384, 12.3358)),
                        ("Triest", MapFixture.at(45.6495, 13.7768))]

    static func roundTrip(perTown count: Int, towns: Int = 3) -> [AssetFacts] {
        MapFixture.members(Self.towns.prefix(towns).enumerated().flatMap { index, town in
            MapFixture.burst(town.0, count: count, at: town.1, day: "2025-06-0\(2 + index)", country: "IT", town: town.0)
        }, of: id)
    }

    static func geometry(_ facts: [AssetFacts]) -> TripGeometry {
        TripGeometry.build(trip: MapFixture.trip(id, facts), facts: facts, airborne: [], timeZone: MapFixture.utc)
    }

    static func kind(_ facts: [AssetFacts]) -> TripFilm.Kind { TripFilm(geometry: geometry(facts), ownFacts: facts).kind }

    static func shown(_ facts: [AssetFacts]) -> Set<AssetID> {
        let geometry = geometry(facts)
        return Set(FilmJourney(geometry: geometry, photos: TripPhotos.collect(geometry: geometry, ownFacts: facts, looks: true), choices: 3).shownPhotos)
    }

    static func paper(_ fact: inout AssetFacts) { fact.looksLikeDocument = true }
    static func screenshot(_ fact: inout AssetFacts) { fact.asset.subtypes.insert(.screenshot) }

    @Test("2.1 to 2.3, 2.6, 2.7: only papers and screenshots, then one photo")
    func onlyPapers() {
        let good = Self.roundTrip(perTown: 4)
        #expect(Self.kind(good) == .film)
        for (name, spoil) in [("papers", Self.paper), ("screenshots", Self.screenshot)] {
            var facts = good
            for index in facts.indices { spoil(&facts[index]) }
            #expect(Self.kind(facts) == .nothing, "\(name)")
            #expect(Self.shown(facts).isEmpty, "\(name)")
        }
        var papers = good
        for index in papers.indices { Self.paper(&papers[index]) }
        let trip = Self.geometry(papers), before = Self.geometry(good)
        #expect(trip.places.map(\.name) == before.places.map(\.name) && trip.countryPhotos == before.countryPhotos && trip.photoCount == before.photoCount)
        for index in good.indices {
            var facts = papers
            facts[index] = good[index]
            #expect(Self.kind(facts) == .film && Self.shown(facts) == [good[index].id])
        }
        // One without a place is in the story, but at no stop of a film.
        var story = papers
        story.append(MapFixture.members([MapFixture.photo("ohne Ort", at: MapFixture.date("2025-06-03"), nil)], of: Self.id)[0])
        #expect(Self.kind(story) == .photoStory && Self.shown(story).isEmpty)
    }

    @Test("2.5: a trip of blurred photos keeps its film, as it shows the best of them")
    func onlyUnfitPhotos() {
        var facts = Self.roundTrip(perTown: 4)
        for index in facts.indices { facts[index].aestheticsScore = -0.9 }
        #expect(Self.kind(facts) == .film && !Self.shown(facts).isEmpty)
    }

    @Test("A trip in one town plays its photos as a story, one of papers nothing")
    func oneTown() {
        var facts = Self.roundTrip(perTown: 6, towns: 1)
        #expect(Self.kind(facts) == .photoStory)
        for index in facts.indices { Self.paper(&facts[index]) }
        #expect(Self.kind(facts) == .nothing)
        #expect(TripPhotos.collect(geometry: Self.geometry(facts), ownFacts: facts).story(ofPlaces: nil).isEmpty)
    }

    /// The rule over random trips: offered exactly when its film shows a photo, and never offered where the places make none.
    @Test func offeredExactlyWhenItShowsAPhoto() {
        var random = SplitMix64(seed: 721), films = 0, none = 0
        for round in 0..<400 {
            let stops = Int.random(in: 2...16, using: &random), good = [0, 0.01, 0.05, 0.3].randomElement(using: &random)!
            let facts = MapFixture.members((0..<stops).flatMap { stop in
                // Some places twice, as on a way there and back.
                let place = stop > 2 && Bool.random(using: &random) ? stop - 2 : stop
                let at = MapFixture.at(42 + Double(place % 4) * 0.7, 2 + Double(place) * 0.9)
                return MapFixture.burst("r\(round)-\(stop)", count: Int.random(in: 1...7, using: &random), at: at,
                                        day: "2025-06-\(String(format: "%02d", stop + 1))", country: "FR", town: "Ort \(place)").map { fact in
                    var fact = fact
                    switch Double.random(in: 0..<1, using: &random) {
                    case ..<good: break
                    case ..<(good + 0.1): fact.aestheticsScore = -0.9
                    default: Bool.random(using: &random) ? Self.paper(&fact) : Self.screenshot(&fact)
                    }
                    if Bool.random(using: &random), fact.aestheticsScore != nil { Self.paper(&fact) }
                    return fact
                }
            }, of: Self.id)
            let geometry = Self.geometry(facts), places = TripFilm(geometry: geometry).kind, kind = Self.kind(facts), shown = Self.shown(facts)
            if places != .film {
                #expect(kind != .film, "round \(round)")
            } else {
                #expect((kind == .film) == !shown.isEmpty, "round \(round): \(kind), \(shown.count) photos")
                if kind == .film { films += 1 } else { none += 1 }
            }
        }
        #expect(films > 50 && none > 20, "\(films) films, \(none) without a photo")
    }

    // MARK: Z711

    @Test("Z711, 2, 3 and 5: copies make no stop, other shots do")
    func copiesMakeNoStop() {
        for (perTown, copies) in [(2, 1), (1, 2)] {
            let own = Self.roundTrip(perTown: perTown, towns: 4)
            let again = own.flatMap { fact in
                (0..<copies).map { number in
                    var copy = fact
                    copy.asset.id = AssetID("\(fact.id.rawValue)-copy\(number)")
                    (copy.asset.pixelWidth, copy.asset.pixelHeight) = (1_600, 1_200)
                    return copy
                }
            }
            let geometry = Self.geometry(own + again)
            #expect(geometry.places.isEmpty && Self.kind(own + again) == .photoStory)
            #expect(geometry.countryPhotos == ["IT": own.count] && geometry.photoCount == own.count + again.count)
            var shots = again
            for index in shots.indices { shots[index].asset.creationDate?.addTimeInterval(0.2 + Double(index % 2) * 0.2) }
            #expect(Self.geometry(own + shots).places.count == 4 && Self.kind(own + shots) == .film)
        }
        // A stop keeps its copies: three photos and one of them again are four at the place, with the height of three.
        var stop = Self.roundTrip(perTown: 3, towns: 1)
        var copy = stop[0]
        copy.asset.id = "copy"
        stop.append(copy)
        #expect(Self.geometry(stop).places.map(\.photoCount) == [4])
        #expect(TripGeometryBuilder.altitude(of: stop.map(\.id), altitudes: Dictionary(uniqueKeysWithValues: stop.map { ($0.id, 700) })) == 700)
    }
}
