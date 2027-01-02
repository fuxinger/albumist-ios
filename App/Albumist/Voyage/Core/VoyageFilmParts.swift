#if ALBUMIST_OWNER
import Foundation

private typealias Score = VoyageTaleScore

/// The parts of the first opening in which the silk does something of its own (A299): it rises and ends a sentence, it pulls up the first photo, it
/// becomes the line between two years, and it comes to rest in the newest trip. Places are the draft's, on its screen of 402 by 874 points.
extension VoyageFilm {
    /// Seconds of part I: until the silk is the full stop, until the words have come, and as long as they stand at least.
    static let words = 11.0

    private func at(_ x: Double, _ y: Double, _ width: Double, _ blur: Double = 0, light: Double = 1) -> SilkPoint {
        let share = stage.width / 402
        return SilkPoint(x: x * share, y: y / 874 * stage.height, width: width * share, blur: blur * share, light: light)
    }

    // MARK: Part I: in the dark

    /// Silk rises out of the dark, very near; then it is the full stop.
    private var rising: [SilkPoint] {
        [at(-60, 930, 56, 16, light: 0.5), at(20, 842, 46, 8.5, light: 0.8), at(110, 742, 33, 2.6), at(208, 640, 23, 0.4, light: 1.05), at(262, 548, 16.5),
         at(256, 456, 12, light: 0.95), at(204, 388, 8.6, light: 0.95), at(172, 318, 6, light: 0.95), at(198, 250, 4.2, 0.1, light: 0.9),
         at(240, 206, 3, 0.3, light: 0.8)]
    }

    /// From the person in one wide swing around the second sentence to where the first one ends: it lands there in a bow, never straight („nicht so ganz
    /// gerade auf dem Punkt landen“, Fuchs, 2 January 2027). `words`: from where to where that second sentence goes.
    private func resting(at stop: SIMD2<Double>, around words: ClosedRange<Double>?) -> [SilkPoint] {
        let share = stage.width / 402, high = stage.height / 874, words = words ?? 420 * high...522 * high
        let under = words.upperBound + 37 * share, over = words.lowerBound - 50 * share, middle = (words.lowerBound + words.upperBound) / 2
        func on(_ x: Double, _ y: Double, _ width: Double, _ blur: Double = 0, _ light: Double = 1) -> SilkPoint {
            SilkPoint(x: x * share, y: y, width: width * share, blur: blur * share, light: light)
        }
        // The last quarter of an oval, and a little more: so it comes into the full stop as a comma's tail does.
        let turns = min(240, stop.x / share - 96), low = over + 4 * high, round = 100 * Double.pi / 180
        let wide = (stop.x - turns * share) / sin(round), deep = (low - stop.y - 1) / (1 - cos(round))
        let last = [0.28, 0.52, 0.72, 0.87, 1].map { part -> SilkPoint in
            SilkPoint(x: turns * share + wide * sin(round * part), y: low - deep * (1 - cos(round * part)), width: (4.2 - 1.5 * part) * share,
                      light: 1.05 + 0.2 * part)
        }
        return [on(-74, under + 430 * high, 52, 16, 0.5), on(26, under + 330 * high, 40, 8, 0.75), on(138, under + 248 * high, 29, 2.8, 0.9),
                on(250, under + 182 * high, 20.5, 0.5), on(334, under + 116 * high, 15), on(370, under + 58 * high, 12.3), on(343, under + 10 * high, 10.6),
                on(270, under - 5 * high, 9.4), on(160, under + 2 * high, 8.2), on(52, under - 22 * high, 7), on(14, middle + 4 * high, 6),
                on(46, over + 22 * high, 5.3), on(min(138, turns - 60), over, 4.7), on(turns, over + 4 * high, 4.2)] + last
    }

