import Foundation
import AlbumistCore

/// Fable's idea 1 „Lichtlinie über der Karte“ (FABLE-IDEEN.md, Phase 2, Schritt 4; Fuchs 2.12.2026, 22:30: „Licht
/// Strahl ist besser“, but „viel schärfer“): the trip film's line as a layer of its own over Apple's map
/// instead of a line the map paints on its ground (Build 58: 4 points with a 7-point edge, at times thicker or thinner,
/// in parts gone behind the hills). Every frame the app turns the way into screen points and draws it as vector lines:
/// the same width everywhere, sharp at the display's full resolution, never hidden.
///
/// It lies on Apple's ground through invisible markers along the way (`supports`): the map lifts each onto its ground,
/// as it does the stops' markers, and where it draws a marker against where its coordinate alone lands tells where the
/// ground is (its lift). A marker the map has only just added may stand at sea level for 0.15 to 1 s (`FilmAim`;
/// Fable: „Die Stützmarken müssen also vor dem Flug gesetzt sein, sonst zuckt die Linie“): the app keeps coarse anchor
/// markers mounted along every leg and mounts dense close-up markers in a sliding window ahead of the active flight, and
/// a lift counts once its marker stood `settle` on the map. Between and beyond the markers that count, lifts are drawn
/// out along the way (`lifted`).
///
/// The line (Schritt 4: „eine schmale, warmweiße Linie mit zartem Schein. Sie ist in jedem Bild gleich breit und nie
/// verdeckt“): a narrow core in warm white with a soft glow in the trip's warm tone, and a fine dark edge so it still
/// reads over pale fields. Its end is a point of light; where it reaches a stop, a ring of light opens. It stays on the
/// ground (Schritt 7: „die Linie bleibt am Boden“).
public enum FilmLight {
    // MARK: Markers along the way

    /// Markers lie this share of the camera's distance apart wherever the camera looks at them from near enough to see
    /// them (the camera lands 2 km from each stop, `TripFlight`: there 140 m) ...
    static let spacing = 0.07
    /// ... near enough: the point it looks at lies at most this share of its distance from them along the way (the
    /// bottom of the picture is about a quarter of the distance behind that point, its top a third ahead) ...
    static let reach = 0.5
    /// ... never closer than this (metres) ...
    static let smallest = 40.0
    /// ... nor farther apart than this share of the way.
    static let widest = 1.0 / 18

    /// The shares of a leg's way (`length` metres) at which the map holds an invisible marker, first and last included:
    /// as close together as the camera is low wherever it looks at that part of the way (`samples`: the share of the
    /// way it looks at, and its distance then), so that on the screen they always lie close together.
    public static func supports(length: Double, samples: [(look: Double, distance: Double)]) -> [Double] {
        guard length > 2 * smallest, !samples.isEmpty else { return [0, 1] }
        // The widest step each stretch of the way may have, in 2,000 stretches.
        let bins = 2_000
        var widestStep = Array(repeating: widest, count: bins)
        for sample in samples {
            let half = reach * sample.distance / length
            let low = max(Int(((sample.look - half) * Double(bins)).rounded(.down)), 0)
            let high = min(Int(((sample.look + half) * Double(bins)).rounded(.up)), bins - 1)
            guard low <= high else { continue }
            let step = max(spacing * sample.distance, smallest) / length
            for bin in low...high where step < widestStep[bin] { widestStep[bin] = step }
        }
        // The widest step from `share` that is no wider than any stretch it ends in: up to where a narrower stretch
        // begins, then on in that one's steps (looking a whole step ahead instead, a narrow stretch at a stop held every
        // step before it as narrow: over 3,000 km a leg had a thousand markers, 3.12.2026).
        func step(from share: Double) -> Double {
            var bin = min(max(Int(share * Double(bins)), 0), bins - 1)
            var step = widestStep[bin]
            while bin + 1 < bins {
                bin += 1
                let ahead = Double(bin) / Double(bins) - share
                if ahead >= step { break }
                if widestStep[bin] < step { step = max(widestStep[bin], ahead) }
            }
            return step
        }
        var shares = [0.0]
        var share = 0.0
        while shares.count < 1_000 {
            share += step(from: share)
            // No last step shorter than a third of the steps there.
            if share >= 1 - step(from: min(share, 1)) / 3 { break }
            shares.append(share)
        }
        shares.append(1)
        return shares
    }

