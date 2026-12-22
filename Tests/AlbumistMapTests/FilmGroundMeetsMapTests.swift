import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Where one picture of the ground, or Apple's map, goes into another, hills and houses must lie at the same place in both, or
/// they show twice for a moment (Fuchs 22.12.2026: „Besonders das raus und rein zoomen und die Übergänge“; recordings
/// 50990025634 and 51004133288: Siena, Florence and Montepulciano for 0.15 s each, and the whole screen where one picture took
/// over from the next in a flight).
@Suite("Trip film: the pictures of the ground meet Apple's map and one another")
struct FilmGroundMeetsMapTests {
    /// Where the hill's top lies on the screen in one of the pictures or in the map, and how much of that shows.
    private struct Top {
        var x: Double
        var y: Double
        var shows: Double
    }

    /// Metres of a hill above the ground the pictures are laid on.
    static let hill = 150.0

    /// How far beside itself the top of a hill shows, in points on average over the screen: in full where two pictures, or one
    /// and Apple's map, show half and half, nothing where one shows alone. (Farther than 12 points it is another place.) Map and
    /// pictures as Apple draws them (`AppleMap`), not by the lens the film lays them with: until 22.12.2026 this read both by the
    /// plan's lens and missed that everything lay 14 to 45 points off.
    static func twice(_ layers: [FilmGroundCover.Layer], of cover: FilmGroundCover, lens: FilmLens, camera: FilmCamera) -> Double {
        var sum = 0.0, count = 0
        for column in 0..<7 {
            for row in 0..<11 {
                let x = lens.width * (0.04 + 0.92 * Double(column) / 6), y = lens.height * (0.04 + 0.92 * Double(row) / 10)
                guard let ground = lens.apple.ground(x: x, y: y, camera: camera) else { continue }
                count += 1
                var left = 1.0, tops: [Top] = []
                for layer in layers.reversed() {
                    let shot = cover.shots[layer.index], shows = left * layer.opacity * layer.place.opacity(x: x, y: y, taken: shot.lens)
                    left -= shows
                    guard shows > 0.001, let top = AppleMap.point(ground, up: camera.aim + hill - shot.camera.aim, camera: shot.camera,
                                                                  width: shot.lens.width, height: shot.lens.height) else { continue }
                    let at = layer.place(x: top.x, y: top.y)
                    tops.append(Top(x: at.x, y: at.y, shows: shows * cover.share))
                }
                if let top = AppleMap.point(ground, up: hill, camera: camera, width: lens.width, height: lens.height, below: lens.below) {
                    tops.append(Top(x: top.x, y: top.y, shows: 1 - cover.share * (1 - left)))
                }
                for (index, one) in tops.enumerated() {
                    for other in tops.dropFirst(index + 1) { sum += 4 * one.shows * other.shows * min(hypot(one.x - other.x, one.y - other.y), 12) }
                }
            }
        }
        return sum / Double(max(count, 1))
    }

    @Test("Hills and houses never show twice all over the screen, neither from picture to picture nor over Apple's map, also landing in 3D",
          arguments: FilmGroundPicturesTests.trips.indices, [true, false])
    func neverTwice(trip: Int, drawn: Bool) {
        let flight = FilmGroundPicturesTests.film(FilmGroundPicturesTests.trips[trip], lens: AppleMap.pro)
        let shots = flight.groundShots(), ready = Set(shots.indices)
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), most = 0.0, at = 0.0, meetings = 0, met = false
        for frame in 0..<Int(flight.duration * 30) {
            let time = Double(frame) / 30, camera = flight.camera(at: time)
            let layers = cover.layers(at: time, camera: camera, drawn: drawn, ready: ready)
            let meets = (0.2..<0.8).contains(cover.share)
            if meets, !met { meetings += 1 }
            met = meets
            let twice = Self.twice(layers, of: cover, lens: flight.lens, camera: camera)
            if twice > most { (most, at) = (twice, time) }
        }
        // Until 22.12.2026 up to 12 points, ten times a film, at each landing and wherever a flight went from gliding to sinking.
        // What is left are soft edges in the fastest zooms. Where the map comes late over a close landing, the camera sinks so fast
        // (halfway in 0.4 s) that the flight's last picture goes into a nearer one first. By the plan's lens: 12 on every trip.
        #expect(meetings >= 6 && most < (drawn ? 7.8 : 10.8), "\(most) points at \(at) s, \(meetings) times over the map")
    }

    @Test("Setting off and landing, the picture over Apple's map is the film's own camera's, or nearly", arguments: FilmGroundPicturesTests.trips.indices)
    func fromTheSamePlace(trip: Int) {
        let flight = FilmGroundPicturesTests.film(FilmGroundPicturesTests.trips[trip]), shots = flight.groundShots(), ready = Set(shots.indices)
        var cover = FilmGroundCover(shots: shots, lens: flight.lens), farthest = 1.0, nearest = 1.0, meetings = 0, met = false
        for frame in 0..<Int(flight.duration * 60) {
            let time = Double(frame) / 60, camera = flight.camera(at: time)
            let layers = cover.layers(at: time, camera: camera, drawn: true, ready: ready)
            let meets = (0.2..<0.8).contains(cover.share) && camera.distance < TripFlight.groundStandsUp
            if meets, !met { meetings += 1 }
            met = meets
            guard meets, let middle = layers.last(where: { layer in
                layer.opacity * layer.place.opacity(x: flight.lens.width / 2, y: flight.lens.height / 2, taken: shots[layer.index].lens) > 0.5
            }) else { continue }
            farthest = max(farthest, shots[middle.index].camera.distance / camera.distance)
            nearest = min(nearest, shots[middle.index].camera.distance / camera.distance)
        }
        // Recording 51004133288: from 1.4 to 1.8 times as far away (as wide pictures are).
        #expect(meetings >= 6 && nearest > 0.75 && farthest < 1.35, "\(meetings) times, from \(nearest) to \(farthest) times the distance")
    }
}
