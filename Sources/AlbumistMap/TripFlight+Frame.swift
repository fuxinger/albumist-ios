import Foundation
import AlbumistCore

/// What the trip film shows at each moment (`frame(at:)`): the camera, the line, the markers, the photos and the
/// cover, worked out from the film's plan.
extension TripFlight {
    // MARK: What shows

    /// Everything the film shows at `time` (clamped to `start ... duration`): today's film exactly as on main
    /// (`todayFrame(at:)`), the new film with all its pieces (E30-42).
    public func frame(at time: Double) -> FilmFrame {
        edition == .today ? todayFrame(at: time) : journeyFrame(at: time)
    }

    /// Everything the new film (`FilmEdition.journey`) shows at `time`.
    func journeyFrame(at time: Double) -> FilmFrame {
        let t = min(max(time, start), duration)
        let camera = camera(at: t)
        var tips: [Double] = []
        var opacities: [Double] = []
        var pen: GeoCoordinate?
        // Beginning A: the whole route under the paper and as it goes, fading as the camera sinks to the first stop.
        let opened = openingLine(at: t)
        for (index, line) in lines.enumerated() {
            var (tip, opacity) = line.state(at: t)
            if tip == 0, opened > 0 { (tip, opacity) = (1, opened) }
            tips.append(tip)
            opacities.append(opacity)
            if !calm, tip > 0, tip < 1 { pen = route.legs[index].point(along: tip) }
        }
        let jump = jumps.firstIndex { t > $0.start && t < $0.end }
        let line = jump.map { FilmJumpLine(jump: $0, opacity: jumps[$0].line(at: t)) }
        var frame = FilmFrame(camera: camera, lineTips: tips, lineOpacities: opacities, pen: pen, markers: markers(at: t),
                     house: houseOpacity(camera), photo: photo(at: t), mapDim: mapDim(at: t), cover: cover(at: t),
                     title: opening != .titleCard ? 0 : 1 - Self.ramp(t, from: 0, seconds: Self.titleFade),
                     endCard: Self.ramp(t, from: endCardTime, seconds: ending.runsLight ? Self.endRowFade : Self.endCardFade),
                     endButtons: Self.ramp(t, from: endButtonsTime, seconds: Self.endButtonsFade),
                     veil: jump.map { jumps[$0].veil(at: t) } ?? 0, jumpLine: line, second: second(at: t),
                     opening: openingFrame(at: t), run: run(at: t), endRows: endRows(at: t), midst: midstFrame(at: t, camera: camera),
                     legLine: legLine(at: t))
        if lineupPhotos {
            frame.lineup = stops.indices.map { lineup($0, at: t) }
            frame.finalPhoto = finalPhoto(at: t)
        }
        frame.ride = rideLight(at: t)
        frame.postcard = postcard(at: t)
        frame.coldOpen = coldOpen(at: t)
        frame.approach = approach(at: t)
        frame.isUnderAlbum = opening == .album && t <= 0 || farewell.map { t > $0 + Self.farewellCovers } ?? false
        return frame
    }

    /// The part of the film `time` lies in, for the measurement of how smoothly each part played.
    public func part(at time: Double) -> FilmPart {
        if visits.contains(where: { time >= $0.open && time < $0.closed }) { return .photo }
        if time < 0 { return .intro }
        if time >= endCardTime { return .ending }
        return .flight
    }

    /// Where the camera is at `time`.
    public func camera(at time: Double) -> FilmCamera {
        Self.camera(shots, at: min(max(time, start), duration))
    }

