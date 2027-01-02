#if ALBUMIST_OWNER
import Foundation

/// The page is pulled up (A299): one goes away from the photo as with a camera, and under it the earth comes up. The photo hangs over the earth on its
/// silk like a kite, grows small, sinks into the place where it was taken and is only a light there; pulled down, the light opens into the photo again
/// („Das Foto sinkt zurück in die Landschaft“, Fuchs' script; „Der Übergang zur Weltkugel … muss besser werden“, 2 January 2027).
struct VoyageSink: Hashable, Sendable {
    var room: VoyageRoom
    var rise: VoyageRise
    /// nil: there is no earth yet, or no trip has a place.
    var ground: VoyageGround?

    private var share: Double { rise.share }

    /// How large the photo still is. Its sides melt first, then it grows small: else one would see it lie on the dark like a card.
    static func scale(_ share: Double) -> Double {
        let gone = min(max(share, 0), 1)
        return pow(1 - gone * gone * 1.05 / (gone + 0.05), 1.25)
    }

    /// Quick from the first touch on, and slow in the end.
    private static func begun(_ share: Double) -> Double { 1 - pow(1 - min(max(share, 0), 1), 2) }

    /// From then on the photo lies over the earth and no longer behind the page: the words are gone, and its foot has melted.
    var isAbove: Bool { share > 0.2 }

    /// Where one looks at in the photo, and where that is now: it hardly moves, until the earth has come up to it with its place. From then on they
    /// go together.
    private var middle: SIMD2<Double> { SIMD2(room.width / 2, room.height * 0.47) }
    private var place: SIMD2<Double> {
        let spot = ground?.spot.map { SIMD2($0.x, rise.onEarth($0.y)) } ?? SIMD2(room.width / 2, rise.onEarth(room.height * 0.4))
        let waits = middle.y + 0.04 * room.height * VoyageGlobe.smooth(share, 0.1, 0.8), soft = 0.08 * room.height
        let near = max(soft - abs(waits - spot.y), 0) / soft
        return SIMD2(middle.x + (spot.x - middle.x) * VoyageGlobe.smooth(share, 0.3, 0.88), min(waits, spot.y) - near * near * soft / 4)
    }

    /// From the page as it lies at rest to how it is seen now.
    var lens: VoyageLens { VoyageLens(scale: Self.scale(share), centre: middle, aside: place - middle) }

    // MARK: The photo

    /// It melts on every side before one sees that it has one, then it is a round glow, and at last it goes out into the light of its place.
    func shot(_ shot: VoyagePicture.Shot) -> VoyagePicture.Shot? {
        var made = shot
        made.solid *= 1 - VoyageGlobe.smooth(share, 0.80, 0.97)
        guard made.solid > 0.002 else { return nil }
        made.place = lens.place(shot.place)
        let lamp = lens.place(SIMD4(shot.lamp.x, shot.lamp.y, shot.lamp.z, 0)), melts = Self.begun(share / 0.12)
        (made.lamp.x, made.lamp.y, made.lamp.z) = (lamp.x, lamp.y, lamp.z)
        made.whole = shot.whole * (1 - VoyageGlobe.smooth(share, 0, 0.03))
        made.edges = SIMD4(0.46 * made.place.z, 0.30 * made.place.w, 0.46 * made.place.z, 0.36 * made.place.w) * melts
        (made.oval, made.cloud) = (Self.begun(share / 0.16), 0.3 + 0.2 * melts)
        made.bright *= 1 + 0.9 * VoyageGlobe.smooth(share, 0.5, 0.9)
        return made
    }

    /// The page's own dark goes with the words.
    func shade(_ shade: VoyageShade) -> VoyageShade {
        var made = shade
        made.much *= 1 - VoyageGlobe.smooth(share, 0, 0.16)
        return made
    }

    // MARK: The silk

    /// Over the earth from the trip before, up through the air into the photo, and through it to its end or down again and on to the next trip.
    struct Silk {
        var way: SilkWay
        /// Where it ends in the photo, or where it leaves that.
        var end: SIMD2<Double>
    }

