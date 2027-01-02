#if ALBUMIST_OWNER
import Foundation

/// The start page at a moment, as it is drawn (A299): the photos side by side in the dark, and the one thread through all of them. At rest a photo
/// fills the screen and the thread lies in it, behind and round what stands there. As soon as a finger pulls, the thread comes out of the photo and
/// tightens, it runs ahead into the dark, and the next photo comes with it, its lights first („vom Faden geholt“, Fuchs 1.1.2027).
struct VoyageRow: Sendable {
    /// One trip's page.
    struct Page: Hashable, Sendable {
        /// The oldest trip's is 0.
        var number: Int
        var rest: VoyageRest
        /// nil: it is not there yet.
        var photo: Photo?
        /// How far its fibres have turned where the thread comes in.
        var turn = 0.0
        /// While it arrives: how far its photo has come out of the dark, and how much of its thread is there, 0 to 1. nil: the thread lay there already.
        var seen = 1.0
        var grown: Double?
    }

    struct Photo: Hashable, Sendable {
        /// Which picture, and which part of it the page shows.
        var name: String
        var part = SIMD4<Double>(0, 0, 1, 1)
        /// So much more of it there is at the page's left and right, in points: a photo only a little aside still fills the screen.
        var spare = SIMD2<Double>(0, 0)
        var tone = VoyageTone()
        var shade = VoyageShade()
    }

    /// Those near the screen, one after the other, the older ones first.
    var pages: [Page]
    var room: VoyageRoom
    /// Reduce Motion: the photos melt into each other where they are, and the silk rests.
    var isCalm = false

    /// Everything there is to see. `place`: which photo is in the middle, 3.5 is halfway between two; `spot`: where the newest trip was, on the earth
    /// as it will stand when the page is up; nil: there is no earth yet.
    func picture(at place: Double, _ sway: VoyageSway = VoyageSway(), _ rise: VoyageRise? = nil, spot: VoyageGlobe.Sight? = nil) -> VoyagePicture {
        if let rise, rise.way < 0 { return picture(at: place, sway).stretched(by: -rise.way, height: room.height) }
        var made = VoyagePicture()
        guard let first = pages.first?.number, let last = pages.last?.number else { return made }
        let low = min(max(Int(place.rounded(.down)), first), last), high = min(max(Int(place.rounded(.up)), low), last)
        let over = min(max(place - Double(low), 0), 1), up = rise?.photoUp ?? 0
        if up < room.height {
            for number in low...high { shot(pages[number - first], at: place, up: up).map { made.shots.append($0) } }
            made.shade = shade(pages[low - first], pages[high - first], over, up: up)
        }
        guard !isCalm else {
            made.threads = still(low - first, high - first, over, rise, spot)
            return made
        }
        let way = way(past: low - first...high - first, at: place, sway, up: up)
        made.threads = silk(way, at: place, sway, rise, spot)
        // The silk warms the photo where the finger has it.
        if way.held > 0 { made.shade?.glow = SIMD4(sway.finger.x, sway.finger.y, 34, 0.5 * way.held) }
        return made
    }

    // MARK: The first picture of a day

    /// So long it takes.
    static let arrives = 1.4

    /// So long after the app was opened: how far the photo has come out of the dark, and how much of the thread is there.
    static func seen(after time: Double) -> Double { 0.2 + 0.8 * VoyageGlobe.smooth(time, 0.05, arrives) }
    private static let grows = (from: 0.1, takes: 0.95)
    /// By then it has run all through the photo: it has it.
    static let caught = grows.from + grows.takes

    /// At first one stands a little nearer.
    private func near(after time: Double) -> Double { isCalm ? 0 : 1 - VoyageTaleScore.softer(time, 0, Self.arrives) }
    func lens(after time: Double) -> VoyageLens { VoyageLens(scale: 1 + 0.05 * near(after: time), centre: SIMD2(room.width / 2, room.height * 0.42)) }

    /// A finger took the photos while this one still arrived, or its photo comes later than its page: the rest of it comes while they move.
    mutating func goesOnArriving(_ number: Int, at time: Double, isLate: Bool) {
        guard let index = pages.firstIndex(where: { $0.number == number }) else { return }
        pages[index].seen = isCalm ? VoyageGlobe.smooth(time, 0, 0.5) : min(Self.seen(after: time), isLate ? VoyageGlobe.smooth(time, 0, 0.15) : 1)
        pages[index].grown = isLate || isCalm ? nil : SilkRun.Pull.growing(from: Self.grows.from, takes: Self.grows.takes, at: time).tip
    }

