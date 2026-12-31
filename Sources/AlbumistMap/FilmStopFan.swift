import Foundation
import AlbumistCore

/// Staggered 3-photo opening collage („3-Bilder-Auftakt-Fächer“) replacing a long single static cold-open frame.
public struct FilmTrioCardState: Hashable, Sendable {
    public var slot: Int
    public var rect: PhotoPair.Rect
    public var opacity: Double
    public var scale: Double

    public init(slot: Int, rect: PhotoPair.Rect, opacity: Double, scale: Double) {
        self.slot = slot
        self.rect = rect
        self.opacity = opacity
        self.scale = scale
    }
}

/// One spatial print card inside a landing stop's two-stage photo fan.
public struct FilmStopFanCard: Hashable, Sendable {
    public var index: Int
    public var rect: PhotoPair.Rect
    public var opacity: Double
    public var scale: Double
    public var rotationDegrees: Double
    /// How far the print has become the place's round photo on the map: 0 the print, 1 the marker (`roundSide`).
    public var round: Double
    /// How much of the light it comes out of still lies on it (`FilmSoftLanding`): 0 none, 1 white.
    public var bright: Double

    public init(index: Int, rect: PhotoPair.Rect, opacity: Double, scale: Double, rotationDegrees: Double, round: Double = 0, bright: Double = 0) {
        self.index = index
        self.rect = rect
        self.opacity = opacity
        self.scale = scale
        self.rotationDegrees = rotationDegrees
        self.round = round
        self.bright = bright
    }

    /// The side of a place's round photo on the map, in points.
    public static let roundSide = 34.0
    static let corner = 12.0

    /// The print's corner: a circle at the end.
    public var cornerRadius: Double { min(Self.corner + (Self.roundSide / 2 - Self.corner) * round, min(rect.width, rect.height) / 2) }
}

/// Two-stage spatial photo fan at a landing stop:
/// - Stage 1 (`0 ... ~1.35 s`): glowing ground anchor + lead photo (`~60 %` width) over the visibly orbiting 3D map.
/// - Stage 2 (`~1.35 ... fall`): lead photo shifts aside and 1–3 companion photos fan out in staggered sizes
///   (or, at a 1-photo 3D showcase stop, expands gently to `~74 %` width while keeping the orbiting 3D skyline visible).
public struct FilmStopFanState: Hashable, Sendable {
    public var stop: Int
    public var anchorOpacity: Double
    public var mapVeilOpacity: Double
    public var cards: [FilmStopFanCard]
    /// Where the lead photo's time is, for its depth (`FilmDepthLayers`).
    public var lead: FilmDepthLayers.Moment
    /// The lead photo's card while it stands by itself: the largest it ever is.
    public var alone: PhotoPair.Rect

    public init(stop: Int, anchorOpacity: Double, mapVeilOpacity: Double, cards: [FilmStopFanCard],
                lead: FilmDepthLayers.Moment = .init(grown: 1, alone: 1, spread: 1), alone: PhotoPair.Rect = .init(x: 0, y: 0, width: 0, height: 0)) {
        self.stop = stop
        self.anchorOpacity = anchorOpacity
        self.mapVeilOpacity = mapVeilOpacity
        self.cards = cards
        self.lead = lead
        self.alone = alone
    }
}

public enum FilmStopFanLayout {
    public static let stageOneSeconds = 1.35
    public static let fanSpreadSeconds = 0.48
    public static let trioStagger = 0.42
    public static let routeClearancePoints = 24.0
    /// Leaving, the further photos set off first and the lead photo last; each flies this share of the time.
    static let gatherShare = 0.62
    static let gatherStagger = 0.10

