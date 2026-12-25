import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// The new film's work on a long trip (second check of #120, S3): its direction is worked out on the main thread when
/// the film is tapped (`FilmRequest(journey:)`), so nothing in it may grow faster than the trip's photos. Before, each
/// place's variety compared every photo with every group of motifs (a long stay of 3,000 photos with many motifs: about
/// 4.5 million comparisons) and each place took a pass over all the trip's photos; on Linux (debug) a trip of 50,000
/// photos at 300 places took 4.5 s for the variety and 4.3 s for the passes, now 0.004 s and 0.09 s. The same answers
/// as before, test data only.
@Suite("Trip film: the new film's work on a long trip")
struct FilmJourneyWorkTests {
    static let start = Date(timeIntervalSince1970: 1_757_142_000)

    static func look(_ keywords: Set<String>, at minute: Int = 0) -> PhotoPair.Look {
        PhotoPair.Look(taken: start.addingTimeInterval(Double(minute) * 60), keywords: keywords, aspect: 1.5, favorite: false, beauty: 0.2)
    }

    /// `items` in a random order (Fisher and Yates).
    static func shuffle<T>(_ items: inout [T], _ random: inout SplitMix64) {
        for index in stride(from: items.count - 1, to: 0, by: -1) { items.swapAt(index, Int(random.next() % UInt64(index + 1))) }
    }

    /// The variety as it was worked out before (every photo against every group, to the last photo).
    static func varietyBefore(_ looks: [PhotoPair.Look?]) -> Double? {
        let seen = looks.compactMap { $0?.keywords }.filter { !$0.isEmpty }
        guard seen.count >= 2 else { return nil }
        var groups: [Set<String>] = []
        for keywords in seen where !groups.contains(where: { !FilmDirection.differ($0, keywords) }) { groups.append(keywords) }
        return min(Double(groups.count) / Double(FilmDirection.varietyFull), 1)
    }

    @Test("A place's variety is the same as before: few photos, no keywords, unknown photos, a few or many motifs")
    func varietyAsBefore() {
        var random = SplitMix64(seed: 120)
        for round in 0..<600 {
            let vocabulary = 2 + Int(random.next() % 14)
            let looks: [PhotoPair.Look?] = (0..<Int(random.next() % 40)).map { minute in
                switch random.next() % 10 {
                case 0: return nil
                case 1: return Self.look([], at: minute)
                default: return Self.look(Set((0..<1 + Int(random.next() % 3)).map { _ in "w\(random.next() % UInt64(vocabulary))" }), at: minute)
                }
            }
            let place = FilmDirection.Place(coordinate: GeoCoordinate(latitude: 43, longitude: 11), looks: looks)
            #expect(place.variety == Self.varietyBefore(looks), "round \(round)")
            #expect(FilmDirection.variety(of: looks) == Self.varietyBefore(looks), "round \(round)")
        }
    }

    @Test("A long stay's variety looks at its photos only until the answer is sure: at most four comparisons a photo")
    func varietyStopsOnceSure() {
        let most = FilmDirection.varietyFull - 1
        // 3,000 photos, every one of other motifs: five photos make five groups, full variety. Before: 4,498,500 comparisons.
        var compared = 0
        let different = (0..<3_000).map { Self.look(["m\($0)", "n\($0)"], at: $0) }
        let full = FilmDirection.variety(of: different) { compared += 1; return FilmDirection.differ($0, $1) }
        #expect(full == 1 && compared == 10, "\(compared) comparisons")
        // One motif: each photo against its one group, once.
        compared = 0
        let same = (0..<3_000).map { Self.look(["beach", "sea"], at: $0) }
        let one = FilmDirection.variety(of: same) { compared += 1; return FilmDirection.differ($0, $1) }
        #expect(one == 1.0 / Double(FilmDirection.varietyFull) && compared == 2_999, "\(compared) comparisons")
        // Four motifs by turns, never full: every photo looked at, at most four comparisons each.
        compared = 0
        let four = (0..<3_000).map { Self.look(["motif\($0 % 4)"], at: $0) }
        let turns = FilmDirection.variety(of: four) { compared += 1; return FilmDirection.differ($0, $1) }
        #expect(turns == 4.0 / Double(FilmDirection.varietyFull) && compared <= most * four.count, "\(compared) comparisons")
    }

