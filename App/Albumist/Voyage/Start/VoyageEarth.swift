#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The earth under the photo (A299, Fuchs 31.12.2026: „Wir nehmen unsere Weltkugel“, „Die Erde lässt sich dann auch drehen?“). While the photo is
/// seen, its rim stands at the foot as one sharp picture. Pulled up, it turns as it rises until the place of the photo's trip lies in front; a finger
/// takes it into the hand (`VoyageGrasp`). For both it is drawn anew with every picture of the screen (`VoyageEarthLive`).
@MainActor @Observable
final class VoyageEarth {
    /// A trip and where it was; nil: nobody knows.
    struct Stop: Hashable {
        var trip: AlbumistID
        var place: GeoCoordinate?
    }

    struct Order: Hashable {
        /// The trips, the oldest first.
        var stops: [Stop]
        /// Their countries shine.
        var countries: [String]
        /// The page, and what of it is free for the earth in the hand.
        var room: VoyageGrasp.Room
        var sky: VoyageGlobe.Sky
        var scale: Double
        var highContrast: Bool
        /// Reduce Motion: it rises without turning and without growing.
        var isCalm: Bool

        /// So much of the glow over the rim is in the picture.
        static let glow = 60.0
        /// Above that there is nothing of it, as long as it stands under the photo.
        var top: Double { sky.rim - Self.glow }
        var size: CGSize { CGSize(width: room.width, height: room.height) }
    }

    /// While it rises it turns by so many degrees.
    nonisolated static let rising = 16.0
    /// How sharp the earth's pictures are that it is drawn with: about 100 MB, as long as the start page is in front.
    nonisolated static let fine = 4_096
    /// Between the photo and the earth, for the report.
    static let reportKey = "voyage.earth"
    static let turnKey = "voyage.earthPace"

    /// How it stands under the photo.
    private(set) var still: UIImage?
    /// For the round button: the same earth by day, and the person's thread on it.
    private(set) var small: UIImage?
    /// Its own layer shows it: the still picture is not seen.
    private(set) var isLive = false
    /// The page has left its photo: only then its shape stands in for it, while it is not drawn yet.
    private(set) var isPulled = false
    /// 0: it lies over the words, which are there. 1: it is in the hand, and they are gone.
    private(set) var alone = 0.0
    /// The trip whose photo one sees; nil: the newest.
    @ObservationIgnored var goal: AlbumistID? { didSet { if goal != oldValue { turnsTheStill() } } }
    /// How it stands now and the thread on it, for whoever lays the silk there.
    @ObservationIgnored var moved: (@MainActor (VoyageGround?) -> Void)?
    /// A tap on it, or two fingers far apart: the large globe.
    @ObservationIgnored var opens: (@MainActor () -> Void)?
    @ObservationIgnored private(set) var brush: VoyageEarthBrush?
    @ObservationIgnored weak var live: VoyageEarthLive?
    @ObservationIgnored private(set) var order: Order?
    /// With the newest trip in front.
    @ObservationIgnored private var scene: VoyageEarthScene?
    @ObservationIgnored private var waking: Task<Void, Never>?
    /// The trip the still picture has in front; nil: the newest. And the next one is being drawn.
    @ObservationIgnored private var front: AlbumistID?
    @ObservationIgnored private var facing: Task<Void, Never>?
    /// The thread to the trip it was last asked for.
    @ObservationIgnored private var thread: (stop: Int?, web: VoyageWeb)?
    /// How far the page is pulled up, 0 to 1, and the earth in the hand.
    @ObservationIgnored private var share = 0.0
    @ObservationIgnored private var grasp: VoyageGrasp?
    /// As its layer shows it.
    @ObservationIgnored private var drawn: VoyageGlobe?

    // MARK: How it stands

    /// As it stands now, in points of the page once that is up. Without what it is drawn with it stays as one sees it.
    var globe: VoyageGlobe? {
        if brush == nil, isLive, let drawn { return drawn }
        return rests.map { grasp?.globe($0) ?? $0 }
    }

    /// The same, and nobody has it in the hand.
    private var rests: VoyageGlobe? {
        guard let order, let stands = showing(front) else { return nil }
        guard !order.isCalm else { return stands }
        return brush == nil ? Self.resting(stands) : (showing(goal) ?? stands).risen(from: stands, share, away: -Self.rising)
    }

    /// While the photo is seen: turned away, and so near that its rim is almost a line.
    nonisolated private static func resting(_ globe: VoyageGlobe) -> VoyageGlobe { globe.seen(east: -rising).wider(VoyageGlobe.near(0)) }