    /// Coarse support indices along a leg (`shares`, sorted in `0 ... 1`) that stay mounted on the map from start to end
    /// (`FilmLightSupports`): both endpoints, every intermediate place (`viaShares`), and evenly spaced indices up to
    /// `maxAnchors` so overview paper placement and the finale light run stay terrain-lifted without mounting all dense
    /// landing markers at once.
    public static func anchorIndices(shares: [Double], viaShares: [Double] = [], maxAnchors: Int = 8) -> Set<Int> {
        guard !shares.isEmpty else { return [] }
        let target = max(maxAnchors, 2)
        guard shares.count > target else { return Set(shares.indices) }
        let last = shares.count - 1
        var kept: Set<Int> = [0, last]
        for via in viaShares {
            if let index = shares.indices.min(by: { abs(shares[$0] - via) < abs(shares[$1] - via) }),
               abs(shares[index] - via) <= 1e-4 {
                kept.insert(index)
            }
        }
        for step in 1..<(target - 1) {
            let index = (step * last + (target - 1) / 2) / (target - 1)
            kept.insert(index)
        }
        return kept
    }

    /// A point of the line this many screens off is a misreading (`FilmLightTrace.runs`).
    public static let wildScreens = 3.0
    /// The map's answer for a marker is read only within this many screens around the picture, and a lift larger than
    /// this share of the screen's height is a misreading (the Mac proof of 3.12.2026: once 200 million points).
    public static let readReach = 1.0
    public static let largestLift = 1.0

    /// A marker counts once it stood this long on the map: the map lifts its markers onto its ground within 0.15 to 1 s
    /// of drawing them (`FilmAim`, Mac proof 2.12.2026). Until then the lifts around it hold its place.
    public static let settle = 0.6
    /// A marker's lift follows its readings this fast (seconds): when the map lifts a marker late, the line glides up
    /// onto the ground instead of jumping.
    public static let liftSmoothing = 0.12

    /// Where the map draws its ground off a point's coordinate alone, in screen points.
    public struct Lift: Hashable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }

        public static let none = Lift(x: 0, y: 0)
    }

    /// Each point's lift from the ones `measured` (nil where the map has no settled marker): between two measured
    /// points, drawn out along the way (`shares`) between theirs; beyond the outermost measured one, its own; none at all
    /// without any measured.
    public static func lifted(_ measured: [Lift?], shares: [Double]) -> [Lift] {
        precondition(measured.count == shares.count)
        let known = measured.indices.filter { measured[$0] != nil }
        guard let first = known.first, let last = known.last else { return Array(repeating: .none, count: measured.count) }
        var lifts: [Lift] = []
        lifts.reserveCapacity(measured.count)
        var next = 0
        for index in measured.indices {
            if let lift = measured[index] {
                lifts.append(lift)
                continue
            }
            if index < first {
                lifts.append(measured[first] ?? .none)
                continue
            }
            if index > last {
                lifts.append(measured[last] ?? .none)
                continue
            }
            while next < known.count - 1, known[next + 1] < index { next += 1 }
            let low = known[next], high = known[next + 1]
            let a = measured[low] ?? .none, b = measured[high] ?? .none
            let span = shares[high] - shares[low]
            let f = span > 0 ? (shares[index] - shares[low]) / span : 0
            lifts.append(Lift(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
        }
        return lifts
    }

    /// The lift at `share` of the way, between the lifts of the markers around it (`lifted`).
    public static func lift(at share: Double, lifts: [Lift], shares: [Double]) -> Lift {
        guard let first = shares.first, let last = shares.last, lifts.count == shares.count, !lifts.isEmpty else { return .none }
        if share <= first { return lifts[0] }
        if share >= last { return lifts[lifts.count - 1] }
        var low = 0, high = shares.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if shares[middle] <= share { low = middle } else { high = middle }
        }
        let span = shares[high] - shares[low]
        let f = span > 0 ? (share - shares[low]) / span : 0
        return Lift(x: lifts[low].x + (lifts[high].x - lifts[low].x) * f, y: lifts[low].y + (lifts[high].y - lifts[low].y) * f)
    }

    // MARK: How it looks (points)

    /// The narrow core in warm white, the same width in every frame (Schritt 4: „schmale, warmweiße Linie“).
    public static let coreWidth = 2.0
    /// The soft glow in the trip's warm tone around it (Schritt 4: „mit zartem Schein“), its bands from the widest in:
    /// together about 45 % next to the core, fading to nothing 9 points out, as the light at the line's end does. No dark
    /// edge: the blind critique of 3.12.2026 found the earlier one (3.6 points of black at 35 % between two flat bands)
    /// made the line look like a rail with dark sides, not like light.
    public static let glowBands: [(width: Double, opacity: Double)] = [(18, 0.045), (13, 0.09), (9, 0.17), (5, 0.24)]
    /// The light running along the whole line at the end (Fable's idea 9, `FilmRun`): the bright stretch behind it glows
    /// this much stronger than the line, its core this wide (points), its older half at this share.
    public static let runGlow = 2.4
    public static let runCore = 3.0
    public static let runFaint = 0.45
    /// From the light run on the line keeps this far off the stops' photos (points).
    public static let photoClearance = 1.5

    /// The ring of light where the line's end reaches a stop (Schritt 4: „Bei der Landung trifft der Punkt den Ort,
    /// ein Lichtring geht auf“): it opens from the stop's dot and fades in `ringSeconds`.
    public static let ringSeconds = 0.9
    public static let ringFrom = 7.0
    public static let ringTo = 38.0

    /// The ring `age` seconds after the line reached the stop: its radius and how much it shows; nil before and after.
    public static func ring(age: Double) -> (radius: Double, opacity: Double)? {
        guard age >= 0, age < ringSeconds else { return nil }
        let x = age / ringSeconds
        let open = 1 - pow(1 - x, 3)
        return (ringFrom + (ringTo - ringFrom) * open, (1 - x) * (1 - x))
    }
}