    @Test("Each place's photos in one pass are what each place's own pass gave: places visited twice, twins, strays")
    func stationsInOnePass() {
        var random = SplitMix64(seed: 42)
        for round in 0..<300 {
            let places = 1 + Int(random.next() % 8)
            // Photos at random places; a few twins (the same photo twice) and photos at no place.
            var byPlace = Array(repeating: [AssetID](), count: places), film: [AssetID] = []
            for index in 0..<Int(random.next() % 60) {
                let id = AssetID("p\(index % 50)")
                if random.next() % 6 != 0 { byPlace[Int(random.next() % UInt64(places))].append(id) }
                if random.next() % 5 != 0 { film.append(id) }
            }
            Self.shuffle(&film, &random)
            let photos = TripPhotos(all: film, byPlace: byPlace, preview: film, film: film)
            // Stations of one or more places, a place in two (there and back), a place out of range, an empty station.
            let stations: [[Int]] = (0..<Int(random.next() % 6)).map { _ in
                (0..<Int(random.next() % 3)).map { _ in Int(random.next() % UInt64(places + 1)) }
            }
            let before = stations.map { station in
                let wanted = Set(station.filter { byPlace.indices.contains($0) }.flatMap { byPlace[$0] })
                return film.filter { wanted.contains($0) }
            }
            #expect(photos.taken(ofStations: stations) == before, "round \(round)")
        }
    }

    /// A long trip: `photos` photos at `places` places 9 km apart, `atOnePlace` of them at the sixth place (a long stay),
    /// three keywords each out of 200, the best first in random order.
    static func longTrip(places: Int, photos: Int, atOnePlace: Int) -> (TripGeometry, TripPhotos) {
        var here = GeoCoordinate(latitude: 43.0925, longitude: 11.7808), points: [(GeoCoordinate, Int)] = []
        for index in 0..<places {
            points.append((here, index / 3))
            let bearing = Double(index) * 0.3
            here = AzimuthalEquidistantProjection(center: here).unproject(x: 9_000 * sin(bearing), y: 9_000 * cos(bearing))
        }
        var random = SplitMix64(seed: 7)
        var byPlace = Array(repeating: [AssetID](), count: places), all: [AssetID] = [], looks: [AssetID: PhotoPair.Look] = [:]
        for index in 0..<photos {
            let id = AssetID("photo-\(index)")
            byPlace[index < atOnePlace ? 5 : Int(random.next() % UInt64(places))].append(id)
            all.append(id)
            let keywords = Set((0..<3).map { _ in "word\(random.next() % 200)" })
            looks[id] = PhotoPair.Look(taken: start.addingTimeInterval(Double(index) * 60), keywords: keywords, aspect: 1.5,
                                       favorite: index % 97 == 0, beauty: random.nextUnit() * 2 - 1)
        }
        var film = all
        shuffle(&film, &random)
        return (PlaybackFixture.geometry(points), TripPhotos(all: all, byPlace: byPlace, preview: film, film: film, looks: looks))
    }

    @Test("A trip of 50,000 photos, 3,000 of them at one place: the new film's direction in a fraction of a second")
    func longTripQuickly() throws {
        let (geometry, photos) = Self.longTrip(places: 300, photos: 50_000, atOnePlace: 3_000)
        let clock = ContinuousClock()
        var journey: FilmJourney?
        let took = clock.measure { journey = FilmJourney(geometry: geometry, photos: photos, choices: 3) }
        let made = try #require(journey)
        #expect(made.places.count == 300 && made.direction.bigTrip && made.best.count == made.direction.stops.count)
        // Linux, debug: 0.15 s (before: about 9 s); the Macs of the cloud are slower.
        #expect(TimingLimit.holds(took, under: .seconds(2), "the new film's direction of 50,000 photos"))
    }