    /// Which of the order's stops that is, below 0: none of them yet; nil: the newest one that has a place.
    private func number(of trip: AlbumistID?) -> Int? { trip.map { trip in order?.stops.lastIndex { $0.trip == trip } ?? -1 } }

    private func place(of trip: AlbumistID?) -> GeoCoordinate? {
        guard let number = number(of: trip) else { return order?.stops.last { $0.place != nil }?.place }
        return number < 0 ? nil : order?.stops[number].place
    }

    /// With this trip's place in front; nil: with the newest one's.
    private func showing(_ trip: AlbumistID?) -> VoyageGlobe? {
        guard let scene, let order else { return nil }
        return place(of: trip).map { scene.globe.turned(to: VoyageGlobe(showing: $0, width: order.room.width, sky: order.sky), 1) } ?? scene.globe
    }

    /// As it is drawn now: the higher it stands, the calmer its rim, and the lights on it come as it rises.
    var seen: VoyageEarthScene? {
        guard var made = scene, let order, let globe else { return nil }
        (made.globe, made.calm) = (globe, Self.restingCalm + 0.3 * VoyageGlobe.smooth(share, 0.1, 0.9))
        (made.tied, made.dusk) = (VoyageGlobe.smooth(share, 0.05, 0.35), order.top * (1 - alone))
        return made
    }
    nonisolated private static let restingCalm = 0.25

    /// Where the thread goes. Reduce Motion: nothing turns as it rises, it is what the still picture has in front.
    private var goes: AlbumistID? { order?.isCalm == false && brush != nil ? goal : front }

    private func web(at stop: Int?) -> VoyageWeb {
        if let thread, thread.stop == stop { return thread.web }
        let made = VoyageWeb(through: order?.stops.map(\.place) ?? [], at: stop)
        thread = (stop, made)
        return made
    }

    /// The page goes up or down.
    func rises(to share: Double) {
        guard share != self.share else { return }
        self.share = share
        if isPulled != (share > 0) { isPulled = share > 0 }
        if share > 0 {
            wakes()
            // The page goes back to its photo: the earth leaves the hand with it.
            if !isUp, !isStill { lets(go: 0.5) }
        } else {
            leavesTheHand()
            if isLive { isLive = false }
            turnsTheStill()
        }
        stands()
    }

    /// The photo rests: at its foot the earth turns to the photo's place, so a pull finds it there, and the thread goes straight down to it.
    private func turnsTheStill() {
        facing?.cancel()
        let trip = goal
        guard share <= 0, let brush, let order, place(of: trip) != place(of: front), var resting = scene, let globe = showing(trip) else { return }
        (resting.globe, resting.calm, resting.tied) = (order.isCalm ? globe : Self.resting(globe), Self.restingCalm, 0)
        facing = Task { [weak self, resting] in
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil, let made = await Self.still(resting, with: brush), !Task.isCancelled,
                  let self, share <= 0 else { return }
            (front, still) = (trip, UIImage(cgImage: made.still, scale: order.scale, orientation: .up))
        }
    }

    @concurrent
    nonisolated private static func still(_ scene: VoyageEarthScene, with brush: VoyageEarthBrush) async -> Made? {
        Task.isCancelled ? nil : brush.picture(scene).map { Made(brush: brush, still: $0) }
    }

    /// The silk goes along, and its layer is drawn anew.
    private func stands() {
        tells()
        if share > 0 { live?.changed() }
    }

    private func tells() {
        guard let order, let globe else {
            moved?(nil)
            return
        }
        // Where the words begin: they slide away under the earth in the hand.
        let foot = order.sky.foot + (order.room.height + 60 - order.sky.foot) * alone
        moved?(VoyageGround(globe: globe, web: web(at: number(of: goes)), foot: foot, loose: grasp?.loose ?? VoyageLoose()))
    }

    /// Its layer holds a picture of it: it takes the still one's place.
    func isDrawn(_ globe: VoyageGlobe) {
        drawn = globe
        if share > 0, !isLive { isLive = true }
    }

    // MARK: In the hand

    private var isUp: Bool { share > 0.995 }
    /// The page is up, and there is something to turn it with.
    var canBeTaken: Bool { brush != nil && grasp != nil && isUp }
    var isStill: Bool { grasp?.isStill != false }
    /// So much of the thread's loose end hangs over it.
    var looseEnd: Double { grasp?.loose.out ?? 0 }