    /// The app was opened: the thread runs in at once, and where its tip is the photo comes out of the dark. In the end it is the page at rest, point for
    /// point.
    func arriving(_ number: Int, at time: Double) -> VoyagePicture {
        guard var page = pages.first(where: { $0.number == number }) else { return VoyagePicture() }
        var made = VoyagePicture()
        page.seen = isCalm ? VoyageGlobe.smooth(time, 0, 0.5) : Self.seen(after: time)
        made.shade = page.photo?.shade ?? VoyageShade()
        let run = SilkRun(page.rest.points.map { point in
            var made = point
            made.turn += page.turn
            return made
        }, isSpun: true)
        var pull = isCalm ? SilkRun.Pull() : .growing(from: Self.grows.from, takes: Self.grows.takes, at: time)
        pull.wind = near(after: time)
        var way = run.drawn(pull)
        if isCalm { way = way.veiled(page.seen) }
        // Its free end does not turn: there the next day's thread goes on.
        let last = page.rest.turns + page.turn
        way = SilkWay(points: way.points.map { point in
            var made = point
            made.turn += last
            return made
        })
        shot(page, at: Double(number), up: 0, from: (way.points.last ?? page.rest.points.first)?.spot).map { made.shots = [$0] }
        let place = SIMD4(0, 0, room.width, room.height)
        made.threads = [VoyagePicture.Thread(way: way, light: page.rest.light, shadow: Self.shadow(),
                                             cover: page.rest.isBehind ? page.photo.map { .init(photo: $0.name, place: place, part: $0.part) } : nil)]
        return made.seen(through: lens(after: time))
    }

    // MARK: The photos

    /// Where a page's photo stands now.
    private func frame(_ page: Page, at place: Double, up: Double) -> SIMD4<Double> {
        SIMD4(isCalm ? 0 : (Double(page.number) - place) * room.step, -up, room.width, room.height)
    }

    /// A photo beside the middle lies in the dark, and as it is pulled in its lights come first. Pulled up it melts at its foot, where the earth rises.
    /// `tip`: the thread runs into it now.
    private func shot(_ page: Page, at place: Double, up: Double, from tip: SIMD2<Double>? = nil) -> VoyagePicture.Shot? {
        guard let photo = page.photo else { return nil }
        let away = Double(page.number) - place, far = min(abs(away), 1), risen = up / room.height, frame = frame(page, at: place, up: up)
        var made = VoyagePicture.Shot(photo: photo.name, place: frame, part: photo.part, tone: photo.tone)
        (made.corners, made.whole, made.edges) = (0, 1, SIMD4(repeating: 0))
        if risen > 0 {
            made.whole = 1 - VoyageGlobe.smooth(risen, 0, 0.03)
            made.edges.w = 360 * VoyageGlobe.smooth(risen, 0, 0.14)
            // Below it the earth comes up, and is the brighter one.
            made.bright = 1 - 0.25 * risen
        }
        if isCalm { made.solid = page.seen } else if page.seen < 1 {
            // No photo is simply there: its light spreads from the thread.
            let own = page.grown.map { page.rest.points[page.rest.last(grown: $0)].spot } ?? page.rest.lamp, lamp = tip ?? SIMD2(frame.x, frame.y) + own
            made.lamp = SIMD4(lamp.x, lamp.y, (0.1 + 1.5 * page.seen * page.seen) * room.width, 0.82 * (1 - VoyageGlobe.smooth(page.seen, 0.4, 1)))
            (made.light, made.soft) = (1.25 * VoyageGlobe.smooth(page.seen, 0, 0.2), 1 - VoyageGlobe.smooth(page.seen, 0, 0.8))
        }
        guard far > 1e-4 else { return made }
        guard !isCalm else {
            // The newer one comes over the older one.
            if away > 0 { made.solid *= Self.melted(1 - far) }
            return made
        }
        // Where no trip follows, more of the photo comes in, as long as there is some.
        let spare = SIMD2(page.number == pages.first?.number && away > 0 ? photo.spare.x : 0, page.number == pages.last?.number && away < 0 ? photo.spare.y : 0)
        made.place.x -= spare.x
        made.place.z += spare.x + spare.y
        made.part.x -= spare.x / room.width * photo.part.z
        made.part.z += (spare.x + spare.y) / room.width * photo.part.z
        made.light = min(made.light, 1.25 - 0.80 * VoyageGlobe.smooth(far, 0.06, 0.95))
        (made.corners, made.soft) = (0.4 * VoyageGlobe.smooth(far, 0, 0.26), made.soft + 0.9 * VoyageGlobe.smooth(far, 0.35, 1))
        return made
    }