    /// - Parameters:
    ///   - lies: how it lies in the photo while the page is at rest, its points at equal distances from each other.
    ///   - isFree: it ends there.
    ///   - grown: so much of it has run into the photo, 0 to 1.
    func silk(_ lies: [SilkPoint], isFree: Bool, grown: Double = 1) -> Silk {
        guard lies.count > 8 else { return Silk(way: SilkWay(points: lies), end: lies.last?.spot ?? place) }
        let comes = ground.flatMap { Ground($0.globe, $0.web.comes, rise) }, goes = isFree ? nil : ground.flatMap { Ground($0.globe, $0.web.goes, rise) }
        let inside = inside(lies, isFree: isFree, on: comes?.heading(at: 1)), shown = max(Int(Double(inside.count) * grown), 4)
        var points = inside.prefix(shown).map { point in
            var made = point
            made.alpha *= isSeen
            return made
        }
        let end = points[points.count - 1].spot, begin = points[0]
        if let comes, let spot = ground?.spot {
            let far = Self.lifts * hypot(begin.x - spot.x, begin.y - rise.onEarth(spot.y))
            let (lying, last) = comes.lying(until: far), rises = Self.air(last, to: Joint(begin, Self.heading(points, at: 0)))
            points = Self.turned(back: lying + rises, from: begin) + points
            if let goes, grown >= 1 {
                let leaves = points[points.count - 1], far = Self.lifts * hypot(leaves.x - spot.x, leaves.y - rise.onEarth(spot.y))
                let (lying, first) = goes.lying(from: far)
                let falls = Self.air(Joint(leaves, Self.heading(points, at: points.count - 1)), to: first)
                points += Self.turned(on: falls + lying, from: leaves)
            }
        }
        return Silk(way: SilkWay(points: points.map(faded)).evened(), end: end)
    }

    /// So much further back than the photo hangs away from its place, the silk leaves the ground.
    private static let lifts = 0.4

    /// The silk in the photo: as that grows small its bends go, the fine ones first, and in the end only a short free end is left, which the air lifts a
    /// little off the earth.
    private func inside(_ lies: [SilkPoint], isFree: Bool, on heading: SIMD2<Double>?) -> [SilkPoint] {
        let lens = lens, calm = VoyageGlobe.smooth(share, 0.26, 0.84), first = lies[0].spot
        // The smaller the photo is, the more the silk comes into it from below: else it would be a little hook beside it.
        let low = lens.place(middle + SIMD2(-0.16 * room.width, 0.20 * room.height)), from = lens.place(first) + (low - lens.place(first)) * calm
        let line = lens.place(lies[lies.count - 1].spot) - from, on = heading ?? SIMD2(1, 0)
        // Its end turns up from where the silk runs, by half a right angle at most.
        let up = min(max(atan2(-on.y, on.x), -.pi), .pi), turn = on.x >= 0 ? min(max(0.9 - up, -0.8), 0.8) : max(min(.pi - 0.9 - up, 0.8), -0.8)
        let rests = isFree ? SIMD2(cos(up + turn), -sin(up + turn)) * 13 : on * 4
        let bends = (0..<SilkBends.count).map { lens.scale * pow(1 - calm, 1 + 0.35 * Double($0)) }
        let wide = ground.map { Self.wide(on: $0.globe) } ?? 2.6, near = pow(lens.scale, 0.9)
        let fine = VoyageGlobe.smooth(share, 0.3, 0.95), behind = 1 - VoyageGlobe.smooth(share, 0.3, 0.6)
        return SilkBends(lies).drawn(bends, line: line + (rests - line) * calm).map { point in
            var made = point
            (made.x, made.y) = (point.x + from.x - first.x, point.y + from.y - first.y)
            made.width = point.width * near + (wide * min(point.width / 2, 1) - point.width * near) * fine
            (made.blur, made.hidden) = (point.blur * lens.scale * (1 - fine), point.hidden * behind)
            (made.casts, made.lifted) = (point.casts * behind, point.lifted * lens.scale)
            return made
        }
    }

    /// As wide as it is on the earth; a little finer where one holds the whole of it.
    private static func wide(on globe: VoyageGlobe) -> Double { 2.6 * pow(min(globe.wide, 1), 0.3) }

    /// One end of the silk in the air: where it is, and where it runs there.
    private struct Joint {
        var point: SilkPoint
        var heading: SIMD2<Double>
        /// 1: in front on the earth; below 0 it lies behind it, and only what stands out over the rim is seen.
        var front = 1.0
        /// The earth's middle and radius on the screen.
        var ball: SIMD3<Double>?

