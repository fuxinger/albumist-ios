#if ALBUMIST_OWNER
import Foundation

/// The end of the first opening (A299): the newest trip's photo is fetched like all others and grows until it is the start page.
extension VoyageFilm {
    /// It is fetched like the others. Then the silk is let go: its end slips back into the photo, the dark edges draw back, the photo grows over the
    /// whole screen, and the silk comes again out of the older trips and ends here: this is its free end.
    func arrives(_ act: Act, _ now: Now, _ made: inout VoyagePicture) {
        guard let newest else { return }
        let time = now.time - score.grows, page = SIMD4(0, 0, stage.width, stage.height)
        guard !isCalm else { return melts(act, newest, now, VoyageGlobe.smooth(time, 0, 1), &made) }
        let grown = score.grown(at: now.time), fetch = fetched(act, at: now.time), growth = newest.growth.grown(grown)
        let frame = stage.place + (page - stage.place) * grown
        made.shots.append(growing(shot(act, fetch, at: now.time), newest, in: grown > 0 ? frame : fetch.place, frame, grown))
        made.shade = newest.photo.shade
        made.shade?.much *= VoyageTaleScore.softer(time, 1.2, 3.0)

        let slips = VoyageTaleScore.softer(time, -0.35, 1.75)
        if slips < 1 {
            var loose = fetch
            loose.pull.tip = 1 - slips
            loose.pull.began = nil
            if slips > 0 { loose.pull.held = nil }
            let near = growth.scale / newest.growth.scale, lens = VoyageLens(scale: near, centre: SIMD2(0, 0), aside: SIMD2(
                growth.left - newest.growth.left * near, growth.top - newest.growth.top * near))
            var silk = thread(act, loose, at: now.time, lens)
            silk.cover?.part = newest.part(stage.place, 0)
            made.threads.append(silk)
            if let spark = tip(of: act, silk.way, at: now.time) { made.sparks.append(spark) }
        }
        guard time > Self.ends.at else { return }
        let silk = end(newest, growth, at: now.time, comes: (score.grows + Self.ends.at, Self.ends.takes))
        made.threads.append(silk)
        // With its tip comes a light; where the silk ends it flares up, and from there it is the page's (`VoyageBreath`).
        guard let tip = silk.way.points.last else { return }
        let arrives = time - Self.ends.at - Self.ends.takes, here = VoyageGlobe.smooth(arrives, -0.5, 0)
        var light = VoyageBreath.ember(at: tip.spot, VoyageBreath(page: 0, time: VoyageBreath.runs + arrives).flare, seen: here)
        light.strength = max(light.strength, 0.28 * VoyageGlobe.smooth(time, Self.ends.at, Self.ends.at + 0.2) * (1 - here))
        made.sparks.append(light)
    }

    /// When the page's own silk comes, after the photo began to grow, and how long that takes.
    private static let ends = (at: 1.5, takes: 2.6)

    /// The newest photo between the stage and the page. `frame`: what is seen of the page then.
    private func growing(_ shot: VoyagePicture.Shot, _ newest: Newest, in place: SIMD4<Double>, _ frame: SIMD4<Double>, _ grown: Double)
        -> VoyagePicture.Shot {
        var shown = shot
        (shown.place, shown.part) = (place, newest.part(frame, grown))
        shown.edges.w *= 1 + 0.5 * VoyageGlobe.smooth(grown, 0.1, 0.6)
        // As long as there is dark above and under it, it melts into it: no edge of it is ever seen.
        let above = place.y, under = stage.height - place.y - place.w
        if grown > 0 { (shown.edges.y, shown.edges.w) = (min(shown.edges.y, 3.4 * max(above, 0)), min(shown.edges.w, 3.4 * max(under, 0))) }
        shown.corners *= 1 - grown
        shown.whole = grown < 1 ? 0 : 1
        return shown
    }

    /// The thread as it lies on the start page; it comes in from the left, out of the older trips, and comes to rest: the last picture is the start
    /// page's first one.
    private func end(_ newest: Newest, _ growth: VoyageStage.Growth, at time: Double, comes: (at: Double, takes: Double)) -> VoyagePicture.Thread {
        let rest = newest.rest, run = SilkRun(rest.points.map(growth.place), isSpun: true)
        let from = run.share[max((run.points.firstIndex { $0.x > 0 } ?? 0) - 1, 0)], left = max(1 - from, 0.1)
        let tip = from + (1 - from) * VoyageTaleScore.softer(time, comes.at, comes.at + comes.takes)
        // When its tip passed a place, for the swing behind it.
        var pull = isCalm ? SilkRun.Pull() : SilkRun.Pull(tip: tip, began: (comes.at - comes.takes * from / left, comes.takes / left), time: time)
        pull.wind = 1 - VoyageGlobe.smooth(time, score.arrives - 1.1, score.arrives - 0.05)
        var light = rest.light, shadow = VoyageRow.shadow()
        let spot = growth.place(SilkPoint(x: light.place.x, y: light.place.y))
        (light.place, light.reach, shadow.beside) = (spot.spot, light.reach * growth.scale, shadow.beside * growth.scale)
        return .init(way: run.drawn(pull), light: light, shadow: shadow,
                     cover: rest.isBehind ? .init(photo: newest.photo.name, place: growth.place(newest.picture)) : nil)
    }

    /// With Reduce Motion nothing grows: the photo on the stage melts into the page.
    private func melts(_ act: Act, _ newest: Newest, _ now: Now, _ share: Double, _ made: inout VoyagePicture) {
        let page = SIMD4(0, 0, stage.width, stage.height)
        var small = growing(calmShot(act, at: now.time), newest, in: stage.place, stage.place, 0), large = growing(small, newest, in: page, page, 1)
        (small.solid, large.solid) = (small.solid * (1 - VoyageGlobe.smooth(share, 0.6, 1)), share)
        made.shots = share < 1 ? [small, large] : [large]
        made.shade = newest.photo.shade
        made.shade?.much *= share
        var silk = calmThread(act, at: now.time), last = end(newest, newest.growth.grown(1), at: now.time, comes: (0, 1))
        silk.cover?.part = newest.part(stage.place, 0)
        (silk.way, last.way) = (silk.way.veiled(1 - share), last.way.veiled(share))
        made.threads = share < 1 ? [silk, last] : [last]
        if let end = last.way.points.last { made.sparks = [VoyageBreath.ember(at: end.spot, seen: share)] }
    }
}
#endif
