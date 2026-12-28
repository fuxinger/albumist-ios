import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

#if DEBUG
/// Where the Mac proof's clock stood in the last frame: the screen's time, the film's `now` and the film's time.
struct FilmProofClock {
    var screen: Double
    var now: Double
    var time: Double
}

/// The trip film's notes for the Mac proof (`FilmPlayer.log`): Apple's camera against the plan, where each photo starts,
/// the waits for the map. Only in the test build, never in the app built for the iPhone (second check 2.12.2026, K9: they
/// write places, which must never reach a report).
extension FilmPlayer {
    /// The film's clock in the Mac proof: `proofSpeed` of the screen's, from the first frame on, and half of that again while
    /// the film moves: the simulator drew 22 pictures a second (run 50961707574), so at half pace a zoom had 45 for a second
    /// of the film, and the recording stuttered where the film does not. While the film waits or a photo stands, `proofSpeed`.
    /// It waits for a frame that took the simulator longer than `proofFrame`: where Apple's map brings Florence's houses it stood
    /// still for up to 1.7 s, and the recording jumped (run 51122725380); how often it did so tells the log (`unix_ms`).
    func proofTime(_ screen: Double) -> Double {
        guard Self.proofSpeed != 1 else { return screen }
        let last = proofClock ?? FilmProofClock(screen: screen, now: screen, time: playback.time), time = playback.time
        let stands = time == last.time || flight.visits.contains { time > $0.standing + 1.9 && time < $0.shrink - 0.1 }
        let now = last.now + min(max(screen - last.screen, 0), Self.proofFrame) * Self.proofSpeed * (stands ? 1 : 0.5)
        proofClock = FilmProofClock(screen: screen, now: now, time: time)
        return now
    }

    /// The most a frame of the proof moves its clock on (seconds of the screen's).
    private static let proofFrame = 0.1

    /// The Mac proof's note of a fine-tuned aim: which stop, by how many metres.
    func noteAim(_ before: [Double], log: @MainActor (String) -> Void) {
        for (index, lift) in playback.aim.lifts.enumerated() where index < before.count && lift != before[index] {
            log(String(format: "FILM_AIM t=%.2f stop=%ld lift=%.0f was=%.0f measurements=%ld", playback.time, index, lift, before[index],
                       playback.aim.measurements[index]))
        }
    }

    /// The Mac proof's notes of the marker of the stop the hidden map looks at, for a second from when the map has drawn
    /// the view: at first, whenever it moves by half a point, and at the end (second check 2.12.2026, N2: whether the
    /// map keeps a marker at sea level after it has drawn, and how long).
    func noteMarker(drawn: Bool, now: Double, log: @MainActor (String) -> Void) {
        guard let stop = playback.stopToAim else {
            marking = nil
            return
        }
        if marking?.stop != stop || marking?.move != map.shownMoves {
            marking = nil
            guard drawn else { return }
        }
        guard let below = map.below(ofStop: stop) else { return }
        var mark = marking ?? FilmMarking(stop: stop, since: now, move: map.shownMoves)
        let after = now - mark.since
        guard !mark.ended else { return }
        if mark.below == nil || abs(below - (mark.below ?? below)) >= 0.5 || after >= 1 {
            log(String(format: "FILM_MARK t=%.2f stop=%ld after=%.3f below=%.1f height=%.0f drawn=%d", playback.time, stop, after, below,
                       flight.stops[stop].height, drawn ? 1 : 0))
            mark.below = below
            mark.ended = after >= 1
        }
        marking = mark
    }

    /// The Mac proof's notes (`log`).
    func note(_ frame: FilmFrame, time: Double, log: @MainActor (String) -> Void) {
        logged.frames += 1
        let t = String(format: "%.2f", time)
        if logged.frames == 1 { noteTrip(log: log) }
        noteDrawing(time: time, t: t, log: log)
        notePlaces(frame, time: time, t: t, log: log)
        noteLines(frame, t: t, log: log)
        if logged.frames % 6 == 1 { noteCamera(frame, t: t, log: log) }
        noteMap(t: t, log: log)
        notePhotos(frame, t: t, log: log)
    }

