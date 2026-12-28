#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// The film's camera from its first to its last picture, as the page of the own world gets it before the film starts (`welt.fahrt`): it
/// loads its maps by it and shows the camera of any moment without being asked for each picture. The app places the light line and the
/// markers by the very same rows, so both always mean the same camera.
struct OwnWorldTrack: Hashable, Sendable {
    /// Rows a second.
    static let rate = 60.0

    /// The film's time of the first row.
    let start: Double
    private var rows: [Row]

    struct Row: Hashable, Sendable {
        var latitude: Double
        var longitude: Double
        /// Metres above the sea of the point the camera looks at.
        var aim: Double
        var distance: Double
        /// Degrees; the heading runs on past 360.
        var pitch: Double
        var heading: Double
        /// Degrees from the picture's top to its bottom; nil: Apple's.
        var field: Double?

        var isRight: Bool {
            [latitude, longitude, aim, distance, pitch, heading, field ?? 1].allSatisfy(\.isFinite) && abs(latitude) <= 90
                && abs(longitude) <= 540 && distance > 1 && (0...90).contains(pitch) && (1...120).contains(field ?? 30)
        }
    }

    /// `fans`: the stops whose photos fan out over the map; after them the camera goes on turned (`TripFlight.openCamera`).
    init(_ flight: TripFlight, fans: Set<Int>) {
        start = flight.start
        let turns = fans.filter { flight.visits.indices.contains($0) }.sorted { flight.visits[$0].dark < flight.visits[$1].dark }
        rows = (0...Int(((flight.duration - flight.start) * Self.rate).rounded(.up))).map { index in
            let time = min(flight.start + Double(index) / Self.rate, flight.duration)
            // The last fan before, as the film plays it (`FilmPlayback.frame`).
            let camera = turns.last { flight.visits[$0].dark <= time }.flatMap { flight.openCamera(after: $0, at: time) } ?? flight.camera(at: time)
            return Row(latitude: camera.center.latitude, longitude: camera.center.longitude, aim: camera.aim, distance: camera.distance,
                       pitch: camera.pitch, heading: camera.heading)
        }
        unwind()
    }

    var end: Double { start + Double(rows.count - 1) / Self.rate }

    /// As the page takes them: latitude, longitude, height looked at, distance, pitch, heading.
    var values: [[Double]] {
        func short(_ value: Double, _ places: Double) -> Double { (value * places).rounded() / places }
        return rows.map {
            [short($0.latitude, 1e8), short($0.longitude, 1e8), short($0.aim, 1e3), short($0.distance, 1e3), short($0.pitch, 1e5), short($0.heading, 1e5)]
        }
    }

    /// The page looks along a way of its own instead (`kamera` in its answer): the same rows with the field of view as a seventh number.
    /// False, and nothing changes, unless every one of them is right.
    mutating func take(_ given: [[Double]]) -> Bool {
        guard given.count == rows.count else { return false }
        let taken = given.compactMap { row in
            row.count == 7 ? Row(latitude: row[0], longitude: row[1], aim: row[2], distance: row[3], pitch: row[4], heading: row[5], field: row[6]) : nil
        }
        guard taken.count == rows.count, taken.allSatisfy(\.isRight) else { return false }
        rows = taken
        unwind()
        return true
    }

    /// The camera at `time` and its field of view (nil: Apple's), between two rows as the page has it.
    func view(at time: Double) -> (camera: FilmCamera, field: Double?) {
        let at = min(max((time - start) * Self.rate, 0), Double(rows.count - 1)), low = min(Int(at), max(rows.count - 2, 0))
        let a = rows[low], b = rows[min(low + 1, rows.count - 1)], share = at - Double(low)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * share }
        let camera = FilmCamera(center: GeoCoordinate(latitude: mix(a.latitude, b.latitude), longitude: mix(a.longitude, b.longitude)),
                                distance: exp(mix(log(a.distance), log(b.distance))), pitch: mix(a.pitch, b.pitch), heading: mix(a.heading, b.heading),
                                aim: mix(a.aim, b.aim))
        return (camera, a.field.flatMap { from in b.field.map { mix(from, $0) } })
    }

    private mutating func unwind() {
        for index in rows.indices.dropFirst() {
            let turn = FilmCamera.turn(from: rows[index - 1].heading, to: rows[index].heading)
            rows[index].heading = rows[index - 1].heading + turn
        }
    }
}
#endif
