#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// The earth that rises when the photo is pulled up (A299): how it is turned, so the newest trip lies in sight over the words, and where the silk
/// ways between the trips run on it. The app's own globe draws it (`VoyageEarth`), with the same view.
struct VoyageGlobe: Hashable, Sendable {
    /// What of the page is free for it: from its upper rim to where the words begin.
    struct Sky: Hashable, Sendable {
        var rim: Double
        var foot: Double

        init(rim: Double, foot: Double) { (self.rim, self.foot) = (rim, foot) }

        /// On a page as high as the screen, under the clock's row, which ends at `top`: the earth rises between the two round buttons. Where the
        /// screen is low the rows under it need more of it.
        init(top: Double, height: Double) { self.init(rim: top + height * 0.0961, foot: height * (height < 740 ? 0.5 : 0.55)) }
    }

    /// A point of the earth on the screen.
    struct Sight: Hashable, Sendable {
        var x: Double
        var y: Double
        /// 1 in the middle of the earth, 0 at its rim, below 0 behind it.
        var front: Double
    }

    let middle: GeoCoordinate
    let radius: Double
    let centre: SIMD2<Double>
    /// So many times larger than it is once the page is up (`wider`).
    let wide: Double
    private let right, up, back: SIMD3<Double>

    init(middle: GeoCoordinate, radius: Double, centre: SIMD2<Double>, wide: Double = 1) {
        (self.middle, self.radius, self.centre, self.wide) = (middle, radius, centre, wide)
        let longitude = middle.longitude * .pi / 180
        back = Self.vector(middle)
        right = SIMD3(-sin(longitude), cos(longitude), 0)
        up = Self.cross(back, right)
    }

    /// A little wider than the screen: one sees the upper half, as from high above. `place`: where the newest trip was; nil: Europe.
    init(showing place: GeoCoordinate?, width: Double, sky: Sky) {
        let radius = max(width, 1) * 1.045, centre = SIMD2(width / 2, sky.rim + radius)
        let place = place ?? GeoCoordinate(latitude: 46, longitude: 9), high = sky.rim + (sky.foot - sky.rim) * 0.6
        let lift = asin(min(max((centre.y - high) / radius, 0.2), 0.92)) * 180 / .pi
        // Never over a pole: north stays above.
        self.init(middle: GeoCoordinate(latitude: min(max(place.latitude - lift, -86), 40), longitude: Self.turned(place.longitude - 6)),
                  radius: radius, centre: centre)
    }

    /// Seen from so many degrees further east.
    func seen(east degrees: Double) -> VoyageGlobe {
        VoyageGlobe(middle: GeoCoordinate(latitude: middle.latitude, longitude: Self.turned(middle.longitude + degrees)), radius: radius, centre: centre,
                    wide: wide)
    }

    /// So near that it is this many times larger, its rim where it was: „Ganz allmählich beginnt sich der Horizont zu krümmen“ (Fuchs' script).
    func wider(_ times: Double) -> VoyageGlobe {
        VoyageGlobe(middle: middle, radius: radius * times, centre: SIMD2(centre.x, centre.y + radius * (times - 1)), wide: wide * times)
    }

    /// On the way to how another one stands: 0 as this one, 1 as that one.
    func turned(to other: VoyageGlobe, _ share: Double) -> VoyageGlobe {
        let east = remainder(other.middle.longitude - middle.longitude, 360)
        return VoyageGlobe(middle: GeoCoordinate(latitude: middle.latitude + (other.middle.latitude - middle.latitude) * share,
                                                 longitude: Self.turned(middle.longitude + east * share)), radius: radius, centre: centre, wide: wide)
    }

    /// While the page is pulled up, `share` of its way, `other` being how it stood before: in the first half of it this one's place comes to the front, so
    /// the thread has somewhere to go, and the whole way it turns on by `away` degrees. At first one is so near that its rim is almost a line.
    func risen(from other: VoyageGlobe, _ share: Double, away: Double) -> VoyageGlobe {
        other.turned(to: self, Self.smooth(share, 0.04, 0.55)).seen(east: away * (1 - share)).wider(Self.near(share))
    }

    /// How many times larger it is while the page comes up.
    static func near(_ share: Double) -> Double { 1 + 1.3 * pow(1 - min(max(share, 0), 1), 2) }

