import Foundation
import AlbumistCore

/// The film's way as its pictures of the ground see it (`TripFlight.groundShots`), every `TripFlight.groundStep`: the cameras the
/// app shows and where Apple's map shows. After a photo fan the flight sets off turned (`TripFlight.openCamera`): pictures for
/// the film's own camera left the screen's corners bare there, in one of ten of the flights' frames (second check of 91e068d).
struct FilmGroundWay {
    /// A moment a picture may show in.
    struct Moment {
        var time: Double
        var camera: FilmCamera
        /// How much larger than taken a picture may show.
        var scale: Double
        /// When its flight ends.
        var flies: Double
    }

    /// A turn at a stop shorter than this is no flight.
    private static let shortest = 10
    /// So long after it came down from farther up the camera still lands.
    private static let landing = Int((4 / TripFlight.groundStep).rounded())

    private let cameras: [FilmCamera]
    /// Whether Apple's map shows; false wherever the camera is too far up for any picture.
    private let shows: [Bool]

    init(_ flight: TripFlight, fans: Set<Int>) {
        let times = (0...Int(flight.duration / TripFlight.groundStep)).map { Double($0) * TripFlight.groundStep }
        let turns = fans.filter { flight.visits.indices.contains($0) }.sorted { flight.visits[$0].dark < flight.visits[$1].dark }
        cameras = times.map { time in
            // The last fan before, as the app plays it (`FilmPlayback.frame`).
            turns.last { flight.visits[$0].dark <= time }.flatMap { flight.openCamera(after: $0, at: time) } ?? flight.camera(at: time)
        }
        shows = zip(times, cameras).map { time, camera in camera.distance <= FilmLens.headingLimit && flight.frame(at: time).mapShows }
    }

    /// The cameras in the flights, and as long after each as a picture may stay; nil in between.
    func moments() -> [Moment?] {
        let step = TripFlight.groundStep, speeds = cameras.indices.map(speed)
        let stays = Int(((FilmGroundCover.longestStay + FilmGroundCover.leaves) / step).rounded(.up))
        var flights: [(start: Double, end: Double)?] = Array(repeating: nil, count: speeds.count), start = 0
        while start < speeds.count {
            var end = start
            while end < speeds.count, (speeds[end] == nil) == (speeds[start] == nil) { end += 1 }
            if speeds[start] != nil, end - start >= Self.shortest {
                // Where the camera climbs on beyond any picture, they are gone before.
                let climbsOn = end < speeds.count && cameras[end].distance > FilmLens.headingLimit
                let flies = climbsOn ? max(end - stays, start) : end
                for index in start..<min(end + stays, speeds.count) { flights[index] = (Double(start) * step, Double(flies) * step) }
            }
            start = end
        }
        return speeds.indices.map { index in
            let time = Double(index) * step
            // Landing close, the last one still goes softly where the camera is already lower than any picture is taken from, also
            // after a hop that never got far up (cut off within one frame until 22.12.2026).
            guard let flight = flights[index], canShow(at: index) || (time >= flight.end && shows[index]) else { return nil }
            let sinceStart = time - flight.start, toHandOver = flight.end + TripFlight.groundHandsOver - time
            var scale = TripFlight.groundLargestScale
            // Beside its start and its end the one from the film's own camera lies over it. Far up there is none: past a place at
            // 65 km up the flight set off with a picture 2.8 times larger than taken (22.12.2026, random trips).
            if sinceStart > TripFlight.groundAround || standsFarUp(at: flight.start),
               toHandOver > TripFlight.groundAround || standsFarUp(at: flight.end + TripFlight.groundHandsOver) {
                scale = min(TripFlight.groundScale + TripFlight.groundScalePerZoom * zoomSpeed(at: index), scale)
            }
            return Moment(time: time, camera: cameras[index], scale: scale, flies: flight.end)
        }
    }

    private func standsFarUp(at time: Double) -> Bool {
        cameras[min(max(Int((time / TripFlight.groundStep).rounded()), 0), cameras.count - 1)].distance >= TripFlight.groundStandsUp
    }

    /// How fast the camera zooms at the moment `index`, in halvings or doublings per second, while it flies over a map that shows,
    /// high enough for pictures of the ground (`TripFlight.groundFrom`) and not yet landing (`TripFlight.groundLands`); nil else.
    func speed(at index: Int) -> Double? {
        guard canShow(at: index) else { return nil }
        let now = cameras[index], (before, after) = beside(index), seconds = 2 * TripFlight.groundStep
        let rises = log2(after.distance / before.distance) / seconds
        let along = GeoMath.distance(before.center, after.center) / (now.distance * FilmLens.extentPerDistance) / seconds
        if now.distance < TripFlight.groundLands, rises < 0.15, lands(at: index) { return nil }
        return abs(rises) > 0.15 || along > 0.05 ? abs(rises) : nil
    }

    /// How fast the camera zooms at the moment `index`, in halvings or doublings per second.
    func zoomSpeed(at index: Int) -> Double {
        let (before, after) = beside(index)
        return abs(log2(after.distance / before.distance)) / (2 * TripFlight.groundStep)
    }

    private func canShow(at index: Int) -> Bool {
        shows.indices.contains(index) && shows[index] && cameras[index].distance >= TripFlight.groundFrom
    }

    /// The cameras of the moments before and after.
    private func beside(_ index: Int) -> (FilmCamera, FilmCamera) {
        (cameras[min(max(index - 1, 0), cameras.count - 1)], cameras[min(max(index + 1, 0), cameras.count - 1)])
    }

    /// Whether the camera came down to where it is from above `TripFlight.groundLands` within the last seconds.
    private func lands(at index: Int) -> Bool {
        let from = max(cameras[index].distance * 1.3, TripFlight.groundLands)
        return cameras[max(index - Self.landing, 0)...index].contains { $0.distance > from }
    }
}