    /// The moments before the first photo. `time`: since the page is there.
    func dark(_ now: Now) -> VoyagePicture {
        let time = now.time, bent = isCalm ? 1 : Score.softer(time, 4.2, 6.7), share = stage.width / 402
        func between(_ one: Double, _ other: Double) -> Double { one + (other - one) * bent }
        let knots = zip(Self.evenly(rising, 80), Self.evenly(resting(at: now.stop, around: now.second), 80)).map { $0.mixed(with: $1, bent) }
        var pull = SilkRun.Pull.growing(from: 0.5, takes: 4.1, at: time)
        pull.wind = 1 + 0.8 * sin(.pi * bent)
        if isCalm { pull = SilkRun.Pull() }
        let way = SilkRun(through: knots).drawn(pull).tapered(over: between(70, 9) * share, to: between(0.06, 0.8)).shimmering()
        let place = SIMD2(between(246, 385) * share, between(566, 540) / 874 * stage.height) + sway(time)
        let light = SilkLight(around: between(0.085, 0.16), lamp: between(1.55, 1.25), place: place, reach: between(138, 118) * share)
        var made = VoyagePicture()
        made.threads = [.init(way: isCalm ? way.veiled(VoyageGlobe.smooth(time, 0.5, 2)) : way, light: light, glow: glow(ofWords: time))]
        let curl = isCalm ? VoyageGlobe.smooth(time, 1.5, 2.5) : VoyageGlobe.smooth(time, 6.45, 6.95)
        if curl > 0.01 { made.threads.append(fullStop(at: now.stop, curl)) }
        if let spark = touched(at: now.stop, time: time) { made.sparks.append(spark) }
        return made
    }

    /// The silk's last bit, curled up: the full stop.
    private func fullStop(at stop: SIMD2<Double>, _ solid: Double) -> VoyagePicture.Thread {
        let knots = (0...26).map { number -> SilkPoint in
            let share = Double(number) / 26, turn = -0.15 + share * 4.2 * .pi, out = 2.05 * (1 - 0.82 * share)
            return SilkPoint(x: stop.x + cos(turn) * out, y: stop.y - sin(turn) * out, width: 2.7 - 0.5 * share, light: 1.25)
        }
        let way = SilkWay(through: knots, pieces: Array(repeating: 3, count: 26)).spun().veiled(solid)
        return .init(way: way, light: SilkLight(around: 0.62, lamp: 1.1, place: SIMD2(stop.x - 1, stop.y - 2), reach: 5))
    }

    /// The same way with so many knots at equal distances.
    static func evenly(_ knots: [SilkPoint], _ count: Int) -> [SilkPoint] {
        spread(SilkWay(through: knots).points, at: (0..<count).map { Double($0) / Double(count - 1) })
    }

    /// Where it goes as it leaves the photo.
    static func heading(_ inside: [SilkPoint]) -> SIMD2<Double> {
        guard let edge = inside.last, let before = inside.dropLast(9).last else { return SIMD2(0, 1) }
        return SIMD2(edge.x - before.x, edge.y - before.y) / max(hypot(edge.x - before.x, edge.y - before.y), 1e-6)
    }

    /// Points that lie in the photo already, and on from there through knots, without a corner.
    static func joined(_ inside: [SilkPoint], _ knots: [SilkPoint]) -> (points: [SilkPoint], knots: [Int]) {
        guard inside.count > 24, let edge = inside.last else { return (SilkWay(through: inside + knots).points, []) }
        let ways = [inside[inside.count - 19], inside[inside.count - 10], edge] + knots, pieces = SilkWay.pieces(through: ways)
        let all = SilkWay(through: ways, pieces: pieces).points
        var at = inside.count - 1, places: [Int] = []
        for count in pieces.dropFirst(2) {
            at += count
            places.append(at)
        }
        return (SilkWay.rounded(inside + all.dropFirst(pieces[0] + pieces[1] + 1), at: inside.count - 1, over: 96), places)
    }

    /// Under the first photo a few knots lie far apart, in the silk of the words many close together: where they meet it goes round too, within `reach`.
    private static func laid(_ inside: [SilkPoint], _ knots: [SilkPoint], round reach: Double) -> (points: [SilkPoint], knots: [Int]) {
        let (points, places) = joined(inside, knots)
        return (places.count > Self.knots ? SilkWay.rounded(points, at: places[5], over: reach) : points, places)
    }

    // MARK: Part II: the first photo

