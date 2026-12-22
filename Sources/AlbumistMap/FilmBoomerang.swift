import Foundation

/// 3-phase side-place Boomerang pose that swings out into the convex free half-plane away from both route branches
/// and parks beside the route point with a thin stem tether instead of cutting across the glowing line.
public struct FilmBoomerangPose: Hashable, Sendable {
    public var rect: PhotoPair.Rect
    public var opacity: Double
    public var bankDegrees: Double
    public var mapTiltDegrees: Double
    public var tetherX: Double
    public var tetherY: Double
    public var tetherOpacity: Double
}

extension FilmStopFanLayout {
    /// Computes the convex free-side unit normal `(nx, ny)` pointing away from both the incoming and outgoing route rays.
    public static func convexFreeNormal(
        origin: (x: Double, y: Double),
        incomingFrom: (x: Double, y: Double)?,
        outgoingTo: (x: Double, y: Double)?,
        preferLeft: Bool,
        screen: (width: Double, height: Double)
    ) -> (dx: Double, dy: Double) {
        func unit(_ vx: Double, _ vy: Double) -> (Double, Double)? {
            let len = hypot(vx, vy)
            return len > 2.0 ? (vx / len, vy / len) : nil
        }
        let uIn = incomingFrom.flatMap { unit($0.x - origin.x, $0.y - origin.y) }
        let uOut = outgoingTo.flatMap { unit($0.x - origin.x, $0.y - origin.y) }

        var nx: Double
        var ny: Double
        if let uIn, let uOut {
            let bx = uIn.0 + uOut.0, by = uIn.1 + uOut.1
            let bLen = hypot(bx, by)
            if bLen > 0.30 {
                nx = -bx / bLen
                ny = -by / bLen
            } else {
                let tx = uOut.0 - uIn.0, ty = uOut.1 - uIn.1
                let tLen = max(hypot(tx, ty), 1e-6)
                let leftN = (-ty / tLen, tx / tLen)
                let rightN = (ty / tLen, -tx / tLen)
                let roomLeft = origin.x, roomRight = screen.width - origin.x
                let pickLeft = abs(roomLeft - roomRight) > 48 ? (roomLeft > roomRight) : preferLeft
                let chosen = pickLeft ? leftN : rightN
                nx = chosen.0
                ny = chosen.1
            }
        } else {
            nx = preferLeft ? -0.92 : 0.92
            ny = 0.38
        }

        // If the chosen normal pushes straight off a narrow screen edge, mirror horizontally only if that still avoids outgoing ray.
        let testX = origin.x + nx * (screen.width * 0.34)
        if testX < 44 || testX > screen.width - 44, let uOut {
            let flipped = (-nx, ny)
            if flipped.0 * uOut.0 + flipped.1 * uOut.1 < 0.25 {
                nx = flipped.0
            }
        }
        let norm = max(hypot(nx, ny), 1e-6)
        return (nx / norm, ny / norm)
    }

    /// Evaluates the 3-phase side-place Boomerang trajectory (`u` in `0 ... 1`): out of a small print beside the place,
    /// hovering large, back into the small print.
    ///
    /// The print always stands above the place (below it only where the screen has no room above), shifted towards the
    /// route's free side: during a pass the place only sinks on the screen, so this side never runs out of room and never
    /// changes. The edge facing the place keeps `routeClearancePoints` in every phase, because size and centre move by the
    /// same share and every arc only leads away from the place.
    public static func boomerangPose(
        progress rawU: Double,
        origin: (x: Double, y: Double),
        freeNormal: (dx: Double, dy: Double),
        screen: (width: Double, height: Double),
        clear: (top: Double, bottom: Double)
    ) -> FilmBoomerangPose {
        let u = min(max(rawU, 0), 1)
        let w = max(screen.width, 1), h = max(screen.height, 1)
        let hero = (w: w * 0.60, h: w * 0.60 / 1.44)
        let parkedW = max(min(w * 0.23, 94.0), 74.0)
        let parked = (w: parkedW, h: parkedW / 1.40)
        let above = origin.y - routeClearancePoints - hero.h >= clear.top
        let away = above ? -1.0 : 1.0

        func centre(_ size: (w: Double, h: Double), margin: Double) -> (x: Double, y: Double) {
            let reach = freeNormal.dx * (size.w / 2 + routeClearancePoints)
            let x = min(max(origin.x + reach, margin + size.w / 2), max(w - margin - size.w / 2, margin + size.w / 2))
            let highest = clear.top + size.h / 2
            let y = origin.y + away * (routeClearancePoints + size.h / 2)
            return (x, min(max(y, highest), max(h - clear.bottom - size.h / 2, highest)))
        }
        let large = centre(hero, margin: 16), small = centre(parked, margin: 14)
        let phase = boomerangPhase(u)
        let share = phase.share, start = phase.shrink
        let size = (w: parked.w * start + (hero.w - parked.w * start) * share, h: parked.h * start + (hero.h - parked.h * start) * share)
        let midX = small.x + (large.x - small.x) * share - freeNormal.dy * phase.arc
        let midY = small.y + (large.y - small.y) * share + away * abs(phase.arc)

        let rect = PhotoPair.Rect(x: midX - size.w / 2, y: midY - size.h / 2, width: size.w, height: size.h)
        return FilmBoomerangPose(rect: rect, opacity: phase.opacity, bankDegrees: (freeNormal.dx >= 0 ? 1 : -1) * phase.bank,
                                 mapTiltDegrees: phase.tilt,
                                 tetherX: min(max(origin.x, rect.x + 4), rect.maxX - 4),
                                 tetherY: min(max(origin.y, rect.y + 4), rect.maxY - 4),
                                 tetherOpacity: phase.tether)
    }

    /// One moment of the Boomerang: `share` of the way from the small to the large print, `shrink` the small print's size,
    /// `arc` how far it swings off the straight way, in points.
    private struct BoomerangPhase {
        var share: Double, shrink: Double, arc: Double, opacity: Double, bank: Double, tilt: Double, tether: Double
    }

    private static func boomerangPhase(_ u: Double) -> BoomerangPhase {
        let swingInEnd = 0.22, hoverEnd = 0.72
        if u < swingInEnd {
            let s = FlightPace.smootherstep(u / swingInEnd), opacity = FlightPace.smoothstep(u / 0.12)
            return BoomerangPhase(share: s, shrink: 0.72, arc: sin(s * .pi) * 24, opacity: opacity,
                                  bank: 4.2 * (1 - s) + 1.8 * s, tilt: 14 * (1 - s), tether: 0.55 * opacity)
        }
        if u <= hoverEnd {
            let held = (u - swingInEnd) / (hoverEnd - swingInEnd)
            return BoomerangPhase(share: 1, shrink: 1, arc: sin(held * .pi) * 5, opacity: 1, bank: 1.8 - 0.8 * held, tilt: 0, tether: 0.65)
        }
        let r = FlightPace.smootherstep((u - hoverEnd) / (1 - hoverEnd))
        // Gone at its end, not a rest of it cut off at once.
        let opacity = 1 - FlightPace.smoothstep((u - 0.88) / 0.12)
        return BoomerangPhase(share: 1 - r, shrink: 1, arc: -sin(r * .pi) * 20, opacity: opacity,
                              bank: 1 + 2.2 * r, tilt: 24 * r, tether: (0.65 + 0.25 * r) * opacity)
    }
}
