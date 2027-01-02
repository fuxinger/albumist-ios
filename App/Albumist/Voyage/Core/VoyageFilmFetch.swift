#if ALBUMIST_OWNER
import Foundation

/// No photo is simply there: „Die Fotos sollen auch nicht einfach da sein sondern vom Faden geholt werden“ (Fuchs, 1 January 2027). Silk runs ahead
/// into the dark and has one there: first its lights glimmer. It is pulled straight, and the photo comes along it to the person; then the silk falls
/// loose into its bow around the words.
extension VoyageFilm {
    /// How a photo hangs on its thread at a moment.
    struct Fetch: Sendable {
        /// Where the photo is, in points of the screen, and how near: 0 far away, 1 on the stage.
        var place: SIMD4<Double>
        var near: Double
        /// 0: the silk is straight, 1: it lies in its bow.
        var loose: Double
        var run: SilkRun
        var pull: SilkRun.Pull
        /// Where the light falls on it: with the tip that runs ahead, later at the near bend.
        var lamp: SIMD2<Double>
    }

    /// `inside`, `near`: how its thread lies when the photo stands; the page with the two years changes that.
    func fetched(_ act: Act, at time: Double, inside: [SilkPoint]? = nil, near: [SilkPoint]? = nil) -> Fetch {
        let scene = act.scene, inside = inside ?? act.lie.inside, near = near ?? act.lie.near, width = stage.width
        let side = act.lie.side == .right ? 1.0 : -1, isQuick = scene.kind == .quick
        // It comes quickly at first and lands softly, a little nearer with every step.
        let drawn = Self.drawn((time - scene.caught) / scene.comes), small = (isQuick ? 0.44 : 0.32) * width
        let wide = small * pow(width / small, drawn), grown = (wide - small) / (width - small), high = wide * stage.photo / width
        // Far away it lies at the other side than the thread comes from, beside the one before, which draws back.
        let turn = turn(before: act), from = turn.map { $0.spot.x < width / 2 ? 1.0 : -1 } ?? side
        let far = SIMD2(0.5 * width + 0.17 * width * from, 0.4 * stage.height), stands = SIMD2(width / 2, stage.top + stage.photo / 2)
        let middle = far + (stands - far) * grown, place = sinking(act, at: time).place(SIMD4(middle.x - wide / 2, middle.y - high / 2, wide, high))
        let size = place.z / width

        // Before it has it, and while it pulls, the silk is straight; it is let go while the photo still glides.
        let release = scene.caught + 0.40 * scene.comes, since = (time - release) * (isQuick ? 11 : 7.4), loose = Self.falls(since)
        func placed(_ point: SilkPoint) -> SilkPoint {
            var made = point
            (made.x, made.y) = (place.x + point.x * size, place.y + (point.y - stage.top) * size)
            (made.width, made.blur) = (point.width * (0.5 + 0.5 * size), point.blur * size)
            return made
        }
        let held = inside.map(placed), edge = held.last ?? SilkPoint(x: 0, y: 0), was = inside.last ?? edge, last = Double(max(near.count - 1, 1))
        var points = held + near.enumerated().dropFirst().map { index, point in
            var made = point
            // All of it right where it leaves the photo, so it has no corner there.
            let along = Double(index) / last, hangs = pow(1 - along, 3) * (1 + 3 * along)
            made.x += (edge.x - was.x) * hangs
            made.y += (edge.y - was.y) * hangs
            return made
        }
        let tip = points.first ?? edge, foot = points.last ?? edge
        var line = SIMD2(foot.x - tip.x, foot.y - tip.y)
        if let turn {
            // It comes from where it left the photo before, and swings over to its own side, under the screen, as it falls.
            let over = min(Self.falls(since), 1), away = turn.spot - SIMD2(foot.x, foot.y)
            if turn.isLine {
                // From the end of the years' line beside the screen: down there first, and only then under it.
                line += SIMD2(away.x * (1 - pow(over, 2.6)), away.y * pow(1 - over, 2))
            } else {
                line += SIMD2(away.x, max(away.y, 0)) * (1 - over) + SIMD2(0, 50 * sin(.pi * over) * min(abs(away.x) / width, 1))
            }
        }
        if since < 12, points.count == act.run.share.count {
            let across = SIMD2(-line.y, line.x) / max(hypot(line.x, line.y), 1e-6) * side * (isCalm ? 0 : waves(scene, at: time) * width)
            // It gives way as a whole first, in one wide curve; then each finer bend runs into it, until it lies in its bow.
            let falls = (0..<SilkBends.count).map { Self.falls(since * (1 + 0.05 * Double($0)) - 0.24 * Double($0)) }
            points = SilkBends(points, act.run.share).drawn(falls, line: line) { across * sin(2 * .pi * (0.94 * $0 + 0.03)) * (0.35 + $0) * (1 - falls[0]) }
        }
        let run = SilkRun(points)
        var pull = SilkRun.Pull(began: (release, 0.4), time: isCalm ? nil : time)
        pull.ahead = pow(1 - min(max((time - scene.from) / max(scene.runs, 1e-6), 0), 1), 1.7)
        pull.wind = 0.2 + 0.8 * min(max(loose, 0), 1)
        pull.held = held.count - 1
        pull.tail = VoyageGlobe.smooth(time, scene.leaves - 0.12, scene.gone - 0.1) * 1.05
        // Off the years' line it has slid by the time the next photo is pulled here: that thread set out from the line's end.
        if case .again = scene.kind { pull.tail = pow(VoyageGlobe.smooth(time, scene.leaves - 0.12, scene.leaves + 0.58), 0.6) * 1.05 }
        let runs = SIMD2(tip.x + line.x * pull.ahead, tip.y + line.y * pull.ahead)
        return Fetch(place: place, near: grown, loose: loose, run: run, pull: pull, lamp: runs + (act.lamp - runs) * VoyageGlobe.smooth(loose, 0, 1))
    }