    /// The silk lets go of the sentence and pulls: something hangs on it, far away in the dark. It comes nearer until it stands on the stage.
    func isPulledUp(_ act: Act, _ now: Now, _ made: inout VoyagePicture) {
        let time = now.time - act.scene.from, share = stage.width / 402, gone = fades(act.scene, at: now.time), opens = VoyageGlobe.smooth(time, 4.3, 6.2)
        let bent = Score.softer(time, 0, 2.1), near = Score.softer(time, 2.3, 6.1), lit = VoyageGlobe.smooth(time, 1.9, 3.4)
        // It comes a little too near and sinks back, so its sides leave the screen while it is still quick: else one sees a box around it for a while.
        let comes = Score.softer(time, 2.3, 5.6), over = 1.02 - 0.02 * Score.softer(time, 4.9, 6.1), small = 0.42 * stage.width
        let wide = small * pow(over * stage.width / small, comes), grown = (wide - small) / (stage.width - small)
        let place = sinking(act, at: now.time).place(SIMD4(
            stage.width / 2 - wide / 2, 182 / 874 * stage.height + (stage.top - 182 / 874 * stage.height) * grown, wide, wide * stage.photo / stage.width))
        made.shots.append(farShot(act, place, .init(grown: min(grown, 1), lit: lit, back: Self.back(act.scene, at: now.time), gone: gone, opens: opens,
                                              round: Self.round(act.scene, opens, at: now.time))))

        // From the photo down in a wide bow and up again to where the sentence ended; then from its side to the person, as it will stay.
        let size = SIMD2(place.z / stage.width, place.z / stage.width), dim = 0.26 + 0.04 * grown
        // While it pulls, the silk is tight in the photo too; it falls into its bow as the photo arrives.
        let tight = 0.86 * VoyageGlobe.smooth(time, 1.9, 3.3) * (1 - Score.softer(time, 4.0, 5.5)), bow = SilkBends(act.lie.inside).taut(tight)
        let whole = bow.enumerated().map { index, point -> SilkPoint in
            var made = point, far = Double(index) / Double(max(bow.count - 1, 1))
            (made.x, made.y) = (place.x + point.x * size.x, place.y + (point.y - stage.top) * size.y)
            (made.width, made.blur) = (point.width * size.x, point.blur * size.x)
            far = 0.30 + 0.16 * far
            made.light *= far + (1 - far) * VoyageGlobe.smooth(grown, 0, 0.9)
            return made
        }
        // Where its bow lies across, it turns down in a round that begins in the photo.
        let turns = Int(44 * min(max(1 - Self.heading(whole).y, 0), 1) * (1 - VoyageGlobe.smooth(near, 0.9, 1))), inside = Array(whole.dropLast(turns))
        let edge = inside.last ?? SilkPoint(x: 0, y: 0), heading = Self.heading(inside) * (1 - 0.6 * Double(turns) / 44)
        let hang = hanging(from: edge, heading: heading, now, bent, dim: dim), count = Double(hang.count)
        let ends = Self.evenly(act.lie.near, hang.count + 1).dropFirst()
        // It stays with the person as the photo draws back.
        let was = act.lie.inside.last ?? edge, back = near < 1 ? SIMD2(0, 0) : edge.spot - was.spot
        let knots = near > 0 ? Self.slack(zip(hang, ends).enumerated().map { index, pair -> SilkPoint in
            var knot = pair.0.mixed(with: pair.1, near)
            let along = Double(index + 1) / count, hangs = pow(1 - along, 3) * (1 + 3 * along)
            (knot.x, knot.y) = (knot.x + back.x * hangs, knot.y + back.y * hangs)
            // On its way it hangs through, as silk does.
            knot.y += 84 * share * sin(.pi * min(max((near - 0.03) / 0.93, 0), 1)) * VoyageGlobe.smooth(along, 0.1, 0.33)
            return knot
        }, from: edge, min(1, 2.4 * sin(.pi * near))) : hang
        let (points, places) = Self.laid(inside, knots, round: 175 * share)
        var run = SilkRun(points), pull = SilkRun.Pull(time: since + now.time, wind: 1 + 0.5 * sin(.pi * bent))
        (pull.tip, pull.tail) = (near > 0 ? tip(of: run, places, near) : 1, slid(act, at: now.time))
        let loop = loop(into: act.number + 1, at: now.time)
        if let loop { goesOver(&run, &pull, loop) }
        var way = run.drawn(pull)
        if near < 0.02 { way = way.tapered(over: 9 + 17 * bent, to: 0.8 - 0.74 * bent) }
        way = entering(way, run, time: time, foot: places.count > 5 ? places[5] : 0).shimmering(beyond: pull.beyond)
        if act.lie.isBehind { way = way.hidden(in: place, melts: VoyageStage.melts, by: VoyageGlobe.smooth(grown, 0.1, 0.35)) }
        // The lamp goes from the end of the sentence down to the near bend.
        let walked = VoyageGlobe.smooth(time, 0.1, 2.6)
        let halfway = SIMD2(340 - 40 * min(grown / 0.6, 1), 640 + 86 * min(grown / 0.6, 1)) * SIMD2(share, stage.height / 874)
        let low = halfway + (act.lamp - halfway) * max((grown - 0.6) / 0.4, 0), from = SIMD2(385 * share, 540 / 874 * stage.height)
        var light = SilkLight(around: 0.62, lamp: 4.8 - 1.5 * grown, place: from + (low - from) * walked + sway(since + now.time),
                              reach: (118 - 14 * grown) * share)
        if let loop { goesOver(&light, loop) }
        let shadow = SilkShadow(beside: SIMD2(0.9, 2.8) * size.x, spread: 1.3, dark: 0.45 * VoyageGlobe.smooth(grown, 0.3, 0.8),
                                part: 0...min(Double(inside.count) / Double(max(way.points.count, 1)), 1))
        made.threads.append(.init(way: way, light: light, shadow: shadow, cover: act.lie.isBehind ? .init(photo: act.scene.photo.id, place: place) : nil,
                                  glow: glow(of: act, at: now.time)))
        goesOut(now, by: 1 - VoyageGlobe.smooth(time, 0.05, 0.6), &made)
    }

