#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

extension FilmPlayer {
    #if DEBUG
    /// The film whose own world the Mac proof measures (`OwnWorld.Asked.isWatched`).
    static weak var watched: FilmPlayer?
    #endif

    /// The sample film asks for our own landscape: it loads under the title, beside Apple's map, which stays there for every trouble.
    func goOnOwnWorld(_ request: FilmRequest, fanCounts: [Int]) {
        guard let asked = request.ownWorld else { return }
        let addresses = OwnWorld.addresses(), calm = flight.edition != .journey || flight.calm
        guard !calm, addresses.hasRoom else {
            var measured = OwnWorldMeasurement(look: asked.look)
            (measured.number, measured.problem, measured.addresses) = (asked.number, calm ? .reduceMotion : .room, addresses)
            return WorldMapDiagnostics.store(ownWorld: measured)
        }
        // A stop without a photo shows its map like one with a fan (`decideFan`).
        let soft = asked.files.takesPhotos ? OwnWorldPhotos.stops(flight, counts: fanCounts) : []
        let fans = soft.union(fanCounts.indices.filter { fanCounts[$0] == 0 || flight.fans($0, photos: fanCounts[$0]) })
        let own = OwnWorld(asked, flight: flight, fans: fans, soft: soft, size: map.view.bounds.size, addresses: addresses)
        #if DEBUG
        own.log = log
        if asked.isWatched { Self.watched = self }
        #endif
        own.gone = { [weak self] in
            guard let self, map.isOwn else { return }
            // Also where the film stands still just now: no picture would come to show Apple's map again.
            map.hold = nil
            map.standsAlone(false)
            showAgain()
        }
        self.own = own
    }

    /// Before the map shows its frame of `time`: the film stands on our own ground, by the camera the page has then, which it gives back
    /// with the frame; or on Apple's.
    func standingOnOwnWorld(_ film: FilmFrame, at time: Double) -> FilmFrame {
        guard let own, own.state == .shows, let ground = own.ground else {
            map.standsAlone(false)
            return film
        }
        var frame = film
        let view = own.camera(at: time, film: frame.camera)
        frame.camera = view.camera
        map.field = view.field
        map.hold = FilmGroundHold(camera: view.camera, lens: map.lens, share: 1, ground: ground)
        map.standsAlone(true, withLine: own.drawsLine, softly: own.softStops, exactly: own.exactStops)
        own.view.carry(map.marks)
        return frame
    }

    /// After the film's frame: the page's clock stays with it, and the closing album gets the page's last picture.
    func leadOwnWorld(now: Double) {
        guard let own else { return }
        #if DEBUG
        let pace = playback.rate * Self.proofSpeed
        #else
        let pace = playback.rate
        #endif
        own.follow(time: playback.time, now: now, isRunning: isRunning, pace: pace)
        if let farewell, let ends = flight.farewell {
            if playback.time > ends - TravelBookFarewellPlayer.rest { own.keepPicture() }
            if isInAlbum, playback.time > ends + 1 { own.rest() }
            if isInAlbum, own.measurement.hasOwnPage == nil { own.measurement.hasOwnPage = farewell.hasOwnPage }
            if farewell.lastPicture == nil, let picture = own.lastPicture, !isInAlbum {
                farewell.lastPicture = picture
                own.measurement.hasLastPicture = true
            }
            // Without it Apple's map would lie in the album: on the Mac the picture came too late (run 52320656916).
            farewell.awaitsPicture = own.awaitsPicture && own.state == .shows
        }
    }

    func holdOwnWorld(now: Double) {
        own?.follow(time: playback.time, now: now, isRunning: false, pace: 1)
    }

    /// The film closes: the page goes with it.
    func closeOwnWorld() {
        guard let own else { return }
        if farewell != nil, isInAlbum, own.measurement.hasLastPicture == nil { own.measurement.hasLastPicture = false }
        if own.measurement.problem != nil, own.measurement.from != nil, own.measurement.until == nil { own.measurement.until = playback.time }
        own.close(at: playback.time)
    }
}

/// Our own ground right over Apple's map, under everything else of the film.
struct OwnWorldLayer: UIViewRepresentable {
    let world: OwnWorld

    func makeUIView(context: Context) -> OwnWorldView { world.view }

    func updateUIView(_ view: OwnWorldView, context: Context) {}
}
#endif