    /// The film's time jumps and the small lines in its flights, at its first frame (Fable's test for idea 3: whether the
    /// map has drawn the approach when the veil goes, no FILM_WAIT at `reveal`).
    private func noteTrip(log: @MainActor (String) -> Void) {
        for (index, jump) in flight.jumps.enumerated() {
            log(String(format: "FILM_JUMP jump=%ld from=%ld to=%ld km=%.0f start=%.2f cut=%.2f reveal=%.2f end=%.2f words=%@", index,
                       jump.from, jump.to, jump.meters / 1_000, jump.start, jump.cut, jump.reveal, jump.end,
                       jumpWords.indices.contains(index) ? jumpWords[index] : "-"))
        }
        for (from, words) in legWords.enumerated() { log("FILM_LEG from=\(from) words=\(words)") }
    }

    /// Beginning A: how long the light took to draw the route (Fable's 2 s; slower while the map still loads).
    private func noteDrawing(time: Double, t: String, log: @MainActor (String) -> Void) {
        guard let window = flight.drawingWindow else { return }
        if time >= window.lowerBound, drawingSince == nil { drawingSince = noteNow }
        if time >= window.upperBound, !logged.drawing, let since = drawingSince {
            logged.drawing = true
            log(String(format: "FILM_DRAWING t=%@ seconds=%.2f pace=%.2f", t, noteNow - since, playback.timeline.pace))
        }
    }

    /// The small line in a flight and a time jump's veil, each as it comes.
    private func noteLines(_ frame: FilmFrame, t: String, log: @MainActor (String) -> Void) {
        if let line = frame.legLine, line.opacity > 0.5, line.from != logged.leg {
            logged.leg = line.from
            log("FILM_LEGLINE t=\(t) from=\(line.from)")
        }
        if let line = frame.jumpLine, line.jump != logged.jump {
            logged.jump = line.jump
            log(String(format: "FILM_VEIL t=%@ jump=%ld soft=%d", t, line.jump,
                       pictures.soft[flight.jumps[line.jump].to] == nil ? 0 : 1))
        }
    }

    /// The light line, and Apple's camera against the film's (every sixth frame).
    private func noteCamera(_ frame: FilmFrame, t: String, log: @MainActor (String) -> Void) {
        let notes = map.lightNotes
        let head = map.lightHead.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
        log(String(format: "FILM_LIGHT t=%@ head=%@ read=%ld points=%ld ms=%.2f", t, head, notes.read, notes.points, notes.milliseconds))
        let plan = frame.camera, apple = map.view.camera
        log(String(format: "FILM_CAM t=%@ plan=%.5f,%.5f,%.0f,%.1f,%.1f apple=%.5f,%.5f,%.0f,%.1f,%.1f drawn=%d", t,
                   plan.center.latitude, plan.center.longitude, plan.distance, plan.pitch, plan.heading,
                   apple.centerCoordinate.latitude, apple.centerCoordinate.longitude, apple.centerCoordinateDistance,
                   Double(apple.pitch), apple.heading, map.isDrawn ? 1 : 0))
    }

    /// The film's waits for the map, and each step of the hidden map: which view of which window, and whether the map had
    /// drawn the one before.
    private func noteMap(t: String, log: @MainActor (String) -> Void) {
        let waits = playback.timeline.waits
        if waits.count > logged.waits, let wait = waits.last {
            logged.waits = waits.count
            log(String(format: "FILM_WAIT t=%@ seconds=%.2f drawn=%d", t, wait.seconds, wait.mapDrawn ? 1 : 0))
        }
        let preloader = playback.preloader
        if let position = preloader.position, position.window != logged.window || position.visit != logged.view {
            logged.window = position.window
            logged.view = position.visit
            let views = flight.preloads[position.window].views.count
            log("FILM_PRELOAD t=\(t) window=\(position.window) view=\(position.view + 1)/\(views) visit=\(position.visit + 1)/\(position.visits) "
                + "mapDrawn=\(map.isDrawn ? 1 : 0) drawn=\(preloader.drawn) undrawn=\(preloader.timedOut) skipped=\(preloader.skipped)")
        }
    }

