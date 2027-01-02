#if ALBUMIST_OWNER
import Foundation

/// The thread's free end over the earth in the hand (A299): „Als ich den Finger vom Bildschirm nehme, hebt sich das lose Ende der roten Seide ganz leicht
/// von der Erdoberfläche. Es schwebt einen Augenblick. Eine kleine Welle läuft durch die Faser. Dann bleibt es in der Luft liegen“ (Fuchs' script, „Das lose
/// Ende“). It swings over what one has turned to the front and ends there in the air: no route, only what may come. Nothing of it with Reduce Motion.
struct VoyageLoose: Hashable, Sendable {
    /// What it swings over, and how it gets there.
    struct Aim: Hashable, Sendable {
        /// What lay in front as the finger had left, on a ball of radius 1.
        var place: SIMD3<Double>
        /// So far it has to turn at its beginning to run there, in radians: to the left, or below 0 to the right.
        var turn: Double
        /// To this side it turns round at its end: 1 to the left, -1 to the right.
        var side: Double
        /// So many times nearer than usual two fingers have brought the earth: its bow is as large on the screen all the same.
        var near = 1.0
    }

    /// nil: the silk ends at its place.
    private(set) var aim: Aim?
    /// So much of it is out, 0 to 1.
    private(set) var out = 0.0
    /// Seconds since it came out.
    private(set) var time = 0.0
    /// How fast it slips back.
    private var speed = 0.0

    init() {}

    /// So long it takes to come out, and so long it is there then; in seconds.
    static let comes = 2.6, stays = 4.4
    /// A small wave sets out from its place then, a light with it, and both run to its end.
    private static let waves = (from: 2.0, takes: 1.9)

    /// It comes out of the silk's end, over what lies in front now.
    mutating func comes(of web: VoyageWeb, on globe: VoyageGlobe, near: Double = 1) {
        if aim == nil { (aim, time) = (Self.calmest(of: web, on: globe, near), 0) }
    }

    /// So many seconds later. `isOut`: nobody holds the earth, and it stays as it is turned. Whoever takes it again has it at once: the silk slips back.
    /// `within`: by then it has to be gone.
    mutating func beats(_ seconds: Double, isOut: Bool, within left: Double = .infinity) {
        guard aim != nil else { return }
        time += seconds
        if isOut {
            // Quick at first, then ever calmer, as silk does in still air.
            let left = 1 - min(time / Self.comes, 1)
            (out, speed) = (max(out, 1 - pow(left, 2.4) * (1 + 1.4 * (1 - left))), 0)
        } else {
            speed = max(min(speed + 6 * seconds, 0.25 + 1.7 * out.squareRoot()), out / max(left, seconds))
            out -= speed * seconds
            if out <= 0 { self = VoyageLoose() }
        }
    }

    /// Where the light is on its way through the free end, 0 to 1; nil: there is none.
    var run: Double? {
        let share = (time - Self.waves.from) / Self.waves.takes
        return share > 0 && share < 1 ? 1 - pow(1 - share, 1.3) : nil
    }

    /// How much its tip glows up as the light arrives, 0 to 1.
    var flare: Double {
        let since = time - Self.waves.from - Self.waves.takes
        return VoyageGlobe.smooth(since, -0.34, 0.06) * exp(-pow(max(since - 0.06, 0) / 0.95, 1.25))
    }

    // MARK: How it lies

    /// A point of it every so many radii of the earth as large as it usually is in the hand; so much of it turns round at its end.
    static let step = 0.02
    private static let curl = 1.6