    /// The full stop that the silk lets go of, and its light.
    private func goesOut(_ now: Now, by curl: Double, _ made: inout VoyagePicture) {
        guard curl > 0.01 else { return }
        made.threads.append(fullStop(at: now.stop, curl))
        guard var spark = touched(at: now.stop, time: since + now.time) else { return }
        spark.strength *= curl
        made.sparks.append(spark)
    }

    /// How near it is, how far it has come out of the dark, how far it has drawn back, and how much of its light is out again.
    private struct Far {
        var grown: Double
        var lit: Double
        var back: Double
        var gone: Double
        /// How far the last dark at its sides has gone.
        var opens: Double
        /// How round its light is.
        var round: Double
    }

    /// The first photo while it is far away: small, soft, only its lights, a cloud without edges.
    private func farShot(_ act: Act, _ place: SIMD4<Double>, _ far: Far) -> VoyagePicture.Shot {
        let (grown, back, gone) = (far.grown, far.back, far.gone)
        /// From far away over the middle of its way to the stage.
        func passing(_ one: Double, _ two: Double, _ three: Double) -> Double {
            grown < 0.61 ? one + (two - one) * grown / 0.61 : two + (three - two) * (grown - 0.61) / 0.39
        }
        let share = stage.width / 402, side = passing(26, 90, 90 * gone) * share, melts = melting(place, opens: far.opens), size = place.z / stage.width
        var made = VoyagePicture.Shot(photo: act.scene.photo.id, place: place, tone: act.tone)
        made.light = passing(0.52, 0.66, 1.25) * far.lit * (1 - gone)
        // Not there at all before the thread's light comes: that would light it in the dark already.
        made.bright = passing(0.9 / act.tone.bright, 0.95 / act.tone.bright, 1) * (0.5 + 0.5 * far.lit) * VoyageGlobe.smooth(far.lit, 0, 0.22)
            * (1 - 0.4 * gone) * (1 - 0.15 * back)
        made.soft = passing(1.5, 0.5, 0) + 1.5 * (1 - far.lit) + 1.5 * gone
        made.edges = SIMD4(max(side, melts.x), max(passing(40, 110, 110 * gone) * share, melts.y), max(side, melts.z),
                           passing(40, 64, stage.edges.w * size / share) * share)
        made.oval = max(passing(1, 0.42, 0), far.round)
        (made.cloud, made.corners) = (max(0.3, 0.7 * made.oval), passing(0, 0, 0.4))
        made.tone.contrast = passing(1, 1, act.tone.contrast)
        made.tone.colour = passing(0.5, 0.8, act.tone.colour)
        return made
    }

    /// So many knots of what hangs between the first photo and the sentence lie in the silk of the words.
    private static let knots = 60