/// One leg of the light line on the screen (`FilmLight`): its points with their shares of the way, in screen points
/// from the map's top left corner.
public struct FilmLightTrace: Hashable, Sendable {
    public struct Point: Hashable, Sendable {
        public var share: Double
        public var x: Double
        public var y: Double

        public init(share: Double, x: Double, y: Double) {
            self.share = share
            self.x = x
            self.y = y
        }
    }

    public var points: [Point]

    public init(_ points: [Point]) {
        self.points = points
    }

    /// The pieces that show on a map of `width` × `height` points: points nil (behind the camera, or where the map gives
    /// none) break the line, and a step with both ends farther than `margin` (a share of the height) outside is left
    /// out, so far-off points never reach the screen's layers. A point more than `wildScreens` screens off breaks the
    /// line too: markers lie close together on the screen, so such a point is a misreading, and a step to it would
    /// streak across the picture (the Mac proof of 3.12.2026 read a lift of 200 million points once).
    public static func runs(_ points: [Point?], width: Double, height: Double, margin: Double = 0.5) -> [FilmLightTrace] {
        let pad = height * margin, wild = FilmLight.wildScreens * max(width, height)
        func near(_ point: Point) -> Bool {
            point.x.isFinite && point.y.isFinite && point.x >= -pad && point.x <= width + pad && point.y >= -pad && point.y <= height + pad
        }
        func tame(_ point: Point) -> Bool {
            point.x.isFinite && point.y.isFinite && point.x >= -wild && point.x <= width + wild && point.y >= -wild && point.y <= height + wild
        }
        var runs: [FilmLightTrace] = []
        var current: [Point] = []
        func close() {
            if current.count >= 2 { runs.append(FilmLightTrace(current)) }
            current = []
        }
        for point in points {
            guard let point, tame(point) else {
                close()
                continue
            }
            if let last = current.last, near(last) || near(point) {
                current.append(point)
            } else {
                close()
                current = [point]
            }
        }
        close()
        return runs
    }

    /// Without its first `start` and its last `end` points of length on the screen: the line ends at a stop's marker,
    /// not under it. Nil when nothing is left.
    public func trimmed(start: Double, end: Double) -> FilmLightTrace? {
        var kept = points
        if start > 0 { kept = Self.cut(kept, length: start) }
        if end > 0 { kept = Array(Self.cut(Array(kept.reversed()), length: end).reversed()) }
        return kept.count >= 2 ? FilmLightTrace(kept) : nil
    }