        init(_ point: SilkPoint, _ heading: SIMD2<Double>, front: Double = 1, ball: SIMD3<Double>? = nil) {
            (self.point, self.heading, self.front, self.ball) = (point, heading, front, ball)
        }
    }

    /// Between the ground and the photo: one bow, which leaves the one and comes into the other just as the silk runs there.
    private static func air(_ one: Joint, to other: Joint) -> [SilkPoint] {
        let from = one.point.spot, until = other.point.spot, far = hypot(until.x - from.x, until.y - from.y)
        let count = max(Int(far * 1.25 / 2.4), 3), hold = min(0.42 * far, 170), ground = one.ball == nil ? other : one
        let first = from + one.heading * hold, second = until - other.heading * hold
        // It swings a little to both sides, as silk does in still air.
        let line = (until - from) / max(far, 1), beside = SIMD2(-line.y, line.x) * 0.055 * far
        return (1..<count).map { step in
            let share = Double(step) / Double(count), left = 1 - share
            let bow = from * (left * left * left) + first * (3 * left * left * share) + second * (3 * left * share * share) + until * (share * share * share)
            let spot = bow + beside * sin(2 * .pi * share) * pow(sin(.pi * share), 2)
            var made = one.point.mixed(with: other.point, VoyageGlobe.smooth(share, 0, 1))
            (made.x, made.y) = (spot.x, spot.y)
            // Over the ground its shadow parts from it and is lost.
            let high = one.ball == nil ? left : share
            let solid = one.ball == nil ? VoyageGlobe.smooth(share, 0.6, 1) : VoyageGlobe.smooth(share, 0, 0.4)
            made.alpha = one.point.alpha + (other.point.alpha - one.point.alpha) * solid
            (made.casts, made.lifted, made.hidden) = (0.7 * (1 - VoyageGlobe.smooth(high, 0, 0.5)), 9 * high, 0)
            if ground.front < 0, let ball = ground.ball {
                made.alpha *= VoyageGlobe.smooth(hypot(spot.x - ball.x, spot.y - ball.y) / max(ball.z, 1), 1, 1.02)
            }
            return made
        }
    }

    /// The silk as it lies on the earth, on the screen now.
    private struct Ground {
        let globe: VoyageGlobe
        let web: [VoyageWeb.Point]
        let points: [SilkPoint]

        init?(_ globe: VoyageGlobe, _ web: [VoyageWeb.Point], _ rise: VoyageRise) {
            guard web.count > 2 else { return nil }
            (self.globe, self.web) = (globe.seen(from: -rise.onEarth(0)), web)
            points = self.globe.way(of: web, width: VoyageSink.wide(on: globe)).points.map { point in
                var made = point
                made.casts = 0.7
                return made
            }
        }

        private func joint(_ index: Int) -> Joint {
            Joint(points[index], VoyageSink.heading(points, at: index), front: globe.sight(on: web[index].place).front,
                  ball: SIMD3(globe.centre.x, globe.centre.y, globe.radius))
        }

        func heading(at share: Double) -> SIMD2<Double> { VoyageSink.heading(points, at: Int(share * Double(points.count - 1))) }

        /// From its beginning to so far before its last point, in points of the screen as if the earth were flat.
        func lying(until far: Double) -> ([SilkPoint], Joint) {
            let end = web[web.count - 1].along - far / globe.radius, last = min(max(web.lastIndex { $0.along <= end } ?? 0, 0), web.count - 1)
            return (Array(points[...last]), joint(last))
        }

        /// From so far behind its first point to its end.
        func lying(from far: Double) -> ([SilkPoint], Joint) {
            let begin = web[0].along + far / globe.radius, first = min(max(web.firstIndex { $0.along >= begin } ?? .max, 0), web.count - 1)
            return (Array(points[first...]), joint(first))
        }
    }

    /// Where it runs at a point, over a few points of the screen.
    private static func heading(_ points: [SilkPoint], at index: Int) -> SIMD2<Double> {
        var (low, high) = (index, index)
        while high < points.count - 1 || low > 0 {
            if high < points.count - 1 { high += 1 }
            if low > 0 { low -= 1 }
            if hypot(points[high].x - points[low].x, points[high].y - points[low].y) > 4 { break }
        }
        let way = points[high].spot - points[low].spot, far = hypot(way.x, way.y)
        return far > 1e-6 ? way / far : SIMD2(1, 0)
    }

