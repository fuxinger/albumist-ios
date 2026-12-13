import Foundation
import AlbumistCore

/// Today's film (`FilmEdition.today`, E30-42: the standard until Fuchs decides): what it shows at each moment, worked out
/// exactly as on main, and none of the new film's pieces (`journeyFrame(at:)`), which it neither shows nor works out.
extension TripFlight {
    /// Everything today's film shows at `time` (clamped to `start ... duration`).
    func todayFrame(at time: Double) -> FilmFrame {
        let t = min(max(time, start), duration)
        let camera = camera(at: t)
        var tips: [Double] = []
        var opacities: [Double] = []
        var pen: GeoCoordinate?
        for (index, line) in lines.enumerated() {
            let (tip, opacity) = line.state(at: t)
            tips.append(tip)
            opacities.append(opacity)
            if !calm, tip > 0, tip < 1 { pen = route.legs[index].point(along: tip) }
        }
        return FilmFrame(camera: camera, lineTips: tips, lineOpacities: opacities, pen: pen, markers: todayMarkers(at: t),
                         house: houseOpacity(camera), photo: todayPhoto(at: t), mapDim: todayMapDim(at: t),
                         cover: 1 - Self.ramp(t, from: 0, seconds: Self.coverFade),
                         title: 1 - Self.ramp(t, from: 0, seconds: Self.titleFade),
                         endCard: Self.ramp(t, from: endCardTime, seconds: Self.endCardFade),
                         endButtons: Self.ramp(t, from: endButtonsTime, seconds: Self.endButtonsFade))
    }

    /// Each stop's dot before its visit, its round photo after it.
    func todayMarkers(at t: Double) -> [FilmMarker] {
        visits.map { visit in
            if t >= visit.closed { return FilmMarker(kind: .photo, opacity: 1) }
            if calm, t >= visit.shrink {
                return FilmMarker(kind: .photo, opacity: Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink))
            }
            if t >= visit.open { return FilmMarker(kind: .dot, opacity: 0) }
            return FilmMarker(kind: .dot, opacity: Self.ramp(t, from: visit.dot, seconds: Self.dotFade))
        }
    }

    /// The photo of the stop being visited: grows out of its place, fills the screen, goes back.
    func todayPhoto(at t: Double) -> FilmPhoto? {
        guard let index = visits.firstIndex(where: { t >= $0.open && t < $0.closed }) else { return nil }
        let visit = visits[index]
        let push = Self.ramp(t, from: visit.full, seconds: visit.shrink - visit.full)
        let scale = calm ? 1 : 1 + Self.photoPush * push
        let caption = Self.fade(t, in: visit.open + Self.captionDelay, Self.captionFade, out: visit.shrink - Self.captionLead,
                                Self.captionLead)
        if calm {
            let opacity = t < visit.shrink ? Self.ramp(t, from: visit.open, seconds: visit.full - visit.open)
                : 1 - Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink)
            return FilmPhoto(stop: index, growth: 1, opacity: opacity, scale: 1, caption: caption)
        }
        let growth = t < visit.shrink
            ? FlightPace.smootherstep((t - visit.open) / (visit.full - visit.open))
            : 1 - FlightPace.smoothstep((t - visit.shrink) / (visit.closed - visit.shrink))
        return FilmPhoto(stop: index, growth: growth, opacity: 1, scale: scale, caption: caption)
    }

    /// The dark under the photo.
    func todayMapDim(at t: Double) -> Double {
        for visit in visits where t >= visit.open && t < visit.closed {
            if calm { return todayPhoto(at: t)?.opacity ?? 0 }
            if t < visit.light { return Self.ramp(t, from: visit.dark - Self.dimSeconds, seconds: Self.dimSeconds) }
            return 1 - Self.ramp(t, from: visit.light, seconds: Self.dimSeconds)
        }
        return 0
    }
}
