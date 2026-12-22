import Foundation

/// A side place's print: it swings out of its place into the convex free half-plane away from both route branches, hovers
/// there on a thin stem tether instead of cutting across the glowing line, and flies back into its place.
public struct FilmBoomerangPose: Hashable, Sendable {
    public var rect: PhotoPair.Rect
    public var opacity: Double
    public var bankDegrees: Double
    public var mapTiltDegrees: Double
    /// How far it is the place's round photo on the map (`FilmStopFanCard.roundSide`): 1 there, 0 the print.
    public var round: Double
    /// The hovering print's size: its words are set for that and only shrink with the print, never broken anew on its way.
    public var wholeWidth: Double
    public var wholeHeight: Double
    public var tetherX: Double
    public var tetherY: Double
    public var tetherOpacity: Double
}

extension FilmBoomerangPose {
    /// The print's corner: a circle in its place.
    public var cornerRadius: Double {
        min(FilmStopFanCard.corner + (FilmStopFanCard.roundSide / 2 - FilmStopFanCard.corner) * round, min(rect.width, rect.height) / 2)
    }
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

    /// Where a side place's print is at `u` (0 ... 1 of its time) and how far it has flown back `into` its place (0 ... 1): it
    /// grows out of the place, hovers large and becomes the place's round photo on the map, never half transparent over it
    /// (until 22.12.2026 it shrank beside the place and faded there, and the round photo sprang up after it).
    ///
    /// Hovering it stands above the place (below it only where the screen has no room above), shifted towards the route's free
    /// side. The edge facing the place keeps `routeClearancePoints`. `above`: as decided once, when it began to show
    /// (`hoversAbove`): during a pass the place sinks on the screen, and decided anew in every frame the print jumped by 200
    /// points from under it to above it on a small iPhone (second check of 91e068d); nil decides it for this frame.
    public static func boomerangPose(
        progress rawU: Double,
        into rawInto: Double = 0,
        origin: (x: Double, y: Double),
        freeNormal: (dx: Double, dy: Double),
        above: Bool? = nil,
        screen: (width: Double, height: Double),
        clear: (top: Double, bottom: Double)
    ) -> FilmBoomerangPose {
        let u = min(max(rawU, 0), 1), into = min(max(rawInto, 0), 1)
        let w = max(screen.width, 1), h = max(screen.height, 1)
        let hero = hoveringSize(width: w), side = FilmStopFanCard.roundSide, margin = 16.0
        let away = above ?? hoversAbove(origin.y, width: w, top: clear.top) ? -1.0 : 1.0

        let halfW: Double = hero.w / 2, halfH: Double = hero.h / 2, clearance: Double = routeClearancePoints
        let reach: Double = freeNormal.dx * (halfW + clearance), highest: Double = clear.top + halfH
        let x: Double = min(max(origin.x + reach, margin + halfW), max(w - margin - halfW, margin + halfW))
        let y: Double = min(max(origin.y + away * (clearance + halfH), highest), max(h - clear.bottom - halfH, highest))

        let grown: Double = FlightPace.smootherstep(u / swingsOut), held: Double = min(max((u - swingsOut) / (1 - swingsOut), 0), 1)
        let back: Double = 1 - into, share: Double = grown * back, comes: Double = min(grown / 0.25, 1)
        // Out in a bow that leads away from the place, then hardly moving, and straight back.
        let bow: Double = u < swingsOut ? sin(grown * Double.pi) * 24 : sin(held * Double.pi) * 5, arc: Double = bow * back
        let width: Double = side + (hero.w - side) * share, height: Double = side + (hero.h - side) * share
        let midX: Double = origin.x + (x - origin.x) * share - freeNormal.dy * arc
        let midY: Double = origin.y + (y - origin.y) * share + away * abs(arc)
        let rect = PhotoPair.Rect(x: midX - width / 2, y: midY - height / 2, width: width, height: height)
        let bank: Double = (4.2 - 2.4 * grown - 0.8 * held) * share
        return FilmBoomerangPose(
            rect: rect, opacity: FlightPace.smoothstep(grown / 0.08), bankDegrees: freeNormal.dx >= 0 ? bank : -bank,
            mapTiltDegrees: 14 * (1 - grown) * comes, round: max(1 - comes, into * into), wholeWidth: hero.w, wholeHeight: hero.h,
            tetherX: min(max(origin.x, rect.x + 4), rect.maxX - 4), tetherY: min(max(origin.y, rect.y + 4), rect.maxY - 4),
            tetherOpacity: 0.65 * share)
    }

    /// Whether the print of a place at `y` hovers above it: where the screen, free from `top` on, has room for it there.
    public static func hoversAbove(_ y: Double, width: Double, top: Double) -> Bool {
        y - routeClearancePoints - hoveringSize(width: width).h >= top
    }

    /// The print's size while it hovers, on a screen `width` wide.
    private static func hoveringSize(width: Double) -> (w: Double, h: Double) { (width * 0.60, width * 0.60 / 1.44) }

    /// The share of its time in which the print swings out of its place.
    static let swingsOut = 0.22
}
