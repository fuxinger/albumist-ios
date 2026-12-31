#if ALBUMIST_OWNER
import Metal
import Observation
import SwiftUI
import UIKit
import AlbumistCore

/// The first opening while it plays (A299, parts I to V): the words in the dark, then the photos after their score (`VoyageTaleScore`), and the one
/// thread through all of it (`VoyageStage`). It only looks at photos that are on this iPhone, and nothing of it is kept.
@MainActor @Observable
final class VoyageStory {
    enum Phase: Equatable { case words, photos, over }

    private(set) var phase = Phase.words
    /// Seconds since the phase began. While a finger holds the two photos, and while the app is away, no time goes by.
    private(set) var time = 0.0
    private(set) var score: VoyageTaleScore?
    private(set) var pictures: [String: VoyagePhoto] = [:]
    /// The newest trip's photo as the start page has it, and how that lies on the stage.
    private(set) var page: (photo: VoyagePhoto, growth: VoyageStage.Growth)?
    /// Of the two photos of the same place: 0 the newer one, 1 the older one.
    private(set) var blend = 0.0
    /// Where the first sentence ends: the thread's tip is its full stop.
    @ObservationIgnored var stop: SIMD2<Double>?
    /// The line of the years: how high it lies, and where the words stand on it.
    @ObservationIgnored var years: (line: Double, gaps: [ClosedRange<Double>])?

    let stage: VoyageStage
    let isCalm: Bool
    @ObservationIgnored private var poses: [VoyageStage.Pose] = []
    /// How the thread lies in the newest photo on the start page: the opening ends with it.
    @ObservationIgnored private var newest: VoyageRest?
    @ObservationIgnored private var fronts: [Int: any MTLTexture] = [:]
    @ObservationIgnored private var thread: SilkBundle?
    @ObservationIgnored private var yearThread: SilkBundle?
    @ObservationIgnored private weak var view: SilkView?
    @ObservationIgnored private var machine: SilkMachine?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var beat: Double?
    @ObservationIgnored private var pace = SilkPace()
    @ObservationIgnored private var order: Order?
    /// For the report: how many photos were ready, and how long they took.
    @ObservationIgnored private var bringing = "no photos"
    /// The finger on the two photos, or the year it tapped.
    @ObservationIgnored private var touch: (x: Double, since: Double)?
    @ObservationIgnored private var aim: Double?
    @ObservationIgnored private var pressed = 0.0
    @ObservationIgnored private var free = 0.0

    /// So long the words in the dark stand at least, and so long the photos are waited for.
    static let words = 9.0
    static let patience = 16.0
    /// The kept numbers of the last one that played, for the report.
    static let paceKey = "voyage.beginningPace"

    /// The one that plays now, for the tests' pictures.
    private(set) static weak var playing: VoyageStory?

    init(stage: VoyageStage, isCalm: Bool) { (self.stage, self.isCalm) = (stage, isCalm) }

    // MARK: The photos

    /// Everything that is asked for from outside.
    struct Order {
        var tale: VoyageTale
        /// The newest trip's photo on the start page, and how the thread lies in it there.
        var newest: VoyagePhoto
        var rest: VoyageRest
        var screen: CGSize
        var scale: Double
        var source: any CoverSource
        var finder: VoyagePhotos.Finder
    }

