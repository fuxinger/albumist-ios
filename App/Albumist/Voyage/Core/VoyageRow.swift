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
    /// So much of the thread one sees before the page it runs into, in points.
    var lead = 12.0
    /// The light at the tip that runs in: how far it reaches, and how strong it is.
    var ahead = (reach: 0.0, strength: 0.0)
    /// The light that runs through the silk now and then while nothing else moves.
    var breath: VoyageBreath?

    /// The silk's fibres go on from page to page without a break. Whatever changes beside it, this page keeps its own.
    mutating func winds(round number: Int) {
        guard let index = pages.firstIndex(where: { $0.number == number }) else { return }
        for later in pages.indices where later > index { pages[later].turn = pages[later - 1].turn + pages[later - 1].rest.turns }
        for earlier in pages.indices.reversed() where earlier < index { pages[earlier].turn = pages[earlier + 1].turn - pages[earlier].rest.turns }
    }

    /// Everything there is to see. `place`: which photo is in the middle, 3.5 is halfway between two; `ground`: the earth under the page and the thread
    /// on it, as it stands now; nil: there is none yet.
    func picture(at place: Double, _ sway: VoyageSway = VoyageSway(), _ rise: VoyageRise? = nil, on ground: VoyageGround? = nil) -> VoyagePicture {
        if let rise, rise.way < 0 { return picture(at: place, sway).stretched(by: -rise.way, height: room.height) }
        var made = VoyagePicture()
        guard let first = pages.first?.number, let last = pages.last?.number else { return made }
        let sink = rise.map { VoyageSink(room: room, rise: $0, ground: ground) }
        if let sink, sink.rise.way > 0, !isCalm {
            sunk(pages[min(max(Int(place.rounded()), first), last) - first], at: place, sway, sink, &made)
            return made
        }
        let low = min(max(Int(place.rounded(.down)), first), last), high = min(max(Int(place.rounded(.up)), low), last)
        let over = min(max(place - Double(low), 0), 1), up = isCalm ? max(rise?.way ?? 0, 0) : 0, way = way(past: low - first...high - first, at: place, sway)
        if up < room.height {
            for number in low...high { shot(pages[number - first], at: place, up: up, from: way.tip.map { way.points[$0].spot }).map { made.shots.append($0) } }
            made.shade = shade(pages[low - first], pages[high - first], over, up: up)
        }
        guard !isCalm else {
            still(low - first, high - first, over, sink, &made)
            return made
        }
        silk(way, at: place, sway, &made)
        return made
    }

    /// Pulled up: only the photo in the middle is left, and it sinks along its silk into its place on the earth.
    private func sunk(_ page: Page, at place: Double, _ sway: VoyageSway, _ sink: VoyageSink, _ made: inout VoyagePicture) {
        guard let index = pages.firstIndex(of: page) else { return }
        let whole = way(past: index...index, at: place, sway), first = whole.from[index] ?? 0, last = first + page.rest.points.count - 1
        made.isAbove = sink.isAbove
        made.shade = sink.shade(shade(page, page, 0, up: 0))
        shot(page, at: place, up: 0, from: whole.tip.map { whole.points[$0].spot }).flatMap(sink.shot).map { made.shots.append($0) }
        let grown = whole.tip.map { min(max(Double($0 - first) / Double(max(last - first, 1)), 0), 1) } ?? 1
        let silk = sink.silk(Array(whole.points[first...last]), isFree: page.rest.isFree, grown: grown)
        guard silk.way.points.count > 1 else { return }
        let cover = page.photo.flatMap { photo in
            page.rest.isBehind ? made.shots.first.map { VoyagePicture.Cover(photo: photo.name, place: $0.place, part: $0.part) } : nil
        }
        var thread = VoyagePicture.Thread(way: silk.way, light: sink.light(light(index, index, at: place, sway)), shadow: Self.shadow(sway.tight), cover: cover)
        thread.glow = glow(silk.way, 0...silk.way.points.count - 1, of: page, sway, held: 0)
        if sink.isTurned { thread.glow.runs = thread.glow.runs.map(\.turned) }
        if let from = silk.loose, let loose = sink.ground?.loose {
            loose.run.map { thread.glow.runs.append(.init(at: from + (1 - from) * $0, strength: 0.8, long: 0.4)) }
            made.sparks.append(VoyageBreath.ember(at: silk.end, loose.flare, seen: loose.out * (silk.way.points.last?.alpha ?? 0)))
        }
        made.threads.append(thread)
        made.sparks += lights(page, end: silk.end, seen: sink.ember)
        // Its place shines as it lands there, and again whenever a light comes to it over the earth.
        sink.home(breath.map { $0.page == page.number ? $0.flare : 0 } ?? 0).map { made.sparks.append($0) }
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
            let lamp = page.grown == nil ? SIMD2(frame.x, frame.y) + page.rest.lamp : tip ?? SIMD2(0, 0)
            made.lamp = SIMD4(lamp.x, lamp.y, (0.1 + 1.5 * page.seen * page.seen) * room.width, 0.82 * (1 - VoyageGlobe.smooth(page.seen, 0.4, 1)))
            (made.light, made.soft) = (1.25 * VoyageGlobe.smooth(page.seen, 0, 0.2), 1 - VoyageGlobe.smooth(page.seen, 0, 0.8))
            // As long as nothing of it is lit it is no hole in the dark either.
            made.solid = VoyageGlobe.smooth(page.seen, 0, 0.1)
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
        /// While it still runs in: its tip.
        var tip: Int?
        var held = 0.0
    }

    private func way(past shown: ClosedRange<Int>, at place: Double, _ sway: VoyageSway) -> Way {
        var made = Way(shown: shown)
        // Two more on each side: the thread comes from there, and however tight it is, it lies the same when a third one comes near.
        for index in max(shown.lowerBound - 2, 0)...min(shown.upperBound + 2, pages.count - 1) {
            let page = pages[index], left = (Double(page.number) - place) * room.step, count = Double(max(page.rest.points.count - 1, 1))
            made.from[index] = max(made.points.count - 1, 0)
            for (number, point) in page.rest.points.enumerated() where number > 0 || made.points.isEmpty {
                var moved = point
                let along = Double(number) / count, inside = page.rest.isFree ? along : sin(.pi * along)
                moved.x += left + sway.lag * inside
                moved.turn += page.turn
                made.points.append(moved)
            }
        }
        // The very first trip's thread comes from before it: one sees where it runs in from.
        if let first = made.points.first, let next = made.points.dropFirst().first, pages[shown.lowerBound].grown != nil, shown.lowerBound == 0 {
            let step = SIMD2(next.x - first.x, next.y - first.y), count = Int(160 / max(hypot(step.x, step.y), 0.5))
            made.points = (1...count).reversed().map { back in
                var point = first
                (point.x, point.y) = (first.x - step.x * Double(back), first.y - step.y * Double(back))
                point.turn -= (next.turn - first.turn) * Double(back)
                return point
            } + made.points
            for index in made.from.keys { made.from[index]? += count }
        }
        made.points = SilkWay(points: made.points).pulled(sway.pull)
        made.held = sway.takes(&made.points)
        if let index = shown.first(where: { pages[$0].grown != nil }), let grown = pages[index].grown, let first = made.from[index], first > 0 {
            // It runs in from the screen's edge, as far away as the photo lies then.
            let one = made.points[first - 1].spot, next = made.points[first].spot, step = max(hypot(next.x - one.x, next.y - one.y), 0.5)
            let begin = max(first - Int(lead / step), 0), last = first + pages[index].rest.points.count - 1
            made.tip = begin + Int(Double(last - begin) * min(max(grown, 0), 1))
        }
        return made
    }

    private func silk(_ whole: Way, at place: Double, _ sway: VoyageSway, _ made: inout VoyagePicture) {
        // Pulled, it lies over the photo and no longer behind anything in it.
        let behind = 1 - VoyageGlobe.smooth(sway.tight, 0.08, 0.6)
        var light = light(whole.shown.lowerBound, whole.shown.upperBound, at: place, sway)
        if let tip = whole.tip, let page = whole.shown.map({ pages[$0] }).first(where: { $0.grown != nil }) {
            // Where it runs in it is brightest, as it brings the photo its light.
            let runs = 1 - VoyageGlobe.smooth(page.seen, 0.45, 1)
            (light.lamp, light.place) = (light.lamp + 1.8 * runs, light.place + (whole.points[tip].spot - light.place) * runs)
        }
        for index in whole.shown {
            let page = pages[index], first = whole.from[index] ?? 0, last = first + page.rest.points.count - 1
            // What runs in comes from the trip before, or from before the first one. Nothing is there yet beyond its tip.
            let tip = min(whole.tip ?? last, last), begin = whole.tip != nil && index == whole.shown.lowerBound ? whole.from[index - 1] ?? 0 : first
            guard tip > begin else { continue }
            var way = whole.points
            for number in first...last { way[number].hidden *= behind }
            if tip < last { for back in 0..<min(24, tip - begin) { way[tip - back].width *= 0.1 + 0.9 * VoyageGlobe.smooth(Double(back), 0, 24) } }
            let cover = page.photo.flatMap { photo in
                behind > 0 && page.rest.isBehind ? VoyagePicture.Cover(photo: photo.name, place: frame(page, at: place, up: 0), part: photo.part) : nil
            }
            var thread = VoyagePicture.Thread(way: SilkWay(points: way), light: light, shadow: Self.shadow(sway.tight), cover: cover)
            thread.part = begin...tip
            thread.glow = glow(thread.way, begin...tip, of: page, sway, held: whole.held)
            made.threads.append(thread)
            made.sparks += lights(page, end: way[last].spot, tip: whole.tip.map { way[min($0, last)].spot })
        }
    }

    /// A hair's shadow on the photo; what is pulled up from it throws a softer one.
    static func shadow(_ tight: Double = 0) -> SilkShadow {
        SilkShadow(beside: SIMD2(0.9, 3.0 + 4 * tight), spread: 1.4 + 1.2 * tight, dark: 0.5 * (1 - 0.6 * tight))
    }

    /// One lamp for both photos: it wanders from one thread's near bend to the next one's, and to the finger that holds the thread.
    private func light(_ low: Int, _ high: Int, at place: Double, _ sway: VoyageSway) -> SilkLight {
        func lamp(_ page: Page) -> SIMD2<Double> { page.rest.lamp + SIMD2((Double(page.number) - place) * room.step, 0) }
        let one = lamp(pages[low]), other = lamp(pages[high]), hold = sway.held
        let rested = one + (other - one) * VoyageGlobe.smooth(place - Double(pages[low].number), 0, 1)
        var made = pages[low].rest.light
        (made.around, made.lamp, made.place) = (made.around - 0.08 * hold, made.lamp + 0.25 * hold, rested + (sway.finger - rested) * hold)
        return made
    }

    /// Reduce Motion: each photo has its own thread, and they melt as the photos do. The one on the earth lies there as that comes.
    private func still(_ low: Int, _ high: Int, _ over: Double, _ sink: VoyageSink?, _ made: inout VoyagePicture) {
        let up = max(sink?.rise.way ?? 0, 0), next = low == high ? 0 : Self.melted(over)
        for (index, seen) in [(low, 1 - next), (high, next)] where seen > 0.01 && up < room.height {
            let page = pages[index], way = VoyageLens(aside: SIMD2(0, -up)).place(SilkWay(points: page.rest.points.map { point in
                var made = point
                made.turn += page.turn
                return made
            })), place = SIMD4(0, -up, room.width, room.height)
            var light = page.rest.light
            light.place.y -= up
            let cover = page.rest.isBehind ? page.photo.map { VoyagePicture.Cover(photo: $0.name, place: place, part: $0.part) } : nil
            var thread = VoyagePicture.Thread(way: way.lost(above: room.top - 68, whole: room.top - 24, by: min(up / 60, 1)), light: light,
                                              shadow: Self.shadow(), cover: cover)
            thread.solid = seen * (page.grown ?? 1)
            made.threads.append(thread)
            if let end = way.points.last { made.sparks += lights(page, end: end.spot, seen: thread.solid) }
        }
        guard let sink, sink.lies > 0.01, let lies = sink.still(isFree: pages[low].rest.isFree) else { return }
        var thread = VoyagePicture.Thread(way: lies.way, light: SilkLight(around: 0.94, lamp: 0.9, place: lies.end, reach: 120), shadow: Self.shadow())
        thread.solid = sink.lies
        made.threads.append(thread)
        made.sparks = [VoyageBreath.ember(at: lies.end, 0.2, seen: sink.lies)]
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