    /// A stop's second photo and its photo, each as it comes, and Apple's logo under the closing titles.
    private func notePhotos(_ frame: FilmFrame, t: String, log: @MainActor (String) -> Void) {
        if let second = frame.second, second.stop != logged.second, let shows = pairShows[second.stop] {
            logged.second = second.stop
            log(String(format: "FILM_PAIR t=%@ stop=%ld form=%@ shows=%d second=%d whole=%d", t, second.stop,
                       second.pair.form == .stacked ? "stacked" : "print", shows ? 1 : 0, pictures.second[second.stop] == nil ? 0 : 1,
                       pictures.whole[second.stop] == nil ? 0 : 1))
        }
        if let photo = frame.photo, photo.stop != logged.photo {
            logged.photo = photo.stop
            let marker = map.point(ofStop: photo.stop).map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            let ground = map.groundPoint(ofStop: photo.stop).map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            let origin = photoOrigin.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            log("FILM_PHOTO t=\(t) stop=\(photo.stop) marker=\(marker) ground=\(ground) origin=\(origin) "
                + "growth=\(String(format: "%.3f", photo.growth)) mapDrawn=\(map.isDrawn ? 1 : 0) loading=\(map.isLoading ? 1 : 0)")
        }
        if frame.endCard > 0, logged.frames % 30 == 0 {
            log("FILM_LOGO t=\(t) \(map.logoFrames())")
        }
    }

    /// The Mac proof's notes of the camera following the point it looks at (`FilmFollow`), every sixth frame it follows:
    /// where the map drew that point (points under the middle), the lift given beyond `FilmAim`'s now, the camera given
    /// (the third wow draft's notes had no tilt), and the readings left out as too coarse and the times it let go.
    func noteFollow(_ focus: Double?, log: @MainActor (String) -> Void) {
        let follow = playback.follow
        guard follow.isFollowing, logged.frames % 6 == 1 else { return }
        let below = focus.map { String(format: "%.1f", $0) } ?? "none"
        log(String(format: "FILM_FOLLOW t=%.2f below=%@ extra=%.0f readings=%ld farthest=%.0f distance=%.0f pitch=%.1f coarse=%ld released=%ld",
                   playback.time, below, follow.extra, follow.readings, follow.farthestOff, playback.appleCamera.distance,
                   playback.appleCamera.pitch, follow.coarse, follow.releases))
    }