    /// `points` without their first `length` points of length, the new first point on the cut.
    private static func cut(_ points: [Point], length: Double) -> [Point] {
        var left = length
        for index in points.indices.dropLast() {
            let a = points[index], b = points[index + 1]
            let step = hypot(b.x - a.x, b.y - a.y)
            if step > left {
                let f = left / step
                let cut = Point(share: a.share + (b.share - a.share) * f, x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
                return [cut] + points[(index + 1)...]
            }
            left -= step
        }
        return []
    }
}

extension TripFlight {
    /// Per leg, the shares of its way at which the map holds an invisible marker (`FilmLight.supports`): close together
    /// where the camera looks at it from low down, as at each stop, wider where it glides high over it. Worked out once
    /// from the whole film, every tenth of a second.
    public func lightSupports() -> [[Double]] {
        var samples: [[(look: Double, distance: Double)]] = Array(repeating: [], count: route.legs.count)
        // The big trip: a leg through places is looked at along its way, laid flat once (`FilmWayLook`), at every stretch
        // of it near enough: the way can pass the same view twice.
        let ways = route.legs.map { $0.vias.isEmpty ? nil : FilmWayLook($0) }
        for time in stride(from: start, through: duration, by: 0.1) {
            let camera = camera(at: time)
            for index in route.legs.indices {
                if let way = ways[index] {
                    for look in way.stretches(near: camera.center, within: FilmLight.reach * camera.distance) {
                        samples[index].append((look: look.share, distance: camera.distance))
                    }
                } else if let look = lookShare(index, camera: camera) {
                    samples[index].append((look: look, distance: camera.distance))
                }
            }
        }
        return route.legs.indices.map { index in
            let leg = route.legs[index]
            guard leg.vias.isEmpty else { return FilmLight.supports(through: leg, samples: samples[index]) }
            return FilmLight.supports(length: GeoMath.distance(leg.from, leg.to), samples: samples[index])
        }
    }

    /// The share of leg `index`'s way `camera` looks at: where its view's middle lies along the leg, nil when it looks at
    /// a point more than half its distance off the leg, or far beyond its ends. A leg through places (the big trip) along
    /// its way, where it passes nearest (`FilmWayLook`), not along the straight line between its ends.
    func lookShare(_ index: Int, camera: FilmCamera) -> Double? {
        let leg = route.legs[index]
        guard leg.vias.isEmpty else {
            let near = FilmWayLook(leg).stretches(near: camera.center, within: FilmLight.reach * camera.distance)
            return near.min { $0.off < $1.off }?.share
        }
        let projection = AzimuthalEquidistantProjection(center: leg.from)
        let end = projection.project(leg.to), here = projection.project(camera.center)
        let length2 = end.x * end.x + end.y * end.y
        guard length2 > 0 else { return nil }
        let along = (here.x * end.x + here.y * end.y) / length2
        let off = abs(here.x * end.y - here.y * end.x) / length2.squareRoot()
        let length = length2.squareRoot()
        guard off <= FilmLight.reach * camera.distance, along * length > -FilmLight.reach * camera.distance,
              (along - 1) * length < FilmLight.reach * camera.distance else { return nil }
        return min(max(along, 0), 1)
    }

    /// The stops leg `index` leads from and to (nil: home, when the film starts and ends there).
    public func legStops(_ index: Int) -> (from: Int?, to: Int?) {
        let offset = home == nil ? 0 : 1
        let from = index - offset, to = index + 1 - offset
        return (stops.indices.contains(from) ? from : nil, stops.indices.contains(to) ? to : nil)
    }

    /// How far leg `index`'s line had reached at `time` (the share of its way, as `FilmFrame.lineTips`).
    func lineTip(_ index: Int, at time: Double) -> Double {
        guard lines.indices.contains(index) else { return 0 }
        return lines[index].state(at: min(max(time, start), duration)).tip
    }

    /// Where and when a ring of light opens (`FilmLight.ring`): at each landing, where the line's end reaches the stop,
    /// and at the first stop also when the film opens on it, as the camera lands there (Fable's script, Fassung 1: „Die
    /// Kamera sinkt zum ersten Ort, Lichtring“; missing there until the blind critique of 3.12.2026). None in the calm
    /// film, where nothing flies.
    public var lightRings: [(stop: Int, time: Double)] {
        guard !calm else { return [] }
        return visits.indices.map { (stop: $0, time: visits[$0].arrival) }
    }
}
