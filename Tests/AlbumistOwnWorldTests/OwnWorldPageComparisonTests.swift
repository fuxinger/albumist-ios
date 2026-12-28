import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistOwnWorld

/// The app's places on the screen against the page's own, point for point, with the page running in a browser on Linux (A244): the
/// invented island (`.github/film-box/insel`) or the real landscape, which never lies in this repository. By hand, not in CI: `ask` writes
/// what the page is asked, `.github/film-box/insel/vergleich.js` has it answered, `compare` reads that.
struct OwnWorldPageComparisonTests {
    static let folder = ProcessInfo.processInfo.environment["ALBUMIST_WORLD_COMPARE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    static let legShares = (0...40).map { Double($0) / 40 }

    struct Question: Codable {
        /// `welt.fahrt`'s own words, per look.
        var ways: [String: String]
        var places: [[Double]]
        var times: [Double]
        /// The stops, then `legShares` of each leg.
        var probes: [[Double]]
    }

    struct Answer: Codable {
        struct Look: Codable {
            var kamera: [[Double]]
            /// Per time and probe: the page's own place on the screen, nil behind the camera.
            var stellen: [[[Double]?]]
        }

        var hoehen: [Double]
        var looks: [String: Look]
    }

    static func flight() -> TripFlight { OwnWorldTrackTests.flight() }

    @Test(.enabled(if: folder != nil && ProcessInfo.processInfo.environment["ALBUMIST_WORLD_STEP"] == "ask"))
    func ask() throws {
        let flight = Self.flight(), track = OwnWorldTrack(flight, fans: [0, 1, 2, 3])
        var ways: [String: String] = [:]
        for look in [OwnWorldLook.own, .wide] {
            ways[look.view] = OwnWorldWord.flight(track, look: look, below: flight.lens.below, height: flight.lens.height, lead: 0)
        }
        let probes = flight.stops.map(\.coordinate) + flight.route.legs.flatMap { leg in Self.legShares.map { leg.point(along: $0) } }
        let question = Question(ways: ways, places: FilmWorldGround.places(flight).map { [$0.latitude, $0.longitude] },
                                times: Array(stride(from: flight.start + 0.1, to: flight.duration, by: 0.7)),
                                probes: probes.map { [$0.latitude, $0.longitude] })
        try JSONEncoder().encode(question).write(to: #require(Self.folder).appendingPathComponent("frage.json"))
    }

    @Test(.enabled(if: folder != nil && ProcessInfo.processInfo.environment["ALBUMIST_WORLD_STEP"] == "compare"))
    func compare() throws {
        let folder = try #require(Self.folder), decoder = JSONDecoder(), flight = Self.flight()
        let question = try decoder.decode(Question.self, from: Data(contentsOf: folder.appendingPathComponent("frage.json")))
        let answer = try decoder.decode(Answer.self, from: Data(contentsOf: folder.appendingPathComponent("antwort.json")))
        let ground = try #require(FilmWorldGround(flight, heights: answer.hoehen))
        for look in [OwnWorldLook.own, .wide] {
            var track = OwnWorldTrack(flight, fans: [0, 1, 2, 3])
            let given = try #require(answer.looks[look.view])
            if look == .wide {
                let isTaken = track.take(given.kamera)
                #expect(isTaken)
            }
            var offs: [Double] = [], flat: [Double] = [], worst = (off: 0.0, words: "")
            for (time, rows) in zip(question.times, given.stellen) {
                let view = track.view(at: time), lens = view.field.map(flight.lens.seeing) ?? flight.lens.apple
                let hold = FilmGroundHold(camera: view.camera, lens: lens, share: 1, ground: ground)
                for (index, row) in rows.enumerated() {
                    let ours: (x: Double, y: Double)?, name: String
                    if index < flight.stops.count {
                        ours = hold.onGround(flight.stops[index].coordinate, height: ground.height(stop: index))
                        name = "stop \(index)"
                    } else {
                        let at = index - flight.stops.count, leg = at / Self.legShares.count, along = Self.legShares[at % Self.legShares.count]
                        ours = hold.linePoint(leg, of: flight.route.legs[leg], along: along)
                        name = "leg \(leg) at \(along)"
                    }
                    guard let row, let ours, (0...402).contains(row[0]), (0...874).contains(row[1]) else { continue }
                    let off = hypot(ours.x - row[0], ours.y - row[1])
                    offs.append(off)
                    if off > worst.off { worst = (off, "\(name), film second \(time)") }
                    let place = GeoCoordinate(latitude: question.probes[index][0], longitude: question.probes[index][1])
                    if let low = lens.project(place, height: 0, camera: view.camera) { flat.append(hypot(low.x - row[0], low.y - row[1])) }
                }
            }
            offs.sort()
            print("OWN_WORLD_COMPARE look=\(look.view) points=\(offs.count) middle=\(offs[offs.count / 2]) most=\(worst.off) (\(worst.words)) "
                  + "flat=\(flat.max() ?? 0) times=\(question.times.count)")
            #expect(offs.count > 1_000 && worst.off <= 1, "\(worst.off) points at \(worst.words)")
        }
    }
}