    /// The way of something that is pulled: 0 at the start, 1 when it stands, fast in between and soft at its end.
    static func drawn(_ share: Double) -> Double {
        let share = min(max(share, 0), 1), way = (1 - (1 + 6 * share) * exp(-6 * share)) / 0.98265
        return way + (1 - way) * VoyageGlobe.smooth(share, 0.6, 1)
    }

    /// Silk that is let go falls into its place, a little too far, and back. `time`: in its own measure.
    static func falls(_ time: Double) -> Double {
        guard time > 0 else { return 0 }
        return 1 - exp(-0.72 * time) * (cos(0.694 * time) + 1.0375 * sin(0.694 * time))
    }

    /// While it runs ahead the silk flies out in a wave; as it catches hold it is pulled straight and trembles once. In shares of the width.
    private func waves(_ scene: VoyageTaleScore.Scene, at time: Double) -> Double {
        let since = time - scene.caught
        return since < 0 ? 0.13 * (1 - 0.45 * (1 + since / max(scene.runs, 1e-6))) : 0.0715 * exp(-since / 0.10) * cos(2 * .pi * since / 0.24)
    }

    /// The photo on its way: small, soft, only its lights, a cloud without edges; then all of it.
    func shot(_ act: Act, _ fetch: Fetch, at time: Double) -> VoyagePicture.Shot {
        let scene = act.scene, there = VoyageGlobe.smooth(time, scene.caught - 0.06, scene.caught + 0.9 * scene.comes), gone = fades(scene, at: time)
        var made = VoyagePicture.Shot(photo: scene.photo.id, place: fetch.place, tone: act.tone)
        let far = pow(1 - fetch.near, 1.4), size = fetch.place.z / stage.width, loose = max(far, gone), unit = stage.width / 402
        made.light = 1.25 * there * (1 - gone)
        made.bright = (0.6 + 0.4 * there) * (1 - 0.5 * gone)
        made.soft = 1.5 * (1 - there) + 1.6 * gone
        let sides = melting(fetch.place), least = 96 * gone * unit
        let soft = SIMD4(max(sides.left, least), 110 * (far * size + gone) * unit, max(sides.right, least), 104 * (far * size + gone) * unit)
        made.edges = pointwiseMax(stage.edges * size, soft)
        (made.oval, made.cloud) = (min(1, 1.2 * far + 0.75 * gone), max(0.3, 0.7 * loose))
        made.corners = 0.4 * fetch.near
        made.covers = VoyageGlobe.smooth(made.light, 0, 0.4)
        return made
    }

    /// Its light goes out only once it has drawn back a good way.
    func fades(_ scene: VoyageTaleScore.Scene, at time: Double) -> Double {
        isCalm ? scene.isGone(at: time) : VoyageGlobe.smooth(time, scene.leaves + 0.35 * scene.goes, scene.gone)
    }

    /// As long as one sees a side of a photo it melts into the dark, each by its own gap; what stands on the stage ends with the screen.
    func melting(_ place: SIMD4<Double>) -> (left: Double, right: Double) {
        func soft(_ gap: Double) -> Double { min(3.4 * max(gap, 0), 0.24 * place.z) }
        return (soft(place.x), soft(stage.width - place.x - place.z))
    }

    /// The silk of a photo as it is there now.
    func thread(_ act: Act, _ fetch: Fetch, at time: Double, _ lens: VoyageLens = VoyageLens()) -> VoyagePicture.Thread {
        var way = fetch.run.drawn(fetch.pull).shimmering()
        let size = fetch.place.z / stage.width
        // Pulled straight it lies over everything; only as it falls into its bow it slips behind what stands in front.
        if act.lie.isBehind { way = way.hidden(in: fetch.place, melts: VoyageStage.melts, by: VoyageGlobe.smooth(fetch.loose, 0.25, 0.85)) }
        let light = SilkLight(around: 0.62, lamp: 3.3, place: fetch.lamp + sway(since + time) * fetch.near,
                              reach: (104 + 40 * fetch.pull.ahead) * stage.width / 402)
        let share = min(Double(act.inside) / Double(max(fetch.run.points.count, 1)), 1)
        return VoyagePicture.Thread(way: lens.place(way), light: lens.place(light),
                                    shadow: SilkShadow(beside: SIMD2(0.9, 2.8) * size, spread: 1.3, dark: 0.45 * VoyageGlobe.smooth(fetch.near, 0.4, 1),
                                                       part: 0...share),
                                    cover: act.lie.isBehind ? .init(photo: act.scene.photo.id, place: lens.place(fetch.place)) : nil)
    }
}
#endif
