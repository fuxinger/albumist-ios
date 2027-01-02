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
    /// go together, also where one has turned the earth in the hand and the place lies further down than the photo ever hung.
    private var middle: SIMD2<Double> { SIMD2(room.width / 2, room.height * 0.47) }
    private var place: SIMD2<Double> {
        let spot = ground?.spot.map { SIMD2($0.x, rise.onEarth($0.y)) } ?? SIMD2(room.width / 2, rise.onEarth(room.height * 0.4))
        let waits = middle.y + room.height * (0.04 * VoyageGlobe.smooth(share, 0.1, 0.8) + VoyageGlobe.smooth(share, 0.92, 1)), soft = 0.08 * room.height
        let near = max(soft - abs(waits - spot.y), 0) / soft
        return SIMD2(middle.x + (spot.x - middle.x) * VoyageGlobe.smooth(share, 0.3, 0.88), min(waits, spot.y) - near * near * soft / 4)
    }

    /// From the page as it lies at rest to how it is seen now.
    var lens: VoyageLens { VoyageLens(scale: Self.scale(share), centre: middle, aside: place - middle) }

    // MARK: The photo

    /// The light goes down around it while it still fills the screen (`beyond` its own edges what lies there goes on, so no frame shows), then it is a
    /// round glow that melts on every side, and at last it goes out into the light of its place.
    func shot(_ shot: VoyagePicture.Shot) -> VoyagePicture.Shot? {
        var made = shot
        made.solid *= 1 - VoyageGlobe.smooth(share, 0.80, 0.97)
        guard made.solid > 0.002 else { return nil }
        made.place = lens.place(shot.place)
        let lamp = lens.place(SIMD4(shot.lamp.x, shot.lamp.y, shot.lamp.z, 0))
        let melts = Self.begun((1 - lens.scale) / 0.14) * VoyageGlobe.smooth(share, 0.04, 0.10)
        (made.lamp.x, made.lamp.y, made.lamp.z) = (lamp.x, lamp.y, lamp.z)
        made.whole = shot.whole * (1 - VoyageGlobe.smooth(share, 0, 0.01))
        made.beyond = 24 * (1 - VoyageGlobe.smooth(share, 0.07, 0.10))
        made.edges = SIMD4(0.46 * made.place.z, 0.42 * made.place.w, 0.46 * made.place.z, 0.36 * made.place.w) * melts
        (made.oval, made.cloud) = (VoyageGlobe.smooth(share, 0, 0.07), 0.3 + 0.5 * melts)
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
        /// Its free end has come out over the earth: from there on, in shares of the whole as a light runs along it (`SilkWay.depths`).
        var loose: Double?
    }

    /// - Parameters:
    ///   - lies: how it lies in the photo while the page is at rest, its points at equal distances from each other.
    ///   - isFree: it ends there.
    ///   - grown: so much of it has run into the photo, 0 to 1.
    func silk(_ lies: [SilkPoint], isFree: Bool, grown: Double = 1) -> Silk {
        guard lies.count > 8 else { return Silk(way: SilkWay(points: lies), end: lies.last?.spot ?? place) }
        let comes = ground.flatMap { Ground($0.globe, $0.web.comes, rise, isComing: true) }, begins = begins(lies)
        let (lying, last) = comes.map { $0.lying(below: begins) } ?? ([], nil)
        let inside = inside(lies, from: begins, isFree: isFree, on: last.map { Self.line(from: $0.point.spot, to: begins) ?? $0.heading })
        var points = inside.prefix(max(Int(Double(inside.count) * grown), 4)).map { point in
            var made = point
            made.alpha *= isSeen
            return made
        }
        let loose = isFree ? loose(points.count) : nil
        if let loose, let out = ground?.loose.out { points = zip(points, loose).map { $0.mixed(with: $1, VoyageGlobe.smooth(out, 0, 0.08)) } }
        let end = points[points.count - 1].spot, begin = points[0]
        var seams: [SIMD2<Double>] = []
        if let last {
            let rises = comesOut(lying + Self.air(last, to: Joint(point: begin, heading: Self.heading(points, at: 0))), beside: begin.spot)
            points = Self.turned(back: rises, from: begin) + points
            seams = [last.point.spot, begin.spot]
            if !isFree, grown >= 1, let goes = ground.flatMap({ Ground($0.globe, $0.web.goes, rise, isComing: false) }) {
                let leaves = points[points.count - 1], (lying, first) = goes.lying(below: leaves.spot)
                let falls = Self.air(Joint(point: leaves, heading: Self.heading(points, at: points.count - 1)), to: first)
                points += Self.turned(on: comesOut(falls + lying, beside: leaves.spot), from: leaves)
                seams += [leaves.spot, first.point.spot]
            }
        }
        // Where its pieces meet it turns in a round.
        points = SilkWay(points: points.map(faded)).evened().points
        for seam in seams {
            func far(_ index: Int) -> Double { hypot(points[index].x - seam.x, points[index].y - seam.y) }
            guard let index = points.indices.min(by: { far($0) < far($1) }) else { continue }
            points = SilkWay.rounded(points, at: index, over: 44 * VoyageGlobe.smooth(share, 0.26, 0.6))
        }
        let way = SilkWay(points: points)
        return Silk(way: way, end: end, loose: loose.map { 1 - (SilkWay(points: $0).depths.last ?? 0) / max(way.depths.last ?? 1, 1e-6) })
    }

    /// So high the photo hangs over its place, in points.
    private var hangs: Double { ground?.spot.map { max(rise.onEarth($0.y) - place.y, 0) } ?? room.height }

    /// The smaller the photo is, the fewer bends its silk has.
    private var calm: Double { VoyageGlobe.smooth(share, 0.22, 0.84) }

    /// Where the silk comes into the photo. The smaller that is, the more it comes from below, else it would be a little hook beside it; and once the photo
    /// lies on its place, there.
    private func begins(_ lies: [SilkPoint]) -> SIMD2<Double> {
        let lens = lens, high = 0.20 * room.height, hangs = hangs
        let low = lens.place(middle + SIMD2(-0.16 * room.width, high) * (hangs / (hangs + high * lens.scale + 1)))
        return lens.place(lies[0].spot) + (low - lens.place(lies[0].spot)) * calm
    }

    /// The silk in the photo: as that grows small it unrolls, the tight bends first, and in the end only a short free end is left, which the air lifts a
    /// little off the earth. It is turned and never moved point by point: so it cannot fold.
    private func inside(_ lies: [SilkPoint], from: SIMD2<Double>, isFree: Bool, on heading: SIMD2<Double>?) -> [SilkPoint] {
        let lens = lens, calm = calm, ways = Self.unrolled(lies, by: calm, to: rests(lies, isFree: isFree, on: heading), isFree: isFree)
        func wide(_ spots: [SIMD2<Double>]) -> Double { spots.reduce(0) { max($0, hypot($1.x - spots[0].x, $1.y - spots[0].y)) } }
        let size = (wide(lies.map(\.spot)) * lens.scale * (1 - calm) + (isFree ? 14 : 4) * calm) / max(wide(ways), 1e-6)
        let thin = ground.map { Self.wide(on: $0.globe) } ?? 2.6, near = pow(lens.scale, 0.9)
        let fine = VoyageGlobe.smooth(share, 0.3, 0.95), behind = 1 - VoyageGlobe.smooth(share, 0.3, 0.6)
        return zip(lies, ways).map { point, way in
            var made = point
            (made.x, made.y) = (from.x + way.x * size, from.y + way.y * size)
            made.width = point.width * near + (thin * min(point.width / 2, 1) - point.width * near) * fine
            (made.blur, made.hidden) = (point.blur * lens.scale * (1 - fine), point.hidden * behind)
            (made.casts, made.lifted) = (point.casts * behind, point.lifted * lens.scale)
            return made
        }
    }

    /// Where it runs at its beginning and at its end when it is unrolled, as angles counted from the right over the top. It leans to the side to which it
    /// runs in the photo; the smaller that is, the more it just goes on as it came up from the earth, and a free end turns up.
    private func rests(_ lies: [SilkPoint], isFree: Bool, on heading: SIMD2<Double>?) -> SIMD2<Double> {
        let side = lies[lies.count - 1].x >= lies[0].x ? 1.0 : -1
        let high = isFree ? SIMD2(.pi / 2 - 0.2 * side, .pi / 2 - 0.9 * side) : SIMD2(repeating: side > 0 ? 0 : .pi)
        guard let heading else { return high }
        let comes = high.x + remainder(atan2(-heading.y, heading.x) - high.x, 2 * .pi), low = SIMD2(comes, comes + (isFree ? Self.turnsUp(heading) : 0))
        // A silk that goes on lies over the top of its bow until the photo is down.
        let lands = isFree ? VoyageGlobe.smooth(calm, 0.6, 1) : 1 - VoyageGlobe.smooth(hangs / (0.2 * room.height * lens.scale + 8), 0, 1)
        return high + (low - high) * lands
    }

    /// So far a free end turns up from where its silk runs, in radians: to the side it runs to; straight up it goes on straight.
    private static func turnsUp(_ on: SIMD2<Double>) -> Double {
        let side = min(max(on.x / 0.35, -1), 1), up = remainder(.pi / 2 - 0.5 * side - atan2(-on.y, on.x), 2 * .pi)
        return min(max(up, -1.1), 1.1) * (on.y > 0 ? min(abs(on.x) / 0.15, 1) : 1)
    }

    /// The same silk with less of its bends, from its first point on. 0: as it lies. 1: one bow, `rests` at its two ends. Where it comes out of the photo it
    /// turns first and the rest follows, as silk does; if all of it turned at once, it would lie flat on itself for a moment where it has to turn round.
    private static func unrolled(_ lies: [SilkPoint], by calm: Double, to rests: SIMD2<Double>, isFree: Bool) -> [SIMD2<Double>] {
        var turns: [Double] = [], sums = [0.0], steps: [Double] = []
        for (one, next) in zip(lies, lies.dropFirst()) {
            let way = atan2(one.y - next.y, next.x - one.x), last = turns.last ?? way
            turns.append(last + remainder(way - last, 2 * .pi))
            sums.append(sums[sums.count - 1] + turns[turns.count - 1])
            steps.append(hypot(next.x - one.x, next.y - one.y))
        }
        let count = Double(turns.count), reach = 0.25 * count * VoyageGlobe.smooth(calm, 0, 0.6)
        func sum(_ place: Double) -> Double {
            let low = min(Int(place), turns.count - 1)
            return sums[low] + turns[low] * (place - Double(low))
        }
        // The side to which it unrolls is the same all the way.
        let middle = sums[turns.count] / count, whole = (((middle - (rests.x + rests.y) / 2) / (2 * .pi)).rounded()) * 2 * .pi
        var made = [SIMD2(0.0, 0.0)]
        for index in turns.indices {
            let at = Double(index) + 0.5, low = max(at - reach, 0), high = min(at + reach, count)
            let soft = high - low > 1 ? (sum(high) - sum(low)) / (high - low) : turns[index]
            let inner = isFree ? at / count : 1 - abs(2 * at / count - 1), now = 1 - pow(1 - calm, 3 - 2 * inner)
            let turn = soft * (1 - now) + (rests.x + (rests.y - rests.x) * at / count + whole) * now
            made.append(made[index] + SIMD2(cos(turn), -sin(turn)) * steps[index])
        }
        return made
    }

    private static func line(from: SIMD2<Double>, to until: SIMD2<Double>) -> SIMD2<Double>? {
        let way = until - from, far = hypot(way.x, way.y)
        return far > 1 ? way / far : nil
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

    /// The silk on the earth begins with the next trip (`VoyageWeb.isTurned`): a light that comes from the older ones runs back along it. Not yet while it
    /// still lies in the photo as at rest, where it always comes from the left.
    var isTurned: Bool { share > 0.5 && ground?.web.isTurned == true }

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
    func still(isFree: Bool) -> Silk? {
        guard let ground else { return nil }
        let globe = ground.globe.seen(from: -rise.onEarth(0)), web = ground.web.comes + (isFree ? [] : ground.web.goes.dropFirst())
        let points = globe.way(of: web, width: Self.wide(on: globe)).points
        guard let spot = globe.way(of: ground.web.comes, width: Self.wide(on: globe)).points.last?.spot else { return nil }
        let way = SilkWay(points: points.map(faded))
        return Silk(way: (isFree ? way.tapered() : way).shimmering(), end: spot)
    }

    /// So much of that silk is there.
    var lies: Double { VoyageGlobe.smooth(share, 0.35, 0.8) }

    /// While the photo still fills the screen one sees only the silk in it, and that goes on a little way: no second one lies across the words.
    private func comesOut(_ points: [SilkPoint], beside spot: SIMD2<Double>) -> [SilkPoint] {
        let much = VoyageGlobe.smooth(share, 0.04, 0.14)
        return points.map { point in
            var made = point
            made.alpha *= max(much, 1 - VoyageGlobe.smooth(hypot(point.x - spot.x, point.y - spot.y), 10, 90))
            return made
        }
    }
}
#endif
