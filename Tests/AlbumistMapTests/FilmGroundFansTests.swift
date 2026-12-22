import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// After a photo fan the film sets off turned, by up to 54° (`TripFlight.openCamera`). Its pictures of the ground were taken for
/// the film's own camera: in one of ten of the flights' frames a corner of the screen lay bare, for up to 0.38 s (second check of
/// 91e068d; every test had played the film without its fans).
@Suite("Trip film: pictures of the ground after a photo fan")
struct FilmGroundFansTests {
    @Test("The flight after a fan sets off turned, and its pictures cover the screen all the same",
          arguments: FilmGroundPicturesTests.trips.indices, [FilmLens.phone, FilmGroundPicturesTests.small])
    func coversTurned(trip: Int, lens: FilmLens) {
        let flight = FilmGroundPicturesTests.film(FilmGroundPicturesTests.trips[trip], lens: lens)
        let fans = Set(flight.visits.indices.filter { flight.fans($0, photos: 4) })
        let shots = flight.groundShots(fans: fans), way = FilmGroundWay(flight, fans: fans)
        #expect(fans.count >= 3 && shots.count <= 95, "\(fans.count) fans, \(shots.count) pictures")
        var playback = FilmPlayback(flight), cover = FilmGroundCover(shots: shots, lens: lens)
        var fan: Int?, now = 0.0, flying = 0, turned = 0.0, bare: [Double] = [], since = 0.0
        while !playback.isFinished, now < 300 {
            let frame = playback.frame(at: now, drawn: true, openAt: fan), time = playback.time
            fan = frame.photo.flatMap { fans.contains($0.stop) ? $0.stop : nil }
            now += 1.0 / 30
            guard time > 0 else { continue }
            let layers = cover.layers(at: time, camera: frame.camera, drawn: false, ready: FilmGroundCover.needed(shots, at: time))
            guard let speed = way.speed(at: Int((time / TripFlight.groundStep).rounded())) else { since = time; continue }
            guard speed > 0.4, time - since > FilmGroundCover.fade + 0.05 else { continue }
            flying += 1
            turned = max(turned, abs(FilmCamera.turn(from: flight.camera(at: time).heading, to: frame.camera.heading)))
            if FilmGroundPicturesTests.seen(layers, of: cover, lens: lens, at: FilmGroundPicturesTests.edge).contains(where: { $0.map > 0.05 }) {
                bare.append(time)
            }
        }
        #expect(playback.isFinished && flying > 100, "\(flying) frames in flights")
        #expect(bare.count * 100 <= flying * 2, "bare in \(bare.count) of \(flying) frames, first at \(bare.first ?? 0) s; turned by up to \(turned)°")
    }

    @Test("A landing with more than one photo shows them as the fan, one over a town in 3D too, a side place never")
    func whichStops() {
        let flight = FilmGroundPicturesTests.film(FilmGroundPicturesTests.siena3D)
        let plain = flight.stops.indices.first { !flight.stops[$0].hasDetailed3D && flight.visits[$0].pass == nil } ?? 0
        #expect(flight.fans(plain, photos: 2) && !flight.fans(plain, photos: 1) && !flight.fans(plain, photos: 0))
        #expect(flight.fans(3, photos: 1) && !flight.fans(3, photos: 0))
        let passing = FilmGroundPicturesTests.film(FilmSprintBMapTests.tuscanyTenStops)
        #expect(passing.visits.indices.filter { passing.visits[$0].pass != nil }.allSatisfy { !passing.fans($0, photos: 4) })
        #expect(!flight.fans(99, photos: 4) && !FilmGroundPicturesTests.film(FilmGroundPicturesTests.siena3D, edition: .today).fans(plain, photos: 4))
    }
}
