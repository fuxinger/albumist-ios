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
        /// Where the light falls on it: with the tip that runs ahead, later at the near bend. How far around, and how much a hand moves it there.
        var lamp: SIMD2<Double>
        var reach: Double
        var sways: Double
    }

    /// Where a photo is, in points of the screen, and how near: 0 far away, 1 on the stage.
    func seat(of act: Act, at time: Double) -> (place: SIMD4<Double>, near: Double) {
        let scene = act.scene, width = stage.width, isHung = scene.hangs > 0
        guard !scene.isFirst else { return (sinking(act, at: time).place(stage.place), 1) }
        // It comes quickly at first and lands softly, a little nearer with every step.
        let drawn = Self.drawn((time - scene.caught) / scene.comes), small = (isHung ? 0.47 : scene.kind == .quick ? 0.40 : 0.30) * width
        let wide = small * pow(width / small, drawn), grown = (wide - small) / (width - small), high = wide * stage.photo / width
        // Far away it lies at the other side than the thread comes from, beside the one before, which draws back.
        let turn = turn(before: act), from = turn.map { $0.spot.x < width / 2 ? 1.0 : -1 } ?? (act.lie.side == .right ? 1 : -1)
        let far = isHung ? SIMD2((0.5 + 0.235 * from) * width, 0.545 * stage.height) : SIMD2((0.5 + 0.17 * from) * width, 0.42 * stage.height)
        let stands = SIMD2(width / 2, stage.top + stage.photo / 2), middle = far + (stands - far) * grown
        return (sinking(act, at: time).place(SIMD4(middle.x - wide / 2, middle.y - high / 2, wide, high)), grown)
    }

    /// A point of the silk in a photo that is somewhere else than on the stage.
    func seated(_ point: SilkPoint, in place: SIMD4<Double>) -> SilkPoint {
        var made = point
        let size = place.z / stage.width
        (made.x, made.y) = (place.x + point.x * size, place.y + (point.y - stage.top) * size)
        (made.width, made.blur) = (point.width * (0.5 + 0.5 * size), point.blur * size)
        return made
    }

    func seated(_ points: [SilkPoint], in place: SIMD4<Double>) -> [SilkPoint] { points.map { seated($0, in: place) } }

    /// `inside`, `near`: how its thread lies when the photo stands; the page with the two years changes that.
    func fetched(_ act: Act, at time: Double, inside: [SilkPoint]? = nil, near: [SilkPoint]? = nil) -> Fetch {
        let scene = act.scene, inside = inside ?? act.lie.inside, near = near ?? act.lie.near, width = stage.width, isQuick = scene.kind == .quick
        let side = act.lie.side == .right ? 1.0 : -1, (place, grown) = seat(of: act, at: time), held = seated(inside, in: place)
        // Before it has it, and while it pulls, the silk is straight; it is let go while the photo still glides.
        let release = scene.caught + 0.40 * scene.comes, since = (time - release) * (isQuick ? 11 : 7.4), loose = Self.falls(since)
        var pull = SilkRun.Pull(began: (release, 0.4), time: isCalm ? nil : time)
        pull.ahead = pow(1 - min(max((time - scene.from) / max(scene.runs, 1e-6), 0), 1), 1.7)
        pull.wind = 0.2 + 0.8 * min(max(loose, 0), 1)
        pull.held = held.count - 1
        pull.tail = slid(act, at: time)
        let reach = (104 + 40 * pull.ahead) * width / 402
        if let loop = loop(into: act.number, at: time), loop.tight < 1 {
            // It is on its way to this photo, or both photos hang on it.
            let hung = hung(held, near: near, in: loop), run = SilkRun(hung.next), tip = hung.next.first?.spot ?? SIMD2(0, 0), lamp = lamp(loop)
            (pull.still, pull.wind, pull.beyond) = (1, 1 - 0.8 * loop.tight, hung.beyond * (1 - loop.tight))
            pull.rolled = Self.rolls(SilkRun(hung.old), loop.old.inside - 1, hung.seam, run, held.count - 1) * (1 - loop.tight)
            return Fetch(place: place, near: grown, loose: 1 - loop.tight, run: run, pull: pull, lamp: lamp + (tip - lamp) * loop.tight, reach: reach, sways: 0)
        }
        var points = Self.lying(held, inside, near)
        let tip = points.first ?? SilkPoint(x: 0, y: 0), foot = points.last ?? tip
        var line = SIMD2(foot.x - tip.x, foot.y - tip.y)
        if let turn = turn(before: act) {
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
        let runs = SIMD2(tip.x + line.x * pull.ahead, tip.y + line.y * pull.ahead)
        var fetch = Fetch(place: place, near: grown, loose: loose, run: SilkRun(points), pull: pull,
                          lamp: runs + (act.lamp - runs) * VoyageGlobe.smooth(loose, 0, 1), reach: reach, sways: grown)
        if let loop = loop(into: act.number + 1, at: time) { goesOver(&fetch.run, &fetch.pull, loop) }
        return fetch
    }

    /// The photo draws back, and its silk goes over into the loop to the next one; the light that falls on it too.
    func goesOver(_ run: inout SilkRun, _ pull: inout SilkRun.Pull, _ loop: Loop) {
        let next = loop.next, hung = hung(seated(next.lie.inside, in: seat(of: next, at: loop.time).place), near: next.lie.near, in: loop)
        run = SilkRun(hung.old)
        // Counted from where it was cut off.
        pull.beyond = hung.beyond - run.gone[run.gone.count - 1] + run.gone[hung.seam]
        pull.still = VoyageGlobe.smooth(loop.time, next.scene.from, next.scene.from + 0.2)
    }

    /// Where two pieces of silk meet their fibres go on into each other: so far the second one is rolled for that, in turns. `held`, `there`: where a
    /// photo holds each of them.
    private static func rolls(_ one: SilkRun, _ held: Int, _ seam: Int, _ next: SilkRun, _ there: Int) -> Double {
        // Seen from the other end everything is the other way round.
        let off = 0.5 - (one.turns[seam] - one.turns[min(held, seam)]) - ((next.turns.last ?? 0) - next.turns[min(there, next.turns.count - 1)])
        return off - off.rounded()
    }

    func goesOver(_ light: inout SilkLight, _ loop: Loop) {
        let share = VoyageGlobe.smooth(loop.time, loop.next.scene.from, loop.next.scene.from + 0.3)
        light.place += (lamp(loop) - light.place) * share
        light.reach += 40 * loop.ahead * share * stage.width / 402
    }

    /// How far the silk has slid out of a photo that goes.
    func slid(_ act: Act, at time: Double) -> Double {
        let scene = act.scene
        // The loop is pulled, and it comes out.
        if scene.isLooped { return VoyageGlobe.smooth(time, scene.gone - VoyageTaleScore.both - 0.2, scene.gone) * 1.05 }
        // Off the years' line it has slid by the time the next photo is pulled here: that thread set out from the line's end.
        if case .again = scene.kind { return pow(VoyageGlobe.smooth(time, scene.leaves - 0.12, scene.leaves + 0.58), 0.6) * 1.05 }
        return VoyageGlobe.smooth(time, scene.leaves - 0.12, scene.gone - 0.1) * 1.05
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
        if scene.hangs > 0 { return since < 0 ? 0 : 0.06 * exp(-since / 0.10) * sin(2 * .pi * since / 0.24) }
        return since < 0 ? 0.13 * (1 - 0.45 * (1 + since / max(scene.runs, 1e-6))) : 0.0715 * exp(-since / 0.10) * cos(2 * .pi * since / 0.24)
    }

    /// The photo on its way: small, soft, only its lights, a cloud without edges; then all of it.
    func shot(_ act: Act, _ fetch: Fetch, at time: Double) -> VoyagePicture.Shot {
        let scene = act.scene, gone = fades(scene, at: time), back = Self.back(scene, at: time)
        var there = VoyageGlobe.smooth(time, scene.caught - 0.06, scene.caught + 0.9 * scene.comes)
        // In the loop it hangs there for a moment already, half in the dark.
        if scene.hangs > 0 { there += (1 - there) * 0.32 * VoyageGlobe.smooth(time, scene.from + scene.runs - 0.28, scene.from + scene.runs + 0.35) }
        var made = VoyagePicture.Shot(photo: scene.photo.id, place: fetch.place, tone: act.tone)
        let far = pow(1 - fetch.near, 1.4), size = fetch.place.z / stage.width, loose = max(far, gone), unit = stage.width / 402
        made.light = 1.25 * there * (1 - gone)
        made.bright = (0.6 + 0.4 * there) * (1 - 0.5 * gone) * (1 - 0.15 * back)
        made.soft = 1.5 * (1 - there) + 1.6 * gone
        // The last dark at its sides goes as it arrives; one that hurries past has less time for that.
        let whole = scene.stands + min(0.45, 0.5 * (scene.leaves - scene.stands)), least = 96 * gone * unit
        let opens = VoyageGlobe.smooth(time, scene.caught + 0.55 * scene.comes, whole), sides = melting(fetch.place, opens: opens)
        let soft = SIMD4(max(sides.x, least), max(sides.y, 110 * (far * size + gone) * unit), max(sides.z, least), 104 * (far * size + gone) * unit)
        made.edges = pointwiseMax(stage.edges * size, soft)
        made.oval = max(min(1, 1.2 * far), Self.round(scene, opens, at: time))
        made.cloud = max(0.3, 0.7 * loose, 0.7 * made.oval)
        made.corners = 0.4 * fetch.near
        made.covers = VoyageGlobe.smooth(made.light, 0, 0.4)
        return made
    }

    /// How round its light is: a glow as it comes (`opens`, as in `melting`) and one again as soon as it leaves; only while it stands it fills the stage.
    static func round(_ scene: VoyageTaleScore.Scene, _ opens: Double, at time: Double) -> Double {
        max(1 - opens, scene.isLooped ? VoyageGlobe.smooth(back(scene, at: time), 0, 0.3)
            : VoyageGlobe.smooth(time, scene.leaves, scene.leaves + 0.35 * scene.goes))
    }

    /// Its light goes out only once it has drawn back a good way.
    func fades(_ scene: VoyageTaleScore.Scene, at time: Double) -> Double {
        guard !isCalm else { return scene.isGone(at: time) }
        return VoyageGlobe.smooth(time, scene.isLooped ? scene.gone - VoyageTaleScore.both - 0.12 : scene.leaves + 0.35 * scene.goes, scene.gone)
    }

    /// As long as one sees a side of a photo it melts into the dark, each by its own gap; what stands on the stage ends with the screen. `opens`: the
    /// last dark at its sides is there until the photo has arrived, and only then goes, like an eye that opens: so it never has an edge.
    /// Left, top, right.
    func melting(_ place: SIMD4<Double>, opens: Double) -> SIMD3<Double> {
        let dark = 64 * (1 - opens) * place.z / 402
        func soft(_ gap: Double) -> Double { min(3.4 * max(gap, 0) + dark, 0.24 * place.z) }
        return SIMD3(soft(place.x), soft(place.y), soft(stage.width - place.x - place.z))
    }

    /// The silk of a photo as it is there now.
    func thread(_ act: Act, _ fetch: Fetch, at time: Double, _ lens: VoyageLens = VoyageLens()) -> VoyagePicture.Thread {
        var way = fetch.run.drawn(fetch.pull).shimmering(beyond: fetch.pull.beyond)
        let size = fetch.place.z / stage.width
        // Pulled straight it lies over everything; only as it falls into its bow it slips behind what stands in front.
        if act.lie.isBehind { way = way.hidden(in: fetch.place, melts: VoyageStage.melts, by: VoyageGlobe.smooth(fetch.loose, 0.25, 0.85)) }
        var light = SilkLight(around: 0.62, lamp: 3.3, place: fetch.lamp + sway(since + time) * fetch.sways, reach: fetch.reach)
        if let loop = loop(into: act.number + 1, at: time) { goesOver(&light, loop) }
        let share = min(Double(act.inside) / Double(max(fetch.run.points.count, 1)), 1)
        return VoyagePicture.Thread(way: lens.place(way), light: lens.place(light),
                                    shadow: SilkShadow(beside: SIMD2(0.9, 2.8) * size, spread: 1.3, dark: 0.45 * VoyageGlobe.smooth(fetch.near, 0.4, 1),
                                                       part: 0...share),
                                    cover: act.lie.isBehind ? .init(photo: act.scene.photo.id, place: lens.place(fetch.place)) : nil,
                                    glow: glow(of: act, at: time))
    }
}
#endif