    /// Where the map draws the stops as beginning A's paper begins to go (from where the paper's line has them), and where
    /// the light is as each photo springs up at the end (Fable's idea 9: at its stop, if all goes well).
    private func notePlaces(_ frame: FilmFrame, time: Double, t: String, log: @MainActor (String) -> Void) {
        // When the paper's line came to lie where the map draws the route, and how far it moved from the film's own view;
        // then each time it moved after the map (how far).
        if let placed = map.paperRoute, let lens = flight.paperRoute, placed != loggedPaper {
            let drawn = frame.opening.map { String(format: "%.2f", $0.drawn) } ?? "none"
            if let before = loggedPaper {
                log(String(format: "FILM_PAPER_MOVED t=%@ drawn=%@ by=%.1f", t, drawn, placed.farthest(from: before)))
            } else {
                log(String(format: "FILM_PAPER_PLACED t=%@ drawn=%@ moved=%.1f", t, drawn, placed.farthest(from: lens)))
            }
            loggedPaper = placed
        }
        if let opening = frame.opening, opening.paper < 1, !logged.opening, let route = paperRoute {
            logged.opening = true
            log(String(format: "FILM_PAPER t=%@ placed=%d", t, map.paperRoute == nil ? 0 : 1))
            for (stop, index) in route.stops.enumerated() {
                let drawn = route.points[index]
                let marker = map.point(ofStop: stop).map { map.view.convert($0, to: nil) }
                let off = marker.map { hypot(Double($0.x) - drawn.x, Double($0.y) - drawn.y) } ?? -1
                let shown = marker.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
                log(String(format: "FILM_OPENING t=%@ stop=%ld paper=%.1f,%.1f map=%@ off=%.1f mapDrawn=%d", t, stop, drawn.x, drawn.y, shown,
                           off, map.isDrawn ? 1 : 0))
            }
        }
        // And over the whole time the paper goes, not only as it begins (blind check of beginning A: the two lines showed
        // from 0.2 to 0.8 s): the farthest a stop on the paper's line lies from the map's, noted once the paper is gone.
        if let opening = frame.opening, opening.paper > 0, opening.paper < 1, let route = paperRoute {
            var most = fadeMost ?? FilmFadeMost(at: t)
            most.frames += 1
            for (stop, index) in route.stops.enumerated() {
                guard let marker = map.point(ofStop: stop).map({ map.view.convert($0, to: nil) }) else { continue }
                let off = hypot(Double(marker.x) - route.points[index].x, Double(marker.y) - route.points[index].y)
                if off > most.off { (most.off, most.stop, most.at) = (off, stop, t) }
                most.seen = max(most.seen, off * opening.paper)
            }
            fadeMost = most
        } else if let most = fadeMost, !logged.fade {
            logged.fade = true
            log(String(format: "FILM_OPENING_FADE t=%@ most=%.1f stop=%ld at=%@ frames=%ld seen=%.1f", t, most.off, most.stop, most.at, most.frames,
                       most.seen))
        }
        while logged.pops < flight.pops.count, time >= flight.pops[logged.pops] {
            let stop = logged.pops
            logged.pops += 1
            let place = map.point(ofStop: stop), light = map.lightHead
            let off = place.flatMap { place in light.map { hypot(Double(place.x - $0.x), Double(place.y - $0.y)) } } ?? -1
            log(String(format: "FILM_POP t=%@ stop=%ld place=%@ light=%@ off=%.1f side=%.1f lean=%.0f titles=%.1f", t, stop,
                       place.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none", light.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none",
                       off, flight.standingSide, flight.leans.indices.contains(stop) ? flight.leans[stop] * 180 / .pi : 0, flight.titles ?? -1))
        }
    }

    /// How its light went, and the lines the diagnosis report gets.
    func noteReport() {
        let notes = map.lightNotes
        log?(String(format: "FILM_LIGHT_SUM growing=%ld missing=%ld underMarker=%ld slowest=%.1f largestLiftStep=%.1f misread=%ld",
                    notes.growing, notes.missing, notes.underMarker, notes.slowest, map.largestLiftStep, map.misreadLifts))
        for line in measurement.lines { log?("FILM_REPORT \(line)") }
    }
}

/// A stop's marker as the Mac proof follows it for a second (`FilmPlayer.noteMarker`): from when the map had drawn the
/// view looking at it, for which move of the camera, and the offset noted last.
struct FilmMarking {
    let stop: Int
    let since: Double
    let move: Int
    var below: Double?
    var ended = false
}

/// Beginning A in the Mac proof (`FILM_OPENING_FADE`): the farthest a stop on the paper's line lay from the map's while the
/// paper went, at which stop and film time, over how many frames; and how much of that was seen at most: how far apart
/// times how much the paper still showed, in points (`TripFlightCombinedTests.oneLine`: at most 1).
struct FilmFadeMost {
    var off = 0.0
    var stop = -1
    var at: String
    var frames = 0
    var seen = 0.0
}
#endif