    /// Evaluates up to 3 staggered prints during `FilmColdOpen` (`since` in `0 ... 2.3+ s` from the film's first frame).
    public static func openingTrio(
        count: Int,
        cold: FilmColdOpen,
        since: Double,
        screen: (width: Double, height: Double),
        targetPoint: (x: Double, y: Double)
    ) -> [FilmTrioCardState] {
        let usable = min(max(count, 0), 3)
        guard usable >= 2, cold.photo > 0 else { return [] }
        let w = max(screen.width, 1), h = max(screen.height, 1)
        let templates: [(cx: Double, cy: Double, widthShare: Double, aspect: Double, driftX: Double, driftY: Double)] = [
            (0.43, 0.45, 0.64, 0.80, -8.0, -6.0),
            (0.68, 0.31, 0.48, 0.88, 9.0, -5.0),
            (0.64, 0.63, 0.50, 1.12, 7.0, 6.0),
        ]
        let retreat = min(max(cold.retreat, 0), 1)
        return (0..<usable).compactMap { slot in
            let delay = Double(slot) * trioStagger
            let enter = FlightPace.smootherstep((since - delay) / 0.46)
            guard enter > 0.005 else { return nil }
            let tpl = templates[slot]
            let cw = w * tpl.widthShare
            let ch = min(cw / tpl.aspect, h * 0.50)
            let drift = FlightPace.smoothstep(since / 2.3)
            let baseMidX = w * tpl.cx + tpl.driftX * drift
            let baseMidY = h * tpl.cy + tpl.driftY * drift + (1 - enter) * 18.0
            let midX = baseMidX + (targetPoint.x - baseMidX) * retreat
            let midY = baseMidY + (targetPoint.y - baseMidY) * retreat
            let curW = cw + (14.0 - cw) * retreat
            let curH = ch + (14.0 - ch) * retreat
            let fadeOut = 1.0 - FlightPace.smoothstep((retreat - 0.72) / 0.28)
            return FilmTrioCardState(
                slot: slot,
                rect: PhotoPair.Rect(x: midX - curW / 2, y: midY - curH / 2, width: curW, height: curH),
                opacity: min(max(enter * fadeOut, 0), 1),
                scale: 1.0 + 0.03 * drift
            )
        }
    }

