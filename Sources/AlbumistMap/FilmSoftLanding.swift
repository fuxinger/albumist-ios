import Foundation

/// How a flight over a ground of the film's own ends in a photo that does not show where it was taken, or not surely: a point of light marks the
/// place, the landscape goes a little out of focus and stays bright, and the photo grows out of the point and lies on it as a card. Leaving, it
/// goes back into the light. Nothing is pretended (A272, Fuchs 30.12.2026: „Ja, so einbauen“). Every photo can end like this, for it needs
/// nothing but its place. The ground's page draws the light and the blur, the film the photo, both by these times (`weichStand` in the page's
/// `foto.js`).
public enum FilmSoftLanding {
    /// The landscape begins to go out of focus so long before the photo comes (`TripFlight.Visit.open`).
    public static let after = 0.45
    /// The photo is there this long after it began to grow, and wholly opaque long before that.
    static let seconds = 1.0, comes = 0.17
    /// Leaving, in seconds before the photo is back in its place (`Visit.closed`): it gets smaller, and goes while it still does. Later it
    /// would be a small white spot over the light.
    static let shrinks = (from: 0.85, to: 0.03), goes = (from: 0.50, to: 0.20)
    /// Of several photos each sets off this long before the next, the first one last.
    static let stagger = 0.10
    /// It is this bright as it comes out of the light and again as it goes back into it: 0 as it is, 1 white.
    static let brightest = 0.55, brightAgain = 0.5
    static let dims = 0.6, brightens = (from: 0.62, to: 0.30)
    /// Its share of the screen's width; in height it stays clear of the words under it, and of the place's large name over it where there is one.
    static let width = 0.93, height = 0.62, heightUnderName = 0.57

    /// How a photo is on its way, `size` and `way` 0 in the light and 1 where it lies.
    struct Stand: Hashable, Sendable {
        var size: Double
        var way: Double
        var opacity: Double
        /// `brightest`.
        var bright: Double
    }

    /// The photo `elapsed` seconds after it began to grow and `left` seconds before it is back.
    static func stand(_ elapsed: Double, left: Double) -> Stand {
        func gone(_ time: (from: Double, to: Double)) -> Double { FlightPace.smoothstep((time.from - left) / (time.from - time.to)) }
        let size = grown(elapsed) * (1 - gone(shrinks))
        return Stand(size: size, way: FlightPace.smoothstep(size), opacity: FlightPace.smoothstep(elapsed / comes) * (1 - gone(goes)),
                     bright: max(brightest * (1 - FlightPace.smoothstep(elapsed / dims)), brightAgain * gone(brightens)))
    }

    /// Fast out of the point, coming to rest softly.
    static func grown(_ elapsed: Double) -> Double { 1 - pow(1 - min(max(elapsed / seconds, 0), 1), 3.2) }

    /// Where the photo, `aspect` times as wide as high, lies by itself: uncut, in the middle of the screen or under the large name.
    static func card(_ aspect: Double, underName: Bool, screen: (width: Double, height: Double)) -> PhotoPair.Rect {
        let high = screen.height * (underName ? heightUnderName : height)
        let size = FilmStopFanLayout.fittedBox(aspect: aspect, maxW: screen.width * width, maxH: high)
        let middle = underName ? screen.height * FilmDepthStage.topShare + high / 2 : screen.height / 2
        return PhotoPair.Rect(x: (screen.width - size.w) / 2, y: middle - size.h / 2, width: size.w, height: size.h)
    }
}

/// The photos of a stop the film ends softly in, at one moment.
struct FilmSoftStop {
    var stop: Int
    var time: Double
    var visit: TripFlight.Visit
    var count: Int
    var aspects: [Double]
    /// Where the light is on the screen.
    var place: (x: Double, y: Double)
    /// The first photo's card while it lies by itself. With more than one it then goes aside for the others, as over every map
    /// (`FilmStopFanLayout.evaluateStop`).
    var lead: PhotoPair.Rect
    var screen: (width: Double, height: Double)

    /// Nil before the photo comes and once it is back.
    var state: FilmStopFanState? {
        let elapsed = time - visit.open, left = visit.closed - time
        guard elapsed >= 0, left > 0 else { return nil }
        let slots = count == 1 ? [lead] : FilmStopFanLayout.ensembleSlots(count: count, screen: screen, aspects: aspects)
        let spread = FlightPace.smootherstep((time - visit.fanStart) / FilmStopFanLayout.fanSpreadSeconds)
        let breath = 1 + 0.032 * FlightPace.smoothstep(elapsed / max(visit.shrink - visit.open, 1))
        var cards: [FilmStopFanCard] = []
        for index in 0..<count {
            var stand = FilmSoftLanding.stand(elapsed, left: left), rest = lead, scale = breath
            if index == 0 {
                rest = mixed(lead, slots[0], spread)
            } else {
                // Out from under the first one.
                let start = visit.fanStart + Double(index - 1) * 0.16, come = FlightPace.smootherstep((time - start) / FilmStopFanLayout.fanSpreadSeconds)
                guard come > 0.005 else { continue }
                let under = slots[index], x = lead.midX + (index.isMultiple(of: 2) ? -18 : 18), y = lead.midY + 14
                let from = PhotoPair.Rect(x: x - under.width * 0.42, y: y - under.height * 0.42, width: under.width * 0.84, height: under.height * 0.84)
                rest = mixed(from, under, come)
                scale = 1 + 0.025 * come
                stand = FilmSoftLanding.stand(.infinity, left: left - Double(count - index) * FilmSoftLanding.stagger)
                stand.opacity *= FlightPace.smoothstep(come / 0.3)
            }
            guard stand.opacity > 0.001 || index == 0 else { continue }
            let w = rest.width * (0.03 + 0.97 * stand.size), h = rest.height * (0.03 + 0.97 * stand.size)
            let x = place.x + (rest.midX - place.x) * stand.way, y = place.y + (rest.midY - place.y) * stand.way
            let turned = count == 1 ? 0 : index == 0 ? -1.6 * spread : index.isMultiple(of: 2) ? -2.2 : 2.4
            cards.append(FilmStopFanCard(index: index, rect: PhotoPair.Rect(x: x - w / 2, y: y - h / 2, width: w, height: h), opacity: stand.opacity,
                                         scale: 1 + (scale - 1) * stand.size, rotationDegrees: turned * stand.size, bright: stand.bright))
        }
        let stand = FilmSoftLanding.stand(elapsed, left: left)
        let moment = FilmDepthLayers.Moment(grown: FilmSoftLanding.grown(elapsed),
                                            alone: elapsed / max(visit.fanStart + FilmStopFanLayout.fanSpreadSeconds - visit.open, 0.25), spread: spread,
                                            scale: cards.first?.scale ?? 1, toRight: !stop.isMultiple(of: 2), swing: stand.size, since: elapsed)
        // The ground's page shows the place, and nothing darkens the landscape.
        return FilmStopFanState(stop: stop, anchorOpacity: 0, mapVeilOpacity: 0, cards: cards, lead: moment, alone: lead)
    }

    private func mixed(_ a: PhotoPair.Rect, _ b: PhotoPair.Rect, _ share: Double) -> PhotoPair.Rect {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * share }
        return PhotoPair.Rect(x: mix(a.x, b.x), y: mix(a.y, b.y), width: mix(a.width, b.width), height: mix(a.height, b.height))
    }
}