    /// Z376 (second check of 221f45a, 22.12.2026): the first tap on a film places the trip's photos on the main thread, for
    /// 50,000 photos at 299 places 1.25 s while each of the 15 million pairs took the distance along the ground. Measured
    /// against that way in the same moment, a part of the photos at a time: a busy machine slows both.
    @Test("Photos find the nearest of 299 places in well under the time the distance along the ground takes")
    func placesQuickly() {
        let (geometry, _) = Self.longTrip(places: 299, photos: 1, atOnePlace: 0)
        let clock = ContinuousClock()
        let shares: [Double] = (0..<9).map { round in
            let facts = geometry.places.indices.flatMap { index in
                FilmJourneyTests.facts("p\(round)-\(index)", 8, at: geometry.places[index].coordinate, day: index / 3, trip: geometry.id)
            }
            var photos: TripPhotos?, along: [Int?] = []
            let took = clock.measure { photos = TripPhotos.collect(geometry: geometry, ownFacts: facts) }
            let before = clock.measure {
                along = facts.map { fact in
                    guard let at = fact.asset.location else { return nil }
                    return geometry.places.indices.min {
                        GeoMath.distance(geometry.places[$0].coordinate, at) < GeoMath.distance(geometry.places[$1].coordinate, at)
                    }
                }
            }
            #expect(photos?.byPlace.map(\.count) == Array(repeating: 8, count: 299) && along.compactMap { $0 }.count == facts.count)
            return took / before
        }
        // Linux, debug: about a sixth, with its sorting. Thread Sanitizer weighs the two ways differently (0.82, night run
        // 51699489425, Z583): there only the places above are judged, the shares are in the log.
        if TimingLimit.isSanitized { print("TIMING_NOT_JUDGED nearest of 299 places under Thread Sanitizer: \(shares)") }
        #expect(TimingLimit.isSanitized || shares.sorted()[4] < 0.6, "\(shares)")
    }

    @Test("The nearest place by the straight line is the nearest along the ground, also across the date line and at the poles")
    func nearestAsAlongTheGround() {
        var random = SplitMix64(seed: 12)
        for centre in [GeoCoordinate(latitude: 43.1, longitude: 11.7), .init(latitude: -17, longitude: 179.98), .init(latitude: 89.6, longitude: 20)] {
            func near(_ metres: Double) -> GeoCoordinate {
                AzimuthalEquidistantProjection(center: centre).unproject(x: (random.nextUnit() * 2 - 1) * metres, y: (random.nextUnit() * 2 - 1) * metres)
            }
            let geometry = PlaybackFixture.geometry((0..<12).map { (near(60_000), $0 / 3) })
            let facts = (0..<400).map { FilmJourneyTests.facts("q\($0)", 1, at: near(90_000), day: 1, trip: geometry.id)[0] }
            let photos = TripPhotos.collect(geometry: geometry, ownFacts: facts)
            for fact in facts {
                guard let at = fact.asset.location else { continue }
                let nearest = geometry.places.indices.min {
                    GeoMath.distance(geometry.places[$0].coordinate, at) < GeoMath.distance(geometry.places[$1].coordinate, at)
                }
                #expect(photos.byPlace.firstIndex { $0.contains(fact.asset.id) } == nearest)
            }
        }
    }

    /// The new film adds each photo's look to the photos the trip's sheet has placed (`WorldMapData.lookedPhotos`,
    /// second check of #120, round 2, M1) instead of placing them all again at the tap: the same photos, places and looks
    /// as one `collect` with looks, also for photos without a date or a place, a screenshot and a photo listed twice.
    /// Neither knows where the photos were taken: only the map says which of them it draws (`TripPhotos.locations(of:drawn:)`,
    /// `FilmExactPlaceTests`).
    @Test("The looks added to the placed photos are what placing them with their looks gives")
    func looksAddedAsCollected() {
        let tuscany = FilmJourneyTests.tuscany
        var geometry = PlaybackFixture.geometry((0..<4).map { (tuscany[$0], $0) })
        let id = geometry.id
        var facts = FilmJourneyTests.facts("a", 12, at: tuscany[0], day: 0, trip: id, favorites: 2)
        facts += FilmJourneyTests.facts("b", 5, at: tuscany[1], day: 1, trip: id, screenshots: true)
        facts += FilmJourneyTests.facts("c", 30, at: tuscany[2], day: 2, trip: id, beauty: nil)
        facts += FilmJourneyTests.facts("d", 20, at: tuscany[3], day: 3, trip: id, beauty: -0.4)
        var undated = FilmJourneyTests.facts("e", 2, at: tuscany[3], day: 3, trip: id)
        undated[0].asset.creationDate = nil
        undated[1].asset.location = nil
        facts += undated + [facts[7]]
        geometry.dayCounts = []
        var placed = TripPhotos.collect(geometry: geometry, ownFacts: facts)
        #expect(placed.looks.isEmpty)
        placed.looks = TripPhotos.looks(of: facts)
        let collected = TripPhotos.collect(geometry: geometry, ownFacts: facts, looks: true)
        #expect(placed == collected && collected.locations.isEmpty)
        #expect(collected.looks.count == 69 && collected.looks[AssetID("e-0")]?.taken == nil)
    }
}

/// A small, fast, well-mixed generator (Steele, Lea, Flood 2014): the same numbers on every platform.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A number in [0, 1) with 53 random bits.
    mutating func nextUnit() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }
}