    /// Evaluates the two-stage spatial fan at a landing stop (`availableCount >= 2`, or `availableCount == 1 && showcase3D`),
    /// guaranteeing continuous visibility across the entire `motion.photo` window (`O6`).
    ///
    /// The prints never stand half transparent over the map: the lead grows out of the place, and leaving they all fly into it
    /// as they are, the lead last, where it becomes the place's round photo (`marker`: the middle of that; nil where the map
    /// shows none, then into `anchor`, going softly at the very end). Until 22.12.2026 they faded where they stood (Fuchs: „Das
    /// muss noch geiler werden. Besonders das raus und rein zoomen und die Übergänge“).
    ///
    /// At a landing that takes its time (`Visit.show`) the lead photo stands larger and longer by itself, under the place's name
    /// (`FilmDepthStage.room`); `stage`: its card there where it is taken apart.
    ///
    /// `softly`: the film ends softly in the photo, also in a single one (`FilmSoftLanding`).
    public static func evaluateStop(
        stop: Int,
        time: Double,
        visit: TripFlight.Visit,
        photoGrowth: Double = 1.0,
        availableCount: Int,
        showcase3D: Bool = false,
        aspects: [Double],
        anchor: (x: Double, y: Double),
        marker: (x: Double, y: Double)? = nil,
        stage: PhotoPair.Rect? = nil,
        softly: Bool = false,
        screen: (width: Double, height: Double)
    ) -> FilmStopFanState? {
        let qualifies = availableCount >= 2 || (availableCount == 1 && (showcase3D || softly))
        guard visit.pass == nil, qualifies else { return nil }
        let count = min(availableCount, 4)
        let w = max(screen.width, 1), h = max(screen.height, 1)
        if softly {
            let lead = stage ?? FilmSoftLanding.card(aspects.first ?? 1, underName: visit.show != nil, screen: (w, h))
            return FilmSoftStop(stop: stop, time: time, visit: visit, count: count, aspects: aspects, place: anchor, lead: lead, screen: (w, h)).state
        }
        let timeAppear = FlightPace.smootherstep((time - visit.open) / max(visit.standing - visit.open, 0.25))
        let timeShrink = time >= visit.shrink
            ? 1.0 - FlightPace.smoothstep((time - visit.shrink) / max(visit.closed - visit.shrink, 0.25))
            : 1.0
        let alive = min(max(max(timeAppear * timeShrink, min(max(photoGrowth, 0), 1) * 0.15), 0), 1)
        guard alive > 0.001 else { return nil }

        let fanStart = visit.fanStart
        let fanShare = FlightPace.smootherstep((time - fanStart) / fanSpreadSeconds)
        let anchorAlpha = alive * (count == 1 ? (1.0 - 0.25 * fanShare) : (1.0 - 0.45 * fanShare))
        let veil = alive * (showcase3D ? (0.08 + 0.14 * fanShare) : (0.14 + 0.22 * fanShare))

        let first = stage ?? alone(aspects.first ?? 1, showcase: visit.show != nil, anchor: anchor, screen: (w, h))
        let stage1MidX = first.midX, stage1MidY = first.midY

        let slots = ensembleSlots(count: count, screen: (w, h), aspects: aspects)
        let leaving = (time - visit.shrink) / max(visit.closed - visit.shrink, 0.25)
        func gathered(_ index: Int) -> Double {
            let from = index == 0 ? 1 - gatherShare : Double(index - 1) * gatherStagger
            return FlightPace.smootherstep((leaving - from) / gatherShare)
        }
        var cards: [FilmStopFanCard] = []
        for idx in 0..<count {
            let target = slots[idx]
            let card: FilmStopFanCard
            if idx == 0 {
                // Out of the place, opaque as soon as it is more than a point of it.
                let grown = min(max(max(timeAppear, min(max(photoGrowth, 0), 1) * 0.15), 0), 1), side = FilmStopFanCard.roundSide
                let mx = stage1MidX + (target.midX - stage1MidX) * fanShare
                let my = stage1MidY + (target.midY - stage1MidY) * fanShare
                let growW = side + (first.width + (target.width - first.width) * fanShare - side) * grown
                let growH = side + (first.height + (target.height - first.height) * fanShare - side) * grown
                let gx = anchor.x * (1 - grown) + mx * grown
                let gy = anchor.y * (1 - grown) + my * grown
                let breath = 1.0 + 0.032 * FlightPace.smoothstep((time - visit.open) / max(visit.shrink - visit.open, 1))
                card = FilmStopFanCard(
                    index: 0,
                    rect: PhotoPair.Rect(x: gx - growW / 2, y: gy - growH / 2, width: growW, height: growH),
                    opacity: FlightPace.smoothstep(grown / 0.08),
                    scale: breath,
                    rotationDegrees: count == 1 ? 0.0 : -1.6 * fanShare,
                    round: 1 - min(grown / 0.25, 1)
                )
            } else {
                let stagger = Double(idx - 1) * 0.16
                let localFan = FlightPace.smootherstep((time - (fanStart + stagger)) / fanSpreadSeconds)
                guard localFan > 0.005 else { continue }
                let startX = stage1MidX + (idx.isMultiple(of: 2) ? -18.0 : 18.0)
                let mx = startX + (target.midX - startX) * localFan
                let my = (stage1MidY + 14.0) + (target.midY - (stage1MidY + 14.0)) * localFan
                let cw = target.width * (0.84 + 0.16 * localFan)
                let ch = target.height * (0.84 + 0.16 * localFan)
                let angle = (idx.isMultiple(of: 2) ? -2.2 : 2.4) * localFan
                card = FilmStopFanCard(
                    index: idx,
                    rect: PhotoPair.Rect(x: mx - cw / 2, y: my - ch / 2, width: cw, height: ch),
                    opacity: FlightPace.smoothstep(localFan / 0.3),
                    scale: 1.0 + 0.025 * localFan,
                    rotationDegrees: angle
                )
            }
            let share = gathered(idx)
            // The further ones are gone once they are in it: the lead photo is the one that stays.
            guard idx == 0 || share < 0.999 else { continue }
            cards.append(gather(card, into: marker ?? anchor, share: share, stays: idx == 0 && marker != nil))
        }
        let lead = FilmDepthLayers.Moment(grown: timeAppear, alone: (time - visit.open) / max(fanStart + fanSpreadSeconds - visit.open, 0.25),
                                          spread: fanShare, scale: cards.first?.scale ?? 1, toRight: !stop.isMultiple(of: 2),
                                          swing: timeAppear * (1 - gathered(0)), since: time - visit.open)
        return FilmStopFanState(stop: stop, anchorOpacity: anchorAlpha, mapVeilOpacity: veil, cards: cards, lead: lead, alone: first)
    }