    /// Brings the photos and begins with them when the words have been read; false: there is nothing to tell with.
    func prepares(_ order: Order) async -> Bool {
        let tale = isCalm ? order.tale.calmed : order.tale, began = ContinuousClock.now
        self.order = order
        defer { self.order = nil }
        await brings(tale, order, until: began + .seconds(Self.patience))
        bringing = "\(pictures.count) of \(tale.photos.count) photos after \(Int((ContinuousClock.now - began) / .milliseconds(1))) ms"
        guard phase == .words, let left = tale.without(Set(tale.photos.map(\.id)).subtracting(pictures.keys)), let last = left.photos.last,
              let small = pictures[last.id] else { return false }
        let score = VoyageTaleScore(left), growth = stage.growth(stage: small.window, page: order.newest.window,
                                                                 pageHeight: Double(order.screen.height) * order.newest.height)
        poses = poses(for: score, rest: order.rest, growth: growth)
        (page, newest) = ((order.newest, growth), order.rest)
        // They are read in peace.
        while phase == .words, time < Self.words {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard phase == .words else { return true }
        self.score = score
        (phase, time) = (.photos, 0)
        return true
    }

    /// Three at a time, the ones it cannot do without first (`VoyageTale.asBrought`).
    private func brings(_ tale: VoyageTale, _ order: Order, until end: ContinuousClock.Instant) async {
        var quick: Set<String> = []
        for case .quick(let photos) in tale.parts { quick.formUnion(photos.map(\.id)) }
        let stage = stage
        await withTaskGroup(of: Void.self) { group in
            var waiting = tale.asBrought[...]
            func next() {
                guard let photo = waiting.popFirst() else { return }
                // Those that hurry past are cut a little coarser.
                let size = VoyagePhotos.Size(width: stage.width, height: stage.photo, scale: order.scale * (quick.contains(photo.id) ? 0.6 : 1), words: 2,
                                             isStage: true)
                group.addTask { [weak self] in await self?.brings(photo.id, size: size) }
            }
            for _ in 0..<3 { next() }
            while await group.next() != nil {
                if ContinuousClock.now > end || phase == .over { group.cancelAll() } else { next() }
            }
        }
    }

    private func brings(_ photo: String, size: VoyagePhotos.Size) async {
        guard let order else { return }
        let found = await VoyagePhotoLoader.first(of: [AssetID(photo)], size: size, from: order.source, front: order.finder)
        if case .photo(let made)? = found { pictures[photo] = made }
    }

    private func poses(for score: VoyageTaleScore, rest: VoyageRest, growth: VoyageStage.Growth) -> [VoyageStage.Pose] {
        let again = score.again?.scene
        var turned: Bool?
        return score.scenes.enumerated().map { number, scene in
            // Up to the place it comes back to the thread lies on the right, afterwards on the left, where the start page has it.
            let side = again.map { number <= $0 } ?? false ? VoyageStage.Side.right : .left, trip = VoyageHash.of(scene.photo.id)
            switch scene.kind {
            case .arrival: return stage.arriving(rest.knots, growth, share: 0, seen: rest.seen, isBehind: rest.isBehind)
            case .again(let old, _):
                // The same bow in both photos: clear of the people in either, and in front of what stands there.
                let both = people(in: pictures[old.id]) + people(in: pictures[scene.photo.id])
                return stage.leaving(stage.lying(in: trip, people: both, front: nil, side: side, turned: turned), side)
            case .calm, .quick:
                let photo = pictures[scene.photo.id], who = people(in: photo)
                let pose = stage.lying(in: trip, people: who, front: photo?.stand.front, side: side, turned: scene.kind == .quick ? turned : nil)
                turned = pose.isTurned
                return pose
            }
        }
    }

    private func people(in photo: VoyagePhoto?) -> [(head: VoyageBox, body: VoyageBox)] {
        photo.map { VoyageStrip.people(in: $0.stand, width: stage.width, height: stage.photo) } ?? []
    }

    // MARK: Time

    func begins() {
        guard link == nil, phase != .over else { return }
        let link = CADisplayLink(target: VoyageBeat { [weak self] in self?.goesOn(with: $0) }, selector: #selector(VoyageBeat.beat(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
        Self.playing = self
    }

    /// The tests look at one moment after the other.
    func goes(to time: Double) {
        guard phase == .photos else { return }
        self.time = time
        draws()
    }

    /// The start page is there, or the person does not want to see it.
    func ends() {
        if phase != .over { UserDefaults.standard.set("\(bringing), \(pace.line)", forKey: Self.paceKey) }
        link?.invalidate()
        (link, phase) = (nil, .over)
        if Self.playing === self { Self.playing = nil }
    }

    /// The person left the app: that is no picture too late.
    func leaves() { pace.rests() }

    private func goesOn(with link: CADisplayLink) {
        pace.beats(at: link.timestamp, every: link.targetTimestamp - link.timestamp)
        let from = CACurrentMediaTime()
        goesOn(to: link.targetTimestamp)
        pace.worked(CACurrentMediaTime() - from)
    }

    private func goesOn(to now: Double) {
        // Away from the screen no time goes by.
        let seconds = min(max(now - (beat ?? now), 0), 0.05)
        beat = now
        pressed += ((touch == nil ? 0 : 1) - pressed) * min(1, seconds * 9)
        guard isWaiting(seconds) == false else { return draws() }
        time += seconds
        if phase == .photos, let score, time >= (isCalm ? score.grows : score.arrives) { return ends() }
        draws()
    }

    /// At the two photos: whether the person has them in hand, so the tale waits.
    private func isWaiting(_ seconds: Double) -> Bool {
        guard phase == .photos, let again = score?.again, time >= again.stands, time < again.until else {
            (touch, aim) = (nil, nil)
            return false
        }
        guard let aim else {
            blend = VoyageTaleScore.shows(after: time - again.stands)
            return false
        }
        blend += (aim - blend) * min(1, seconds * (touch == nil ? 6 : 16))
        free = touch == nil ? free + seconds : 0
        // Let go: a moment more, then it goes on by itself.
        guard free > 4 else { return true }
        time = max(time, again.until - 0.45)
        return false
    }

    /// A finger lies on the two photos or slides from year to year.
    func touches(_ x: Double) {
        guard isAgain else { return }
        touch = (x, time)
        aim = min(max((0.72 * stage.width - x) / (0.44 * stage.width), 0), 1)
    }

    func letsGo() {
        guard touch != nil else { return }
        touch = nil
        aim = (aim ?? 0) > 0.5 ? 1 : 0
    }

    func chooses(older: Bool) {
        guard isAgain else { return }
        (touch, aim, free) = (nil, older ? 1 : 0, 0)
    }

    var isAgain: Bool {
        guard phase == .photos, let again = score?.again else { return false }
        return time >= again.stands && time < again.until
    }

    // MARK: The thread

    func stands(on view: SilkView, _ machine: SilkMachine) {
        (self.view, self.machine) = (view, machine)
        Task {
            let made = await Self.spun(stage, on: machine)
            (thread, yearThread) = (made.thread, made.years)
        }
    }

    @concurrent
    nonisolated private static func spun(_ stage: VoyageStage, on machine: SilkMachine) async -> (thread: SilkBundle?, years: SilkBundle?) {
        (SilkBundle(stage.yarn, on: machine), SilkBundle(VoyageStage.yearYarn, on: machine))
    }

    private func draws() { view?.show(strands) }

    private var strands: [SilkStrand] {
        guard let thread, let stop else { return [] }
        let dark = stage.rising(to: stop), drift = isCalm ? nil : beat
        guard phase == .photos, let score else {
            let share = isCalm ? 1 : VoyageGlobe.smooth(time, 0.5, 4.0), way = stage.way(from: dark, to: dark, 1, drift: drift).grown(share)
            return [strand(way, thread, solid: isCalm ? VoyageGlobe.smooth(time, 0.5, 2) : 1)]
        }
        let number = score.scene(at: time), there = score.isThere(number, at: time), before = number > 0 ? poses[number - 1] : dark
        var now = poses[number]
        if number == poses.count - 1, let page, let rest = newest {
            now = stage.arriving(rest.knots, page.growth, share: isCalm ? 0 : score.grown(at: time), seen: rest.seen, isBehind: rest.isBehind)
        }
        // With Reduce Motion it goes and comes instead of moving.
        let share = isCalm ? (there < 0.5 ? 0.0 : 1) : there
        var made = strand(stage.way(from: before, to: now, share, drift: drift).tapered(over: 34), thread, solid: isCalm ? abs(there * 2 - 1) : 1)
        made.cover = cover(of: share < 0.5 ? number - 1 : number, score)
        if let again = score.again, number == again.scene, time > again.stands {
            made.light.gold = SilkLight.Gold(place: made.way.points[min(made.way.points.count - 1, Int((time - again.stands) * 210))].spot, reach: 60,
                                             strength: 0.9 * (1 - VoyageGlobe.smooth(time - again.stands, 1.2, 2.2)))
        }
        return [made] + yearStrand(score, number)
    }

    private func strand(_ way: SilkWay, _ bundle: SilkBundle, solid: Double) -> SilkStrand {
        let points = way.points, middle = points[points.count * 6 / 10]
        return SilkStrand(way: way.shimmering(from: 0), bundle: bundle, light: SilkLight(around: 0.62, lamp: 0.9, place: middle.spot, reach: 120),
                          shadows: [SilkShadow(beside: SIMD2(1, 4.5), spread: 1.7, dark: 0.42)], solid: solid)
    }

    private func yearStrand(_ score: VoyageTaleScore, _ number: Int) -> [SilkStrand] {
        guard let years, let yearThread, number == score.again?.scene else { return [] }
        let seen = score.words(of: number, at: time)
        guard seen > 0 else { return [] }
        let hand = touch?.x ?? (0.72 - 0.44 * blend) * stage.width
        let way = stage.years(at: years.line, gaps: years.gaps, touch: hand, pressed: pressed)
        return [SilkStrand(way: way, bundle: yearThread, light: SilkLight(around: 0.6, lamp: 1, place: SIMD2(hand, years.line), reach: 80), solid: seen)]
    }

    /// What stands in front of the thread in a scene's photo.
    private func cover(of number: Int, _ score: VoyageTaleScore) -> SilkStrand.Cover? {
        guard score.scenes.indices.contains(number), poses[number].isBehind else { return nil }
        let isLast = number == score.scenes.count - 1, photo = isLast ? page?.photo : pictures[score.scenes[number].photo.id]
        guard let full = photo?.stand.full, let texture = fronts[number] ?? machine?.picture(of: full) else { return nil }
        if fronts[number] == nil {
            fronts = fronts.filter { abs($0.key - number) <= 1 }
            fronts[number] = texture
        }
        guard isLast, let page else {
            return SilkStrand.Cover(texture: texture, place: SilkCoverPlace(place: SIMD4(0, stage.top, stage.width, stage.photo)))
        }
        let growth = page.growth.grown(isCalm ? 0 : score.grown(at: time))
        return SilkStrand.Cover(texture: texture, place: SilkCoverPlace(place: SIMD4(growth.left, growth.top, stage.width * growth.scale,
                                                                                     stage.height * page.photo.height * growth.scale)))
    }
}

private extension SilkPoint {
    var spot: SIMD2<Double> { SIMD2(x, y) }
}

/// The display link holds its target: so not the story itself.
@MainActor
private final class VoyageBeat: NSObject {
    private let goesOn: (CADisplayLink) -> Void

    init(_ goesOn: @escaping (CADisplayLink) -> Void) { self.goesOn = goesOn }

    @objc func beat(_ link: CADisplayLink) { goesOn(link) }
}
#endif