    /// Of two photos that melt into each other: how much of the next one is there.
    private static func melted(_ over: Double) -> Double { VoyageGlobe.smooth(over, 0.2, 0.8) }

    /// The dark under the clock and the words goes over from one photo's to the next one's.
    private func shade(_ one: Page, _ other: Page, _ over: Double, up: Double) -> VoyageShade {
        var made = (one.photo?.shade ?? VoyageShade()).mixed(with: other.photo?.shade ?? VoyageShade(), VoyageGlobe.smooth(over, 0, 1))
        made.up = up / room.height
        return made
    }

    // MARK: The thread

    /// The whole way the thread takes past the screen: which pages are seen, where each one's part of it begins, and how firmly a finger has it, 0 to 1.
    private struct Way {
        var shown: ClosedRange<Int>
        var points: [SilkPoint] = []
        var from: [Int: Int] = [:]
        var held = 0.0
    }

    private func way(past shown: ClosedRange<Int>, at place: Double, _ sway: VoyageSway, up: Double) -> Way {
        var made = Way(shown: shown)
        // One more on each side: the thread comes from there.
        for index in max(shown.lowerBound - 1, 0)...min(shown.upperBound + 1, pages.count - 1) {
            let page = pages[index], left = (Double(page.number) - place) * room.step, count = Double(max(page.rest.points.count - 1, 1))
            made.from[index] = max(made.points.count - 1, 0)
            for (number, point) in page.rest.points.enumerated() where number > 0 || made.points.isEmpty {
                var moved = point
                let along = Double(number) / count, inside = page.rest.isFree ? along : sin(.pi * along)
                moved.x += left + sway.lag * inside
                moved.y -= up
                moved.turn += page.turn
                made.points.append(moved)
            }
        }
        made.points = SilkWay(points: made.points).pulled(sway.pull)
        made.held = sway.takes(&made.points)
        return made
    }

    private func silk(_ whole: Way, at place: Double, _ sway: VoyageSway, _ rise: VoyageRise?, _ spot: VoyageGlobe.Sight?) -> [VoyagePicture.Thread] {
        let up = rise?.photoUp ?? 0, share = rise?.share ?? 0
        // Pulled, it lies over the photo and no longer behind anything in it.
        let behind = (1 - VoyageGlobe.smooth(sway.tight, 0.08, 0.6)) * (1 - VoyageGlobe.smooth(share, 0, 0.25))
        var light = light(whole.shown.lowerBound, whole.shown.upperBound, at: place, sway, up: up), isFalling = false
        var made: [VoyagePicture.Thread] = []
        for index in whole.shown {
            let page = pages[index], first = whole.from[index] ?? 0, last = first + page.rest.points.count - 1
            var way = whole.points
            // Whichever photo it is: its thread comes down to the place on the earth.
            if Double(page.number) == place.rounded(), let rise, let spot, share > 0 {
                way = Array(way.prefix(first)) + VoyageFall.fallen(Array(way[first...last]), to: spot, rise, in: room)
                isFalling = true
                light = VoyageFall.lit(light, at: way[first + (last - first) * 8 / 10].spot, share)
            }
            for number in first...last { way[number].hidden *= behind }
            let grown = page.grown ?? 1, tip = first + page.rest.last(grown: grown)
            if grown < 1 { for back in 0..<min(24, tip - first) { way[tip - back].width *= 0.1 + 0.9 * VoyageGlobe.smooth(Double(back), 0, 24) } }
            let cover = page.photo.flatMap { photo in
                behind > 0 && page.rest.isBehind ? VoyagePicture.Cover(photo: photo.name, place: frame(page, at: place, up: up), part: photo.part) : nil
            }
            let silk = SilkWay(points: way).lost(above: room.top - 38, whole: room.top + 28, by: VoyageGlobe.smooth(share, 0.55, 0.9))
            var thread = VoyagePicture.Thread(way: silk, light: light, shadow: Self.shadow(sway.tight, share), cover: cover)
            thread.part = first...tip
            thread.solid = isFalling ? 1 - VoyageGlobe.smooth(share, 0.5, 0.9) * (1 - VoyageFall.seen(spot)) : 1
            made.append(thread)
        }
        return made
    }

