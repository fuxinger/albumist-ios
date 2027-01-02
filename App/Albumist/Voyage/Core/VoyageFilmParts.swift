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

    /// From below the screen up beside the words to where the sentence ends.
    private func resting(at stop: SIMD2<Double>) -> [SilkPoint] {
        let share = stage.width / 402, right = max(stop.x + 18 * share, 0.955 * stage.width), long = 1.121 * stage.height - stop.y
        func beside(_ x: Double, _ up: Double, _ width: Double, _ blur: Double, _ light: Double) -> SilkPoint {
            SilkPoint(x: right + x * share, y: stop.y + up * long, width: width * share, blur: blur * share, light: light)
        }
        return [beside(-135, 1, 34, 14, 0.5), beside(-63, 0.868, 25, 8, 0.7), beside(-21, 0.721, 16.5, 3.4, 0.85), beside(-4, 0.559, 10.8, 1, 0.95),
                beside(1, 0.397, 7.2, 0.1, 1), beside(-1, 0.25, 5.2, 0, 1.05), beside(-7, 0.1235, 4.1, 0, 1.1),
                SilkPoint(x: stop.x + 4.6, y: stop.y + 22, width: 3.3, light: 1.15), SilkPoint(x: stop.x + 2.4, y: stop.y + 5, width: 2.9, light: 1.2)]
    }

    /// The moments before the first photo. `time`: since the page is there.
    func dark(_ now: Now) -> VoyagePicture {
        let time = now.time, bent = isCalm ? 1 : Score.softer(time, 4.2, 6.7), share = stage.width / 402
        func between(_ one: Double, _ other: Double) -> Double { one + (other - one) * bent }
        let knots = zip(Self.evenly(rising, 44), Self.evenly(resting(at: now.stop), 44)).map { $0.mixed(with: $1, bent) }
        var pull = SilkRun.Pull.growing(from: 0.5, takes: 4.1, at: time)
        pull.wind = 1 + 0.8 * sin(.pi * bent)
        if isCalm { pull = SilkRun.Pull() }
        let way = SilkRun(through: knots).drawn(pull).tapered(over: between(70, 9) * share, to: between(0.06, 0.8)).shimmering()
        let place = SIMD2(between(246, 385) * share, between(566, 540) / 874 * stage.height) + sway(time)
        let light = SilkLight(around: between(0.085, 0.16), lamp: between(1.55, 1.25), place: place, reach: between(138, 118) * share)
        var made = VoyagePicture()
        made.threads = [.init(way: isCalm ? way.veiled(VoyageGlobe.smooth(time, 0.5, 2)) : way, light: light)]
        let curl = isCalm ? VoyageGlobe.smooth(time, 1.5, 2.5) : VoyageGlobe.smooth(time, 6.45, 6.95)
        if curl > 0.01 { made.threads.append(fullStop(at: now.stop, curl)) }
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
        let run = SilkRun(SilkWay(through: knots).points)
        var index = 0
        return (0..<count).map { number in
            let aim = Double(number) / Double(count - 1)
            while index < run.share.count - 2, run.share[index + 1] < aim { index += 1 }
            let long = run.share[index + 1] - run.share[index]
            return run.points[index].mixed(with: run.points[index + 1], min(max((aim - run.share[index]) / max(long, 1e-9), 0), 1))
        }
    }

    /// Where it goes as it leaves the photo.
    private static func heading(_ inside: [SilkPoint]) -> SIMD2<Double> {
        guard let edge = inside.last, let before = inside.dropLast(9).last else { return SIMD2(0, 1) }
        return SIMD2(edge.x - before.x, edge.y - before.y) / max(hypot(edge.x - before.x, edge.y - before.y), 1e-6)
    }

    /// Points that lie in the photo already, and on from there through knots, without a corner.
    private static func joined(_ inside: [SilkPoint], _ knots: [SilkPoint]) -> (points: [SilkPoint], knots: [Int]) {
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

    // MARK: Part II: the first photo

    /// The silk lets go of the sentence and pulls: something hangs on it, far away in the dark. It comes nearer until it stands on the stage.
    func isPulledUp(_ act: Act, _ now: Now, _ made: inout VoyagePicture) {
        let time = now.time - act.scene.from, share = stage.width / 402, gone = fades(act.scene, at: now.time)
        let bent = Score.softer(time, 0, 2.4), near = Score.softer(time, 2.3, 6.1), lit = VoyageGlobe.smooth(time, 1.2, 3.0)
        // It comes a little too near and sinks back, so its sides leave the screen while it is still quick: else one sees a box around it for a while.
        let comes = Score.softer(time, 2.3, 5.6), over = 1.02 - 0.02 * Score.softer(time, 4.9, 6.1), small = 0.4876 * stage.width
        let wide = small * pow(over * stage.width / small, comes), grown = (wide - small) / (stage.width - small)
        let place = sinking(act, at: now.time).place(SIMD4(
            stage.width / 2 - wide / 2, 214 / 874 * stage.height + (stage.top - 214 / 874 * stage.height) * grown, wide, wide * stage.photo / stage.width))
        made.shots.append(farShot(act, place, .init(grown: min(grown, 1), lit: lit, gone: gone)))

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
        let hang = hanging(from: edge, heading: heading, stop: now.stop, bent, dim: dim)
        let ends = Self.evenly(act.lie.near, 22).dropFirst()
        // It stays with the person as the photo draws back.
        let was = act.lie.inside.last ?? edge, back = near < 1 ? SIMD2(0, 0) : edge.spot - was.spot
        let knots = near > 0 ? Self.slack(zip(hang, ends).enumerated().map { index, pair -> SilkPoint in
            var knot = pair.0.mixed(with: pair.1, near)
            let along = Double(index + 1) / 21, hangs = pow(1 - along, 3) * (1 + 3 * along)
            (knot.x, knot.y) = (knot.x + back.x * hangs, knot.y + back.y * hangs)
            // On its way it hangs through, as silk does.
            knot.y += 84 * share * sin(.pi * min(max((near - 0.03) / 0.93, 0), 1)) * VoyageGlobe.smooth(Double(index), 1, 6)
            return knot
        }, from: edge, min(1, 2.4 * sin(.pi * near))) : hang
        let (points, places) = Self.joined(inside, knots), run = SilkRun(points)
        var pull = SilkRun.Pull(time: since + now.time, wind: 1 + 0.5 * sin(.pi * bent))
        pull.tip = near > 0 ? tip(of: run, places, near) : 1
        pull.tail = VoyageGlobe.smooth(time, act.scene.leaves - act.scene.from - 0.1, act.scene.gone - act.scene.from) * 1.05
        var way = run.drawn(pull)
        if near < 0.02 { way = way.tapered(over: 9 + 17 * bent, to: 0.8 - 0.74 * bent) }
        way = entering(way, run, time: time, foot: places.count > 4 ? places[4] : 0).shimmering()
        if act.lie.isBehind { way = way.hidden(in: place, melts: VoyageStage.melts, by: VoyageGlobe.smooth(grown, 0.1, 0.35)) }
        // The lamp goes from the end of the sentence down to the near bend.
        let walked = VoyageGlobe.smooth(time, 0.1, 2.1)
        let halfway = SIMD2(340 - 40 * min(grown / 0.6, 1), 640 + 86 * min(grown / 0.6, 1)) * SIMD2(share, stage.height / 874)
        let low = halfway + (act.lamp - halfway) * max((grown - 0.6) / 0.4, 0), from = SIMD2(385 * share, 540 / 874 * stage.height)
        let light = SilkLight(around: 0.62, lamp: 4.8 - 1.5 * grown, place: from + (low - from) * walked + sway(since + now.time),
                              reach: (118 - 14 * grown) * share)
        made.threads.append(.init(way: way, light: light,
                                  shadow: SilkShadow(beside: SIMD2(0.9, 2.8) * size.x, spread: 1.3, dark: 0.45 * VoyageGlobe.smooth(grown, 0.3, 0.8),
                                                     part: 0...min(Double(inside.count) / Double(max(way.points.count, 1)), 1)),
                                  cover: act.lie.isBehind ? .init(photo: act.scene.photo.id, place: place) : nil))
        let curl = 1 - VoyageGlobe.smooth(time, 0.05, 0.6)
        if curl > 0.01 { made.threads.append(fullStop(at: now.stop, curl)) }
    }

    /// How near it is, how far it has come out of the dark, and how far it has sunk back.
    private struct Far {
        var grown: Double
        var lit: Double
        var gone: Double
    }

    /// The first photo while it is far away: small, soft, only its lights, a cloud without edges.
    private func farShot(_ act: Act, _ place: SIMD4<Double>, _ far: Far) -> VoyagePicture.Shot {
        let (grown, gone) = (far.grown, far.gone)
        /// From far away over the middle of its way to the stage.
        func passing(_ one: Double, _ two: Double, _ three: Double) -> Double {
            grown < 0.61 ? one + (two - one) * grown / 0.61 : two + (three - two) * (grown - 0.61) / 0.39
        }
        let share = stage.width / 402, side = passing(26, 90, 90 * gone) * share, melts = melting(place)
        var made = VoyagePicture.Shot(photo: act.scene.photo.id, place: place, tone: act.tone)
        made.light = passing(0.52, 0.66, 1.25) * far.lit * (1 - gone)
        made.bright = passing(0.9 / act.tone.bright, 0.95 / act.tone.bright, 1) * (0.5 + 0.5 * far.lit) * (1 - 0.4 * gone)
        made.soft = passing(1.5, 0.5, 0) + 1.5 * (1 - far.lit) + 1.5 * gone
        made.edges = SIMD4(max(side, melts.left), passing(40, 110, stage.edges.y / share) * share, max(side, melts.right),
                           passing(40, 64, stage.edges.w / share) * share)
        (made.oval, made.cloud, made.corners) = (passing(1, 0.42, 0.7 * gone), passing(0.7, 0.5, 0.3), passing(0, 0, 0.4))
        made.tone.contrast = passing(1, 1, act.tone.contrast)
        made.tone.colour = passing(0.5, 0.8, act.tone.colour)
        return made
    }

    /// From the small photo to where the sentence ended, in 21 knots. `bent`: 0 the silk still stands beside the words, 1 it hangs in its bow.
    /// `heading`: where it goes as it leaves the photo.
    private func hanging(from edge: SilkPoint, heading: SIMD2<Double>, stop: SIMD2<Double>, _ bent: Double, dim: Double) -> [SilkPoint] {
        let share = stage.width / 402, far = SIMD2(heading.x * 0.8, max(heading.y, 0.5)) * 46 * share
        let first = SilkPoint(x: edge.x + far.x, y: edge.y + far.y, width: 3.4 * share, light: 0.45)
        let below = [at(262, 640, 5, light: 0.5), at(196, 780, 7.6, 0.8, light: 0.6), at(130, 900, 14, 3, light: 0.6), at(150, 990, 24, 8, light: 0.5)]
        let bow = [at(246, 580, 5, light: 0.66), at(172, 640, 7.6, 0.4, light: 0.8), at(114, 706, 11, 1.5, light: 0.92), at(118, 790, 14.6, 2.8, light: 0.98)]
        let up = Self.evenly([at(200, 826, 15.4, 3), at(298, 776, 12.2, 1.1, light: 1.05), at(354, 664, 8.4, light: 1.1), at(377, 540, 5.6, light: 1.1),
                              at(377, 440, 4, light: 1.1), SilkPoint(x: stop.x, y: stop.y + 66 * share, width: 3 * share, light: 1.1)], 16)
        // Its last bit turns sharply up to the full stop: those two knots stay where they are.
        let words = resting(at: stop), old = [first] + below + Self.evenly(Array(words.dropLast()), 15) + words.suffix(1), new = [first] + bow + up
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
        for _ in 0..<6 {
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
        let back = VoyageGlobe.smooth(near, 0, 0.3), down = VoyageGlobe.smooth(near, 0.84, 0.96), knot = near < 0.3 ? 20 - 13.5 * back : 6.5 + 13.5 * down
        guard knot < 19.9, places.count == 21 else { return 1 }
        let index = Int(knot), over = knot - Double(index)
        return run.share[places[index]] * (1 - over) + run.share[places[min(index + 1, 20)]] * over
    }

    /// Light walks along the silk into the dark, before the photo itself is seen: from under the screen, where the silk of the words comes from
    /// (`foot`), up to the photo and into it.
    private func entering(_ way: SilkWay, _ run: SilkRun, time: Double, foot: Int) -> SilkWay {
        let from = run.share[min(foot, run.share.count - 1)], walked = VoyageGlobe.smooth(time, 0, 2.7), at = from + (-0.15 - from) * walked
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
        let time = now.time - act.scene.stands, share = stage.width / 402, line = now.years?.line ?? 0.8135 * stage.height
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

    // MARK: Part V: the newest trip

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
        }
        guard time > 1.5 else { return }
        made.threads.append(end(newest, growth, at: now.time, comes: (score.grows + 1.5, 2.6)))
    }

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
        let tip = from + (1 - from) * Score.softer(time, comes.at, comes.at + comes.takes)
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
    }
}

#endif
