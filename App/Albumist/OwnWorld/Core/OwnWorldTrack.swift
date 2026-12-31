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
    /// Degrees from top to bottom where a row says nothing: Apple's map (`BILD30` in the page's `kamera.js`).
    static let field = 30.0

    /// The film's time of the first row.
    let start: Double
    private(set) var rows: [Row]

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
        /// How far the top of the world leans to the left, as the page has it the other way round; nil: not at all.
        var roll: Double?

        /// Only on the way into a photo the camera may look above the horizon.
        var isRight: Bool {
            [latitude, longitude, aim, distance, pitch, heading, field ?? 1, roll ?? 0].allSatisfy(\.isFinite) && abs(latitude) <= 90
                && abs(longitude) <= 540 && distance > 1 && (0...(roll == nil ? 90 : 150)).contains(pitch) && (1...130).contains(field ?? 30)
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

    /// As the page takes them: latitude, longitude, height looked at, distance, pitch, heading; on the way into a photo also field and roll.
    var values: [[Double]] {
        func short(_ value: Double, _ places: Double) -> Double { (value * places).rounded() / places }
        return rows.map { row in
            [short(row.latitude, 1e8), short(row.longitude, 1e8), short(row.aim, 1e3), short(row.distance, 1e3), short(row.pitch, 1e5), short(row.heading, 1e5)]
                + (row.roll.map { [short(row.field ?? Self.field, 1e5), short(-$0, 1e5)] } ?? [])
        }
    }

    /// Another way for a part of the film, from the row `first` on. False, and nothing changes, unless every one of them is right.
    mutating func fly(_ way: [Row], from first: Int) -> Bool {
        guard rows.indices.contains(first), rows.count - first >= way.count, way.allSatisfy(\.isRight) else { return false }
        rows.replaceSubrange(first..<first + way.count, with: way)
        unwind()
        return true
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
        return (camera, a.field == nil && b.field == nil ? nil : mix(a.field ?? Self.field, b.field ?? Self.field))
    }

    private mutating func unwind() {
        for index in rows.indices.dropFirst() {
            let turn = FilmCamera.turn(from: rows[index - 1].heading, to: rows[index].heading)
            rows[index].heading = rows[index - 1].heading + turn
        }
    }
}
#endif