    /// A finger comes, or a second one: `spot` is between them, in points of the page.
    func isTaken(at spot: SIMD2<Double>) {
        guard canBeTaken, let rests else { return }
        grasp?.takes(at: spot, rests)
    }

    /// The ground goes along. `near`: two fingers went apart by so much.
    func isMoved(to spot: SIMD2<Double>, near: Double = 1) {
        guard let rests else { return }
        grasp?.goes(to: spot, near: near, rests)
        stands()
    }

    func isLeft() {
        guard let grasp, grasp.isHeld else { return }
        if grasp.wantsMore { opens?() }
        self.grasp?.leaves()
    }

    /// The words come again, now.
    func lets(go seconds: Double? = nil) { grasp?.lets(go: seconds) }

    /// So much later; false: it rests.
    func beats(_ seconds: Double) -> Bool {
        guard brush != nil, let rests else { return false }
        // An older trip's silk goes on and has no free end.
        let web = web(at: number(of: goes))
        grasp?.ends = web.runsOut == nil ? nil : web
        grasp?.beats(seconds, rests)
        if let now = grasp?.alone, now != alone { alone = now }
        stands()
        return !isStill
    }

    private func leavesTheHand() {
        grasp = order.map { VoyageGrasp(room: $0.room, isCalm: $0.isCalm) }
        if alone != 0 { alone = 0 }
    }

    // MARK: Its pictures

    func draw(_ order: Order) async {
        guard order != self.order || still == nil else { return wakes() }
        let places = order.stops.compactMap(\.place)
        let scene = VoyageEarthScene(globe: VoyageGlobe(showing: places.last, width: order.room.width, sky: order.sky), web: VoyageWeb(through: places),
                                     countries: order.countries, highContrast: order.highContrast, size: order.size, scale: order.scale, dusk: order.top)
        let clock = ContinuousClock(), began = clock.now
        guard let machine = await SilkMachine.shared.value, let made = await Self.drawn(scene, isCalm: order.isCalm, places, on: machine),
              !Task.isCancelled else { return }
        UserDefaults.standard.set("earth \(Int((clock.now - began) / .milliseconds(1))) ms, \(made.brush.textures.megabytes) MB", forKey: Self.reportKey)
        facing?.cancel()
        (self.order, self.scene, brush, front, thread) = (order, scene, made.brush, nil, nil)
        (still, small) = (UIImage(cgImage: made.still, scale: order.scale, orientation: .up), made.small.map { UIImage(cgImage: $0) } ?? small)
        if grasp?.room != order.room || grasp?.isCalm != order.isCalm { leavesTheHand() }
        stands()
        turnsTheStill()
    }

    private struct Made: @unchecked Sendable {
        var brush: VoyageEarthBrush
        var still: CGImage
        var small: CGImage?
    }

    @concurrent
    nonisolated private static func drawn(_ scene: VoyageEarthScene, isCalm: Bool, _ places: [GeoCoordinate], on machine: SilkMachine) async -> Made? {
        guard !Task.isCancelled, let brush = VoyageEarthBrush(width: fine, countries: scene.countries, on: machine), !Task.isCancelled else { return nil }
        var first = scene
        (first.globe, first.calm, first.tied) = (isCalm ? scene.globe : resting(scene.globe), restingCalm, 0)
        return brush.picture(first).map { Made(brush: brush, still: $0, small: brush.small(places)) }
    }

    /// The start page is in front again, or it was let go of: what it is drawn with is read once more.
    func wakes() {
        guard brush == nil, waking == nil, let scene else { return }
        waking = Task { [weak self] in
            let made = await Self.woken(scene)
            guard !Task.isCancelled, let self else { return }
            waking = nil
            guard let made, brush == nil else { return }
            brush = made
            stands()
            turnsTheStill()
            if !isStill { live?.begins() }
        }
    }

    @concurrent
    nonisolated private static func woken(_ scene: VoyageEarthScene) async -> VoyageEarthBrush? {
        guard let machine = await SilkMachine.shared.value, !Task.isCancelled else { return nil }
        return VoyageEarthBrush(width: fine, countries: scene.countries, on: machine)
    }

    /// Another page is in front, or memory runs short: only the pictures stay. One of its layer stays where it is, until the page goes back to the photo.
    func sleeps() {
        waking?.cancel()
        facing?.cancel()
        (waking, brush) = (nil, nil)
    }

    /// The line for the diagnostic report.
    static var reportLine: String {
        let kept = UserDefaults.standard
        return "\(kept.string(forKey: reportKey) ?? "earth not drawn yet"), turned: \(kept.string(forKey: turnKey) ?? "never")"
    }
}
#endif