    /// From the small photo to where the sentence ended. `bent`: 0 the silk still goes around the words, 1 it hangs in its bow. `heading`: where it
    /// goes as it leaves the photo.
    private func hanging(from edge: SilkPoint, heading: SIMD2<Double>, _ now: Now, _ bent: Double, dim: Double) -> [SilkPoint] {
        let share = stage.width / 402, stop = now.stop, far = SIMD2(heading.x * 0.8, max(heading.y, 0.5)) * 46 * share
        let first = SilkPoint(x: edge.x + far.x, y: edge.y + far.y, width: 3.4 * share, light: 0.45)
        let below = [at(262, 640, 5, light: 0.5), at(226, 800, 7.6, 0.8, light: 0.6), at(120, 960, 20, 6, light: 0.6), at(-30, 1040, 40, 14, light: 0.5)]
        let bow = [at(246, 580, 5, light: 0.66), at(172, 640, 7.6, 0.4, light: 0.8), at(114, 706, 11, 1.5, light: 0.92), at(118, 790, 14.6, 2.8, light: 0.98)]
        let up = Self.evenly([at(200, 826, 15.4, 3), at(298, 776, 12.2, 1.1, light: 1.05), at(354, 664, 8.4, light: 1.1), at(377, 540, 5.6, light: 1.1),
                              at(377, 440, 4, light: 1.1), SilkPoint(x: stop.x, y: stop.y + 66 * share, width: 3 * share, light: 1.1)], Self.knots)
        let old = [first] + below + Self.evenly(resting(at: stop, around: now.second), Self.knots), new = [first] + bow + up
        return zip(old, new).enumerated().map { index, pair in
            var knot = pair.0.mixed(with: pair.1, bent)
            // The next ones follow the place where it leaves the photo.
            if index > 0, index < 4 { knot.x += (edge.x - 268 * share) * (1 - Double(index) / 4) }
            knot.light *= dim
            return knot
        }
    }

    /// Silk never bends sharply while it is pulled: each knot goes halfway to where its neighbours would have it.
    private static func slack(_ knots: [SilkPoint], from edge: SilkPoint, _ amount: Double) -> [SilkPoint] {
        var made = knots
        // As far as with a third of the knots and six times.
        for _ in 0..<54 {
            let was = made
            for index in was.indices.dropLast() {
                let before = index > 0 ? was[index - 1] : edge, after = was[index + 1]
                made[index].x += ((before.x + after.x) / 2 - was[index].x) * 0.5 * amount
                made[index].y += ((before.y + after.y) / 2 - was[index].y) * 0.5 * amount
            }
        }
        return made
    }

    /// While the photo comes the tip goes back along the bow, and then down to the person.
    private func tip(of run: SilkRun, _ places: [Int], _ near: Double) -> Double {
        let back = VoyageGlobe.smooth(near, 0, 0.3), down = VoyageGlobe.smooth(near, 0.84, 0.96), last = Double(places.count - 1), way = 0.844 * (last - 4)
        let knot = near < 0.3 ? last - way * back : last - way * (1 - down)
        guard knot < last - 0.1, places.count > Self.knots else { return 1 }
        let index = Int(knot), over = knot - Double(index)
        return run.share[places[index]] * (1 - over) + run.share[places[min(index + 1, places.count - 1)]] * over
    }

    /// Light walks along the silk into the dark, before the photo itself is seen: from under the screen, where the silk of the words comes from
    /// (`foot`), up to the photo and into it.
    private func entering(_ way: SilkWay, _ run: SilkRun, time: Double, foot: Int) -> SilkWay {
        let from = run.share[min(foot, run.share.count - 1)], walked = VoyageGlobe.smooth(time, 1.15, 3.0), at = from + (-0.15 - from) * walked
        let soft = 0.03 + 0.07 * min(walked * 4, 1)
        return SilkWay(points: way.points.enumerated().map { index, point in
            var made = point
            let share = run.share[min(index, run.share.count - 1)]
            made.alpha = SilkRun.veil(point.alpha * VoyageGlobe.smooth(share, at - soft, at + soft))
            return made
        })
    }

    // MARK: Part IV: the place it comes back to