    /// Their fibres go on from one point of the silk, back along it or on; and a sheen comes and goes in them.
    private static func turned(back points: [SilkPoint], from: SilkPoint) -> [SilkPoint] { turned(on: points.reversed(), from: from, by: -1).reversed() }

    private static func turned(on points: [SilkPoint], from: SilkPoint, by sense: Double = 1) -> [SilkPoint] {
        var made = points, last = from, gone = 0.0
        for index in points.indices {
            let far = hypot(points[index].x - last.x, points[index].y - last.y)
            gone += far
            made[index].turn = last.turn + sense * SilkYarn.turns(along: far, width: (points[index].width + last.width) / 2)
            let slow = 0.62 * sin(gone / 23), quick = 0.55 * sin(gone / 9.7 + 1.3) * sin(gone / 41 + 0.4)
            made[index].light *= 1 + 0.34 * (slow + quick) * VoyageGlobe.smooth(gone, 0, 70)
            last = made[index]
        }
        return made
    }

    /// Nothing of it hangs over the words under the earth, and nothing under the clock.
    private func faded(_ point: SilkPoint) -> SilkPoint {
        guard let ground else { return point }
        var made = point
        let foot = rise.onEarth(ground.foot)
        made.alpha *= 1 - VoyageGlobe.smooth(point.y, foot - 46, foot + 4) * VoyageGlobe.smooth(share, 0.2, 0.5)
        return made
    }

    // MARK: Its light

    /// The lamp goes with the photo and lights the silk on the earth in the end.
    func light(_ light: SilkLight) -> SilkLight {
        var made = lens.place(light)
        let down = VoyageGlobe.smooth(share, 0.1, 0.9)
        made.reach = max(made.reach, 120)
        (made.around, made.lamp) = (light.around + (0.94 - light.around) * down, light.lamp + (0.9 - light.lamp) * down)
        return made
    }

    /// The light of the place itself („der Punkt … ist nicht an der richtigen Stelle“, Fuchs, 2 January 2027): it is there before the photo is, shines
    /// most as that lands, and a part of it stays. `breath`: how much a light that came along the silk makes it glow up.
    func home(_ breath: Double) -> SilkSpark? {
        guard let spot = ground?.spot, share > 0.2 else { return nil }
        let flare = 0.14 * VoyageGlobe.smooth(share, 0.3, 0.6) + 0.41 * VoyageGlobe.smooth(share, 0.66, 0.88) - 0.30 * VoyageGlobe.smooth(share, 0.91, 1)
        return VoyageBreath.ember(at: SIMD2(spot.x, rise.onEarth(spot.y)), flare + 0.4 * breath,
                                  seen: VoyageGlobe.smooth(share, 0.2, 0.45) * VoyageGlobe.smooth(spot.front, 0.02, 0.2))
    }

    /// The silk's free end glows in the photo, and no longer once that has landed: there the place does.
    var ember: Double { isSeen * (1 - VoyageGlobe.smooth(share, 0.6, 0.86)) }

    /// The silk's end is seen. Once it lies on the earth, that can have turned it away.
    private var isSeen: Double {
        guard let front = ground?.spot?.front else { return 1 - VoyageGlobe.smooth(share, 0.5, 0.9) }
        return 1 - VoyageGlobe.smooth(share, 0.7, 1) * (1 - VoyageGlobe.smooth(front, 0.02, 0.2))
    }
}

extension VoyageSink {
    /// Reduce Motion: nothing flies. The photo goes as the page does, and the silk lies on the earth, which comes out of the dark.
    func still(isFree: Bool) -> (way: SilkWay, solid: Double, end: SIMD2<Double>)? {
        guard let ground, rise.way > 0 else { return nil }
        let globe = ground.globe.seen(from: -rise.onEarth(0)), web = ground.web.comes + (isFree ? [] : ground.web.goes.dropFirst())
        let points = globe.way(of: web, width: Self.wide(on: globe)).points
        guard let spot = globe.way(of: ground.web.comes, width: Self.wide(on: globe)).points.last?.spot else { return nil }
        let way = SilkWay(points: points.map(faded))
        return ((isFree ? way.tapered() : way).shimmering(), VoyageGlobe.smooth(share, 0.35, 0.8), spot)
    }
}
#endif