    /// The finger drew over it sideways, this far in points, and the ground goes along: so many degrees further west it is seen from then.
    func degrees(for way: Double) -> Double {
        // Where the finger lies, well over the middle of the earth.
        let under = min(max(middle.latitude + 35, -60), 60)
        return way / (radius * cos(under * .pi / 180)) * 180 / .pi
    }

    /// The same, in a picture whose upper edge lies at `top`.
    func seen(from top: Double) -> VoyageGlobe { VoyageGlobe(middle: middle, radius: radius, centre: SIMD2(centre.x, centre.y - top), wide: wide) }

    /// The place that lies there on the screen, on a ball of radius 1; nil: nothing of the earth does.
    func place(at spot: SIMD2<Double>) -> SIMD3<Double>? {
        let x = (spot.x - centre.x) / radius, y = (centre.y - spot.y) / radius, left = 1 - x * x - y * y
        return left > 0 ? right * x + up * y + back * left.squareRoot() : nil
    }

    /// What it has in its middle when this place lies there on the screen, north above as ever; nil: it cannot lie there.
    func middle(with place: SIMD3<Double>, at spot: SIMD2<Double>) -> GeoCoordinate? {
        let x = (spot.x - centre.x) / radius, y = (centre.y - spot.y) / radius, flat = hypot(place.x, place.y), deep = max(1 - x * x, 0).squareRoot()
        guard abs(x) < flat, abs(y) < deep else { return nil }
        let beside = asin(x / flat), high = atan2(place.z, flat * cos(beside)) - asin(y / deep)
        return GeoCoordinate(latitude: high * 180 / .pi, longitude: Self.turned((atan2(place.y, place.x) - beside) * 180 / .pi))
    }

    /// Of a place on a ball of radius 1 (`VoyageWeb.stops`).
    func sight(on ball: SIMD3<Double>) -> Sight { sight(of: ball, lifted: 0) }

    private func sight(of point: SIMD3<Double>, lifted: Double) -> Sight {
        let far = radius * (1 + lifted)
        return Sight(x: centre.x + far * (point * right).sum(), y: centre.y - far * (point * up).sum(), front: (point * back).sum())
    }

    /// The thread over the earth as it is seen from here. What is behind the earth is there too, unseen: it keeps its points while the earth turns.
    func way(of thread: [VoyageWeb.Point], width: Double = 2.8) -> SilkWay {
        let sights = thread.map { sight(of: $0.place, lifted: $0.lift) }, haze = haze(over: sights)
        return SilkWay(points: thread.indices.map { index in
            let point = thread[index], sight = sights[index]
            // Behind the earth only what stands out over its rim is seen.
            let seen = (sight.front > 0 ? 1 : Self.smooth(high(sight), 1, 1.02)) * point.alpha * haze[index]
            // Its fibres lie in it once for all, however it is turned.
            return SilkPoint(x: sight.x, y: sight.y, width: width * (0.72 + 0.33 * min(max(sight.front, 0), 1)),
                             alpha: seen * (0.55 + 0.45 * Self.smooth(abs(sight.front), 0, 0.25)), light: 0.72 + 0.24 * Self.smooth(point.lift, 0, 0.05),
                             turn: SilkYarn.turns(along: point.along * radius / wide, width: width))
        })
    }

    /// So far from the earth's middle as it is seen; 1: on its rim.
    private func high(_ sight: Sight) -> Double { hypot(sight.x - centre.x, sight.y - centre.y) / radius }

