import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Trips by chance anywhere in the world, filmed as the app films them (Fuchs 22.12.2026: „Funktioniert das dann auch mit jeder
/// belieben Reise?“). All other tests play a handful of trips, most of them in Europe, none with a place on its line between two
/// stops. Of the first 200 by chance every third jolted: at the corner of such a place by up to 16 points from one frame to the
/// next, falling from over a trip round the world, and standing still at once at its end. Each kind of trip comes five times
/// here, its pictures once; all 200 only by hand, by `seed`.
@Suite("Trip film: any trip, anywhere in the world")
struct FilmAnywhereTests {
    @Test("The camera moves without a jolt, never tilts more than Apple's map can and ends where it stands", arguments: 0..<40)
    func movesEvenly(seed: Int) { Self.checkMoves(FilmRandomTrip(seed: seed).film()) }

    @Test("Opened and ended by the album (A185) just as evenly, and the album finds the way to its first picture", arguments: 40..<56)
    func movesEvenlyWithAlbum(seed: Int) throws {
        let flight = FilmRandomTrip(seed: seed).film(opening: .album, ending: .album), first = flight.albumCamera
        Self.checkMoves(flight)
        #expect(flight.combined && first.distance < TripFlight.albumDistance * 1.2 && first.pitch < 60, "\(first)")
        let sheet = try #require(TravelBookSheet(places: flight.stops.map(\.coordinate)))
        let landing = sheet.landing(first, below: flight.lens.below, height: flight.lens.height)
        #expect(abs(landing.x) < TravelBookSheet.width / 2 && abs(landing.z) < TravelBookSheet.height / 2 && landing.distance > 0, "\(landing)")
    }

    private static func checkMoves(_ flight: TripFlight) {
        let apple = flight.lens.apple, rate = 60.0
        var jolt = (much: 0.0, at: 0.0), steep = 0.0, before: [(x: Double, y: Double)] = [], camera = flight.camera(at: 0)
        for frame in 0..<Int(flight.duration * rate) {
            let time = Double(frame) / rate, next = flight.camera(at: time + 1 / rate)
            guard next.distance.isFinite, next.pitch.isFinite, next.heading.isFinite, next.center.isPlausible else {
                Issue.record("no camera at \(time) s")
                return
            }
            steep = max(steep, next.pitch - FilmLens.maximumPitch(at: next.distance))
            let now = FilmEvenCameraTests.steps(from: camera, to: next, lens: apple)
            if now.count == before.count {
                let change = zip(now, before).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
                // Under a photo that fills the screen the camera goes over to the next flight at once.
                if change > jolt.much, [-1, 0, 1].allSatisfy({ flight.frame(at: time + $0 / rate).mapShows }) { jolt = (change, time) }
            }
            before = now
            camera = next
        }
        // The largest of the first 200: 1.4 (in the recorded trip, 1.07).
        #expect(jolt.much < 1.6, "\(jolt.much) points from one frame to the next at \(jolt.at) s")
        #expect(steep < 0.01, "\(steep)° steeper than Apple's map tilts")
        #expect(flight.duration > 10 && flight.duration < 210, "\(flight.duration) s long")
    }

    @Test("Pictures lie under every flight, the middle of the screen sharp, and none comes or goes at once", arguments: 0..<8)
    func showsItsGround(seed: Int) {
        let flight = FilmRandomTrip(seed: seed).film(), lens = flight.lens, shots = flight.groundShots(), way = FilmGroundWay(flight, fans: [])
        // 268 MB at most on the iPhone 18 Pro, 64 on the SE (two pixels a point, less memory).
        let isPro = lens.width > 390, memory = FilmGroundPicturesTests.unpacked(shots, seconds: flight.duration, scale: isPro ? 3 : 2)
        #expect(shots.count >= 4 && shots.count <= 150 && memory <= (isPro ? 300 : 75), "\(shots.count) pictures, \(memory) MB of them unpacked at once")
        var cover = FilmGroundCover(shots: shots, lens: lens), bare: [Double] = [], soft = (much: 0.0, at: 0.0), since = 0.0, cut = 0.0
        // However long the trip, only so much lies in memory (24.12.2026: 2,109 MB with nine places), and no film misses a picture for it.
        let closed = flight.visits.map(\.closed)
        for time in stride(from: 0.0, to: flight.duration, by: 0.1) {
            let ahead = FilmGroundCover.unpacksAhead, after = 1.5 * FilmGroundCover.fade
            let near = shots.count { $0.fadesFrom - ahead <= time && time <= $0.until + after }
            let stops = FilmRoundTrip.keptStops(closedTimes: closed, passing: flight.passing, at: time, edition: flight.edition,
                                                lineupPhotos: flight.lineupPhotos)
            guard near <= FilmGroundCover.mostUnpacked, stops.count <= 3 else {
                Issue.record("\(near) pictures and the photos of \(stops.count) stops at \(time) s")
                break
            }
        }
        for time in stride(from: 0.0, to: flight.duration, by: 1.0 / 30) {
            let camera = flight.camera(at: time), before = cover.share
            let layers = cover.layers(at: time, camera: camera, drawn: false, ready: FilmGroundCover.needed(shots, at: time))
            if flight.frame(at: time).mapShows, flight.frame(at: time - 1.0 / 30).mapShows { cut = max(cut, abs(cover.share - before)) }
            // From 1,000 km up it is the globe (`FilmLens.headingLimit`): the pictures go softly before it.
            guard let speed = way.speed(at: Int((time / TripFlight.groundStep).rounded())), camera.distance < 400_000 else { since = time; continue }
            guard speed > 0.4, time - since > FilmGroundCover.fade + 0.05 else { continue }
            let inside = FilmGroundPicturesTests.seen(layers, of: cover, lens: lens, at: FilmGroundPicturesTests.middle)
            let around = FilmGroundPicturesTests.seen(layers, of: cover, lens: lens, at: FilmGroundPicturesTests.edge)
            if (inside + around).contains(where: { $0.map > 0.05 }) { bare.append(time) }
            let much = inside.map(\.scale).max() ?? 9
            if much > soft.much { soft = (much, time) }
        }
        #expect(bare.isEmpty, "Apple's map shows in a flight at \(bare.prefix(5)) s")
        #expect(soft.much < 2.6, "\(soft.much) times larger than taken at \(soft.at) s")
        #expect(cut < 1.01 / 30 / FilmGroundCover.fade, "\(cut) of the pictures within one frame")
    }

    @Test("Flying round the places on a line, the camera stays beside it, also across the date line", arguments: [178.4, 10])
    func roundsItsPlaces(longitude: Double) {
        // From one island over a second, where the line turns by 90°, to a third: 600 km.
        var way: [GeoCoordinate] = []
        for index in 0...200 {
            let north = -17 + 0.02 * Double(min(index, 200 - index)), east = longitude + 0.02 * Double(index)
            way.append(GeoCoordinate(latitude: north, longitude: east.remainder(dividingBy: 360)))
        }
        let flown = TripFlight.rounded(way)
        #expect(flown.count == way.count && GeoMath.distance(flown[0], way[0]) < 1 && GeoMath.distance(flown[200], way[200]) < 1)
        var beside = 0.0, longest = 0.0
        for (index, point) in flown.enumerated() {
            beside = max(beside, way.map { GeoMath.distance(point, $0) }.min() ?? .infinity)
            if index > 0 { longest = max(longest, GeoMath.distance(flown[index - 1], point)) }
        }
        #expect(beside > 5_000 && beside < 40_000, "\(beside) m beside the line")
        #expect(longest < 4_000, "one step \(longest) m long")
    }
}

/// A trip by chance, and its film as the app plans it (`FilmDirection`, `FilmLookAroundProbe.candidateIndices`,
/// `FilmJourney.routeWaypoints`).
struct FilmRandomTrip {
    enum Kind: Int, CaseIterable { case town, round, country, world, long, base, two, farAndNear }

    let kind: Kind
    let lens: FilmLens
    private(set) var points: [GeoCoordinate] = []
    /// Only the places on its way are known, not the photos around them.
    private let knowsOnlyPlaces: Bool
    private var random: SplitMix64

    init(seed: Int) {
        kind = Kind.allCases[seed % Kind.allCases.count]
        lens = seed % 3 == 0 ? FilmGroundPicturesTests.small : AppleMap.pro
        knowsOnlyPlaces = seed % 5 == 0
        random = SplitMix64(seed: 90_000 + UInt64(seed))
        points = travelled()
    }

    private mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * random.nextUnit() }
    /// As often from 1 to 10 as from 10 to 100.
    private mutating func evenly(_ low: Double, _ high: Double) -> Double { exp(between(log(low), log(high))) }
    private mutating func count(_ low: Int, _ high: Int) -> Int { low + Int(random.next() % UInt64(high - low + 1)) }

    private mutating func step(from start: GeoCoordinate, _ metres: Double) -> GeoCoordinate {
        for _ in 0..<20 {
            let bearing = between(0, 2 * .pi)
            let next = AzimuthalEquidistantProjection(center: start).unproject(x: metres * sin(bearing), y: metres * cos(bearing))
            if abs(next.latitude) < 75, next.isPlausible { return next }
        }
        return start
    }

    private mutating func travelled() -> [GeoCoordinate] {
        var here = GeoCoordinate(latitude: between(-55, 70), longitude: between(-180, 180)), way = [here]
        func on(_ places: Int, _ low: Double, _ high: Double, _ trip: inout FilmRandomTrip) {
            for _ in 1..<places {
                here = trip.step(from: here, trip.evenly(low, high))
                way.append(here)
            }
        }
        switch kind {
        case .town:
            let middle = here
            for _ in 1..<count(2, 8) { way.append(step(from: middle, evenly(600, 12_000))) }
        case .round: on(count(3, 14), 15_000, 160_000, &self)
        case .country: on(count(3, 10), 80_000, 700_000, &self)
        case .world: on(count(3, 8), 900_000, 9_500_000, &self)
        case .long: on(count(15, 45), 4_000, 300_000, &self)
        case .base:
            let base = here
            for _ in 1..<count(2, 6) { way += [step(from: base, evenly(5_000, 90_000)), base] }
        case .two: on(2, 700, 9_000_000, &self)
        case .farAndNear:
            on(2, 3_000_000, 9_000_000, &self)
            on(count(2, 7), 2_000, 120_000, &self)
        }
        return way
    }

    /// Its places as the app knows them: how high, how many photos, what they show.
    private mutating func placesAndHeights() -> (places: [FilmDirection.Place], heights: [Double]) {
        let isMountainous = random.nextUnit() < 0.3
        var heights: [Double] = [], places: [FilmDirection.Place] = []
        for point in points {
            let height = isMountainous ? between(0, 3_800) : evenly(1, 700)
            heights.append(points.firstIndex(of: point).flatMap { $0 < heights.count ? heights[$0] : nil } ?? height)
        }
        for point in points {
            var looks: [PhotoPair.Look?] = []
            for index in 0..<Int(evenly(1, 160)) {
                let taken = Date(timeIntervalSince1970: 1_757_142_000 + Double(index) * evenly(20, 4_000))
                var words: Set<String> = []
                for _ in 0..<count(1, 3) { words.insert("w\(count(0, 13))") }
                looks.append(PhotoPair.Look(taken: taken, keywords: words, aspect: random.nextUnit() < 0.5 ? 0.75 : 1.33,
                                            favorite: random.nextUnit() < 0.04, beauty: between(-0.4, 0.9)))
            }
            places.append(FilmDirection.Place(coordinate: point, looks: looks, stay: evenly(600, 200_000)))
        }
        return (places, heights)
    }

    /// The photos on the way of each leg, as `FilmJourney.routeWaypoints` hands them on.
    private mutating func waypoints(_ direction: FilmDirection) -> [[GeoCoordinate]] {
        var legs: [[GeoCoordinate]] = []
        for (leg, between) in direction.vias.enumerated() {
            let from = points[direction.stops[leg]], to = points[direction.stops[leg + 1]]
            var raw: [GeoCoordinate] = []
            for place in between {
                if knowsOnlyPlaces { raw.append(points[place]); continue }
                for _ in 0..<count(1, 5) { raw.append(step(from: points[place], evenly(30, 4_000))) }
            }
            raw = raw.filter { GeoMath.distance($0, from) > 1_200 && GeoMath.distance($0, to) > 1_200 }
            let isBare = raw.isEmpty || knowsOnlyPlaces && raw.count < 2
            legs.append(isBare ? raw : FilmRoundTrip.smoothedLegWaypoints(from: from, to: to, rawWaypoints: raw))
        }
        return legs
    }

    /// Its film; every call the same one.
    func film(opening: FilmOpening = FilmDirection.opening, ending: FilmEnding = FilmDirection.ending) -> TripFlight {
        var trip = self
        let (places, heights) = trip.placesAndHeights(), direction = FilmDirection(places: places)
        var stops: [TripFlight.Stop] = []
        for place in direction.stops {
            let lead = trip.random.nextUnit() < 0.6 ? trip.step(from: points[place], trip.evenly(20, 1_500)) : nil
            stops.append(TripFlight.Stop(coordinate: points[place], height: heights[place], leadCoordinate: lead))
        }
        // As `FilmLookAroundProbe.candidateIndices`; not everywhere has Apple houses in 3D.
        let landings = stops.indices.filter { !direction.passing.contains($0) }, before = landings.filter { $0 < stops.count - 1 }
        let highlight = direction.highlight.flatMap { before.contains($0) ? $0 : nil } ?? before.dropFirst().first ?? before.first
        for stop in stops.count <= 3 ? Array(landings.prefix(2)) : highlight.map({ [$0] }) ?? [] where trip.random.nextUnit() < 0.7 {
            stops[stop].hasDetailed3D = true
        }
        let pairs = direction.seconds.mapValues { _ in PhotoPair(first: 1.33, second: 0.75) }
        return TripFlight(stops: stops, home: nil, lens: lens, calm: false, bloom: FilmDirection.bloom, pairs: pairs, opening: opening,
                          ending: ending, titles: nil, legLines: true, highlight: direction.highlight, lineupPhotos: true,
                          wholeFirst: nil, ride: true, passing: direction.passing,
                          postcardLengths: Dictionary(uniqueKeysWithValues: direction.passing.map { ($0, 12) }), combined: true,
                          longerCaptions: false, beginning: FilmDirection.beginning, vias: trip.waypoints(direction), edition: .journey)
    }
}