    /// Where the camera of `shots` is at `t`: the shots are in time order, the last one whose start has come.
    static func camera(_ shots: [TimedShot], at t: Double) -> FilmCamera {
        var low = 0, high = shots.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if shots[middle].start <= t { low = middle } else { high = middle - 1 }
        }
        return shots[low].shot.camera(at: t)
    }

    /// The width of the ground across the screen at the camera's point: what the house rule asks.
    public func viewWidth(_ camera: FilmCamera) -> Double { camera.distance * lens.widthPerDistance }

    // MARK: Pieces of the frame

    func markers(at t: Double) -> [FilmMarker] {
        visits.enumerated().map { index, visit in
            // Fable's idea 9: it springs up on its stem as the light at the end reaches it (`lift`).
            if t >= visit.closed { return FilmMarker(kind: .photo, opacity: 1, lift: lift(index, at: t)) }
            if calm, t >= visit.shrink {
                return FilmMarker(kind: .photo, opacity: Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink))
            }
            // In two beats the dot stays under the small card, where the photo comes from, until the map is dark.
            if t >= visit.open { return FilmMarker(kind: .dot, opacity: visit.standing > visit.open && t < visit.dark ? 1 : 0) }
            // Beginning A: every stop's dot with the whole route (`openingLine`), as on the paper.
            return FilmMarker(kind: .dot, opacity: max(Self.ramp(t, from: visit.dot, seconds: Self.dotFade), openingLine(at: t)))
        }
    }

    func photo(at t: Double) -> FilmPhoto? {
        guard let index = visits.firstIndex(where: { t >= $0.open && t < $0.closed }) else { return nil }
        let visit = visits[index]
        // A photo standing whole first (`wholeFirst`) fills the screen only once it has gone from its whole place there.
        let pushes = visit.filling?.lowerBound ?? visit.full, fills = visit.filling?.upperBound ?? visit.full
        let push = Self.ramp(t, from: pushes, seconds: visit.shrink - pushes)
        let scale = calm ? 1 : 1 + Self.photoPush * push
        // The name comes 0.3 s before the photo fills the screen (Build 58: 0.3 s after it opened, 0.6 s growth), never
        // while it is still small over the map.
        let captionIn = calm ? visit.open + Self.captionDelay
            : max(visit.open + Self.captionDelay, fills - (Self.photoGrow - Self.captionDelay))
        let caption = Self.fade(t, in: captionIn, Self.captionFade, out: visit.fall - Self.captionLead, Self.captionLead)
        if calm {
            let opacity = t < visit.shrink ? Self.ramp(t, from: visit.open, seconds: visit.full - visit.open)
                : 1 - Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink)
            return FilmPhoto(stop: index, growth: 1, opacity: opacity, scale: 1, caption: caption)
        }
        let (growth, lift) = Self.bloom(visit, at: t)
        // Stacked with the second, the first goes from the whole screen to its place above it as the second glides in.
        let share = visit.pair?.form == .stacked ? FlightPace.smootherstep((t - visit.slide) / (visit.slid - visit.slide)) : 0
        // Standing whole, it pushes on to the screen's cut softly („dann schiebt es sich zum bildfüllenden Ausschnitt“).
        let whole = visit.filling.map { 1 - FlightPace.smootherstep((t - $0.lowerBound) / max($0.upperBound - $0.lowerBound, 0.01)) } ?? 0
        return FilmPhoto(stop: index, growth: growth, opacity: 1, scale: scale, caption: caption, lift: lift, pair: share, whole: whole)
    }

    /// The second photo of a stop with two (Fable's idea 5): glides in over the first and goes back into the stop's
    /// point before it, fading as it gets there (the first's round photo shows in the marker).
    func second(at t: Double) -> FilmSecondPhoto? {
        guard !calm, let index = visits.firstIndex(where: { $0.pair != nil && t >= $0.slide && t < $0.fall + Self.photoShrink }),
              let pair = visits[index].pair else { return nil }
        let visit = visits[index]
        let x = min(max((t - visit.slide) / (visit.slid - visit.slide), 0), 1)
        // A print laid down: fast at first, settling softly.
        let slide = 1 - pow(1 - x, 3)
        let growth = t < visit.fall ? 1 : 1 - FlightPace.smoothstep((t - visit.fall) / Self.photoShrink)
        return FilmSecondPhoto(stop: index, pair: pair, slide: slide, growth: growth, opacity: min(growth / Self.secondFadeBelow, 1))
    }

    /// How far the photo of `visit` has grown at `t` (0 its round marker, 1 the whole screen) and how far it stands above
    /// its place (1 the small card of two beats just above it).
    static func bloom(_ visit: Visit, at t: Double) -> (growth: Double, lift: Double) {
        if t >= visit.shrink { return (1 - FlightPace.smoothstep((t - visit.shrink) / (visit.closed - visit.shrink)), 0) }
        let card = PhotoBloom.cardGrowth
        if visit.standing > visit.open {
            if t < visit.standing {
                let lifted = FlightPace.smootherstep((t - visit.open) / (visit.standing - visit.open))
                return (card * lifted, lifted)
            }
            if t < visit.growing { return (card, 1) }
            let grown = FlightPace.smootherstep((t - visit.growing) / (visit.full - visit.growing))
            return (card + (1 - card) * grown, 1 - grown)
        }
        return (FlightPace.smootherstep((t - visit.open) / (visit.full - visit.open)), 0)
    }

    func mapDim(at t: Double) -> Double {
        for visit in visits where t >= visit.open && t < visit.closed {
            if calm { return photo(at: t)?.opacity ?? 0 }
            if t < visit.light { return Self.ramp(t, from: visit.dark - Self.dimSeconds, seconds: Self.dimSeconds) }
            return 1 - Self.ramp(t, from: visit.light, seconds: Self.dimSeconds)
        }
        return 0
    }

    /// The dark cover at the start: none under beginning A's paper.
    func cover(at t: Double) -> Double { opening != .titleCard ? 0 : 1 - Self.ramp(t, from: 0, seconds: Self.coverFade) }

    func houseOpacity(_ camera: FilmCamera) -> Double {
        guard home != nil else { return 0 }
        let width = viewWidth(camera)
        let low = MapHome.houseMinimumWidthMeters, high = MapHome.houseMaximumWidthMeters
        guard MapHome.showsHouse(atWidth: width) else { return 0 }
        return FlightPace.smoothstep((width - low) / (low * 0.2)) * (1 - FlightPace.smoothstep((width - high * 0.9) / (high * 0.1)))
    }

    // MARK: Easing

    /// 0 before `from`, 1 after `seconds`, smooth in between.
    static func ramp(_ t: Double, from: Double, seconds: Double) -> Double {
        guard seconds > 0 else { return t >= from ? 1 : 0 }
        return FlightPace.smoothstep((t - from) / seconds)
    }

    /// In from `inStart` over `inSeconds`, out until `outEnd` over `outSeconds`.
    static func fade(_ t: Double, in inStart: Double, _ inSeconds: Double, out outEnd: Double, _ outSeconds: Double) -> Double {
        ramp(t, from: inStart, seconds: inSeconds) * (1 - ramp(t, from: outEnd - outSeconds, seconds: outSeconds))
    }
}