    /// Where the lead photo stands by itself: over its place, or, at a landing that takes its time, large under the place's name.
    private static func alone(_ aspect: Double, showcase: Bool, anchor: (x: Double, y: Double),
                              screen: (width: Double, height: Double)) -> PhotoPair.Rect {
        if showcase {
            let room = FilmDepthStage.room(width: screen.width, height: screen.height), size = fittedBox(aspect: aspect, maxW: room.width, maxH: room.height)
            return PhotoPair.Rect(x: room.midX - size.w / 2, y: room.midY - size.h / 2, width: size.w, height: size.h)
        }
        let size = fittedBox(aspect: aspect, maxW: screen.width * 0.60, maxH: screen.height * 0.50)
        let x = min(max(anchor.x, size.w / 2 + 16), screen.width - size.w / 2 - 16)
        let y = min(max(anchor.y - 34 - size.h / 2, 92 + size.h / 2), screen.height * 0.48)
        return PhotoPair.Rect(x: x - size.w / 2, y: y - size.h / 2, width: size.w, height: size.h)
    }

    /// `card` on its way into the place, `share` of it: smaller, rounder and straight, as it is there (`stays`: it becomes the
    /// place's photo on the map; else it goes softly in the last bit, when it is hardly larger than that).
    private static func gather(_ card: FilmStopFanCard, into place: (x: Double, y: Double), share: Double, stays: Bool) -> FilmStopFanCard {
        guard share > 0 else { return card }
        let side = FilmStopFanCard.roundSide, left = 1 - share
        let w = side + (card.rect.width - side) * left, h = side + (card.rect.height - side) * left
        let x = place.x + (card.rect.midX - place.x) * left, y = place.y + (card.rect.midY - place.y) * left
        return FilmStopFanCard(index: card.index, rect: PhotoPair.Rect(x: x - w / 2, y: y - h / 2, width: w, height: h),
                               opacity: card.opacity * (stays ? 1 : FlightPace.smoothstep(left / 0.12)), scale: 1 + (card.scale - 1) * left,
                               rotationDegrees: card.rotationDegrees * left, round: max(card.round, share * share))
    }

    static func fittedBox(aspect: Double, maxW: Double, maxH: Double) -> (w: Double, h: Double) {
        let a = min(max(aspect, 0.45), 2.4)
        let w = min(maxW, maxH * a)
        return (w, w / a)
    }

    static func ensembleSlots(
        count: Int,
        screen: (width: Double, height: Double),
        aspects: [Double]
    ) -> [PhotoPair.Rect] {
        let w = screen.width, h = screen.height
        let specs: [(cx: Double, cy: Double, mw: Double, mh: Double)]
        switch count {
        case 1:
            specs = [(0.50, 0.40, 0.74, 0.54)]
        case 2:
            specs = [(0.38, 0.37, 0.62, 0.42), (0.65, 0.56, 0.56, 0.38)]
        case 3:
            specs = [(0.37, 0.35, 0.58, 0.39), (0.68, 0.32, 0.46, 0.32), (0.58, 0.58, 0.56, 0.34)]
        default:
            specs = [
                (0.35, 0.32, 0.54, 0.34), (0.69, 0.30, 0.44, 0.30),
                (0.36, 0.57, 0.46, 0.30), (0.67, 0.56, 0.50, 0.32),
            ]
        }
        return specs.enumerated().map { idx, sp in
            let asp = aspects.indices.contains(idx) ? aspects[idx] : 1.0
            let sz = fittedBox(aspect: asp, maxW: w * sp.mw, maxH: h * sp.mh)
            let mx = min(max(w * sp.cx, sz.w / 2 + 14), w - sz.w / 2 - 14)
            let my = min(max(h * sp.cy, sz.h / 2 + 86), h * 0.71 - sz.h / 2)
            return PhotoPair.Rect(x: mx - sz.w / 2, y: my - sz.h / 2, width: sz.w, height: sz.h)
        }
    }
}
