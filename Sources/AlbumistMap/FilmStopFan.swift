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

    public init(index: Int, rect: PhotoPair.Rect, opacity: Double, scale: Double, rotationDegrees: Double) {
        self.index = index
        self.rect = rect
        self.opacity = opacity
        self.scale = scale
        self.rotationDegrees = rotationDegrees
    }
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

    public init(stop: Int, anchorOpacity: Double, mapVeilOpacity: Double, cards: [FilmStopFanCard]) {
        self.stop = stop
        self.anchorOpacity = anchorOpacity
        self.mapVeilOpacity = mapVeilOpacity
        self.cards = cards
    }
}

public enum FilmStopFanLayout {
    public static let stageOneSeconds = 1.35
    public static let fanSpreadSeconds = 0.48
    public static let trioStagger = 0.42
    public static let routeClearancePoints = 24.0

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
    public static func evaluateStop(
        stop: Int,
        time: Double,
        visit: TripFlight.Visit,
        photoGrowth: Double = 1.0,
        availableCount: Int,
        showcase3D: Bool = false,
        aspects: [Double],
        anchor: (x: Double, y: Double),
        screen: (width: Double, height: Double)
    ) -> FilmStopFanState? {
        let qualifies = availableCount >= 2 || (availableCount == 1 && showcase3D)
        guard visit.pass == nil, qualifies else { return nil }
        let count = min(availableCount, 4)
        let w = max(screen.width, 1), h = max(screen.height, 1)
        let timeAppear = FlightPace.smootherstep((time - visit.open) / max(visit.standing - visit.open, 0.25))
        let timeShrink = time >= visit.shrink
            ? 1.0 - FlightPace.smoothstep((time - visit.shrink) / max(visit.closed - visit.shrink, 0.25))
            : 1.0
        let alive = min(max(max(timeAppear * timeShrink, min(max(photoGrowth, 0), 1) * 0.15), 0), 1)
        guard alive > 0.001 else { return nil }

        let fanStart = visit.open + stageOneSeconds
        let fanShare = FlightPace.smootherstep((time - fanStart) / fanSpreadSeconds)
        let anchorAlpha = alive * (count == 1 ? (1.0 - 0.25 * fanShare) : (1.0 - 0.45 * fanShare))
        let veil = alive * (showcase3D ? (0.08 + 0.14 * fanShare) : (0.14 + 0.22 * fanShare))

        let stage1Size = fittedBox(aspect: aspects.first ?? 1.0, maxW: w * 0.60, maxH: h * 0.50)
        let stage1MidX = min(max(anchor.x, stage1Size.w / 2 + 16), w - stage1Size.w / 2 - 16)
        let stage1MidY = min(max(anchor.y - 34 - stage1Size.h / 2, 92 + stage1Size.h / 2), h * 0.48)

        let slots = ensembleSlots(count: count, screen: (w, h), aspects: aspects)
        var cards: [FilmStopFanCard] = []
        for idx in 0..<count {
            let target = slots[idx]
            if idx == 0 {
                let mx = stage1MidX + (target.midX - stage1MidX) * fanShare
                let my = stage1MidY + (target.midY - stage1MidY) * fanShare
                let cw = stage1Size.w + (target.width - stage1Size.w) * fanShare
                let ch = stage1Size.h + (target.height - stage1Size.h) * fanShare
                let growW = 34.0 + (cw - 34.0) * alive
                let growH = 34.0 + (ch - 34.0) * alive
                let gx = anchor.x * (1 - alive) + mx * alive
                let gy = anchor.y * (1 - alive) + my * alive
                let breath = 1.0 + 0.032 * FlightPace.smoothstep((time - visit.open) / max(visit.shrink - visit.open, 1))
                let tilt = count == 1 ? 0.0 : -1.6 * fanShare
                cards.append(FilmStopFanCard(
                    index: 0,
                    rect: PhotoPair.Rect(x: gx - growW / 2, y: gy - growH / 2, width: growW, height: growH),
                    opacity: alive,
                    scale: breath,
                    rotationDegrees: tilt
                ))
            } else {
                let stagger = Double(idx - 1) * 0.16
                let localFan = FlightPace.smootherstep((time - (fanStart + stagger)) / fanSpreadSeconds)
                let cardAlpha = localFan * timeShrink
                guard cardAlpha > 0.005 else { continue }
                let startX = stage1MidX + (idx.isMultiple(of: 2) ? -18.0 : 18.0)
                let mx = startX + (target.midX - startX) * localFan
                let my = (stage1MidY + 14.0) + (target.midY - (stage1MidY + 14.0)) * localFan
                let cw = target.width * (0.84 + 0.16 * localFan)
                let ch = target.height * (0.84 + 0.16 * localFan)
                let angle = (idx.isMultiple(of: 2) ? -2.2 : 2.4) * localFan
                cards.append(FilmStopFanCard(
                    index: idx,
                    rect: PhotoPair.Rect(x: mx - cw / 2, y: my - ch / 2, width: cw, height: ch),
                    opacity: cardAlpha,
                    scale: 1.0 + 0.025 * localFan,
                    rotationDegrees: angle
                ))
            }
        }
        return FilmStopFanState(stop: stop, anchorOpacity: anchorAlpha, mapVeilOpacity: veil, cards: cards)
    }

    private static func fittedBox(aspect: Double, maxW: Double, maxH: Double) -> (w: Double, h: Double) {
        let a = min(max(aspect, 0.45), 2.4)
        let w = min(maxW, maxH * a)
        return (w, w / a)
    }

    private static func ensembleSlots(
        count: Int,
        screen: (w: Double, h: Double),
        aspects: [Double]
    ) -> [PhotoPair.Rect] {
        let w = screen.w, h = screen.h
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
