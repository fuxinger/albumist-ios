#if ALBUMIST_OWNER
import Observation
import SwiftUI
import UIKit
import AlbumistCore

/// The first opening while it plays (A299, parts I to V): it brings the photos, counts the seconds and asks the film (`VoyageFilm`) for what is seen.
/// It draws on the start page's own two layers, and its last picture is the page's first. It only looks at photos that are on this iPhone, and
/// nothing of it is kept.
@MainActor @Observable
final class VoyageStory {
    enum Phase: Equatable { case words, photos, over }

    private(set) var phase = Phase.words
    /// Seconds since the phase began. While a finger holds the two photos, and while the app is away, no time goes by.
    private(set) var time = 0.0
    /// nil: there are only the words yet.
    private(set) var score: VoyageTaleScore?
    /// Of the two photos of the same place: 0 the newer one, 1 the older one.
    private(set) var blend = 0.0
    /// It went on to its end, where the page is.
    private(set) var isWhole = false
    /// The page's words come already: its photo stands, and only the silk still winds into it.
    private(set) var isComing = false
    /// The way out stands there once the thread does: the first moments belong to it alone.
    private(set) var showsWayOut = false
    /// Where the first sentence ends: the thread's tip is its full stop.
    @ObservationIgnored var stop: SIMD2<Double>?
    /// From where to where the second one goes, in points.
    @ObservationIgnored var second: ClosedRange<Double>?

    let stage: VoyageStage
    let isCalm: Bool
    @ObservationIgnored private let silk: SilkView
    @ObservationIgnored private var film: VoyageFilm
    @ObservationIgnored private var prints: [String: SilkPrint] = [:]
    @ObservationIgnored private var years: (line: Double, gaps: [ClosedRange<Double>])?
    @ObservationIgnored private var beat = 0.0
    /// The person does not want to see it: so long it has been sinking back into the dark.
    private var sinks: Double?
    /// While the photos are brought.
    @ObservationIgnored private var order: Order?
    @ObservationIgnored private var cuts: [String: VoyageCut] = [:]
    /// For the report: how many photos were ready, and how long they took.
    @ObservationIgnored private var bringing = "no photos"
    /// Where the finger is on the two photos, and the one it goes to.
    @ObservationIgnored private var touch: Double?
    @ObservationIgnored private var aim: Double?
    @ObservationIgnored private var pressed = 0.0
    @ObservationIgnored private var free = 0.0

    /// So long the photos are waited for. A test build needs more.
    static var patience = 16.0
    /// The kept numbers of the last one that played, for the report.
    static let paceKey = "voyage.beginningPace"

    /// The one that plays now, for the tests' pictures.
    private(set) static weak var playing: VoyageStory?

    init(stage: VoyageStage, isCalm: Bool, on silk: SilkView) {
        (self.stage, self.isCalm, self.silk) = (stage, isCalm, silk)
        film = VoyageFilm(on: stage, isCalm: isCalm)
    }

    // MARK: The photos

    /// Everything that is asked for from outside.
    struct Order {
        var tale: VoyageTale
        /// The newest trip's photo as the start page has it, and the thread in it there.
        var page: VoyagePhoto
        /// Half the width of the words under each photo, in points.
        var words: [String: Double]
        /// Where the two years stand on their line.
        var years: (line: Double, gaps: [ClosedRange<Double>])?
        var scale: Double
        var source: any CoverSource
        var finder: VoyageCut.Finder?
    }

