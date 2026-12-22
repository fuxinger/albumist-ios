import MapKit
import AlbumistCore
import AlbumistMap

/// The roads between a trip's places as Apple gives them (Fuchs 22.12.2026: „Kann sich die Lichtlinie nicht durch alle Straßen
/// schlängeln?“), before the film's line follows them: how long an answer takes, one by one and all at once, how many points it
/// has, how near its ends lie to the places asked for, and what comes back where no road goes. The film box plays it instead of
/// the film when the run names the probe `roads` (`FilmBox.probe`). The roads themselves are Apple's: their points stand only in
/// the encrypted marks (`apple=`), never in the public log.
@MainActor
enum FilmBoxRoads {
    struct Way: Sendable {
        var name: String
        var from: GeoCoordinate
        var to: GeoCoordinate
        var walks = false
    }

    /// One of Apple's routes, taken out of MapKit's own objects where they arrive.
    struct Road: Sendable {
        var points: [GeoCoordinate]
        var metres: Double
        var minutes: Double
        var steps: Int

        nonisolated init(_ route: MKRoute) {
            let line = route.polyline
            var all = Array(repeating: CLLocationCoordinate2D(), count: line.pointCount)
            line.getCoordinates(&all, range: NSRange(location: 0, length: line.pointCount))
            points = all.map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
            metres = route.distance
            minutes = route.expectedTravelTime / 60
            steps = route.steps.count
        }
    }

    struct Answer: Sendable {
        var roads: [Road] = []
        var error = "-"
        var seconds = 0.0
    }

    private static func place(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }

    /// The sample trip's landings, in its order (`FilmProofTests.stops`).
    static let trip = [
        place(43.0925, 11.7808), place(43.0642, 11.6108), place(43.0580, 11.4890), place(43.3177, 11.3289), place(43.4677, 11.0432),
        place(43.7680, 11.2531),
    ]

    static let ways: [Way] = {
        var all = zip(trip, trip.dropFirst()).enumerated().map { Way(name: "toskana-\($0.offset)", from: $0.element.0, to: $0.element.1) }
        let livorno = place(43.5485, 10.3106), elba = place(42.8140, 10.3180), palermo = place(38.1157, 13.3615), naples = place(40.8518, 14.2681)
        let lisbon = place(38.7139, -9.1334), paris = place(48.8584, 2.2945), funchal = place(32.6500, -16.9080), pisa = place(43.7230, 10.3966)
        let tokyo = place(35.6586, 139.7454), kyoto = place(34.9671, 135.7727), summit = place(45.8326, 6.8652), chamonix = place(45.9237, 6.8694)
        all += [
            Way(name: "faehre-elba", from: livorno, to: elba), Way(name: "faehre-palermo", from: naples, to: palermo),
            Way(name: "weit-paris", from: lisbon, to: paris), Way(name: "insel-funchal", from: lisbon, to: funchal),
            Way(name: "japan", from: tokyo, to: kyoto), Way(name: "gipfel", from: chamonix, to: summit),
            Way(name: "nah-pisa", from: pisa, to: place(43.7190, 10.4017)), Way(name: "nah-pisa-fuss", from: pisa, to: place(43.7190, 10.4017), walks: true),
            Way(name: "florenz-fuss", from: place(43.7731, 11.2560), to: place(43.7680, 11.2531), walks: true),
        ]
        return all
    }()

    static func run() async throws {
        var answers: [Answer] = []
        for (index, way) in ways.enumerated() {
            let answer = await asked(way)
            answers.append(answer)
            tell(index, way, answer)
        }
        let began = CACurrentMediaTime()
        let together = await withTaskGroup(of: Int.self) { group in
            for way in ways.prefix(trip.count - 1) { group.addTask { await asked(way).roads.count } }
            var counts: [Int] = []
            for await count in group { counts.append(count) }
            return counts
        }
        FilmProofTests.mark(String(format: "FILM_ROADS together=%ld ms=%.0f", together.filter { $0 > 0 }.count, (CACurrentMediaTime() - began) * 1_000))
        for (index, answer) in answers.enumerated() {
            for (choice, road) in answer.roads.enumerated() { points(index, choice, road) }
        }
    }

    private static func asked(_ way: Way) async -> Answer {
        let request = MKDirections.Request()
        request.source = item(way.from)
        request.destination = item(way.to)
        request.transportType = way.walks ? .walking : .automobile
        request.requestsAlternateRoutes = true
        let directions = MKDirections(request: request)
        let began = CACurrentMediaTime()
        let answer = FilmFirstAnswer<Answer>()
        var given = await withCheckedContinuation { continuation in
            answer.wait(continuation)
            directions.calculate { response, error in
                let code = error.map { ($0 as NSError).domain + "/" + String(($0 as NSError).code) }
                answer.give(Answer(roads: (response?.routes ?? []).map { Road($0) }, error: code ?? "-"))
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(15))
                if answer.give(Answer(error: "timeout")) { directions.cancel() }
            }
        }
        given.seconds = CACurrentMediaTime() - began
        return given
    }

    private static func item(_ at: GeoCoordinate) -> MKMapItem {
        MKMapItem(location: CLLocation(latitude: at.latitude, longitude: at.longitude), address: nil)
    }

    private static func tell(_ index: Int, _ way: Way, _ answer: Answer) {
        let straight = GeoMath.distance(way.from, way.to)
        FilmProofTests.mark(String(format: "FILM_ROAD way=%ld name=%@ routes=%ld ms=%.0f straight=%.0f error=%@", index, way.name, answer.roads.count,
                                   answer.seconds * 1_000, straight, answer.error))
        for (choice, road) in answer.roads.enumerated() {
            let from = road.points.first.map { GeoMath.distance($0, way.from) } ?? -1
            let to = road.points.last.map { GeoMath.distance($0, way.to) } ?? -1
            FilmProofTests.mark(String(format: "FILM_ROAD way=%ld route=%ld points=%ld metres=%.0f longer=%.2f minutes=%.0f from=%.0f to=%.0f steps=%ld",
                                       index, choice, road.points.count, road.metres, road.metres / max(straight, 1), road.minutes, from, to, road.steps))
        }
    }

    /// `state`: such marks never reach the run's public log (mac-proof.yml).
    private static func points(_ index: Int, _ choice: Int, _ road: Road) {
        for (part, start) in stride(from: 0, to: road.points.count, by: 60).enumerated() {
            let written = road.points[start..<min(start + 60, road.points.count)].map { String(format: "%.5f,%.5f", $0.latitude, $0.longitude) }
            FilmProofTests.mark("state road way=\(index) route=\(choice) part=\(part) apple=\(written.joined(separator: ";"))")
        }
    }
}