    /// A bow that rises over the rim and comes down behind the earth would be a needle as long as one looks along it. It is lost in the haze up there then;
    /// its way down comes out of it the more one sees the bow from its side.
    private func haze(over thread: [Sight]) -> [Double] {
        let high = thread.map { high($0) }
        var made = [Double](repeating: 1, count: thread.count), from = 0
        while let first = high[from...].firstIndex(where: { $0 > 1 }) {
            let next = high[first...].firstIndex { $0 <= 1 } ?? high.count, top = (first..<next).max { high[$0] < high[$1] } ?? first
            from = next
            let goes = [first, next - 1].map { thread[$0].front < 0 }
            guard goes[0] || goes[1] else { continue }
            func beside(_ end: Int) -> Double {
                let (one, other) = (thread[top], thread[end])
                let turn = atan2(one.x - centre.x, centre.y - one.y) - atan2(other.x - centre.x, centre.y - other.y)
                return abs(remainder(turn, 2 * .pi)) * radius
            }
            let wide = zip([first, next - 1], goes).filter(\.1).map { beside($0.0) }.min() ?? 0
            let lost = (1 - Self.smooth(wide, 9, 22)) * Self.smooth(high[top] - 1, 0, 0.02)
            for index in first..<next {
                let isBehind = index < top ? goes[0] : index > top ? goes[1] : true
                made[index] = 1 - lost * (isBehind ? 1 : Self.smooth((high[index] - 1) / (high[top] - 1), 0.3, 1))
            }
        }
        return made
    }

    /// The lights of the places, those in sight, and how bright each is: towards the rim they fade.
    func lights(of web: VoyageWeb) -> [(sight: Sight, light: Double)] {
        web.stops.map { (sight(on: $0.place), $0.light) }.filter { $0.0.front > 0.05 }
    }

    // MARK: On a ball

    static func vector(_ place: GeoCoordinate) -> SIMD3<Double> {
        let latitude = place.latitude * .pi / 180, longitude = place.longitude * .pi / 180
        return SIMD3(cos(latitude) * cos(longitude), cos(latitude) * sin(longitude), sin(latitude))
    }

    static func cross(_ one: SIMD3<Double>, _ other: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(one.y * other.z - one.z * other.y, one.z * other.x - one.x * other.z, one.x * other.y - one.y * other.x)
    }

    static func unit(_ vector: SIMD3<Double>) -> SIMD3<Double> { vector / max((vector * vector).sum().squareRoot(), 1e-12) }

    static func angle(_ one: SIMD3<Double>, _ other: SIMD3<Double>) -> Double {
        let across = cross(one, other)
        return atan2((across * across).sum().squareRoot(), (one * other).sum())
    }

    private static func turned(_ longitude: Double) -> Double { remainder(longitude, 360) }
    static func smooth(_ value: Double, _ from: Double, _ until: Double) -> Double {
        let share = min(max((value - from) / (until - from), 0), 1)
        return share * share * (3 - 2 * share)
    }
}

/// The page while it is pulled up: the photo above goes, the earth below comes, each at its own speed (A299).
struct VoyageRise: Hashable, Sendable {
    /// How high the photo's page is, and how far it is pulled up, in points.
    var height: Double
    var way = 0.0
    /// Reduce Motion: photo and earth go exactly as the finger does.
    var isCalm = false
    /// Where the earth's upper rim stands once the page is up (`VoyageGlobe.Sky`), on an iPhone 18 Pro.
    var rim = 146.0

    /// Of the photo's page: 0 one sees the photo, 1 the earth.
    var share: Double { height > 0 ? min(max(way / height, 0), 1) : 0 }

    /// The photo goes slower than the finger, the earth too: it stands behind.
    static let photo = 0.78
    private var earth: Double { height > 0 ? 1 - (rim + Self.peek) / height : 0 }
    /// While one sees the photo so much of the earth looks over the page's foot, on every iPhone: on the small one it stood behind the button.
    static let peek = 22.0

    /// Where the photo is, how far up from where it lies at rest.
    var photoUp: Double { isCalm || way < 0 ? way : way * Self.photo }

    /// Where something on the earth stands on the screen, that stands at `y` once the page is up.
    func onEarth(_ y: Double) -> Double {
        let left = height - way
        return y + (left > 0 && !isCalm ? left * earth : left)
    }

    /// Where the page comes to rest when the finger lets it go: at the photo or at the earth, below that wherever it runs out.
    /// `from`: where it stood when the finger came, `aim`: where it would run out by itself.
    static func rest(at aim: Double, from: Double, height: Double) -> Double {
        guard height > 0 else { return aim }
        let step = height * 0.18
        // From further below the first stop is the earth, and a strong pull does not run past it.
        if from > height + 1 { return max(aim, height) }
        if from > height / 2 { return aim >= height ? aim : aim < height - step ? 0 : height }
        return aim > step ? height : 0
    }
}
#endif