    /// Brings the photos and begins with them when the words have been read; false: there is nothing to tell with.
    func prepares(_ order: Order) async -> Bool {
        let tale = isCalm ? order.tale.calmed : order.tale, began = ContinuousClock.now
        self.order = order
        defer { (self.order, cuts) = (nil, [:]) }
        await brings(tale, order, until: began + .seconds(Self.patience))
        bringing = "\(cuts.count + 1) of \(tale.photos.count) photos after \(Int((ContinuousClock.now - began) / .milliseconds(1))) ms"
        guard phase == .words, let last = tale.photos.last, last.id == order.page.id.rawValue,
              let left = tale.without(Set(tale.photos.map(\.id)).subtracting(Array(cuts.keys) + [last.id])),
              let made = await Self.film(VoyageTaleScore(left), cuts, order.page, order.words, on: Ground(stage: stage, isCalm: isCalm)) else { return false }
        // They are read in peace.
        while phase == .words, time < VoyageFilm.words {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard phase == .words else { return true }
        prints = cuts.compactMapValues(\.print)
        // The newest one's print is the page's own, under both its names.
        (prints[last.id], prints[order.page.name]) = (order.page.print, order.page.print)
        (film, score, years) = (made, made.score, order.years)
        film.since = time
        (phase, time) = (.photos, 0)
        return true
    }

    /// What it is told on; `isCalm`: Reduce Motion.
    private struct Ground: Sendable {
        var stage: VoyageStage
        var isCalm: Bool
    }

    /// How the thread lies in each photo, worked out beside the screen's own work.
    @concurrent
    nonisolated private static func film(_ score: VoyageTaleScore, _ cuts: [String: VoyageCut], _ page: VoyagePhoto, _ words: [String: Double],
                                         on ground: Ground) async -> VoyageFilm? {
        guard let onStage = page.cut.onStage else { return nil }
        let room = page.size.room, stage = ground.stage
        var photos = cuts.reduce(into: [String: VoyageFilm.Photo]()) { $0[$1.key] = $1.value.film(on: stage, words: words[$1.key] ?? 0) }
        photos[page.id.rawValue] = page.cut.film(on: stage, words: words[page.id.rawValue] ?? 0)
        let growth = stage.growth(stage: CGRect(onStage), page: CGRect(page.cut.window), pageHeight: room.height)
        return VoyageFilm(score, photos: photos, newest: .init(rest: page.rest, photo: page.shown, page: SIMD2(room.width, room.height), growth: growth),
                          on: stage, isCalm: ground.isCalm)
    }

    /// Three at a time, the ones it cannot do without first (`VoyageTale.asBrought`); the newest one is there.
    private func brings(_ tale: VoyageTale, _ order: Order, until end: ContinuousClock.Instant) async {
        var quick: Set<String> = []
        for case .quick(let photos) in tale.parts { quick.formUnion(photos.map(\.id)) }
        let stage = stage
        await withTaskGroup(of: Void.self) { group in
            var waiting = tale.asBrought.filter { $0.id != order.page.id.rawValue }[...]
            func next() {
                guard let photo = waiting.popFirst() else { return }
                // Those that hurry past are cut a little coarser.
                let place = VoyageCut.Place(width: stage.width, height: stage.photo, scale: order.scale * (quick.contains(photo.id) ? 0.6 : 1))
                group.addTask { [weak self] in await self?.brings(photo.id, for: place) }
            }
            for _ in 0..<3 { next() }
            while await group.next() != nil {
                if ContinuousClock.now > end || phase != .words { group.cancelAll() } else { next() }
            }
        }
    }

    private func brings(_ photo: String, for place: VoyageCut.Place) async {
        guard let order else { return }
        if case .cut(let made) = await VoyagePhotoLoader.cut(AssetID(photo), for: place, from: order.source, front: order.finder) { cuts[photo] = made }
    }

    // MARK: Time

    func begins() {
        guard phase != .over else { return }
        (beat, Self.playing) = (0, self)
        silk.move({ [weak self] in self?.goesOn(to: $0) ?? false }, scene: { [weak self] in self?.scene ?? SilkScene() })
    }

    /// The tests look at one moment after the other.
    func goes(to time: Double) {
        guard phase == .photos else { return }
        self.time = time
        silk.show(scene)
    }

    /// The person does not want to see it, or there is nothing more to tell: it sinks back into the dark.
    func ends() {
        guard phase != .over, sinks == nil else { return }
        guard silk.isMoving else { return isOver() }
        sinks = 0
    }

    /// Another page is in front of it.
    func breaks() { if phase != .over { isOver() } }

    private func isOver() {
        UserDefaults.standard.set("\(bringing), \(silk.pace.line)", forKey: Self.paceKey)
        phase = .over
        if Self.playing === self { Self.playing = nil }
    }

    /// So long the page's words are ahead of its end. With Reduce Motion the photo itself melts into the page until then.
    var ahead: Double { isCalm ? 0 : VoyageTaleScore.ahead }

    /// The person left the app: that is no picture too late.
    func leaves() { beat = 0 }

    private func goesOn(to now: Double) -> Bool {
        guard phase != .over else { return false }
        // Away from the screen no time goes by.
        let seconds = beat > 0 ? min(max(now - beat, 0), 0.05) : 0
        beat = now
        pressed += ((touch == nil ? 0 : 1) - pressed) * min(1, seconds * 9)
        if let sunk = sinks {
            sinks = sunk + seconds
            guard sunk > 0.35 else { return true }
            isOver()
            return false
        }
        guard !isWaiting(seconds) else { return true }
        time += seconds
        if !showsWayOut, phase == .photos || time > 2.6 { showsWayOut = true }
        guard phase == .photos, let score else { return true }
        let end = isCalm ? score.grows + 1 : score.arrives
        if !isComing, time >= end - ahead { isComing = true }
        guard time >= end else { return true }
        (time, isWhole) = (end, true)
        isOver()
        return false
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
        touch = x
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

    // MARK: The picture

    private var scene: SilkScene {
        guard let stop else { return SilkScene() }
        let hand = touch ?? (0.72 - 0.44 * blend) * stage.width
        let now = VoyageFilm.Now(time: time, stop: stop, second: second, years: years, blend: blend, hand: hand, pressed: pressed)
        let picture = score == nil ? film.dark(now) : film.picture(now)
        return SilkScene(picture: picture.sunk(VoyageGlobe.smooth(sinks ?? 0, 0, 0.35)), prints: prints)
    }

    /// How much of the words is seen: they sink with everything else.
    var words: Double { 1 - VoyageGlobe.smooth(sinks ?? 0, 0, 0.35) }
}
#endif