    /// The bow is found again; the silk is pulled tight and becomes the line between the years.
    func comesBack(_ act: Act, _ before: VoyageTale.Photo, _ now: Now, _ made: inout VoyagePicture) {
        let time = now.time - act.scene.stands, share = stage.width / 402, line = now.years?.line ?? stage.line
        let parts = isCalm ? 1 : Score.softer(time, 1.3, 2.5), tight = isCalm ? 0 : Score.softer(time, 1.4, 2.4) * (1 - Score.softer(time, 3.5, 4.4))
        var inside = act.lie.inside, near = act.lie.near
        if parts > 0 || tight > 0 {
            inside = SilkBends(inside).taut(0.2 * tight)
            let ends = years(from: inside.last ?? SilkPoint(x: 0, y: 0), heading: Self.heading(inside), to: act.lie.side, line)
            let knots = zip(Self.evenly(near, 9).dropFirst(), ends).map { $0.mixed(with: $1, parts) }, all = Self.joined(inside, knots).points
            near = Array(all.dropFirst(inside.count - 1))
            inside = Array(all.prefix(inside.count))
        }
        let fetch = fetched(act, at: now.time, inside: inside, near: near)
        twoShots(isCalm ? calmShot(act, at: now.time) : shot(act, fetch, at: now.time), before, now, &made)

        var silk: VoyagePicture.Thread
        if isCalm {
            var way = SilkRun(inside + near.dropFirst()).drawn(SilkRun.Pull()).shimmering().veiled(act.scene.isThere(at: now.time))
            if act.lie.isBehind { way = way.hidden(in: stage.place, melts: VoyageStage.melts) }
            silk = .init(way: way, light: light(act, at: now.time), shadow: shadow(act, of: way),
                         cover: act.lie.isBehind ? .init(photo: act.scene.photo.id, place: stage.place) : nil)
        } else {
            silk = thread(act, fetch, at: now.time)
            if let spark = tip(of: act, silk.way, at: now.time) { made.sparks.append(spark) }
        }
        silk.cover?.other = before.id
        silk.cover?.blend = now.blend
        if parts > 0.02 {
            silk.way = lined(silk.way, from: inside.count, parts, now)
            // The lamp stands by the line, or where the finger is.
            let hand = SIMD2(now.pressed > 0.02 ? now.hand : 201 * share, line + 12)
            silk.light.lamp -= 1.9 * parts
            silk.light.place += (hand - silk.light.place) * parts
            silk.light.reach -= 40 * parts * share
        }
        // The thread is found again: gold runs along it once.
        let glint = (time - 2.3) / 1.45
        if glint > 0, glint < 1, !isCalm, silk.way.points.count > 2 {
            let spot = silk.way.points[Int((0.06 + 0.93 * glint) * Double(silk.way.points.count - 1))]
            silk.light.gold = .init(place: SIMD2(spot.x, spot.y), reach: (40 + 22 * glint) * share, strength: 1.5 * pow(sin(.pi * glint), 0.6))
        }
        made.threads.append(silk)
    }

    /// Of the two photos of one place as much of each as the finger asks for.
    private func twoShots(_ shot: VoyagePicture.Shot, _ before: VoyageTale.Photo, _ now: Now, _ made: inout VoyagePicture) {
        var shown = shot
        let newer = 1 - now.blend
        if now.blend > 0.001 {
            var old = shown
            (old.photo, old.tone, old.solid) = (before.id, tone(of: before.id), old.solid * (1 - VoyageGlobe.smooth(newer, 0.72, 1)))
            made.shots.append(old)
            shown.solid *= newer
            shown.covers = 1
        }
        if newer > 0.001 { made.shots.append(shown) }
    }

    /// Out over the photo's side, and back in from there as the line on which the years stand. It leaves the photo as it lies in it and turns only then.
    private func years(from edge: SilkPoint, heading: SIMD2<Double>, to way: VoyageStage.Side, _ line: Double) -> [SilkPoint] {
        let width = stage.width, share = width / 402, fine = 5.4 * share, side = way == .right ? 1.0 : -1
        func at(_ x: Double, _ y: Double) -> SilkPoint { SilkPoint(x: x, y: y, width: fine, light: 0.77) }
        let turn = SIMD2(edge.x, edge.y) + SIMD2(heading.x + side * 0.45, max(heading.y, 0.3)) * 26 * share, out = turn.y + 24 * share
        func across(_ x: Double) -> Double { side > 0 ? x * width : (1 - x) * width }
        return [at(turn.x, turn.y), at(across(1.03), out), at(across(1.15), (out + line) / 2), at(across(1.035), line), at(across(0.80), line),
                at(across(0.58), line), at(across(0.36), line), at(across(-0.075), line)]
    }

    /// The words stand on the line, and where a finger lies it gives way.
    private func lined(_ way: SilkWay, from first: Int, _ parts: Double, _ now: Now) -> SilkWay {
        guard let years = now.years else { return way }
        let share = stage.width / 402, reach = 34 * share
        return SilkWay(points: way.points.enumerated().map { index, point in
            guard index > first, abs(point.y - years.line) < 60 * share else { return point }
            var made = point
            let words = (years.gaps.map { gap in VoyageGlobe.smooth(min(point.x - gap.lowerBound, gap.upperBound - point.x), -4, 4) }.max() ?? 0)
                * (1 - VoyageGlobe.smooth(abs(point.y - years.line), 8 * share, 30 * share))
            made.alpha *= SilkRun.veil(1 - 0.86 * words * VoyageGlobe.smooth(parts, 0.55, 0.95))
            made.y += now.pressed * 27 * share * exp(-pow((point.x - now.hand) / reach, 2))
            return made
        })
    }
}
#endif