    /// Of the ways it could take the one on which one sees it cross the silk on the ground least, and itself: then the one that turns least, and to the
    /// other side at its end than at its beginning, like an S. Where each of them crosses something it may swing beside the middle too.
    private static func calmest(of web: VoyageWeb, on globe: VoyageGlobe, _ near: Double) -> Aim? {
        guard let here = web.here, let on = web.runsOut else { return nil }
        let front = VoyageGlobe.vector(globe.middle), left = VoyageGlobe.cross(here, on), ground = seen(globe.way(of: web.comes).points.reversed())
        /// Both ways round and to both sides over this place, each with what speaks against it.
        func ways(over place: SIMD3<Double>, _ beside: Double = 0) -> [(aim: Aim, against: Double)] {
            let turn = atan2((place * left).sum(), (place * on).sum()), turns = abs(turn) > 1.9 ? [turn, turn - (turn > 0 ? 2 : -2) * .pi] : [turn]
            return turns.flatMap { turn in [-1.0, 1].map { Aim(place: place, turn: turn, side: $0, near: near) } }.map { aim in
                let way = seen(globe.way(ofLoose: Self.way(from: here, on, aim, at: comes + stays), 1, count: 160, width: 2.6, near: near))
                let crossed = Double(crossings(way, ground) + crossings(way, way) / 2)
                // Its tip, with the little light: always to be seen, and never at the screen's edge. The earth stands in the screen's middle.
                let isSeen = way[way.count - 1].map { abs($0.x - globe.centre.x) < globe.centre.x - 14 && abs($0.y - globe.centre.y) < globe.centre.y - 70 }
                let odd = (abs(aim.turn) > .pi ? 1.0 : 0) + (aim.turn * aim.side > 0.15 ? 1.5 : 0) + (isSeen == true ? 0 : 2)
                return (aim, 3 * crossed + odd + beside)
            }
        }
        var all = ways(over: front)
        if all.allSatisfy({ $0.against >= 3 }) {
            let east = VoyageGlobe.unit(SIMD3(-front.y, front.x, 1e-9)), north = VoyageGlobe.cross(front, east)
            for way in [east, -east, north, -north] { all += ways(over: VoyageGlobe.unit(front + way * (0.6 / near)), 1) }
        }
        return all.min { $0.against < $1.against }?.aim
    }

    /// Every third point, from where the two silks part; nil: one does not see it.
    private static func seen(_ points: [SilkPoint]) -> [SIMD2<Double>?] {
        stride(from: 0, to: points.count, by: 3).map { index in
            let isThere = points[index].alpha > 0.2 && hypot(points[index].x - points[0].x, points[index].y - points[0].y) > 6
            return isThere ? points[index].spot : nil
        }
    }

    private static func crossings(_ one: [SIMD2<Double>?], _ other: [SIMD2<Double>?]) -> Int {
        func side(_ from: SIMD2<Double>, _ until: SIMD2<Double>, _ spot: SIMD2<Double>) -> Double {
            (until.x - from.x) * (spot.y - from.y) - (until.y - from.y) * (spot.x - from.x)
        }
        let steps = zip(other, other.dropFirst()).compactMap { from, until in from.flatMap { from in until.map { (from, $0) } } }
        return zip(one, one.dropFirst()).reduce(0) { count, step in
            guard let from = step.0, let until = step.1 else { return count }
            return count + steps.count { side(from, until, $0.0) * side(from, until, $0.1) < 0 && side($0.0, $0.1, from) * side($0.0, $0.1, until) < 0 }
        }
    }

    /// Its way from a place where the silk runs `on`, on the ball and over it: one bow towards the aim, and over that it turns round. It is steered and
    /// never drawn through points, so it has no narrow bend, whatever lies where. `time`: it swings out as it comes.
    static func way(from here: SIMD3<Double>, _ on: SIMD3<Double>, _ aim: Aim, at time: Double) -> [VoyageWeb.Point] {
        typealias Ball = VoyageGlobe
        var spot = here, runs = on, made = [VoyageWeb.Point(place: here)], off = aim.turn, gone = 0.0
        let goes = step / aim.near
        let swings = 1.2 * exp(-time / 1.7) * Ball.smooth(time, 0, 0.5)
        for index in 1...400 {
            let along = Double(index) * step, left = Ball.cross(spot, runs)
            // It never changes its mind about which way round it goes.
            off += remainder(atan2((aim.place * left).sum(), (aim.place * runs).sum()) - off, 2 * .pi)
            if gone > 0 || Ball.angle(spot, aim.place) * aim.near < 0.42 || along > 2.2 * aim.near { gone += step }
            guard gone <= curl else { break }
            let round = Ball.smooth(gone, 0, 0.45), seeks = min(max(off * 2.4, -2.4), 2.4) * Ball.smooth(along, 0, 0.3)
            let swing = swings * cos(4.2 * along - 3.4 * time) * Ball.smooth(along, 0.1, 0.8)
            let by = (seeks * (1 - round) + aim.side * (1.5 + 1.3 * gone * gone) * round + swing) * step
            (spot, runs) = (Ball.unit(spot * cos(goes) + runs * sin(goes)), Ball.unit(runs * cos(goes) - spot * sin(goes)))
            runs = runs * cos(by) + Ball.cross(spot, runs) * sin(by)
            made.append(VoyageWeb.Point(place: spot, along: along))
        }
        lifts(&made, at: time, near: aim.near)
        return made
    }