    /// A hair's shadow on the photo; what is pulled up from it throws a softer one.
    static func shadow(_ tight: Double = 0, _ share: Double = 0) -> SilkShadow {
        SilkShadow(beside: SIMD2(0.9, 3.0 + 4 * tight), spread: 1.4 + 1.2 * tight, dark: 0.5 * (1 - 0.6 * tight) * (1 - 0.6 * share))
    }

    /// One lamp for both photos: it wanders from one thread's near bend to the next one's, and to the finger that holds the thread.
    private func light(_ low: Int, _ high: Int, at place: Double, _ sway: VoyageSway, up: Double) -> SilkLight {
        func lamp(_ page: Page) -> SIMD2<Double> { page.rest.lamp + SIMD2((Double(page.number) - place) * room.step, -up) }
        let one = lamp(pages[low]), other = lamp(pages[high]), hold = sway.held
        let rested = one + (other - one) * VoyageGlobe.smooth(place - Double(pages[low].number), 0, 1)
        var made = pages[low].rest.light
        (made.around, made.lamp, made.place) = (made.around - 0.08 * hold, made.lamp + 0.25 * hold, rested + (sway.finger - rested) * hold)
        return made
    }

    /// Reduce Motion: each photo has its own thread, and they melt as the photos do.
    private func still(_ low: Int, _ high: Int, _ over: Double, _ rise: VoyageRise?, _ spot: VoyageGlobe.Sight?) -> [VoyagePicture.Thread] {
        let up = rise?.photoUp ?? 0, next = low == high ? 0 : Self.melted(over)
        var made: [VoyagePicture.Thread] = []
        for (index, seen) in [(low, 1 - next), (high, next)] where seen > 0.01 {
            let page = pages[index]
            let way = SilkWay(points: page.rest.points.map { point in
                var made = point
                (made.y, made.turn) = (point.y - up, point.turn + page.turn)
                return made
            }).lost(above: room.top - 38, whole: room.top + 28, by: VoyageGlobe.smooth(rise?.share ?? 0, 0.55, 0.9))
            let place = SIMD4(0, -up, room.width, room.height)
            var light = page.rest.light
            light.place.y -= up
            var thread = VoyagePicture.Thread(way: way, light: light, shadow: Self.shadow(),
                                              cover: page.rest.isBehind ? page.photo.map { .init(photo: $0.name, place: place, part: $0.part) } : nil)
            thread.solid = seen
            made.append(thread)
        }
        if let fall = VoyageFall.thread(from: room, rise, spot) { made.append(fall) }
        return made
    }
}

extension SilkWay {
    /// The silk is pulled: first its small bends go, then the wide ones, and its ends stay where they are. Below 0 it swings out, and every bend is a
    /// little deeper than it lies. Its points have to lie at the same distance from each other.
    func pulled(_ pull: Double) -> [SilkPoint] {
        guard abs(pull) > 1e-3, points.count > 8, let first = points.first, let next = points.dropFirst().first else { return points }
        let step = max(hypot(next.x - first.x, next.y - first.y), 0.5), reach = (pull > 0 ? 210 * pull : 105) / step
        // Three even means one after the other come very near to the bell curve of this width.
        let half = (sqrt(4 * reach * reach + 1) - 1) / 2
        var across = points.map(\.x), down = points.map(\.y)
        for _ in 0..<3 { (across, down) = (Self.evened(across, half), Self.evened(down, half)) }
        let share = pull > 0 ? 1 : max(1.2 * pull, -0.4)
        return points.indices.map { index in
            var made = points[index]
            made.x += (across[index] - made.x) * share
            made.y += (down[index] - made.y) * share
            return made
        }
    }

    /// The mean of so many neighbours on each side, and of a part of the next ones. Beyond the ends it goes on as if it were turned round there.
    private static func evened(_ values: [Double], _ half: Double) -> [Double] {
        let count = values.count, whole = Int(half), part = half - Double(whole)
        func at(_ index: Int) -> Double {
            if index < 0 { return 2 * values[0] - values[min(-index, count - 1)] }
            return index < count ? values[index] : 2 * values[count - 1] - values[max(2 * (count - 1) - index, 0)]
        }
        var sum = (-whole...whole).reduce(0) { $0 + at($1) }, made = values
        for index in 0..<count {
            made[index] = (sum + part * (at(index - whole - 1) + at(index + whole + 1))) / (2 * half + 1)
            sum += at(index + whole + 1) - at(index - whole)
        }
        return made
    }
}
#endif