    /// It leaves the ground, the highest before its tip, breathes a little up there, and the wave runs through it.
    private static func lifts(_ way: inout [VoyageWeb.Point], at time: Double, near: Double) {
        let whole = Double(way.count - 1) * step, wave = (time - waves.from) / waves.takes * (whole + 0.3)
        for index in way.indices {
            let along = Double(index) * step, off = (along - wave) / 0.16, loose = VoyageGlobe.smooth(along, 0, 0.1)
            let high = 0.19 * VoyageGlobe.smooth(along, 0, 0.7) + 0.09 * VoyageGlobe.smooth(along / whole, 0.5, 1) + 0.014 * sin(1.1 * time - 1.7 * along)
            way[index].lift = loose * (high * VoyageGlobe.smooth(time - 0.5 * along, 0, 1.6) + (time > waves.from ? 0.05 * exp(-off * off) : 0)) / near
        }
    }

    #if DEBUG
    /// Held at one moment, for the tests and the pictures.
    init(of web: VoyageWeb, on globe: VoyageGlobe, near: Double = 1, out: Double, time: Double) {
        comes(of: web, on: globe, near: near)
        (self.out, self.time) = (out, time)
    }
    #endif
}

extension VoyageWeb {
    /// How the silk runs on the ground where it ends; nil: it goes on, or there is none.
    var runsOut: SIMD3<Double>? {
        guard let here, goes.isEmpty, comes.count > 1 else { return nil }
        let on = here - comes[comes.count - 2].place
        return VoyageGlobe.unit(on - here * (on * here).sum())
    }
}

extension VoyageSink {
    /// The free end as one sees it, in so many points; nil: it has not come out.
    func loose(_ count: Int) -> [SilkPoint]? {
        guard let ground, ground.loose.out > 0, let aim = ground.loose.aim, let here = ground.web.here, let on = ground.web.runsOut else { return nil }
        let way = VoyageLoose.way(from: here, on, aim, at: ground.loose.time)
        return ground.globe.seen(from: -rise.onEarth(0))
            .way(ofLoose: way, ground.loose.out, count: count, width: Self.wide(on: ground.globe), near: aim.near)
    }
}

extension VoyageGlobe {
    /// Silk in the air over the earth, the first `out` of its way, in so many points: the nearer to the eye the wider, its shadow on the ground under it,
    /// and its end fine.
    func way(ofLoose thread: [VoyageWeb.Point], _ out: Double, count: Int, width: Double, near much: Double) -> [SilkPoint] {
        guard thread.count > 2, count > 1 else { return [] }
        let long = Double(thread.count - 1) * out, haze = haze(over: thread.map { sight(of: $0.place, lifted: $0.lift) }), step = VoyageLoose.step
        // A lamp hangs before the earth, up on the left: there the silk shines, and elsewhere it has its dark depths.
        let lamp = centre + SIMD2(-0.35, -0.45) * radius
        return (0..<count).map { number in
            let at = long * Double(number) / Double(count - 1), low = min(Int(at), thread.count - 2), share = at - Double(low)
            let one = thread[low], next = thread[low + 1], lift = one.lift + (next.lift - one.lift) * share
            let sight = sight(of: Self.unit(one.place + (next.place - one.place) * share), lifted: lift), near = sight.front * (1 + lift)
            let seen = (sight.front > 0 ? 1 : Self.smooth(high(sight), 1, 1.02)) * (haze[low] + (haze[low + 1] - haze[low]) * share)
            let off = hypot(sight.x - lamp.x, sight.y - lamp.y) / radius, sheen = 1 + 0.24 * sin(at * 0.16) + 0.16 * sin(at * 0.41 + 1.3)
            let thick = 1 + 4.6 * Self.smooth(near, 0.1, 1.3) * Self.smooth(at * step, 0.05, 1)
            let ends = 0.06 + 0.94 * pow(min(max(long - at, 0) * step / 0.42, 1), 0.62)
            return SilkPoint(x: sight.x, y: sight.y, width: width * thick * ends, alpha: seen * (0.5 + 0.5 * Self.smooth(near, -0.3, 0.5)),
                             light: (0.5 + 0.42 * exp(-2 * off * off)) * sheen, turn: SilkYarn.turns(along: at * step * radius / much, width: width * 2.2),
                             casts: sight.front > 0 ? 0.75 : 0, lifted: 22 * lift * much)
        }
    }
}
#endif
