#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The earth under the photo (A299, Fuchs 31.12.2026: „Wir nehmen unsere Weltkugel“, „Die Erde lässt sich dann auch drehen?“). While the photo is
/// seen, its rim stands at the foot as one sharp picture. Pulled up, it turns as it rises until the place of the photo's trip lies in front, and then
/// under the finger: for that it is drawn anew with every picture of the screen.
@MainActor @Observable
final class VoyageEarth {
    struct Order: Hashable {
        /// Where the trips were, the oldest first.
        var places: [GeoCoordinate]
        /// Their countries shine.
        var countries: [String]
        var width: Double
        var height: Double
        var sky: VoyageGlobe.Sky
        var scale: Double
        var highContrast: Bool
        /// Reduce Motion: it rises without turning.
        var isCalm: Bool

        /// So much of the glow over the rim is in the picture.
        static let glow = 60.0
        var top: Double { sky.rim - Self.glow }
    }

    /// While it rises it turns by so many degrees.
    static let rising = 16.0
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
    /// Where the photo's trip was; nil: as the newest one.
    @ObservationIgnored var goal: GeoCoordinate? { didSet { if goal != oldValue { turnsTheStill() } } }
    /// The place the thread comes down to and how far in front it is, in points of the page.
    @ObservationIgnored var moved: (@MainActor (VoyageGlobe.Sight?) -> Void)?
    /// A tap on it, or two fingers apart: the large globe.
    @ObservationIgnored var opens: (@MainActor () -> Void)?
    /// With the newest trip in front.
    @ObservationIgnored private(set) var scene: VoyageEarthScene?
    @ObservationIgnored private(set) var brush: VoyageEarthBrush?
    @ObservationIgnored weak var live: VoyageEarthLive?
    @ObservationIgnored private var order: Order?
    @ObservationIgnored private var waking: Task<Void, Never>?
    /// What the still picture has in front; nil: the newest trip's place. And the next one is being drawn.
    @ObservationIgnored private var front: GeoCoordinate?
    @ObservationIgnored private var facing: Task<Void, Never>?
    /// How far the page is pulled up, 0 to 1, and how far a finger turned it, in degrees to the east.
    @ObservationIgnored private var share = 0.0
    @ObservationIgnored private var turned = 0.0

    // MARK: How it stands

    /// So far it is turned away while the photo is seen.
    private var away: Double { order?.isCalm == false ? -Self.rising : 0 }

    /// As it stands now. Without what it is drawn with it stays as the still picture has it.
    var globe: VoyageGlobe? {
        guard let stands = showing(front) else { return nil }
        guard brush != nil else { return stands.seen(east: away) }
        return (showing(goes) ?? stands).risen(from: stands, share, away: away).seen(east: turned)
    }

    /// With this place in front, and not turned away; nil: with the newest trip's.
    private func showing(_ place: GeoCoordinate?) -> VoyageGlobe? {
        guard let scene, let order else { return nil }
        return place.map { scene.globe.turned(to: VoyageGlobe(showing: $0, width: order.width, sky: order.sky), 1) } ?? scene.globe
    }

    /// The higher it stands, the calmer its rim.
    var calm: Double { Self.restingCalm + 0.3 * VoyageGlobe.smooth(share, 0.1, 0.9) }
    nonisolated private static let restingCalm = 0.25
    /// The thread on it comes as it rises.
    var tied: Double { VoyageGlobe.smooth(share, 0.05, 0.35) }

    /// Where the thread comes down to. Reduce Motion: nothing turns under the finger, it is what the still picture has in front.
    private var goes: GeoCoordinate? { order?.isCalm == false && brush != nil ? goal : front }

    /// The page goes up or down.
    func rises(to share: Double) {
        guard share != self.share else { return }
        self.share = share
        if share > 0 {
            wakes()
        } else {
            turned = 0
            live?.isLeft(at: 0)
            if isLive { isLive = false }
            turnsTheStill()
        }
        stands()
    }

    /// The photo rests: at its foot the earth turns to the photo's place, so a pull finds it there, and the thread goes straight down to it.
    private func turnsTheStill() {
        facing?.cancel()
        let place = goal
        guard share <= 0, let brush, let order, var resting = scene, place ?? order.places.last != front ?? order.places.last,
              let globe = showing(place) else { return }
        (resting.globe, resting.calm, resting.tied) = (globe.seen(east: away), Self.restingCalm, 0)
        facing = Task { [weak self, resting] in
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil, let made = await Self.still(resting, with: brush), !Task.isCancelled,
                  let self, share <= 0 else { return }
            (front, still) = (place, UIImage(cgImage: made.still, scale: order.scale, orientation: .up))
        }
    }

    @concurrent
    nonisolated private static func still(_ scene: VoyageEarthScene, with brush: VoyageEarthBrush) async -> Made? {
        Task.isCancelled ? nil : brush.picture(scene).map { Made(brush: brush, still: $0) }
    }

    /// The finger drew over it, in points; or it runs out.
    func turns(by way: Double) {
        guard let scene, brush != nil, way != 0 else { return }
        turned -= scene.globe.degrees(for: way)
        stands()
    }

    /// The thread from the photo goes along, and its layer is drawn anew.
    private func stands() {
        tells()
        if share > 0 { live?.changed() }
    }

    private func tells() {
        guard let order, let place = goes.map(VoyageGlobe.vector) ?? scene?.web.stops.first, var sight = globe?.sight(on: place) else {
            moved?(nil)
            return
        }
        sight.y += order.top
        moved?(sight)
    }

    /// Its layer holds the first picture: it takes the still one's place.
    fileprivate func isDrawn() { if share > 0, !isLive { isLive = true } }

    // MARK: Its pictures

    func draw(_ order: Order) async {
        guard order != self.order || still == nil else { return wakes() }
        let scene = VoyageEarthScene(globe: VoyageGlobe(showing: order.places.last, width: order.width, sky: order.sky).seen(from: order.top),
                                     web: VoyageWeb(through: order.places), countries: order.countries, highContrast: order.highContrast,
                                     size: CGSize(width: order.width, height: order.height - order.top), scale: order.scale)
        let clock = ContinuousClock(), began = clock.now
        guard let machine = await SilkMachine.shared.value,
              let made = await Self.drawn(scene, east: order.isCalm ? 0 : -Self.rising, order.places, on: machine), !Task.isCancelled else { return }
        UserDefaults.standard.set("earth \(Int((clock.now - began) / .milliseconds(1))) ms, \(made.brush.textures.megabytes) MB", forKey: Self.reportKey)
        facing?.cancel()
        (self.order, self.scene, brush, front) = (order, scene, made.brush, nil)
        (still, small) = (UIImage(cgImage: made.still, scale: order.scale, orientation: .up), made.small.map { UIImage(cgImage: $0) } ?? small)
        // The page was pulled up before: it goes on from how the still picture stands.
        turned = away * share
        stands()
        turnsTheStill()
    }

    private struct Made: @unchecked Sendable {
        var brush: VoyageEarthBrush
        var still: CGImage
        var small: CGImage?
    }

    @concurrent
    nonisolated private static func drawn(_ scene: VoyageEarthScene, east: Double, _ places: [GeoCoordinate], on machine: SilkMachine) async -> Made? {
        guard !Task.isCancelled, let brush = VoyageEarthBrush(width: fine, countries: scene.countries, on: machine), !Task.isCancelled else { return nil }
        var resting = scene
        (resting.globe, resting.calm, resting.tied) = (scene.globe.seen(east: east), restingCalm, 0)
        return brush.picture(resting).map { Made(brush: brush, still: $0, small: brush.small(places)) }
    }

    /// The start page is in front again, or it was let go of: what it is drawn with is read once more.
    func wakes() {
        guard brush == nil, waking == nil, let scene else { return }
        waking = Task { [weak self] in
            let made = await Self.woken(scene)
            guard !Task.isCancelled, let self else { return }
            waking = nil
            guard let made, brush == nil else { return }
            (brush, turned) = (made, away * share)
            stands()
            turnsTheStill()
        }
    }

    @concurrent
    nonisolated private static func woken(_ scene: VoyageEarthScene) async -> VoyageEarthBrush? {
        guard let machine = await SilkMachine.shared.value, !Task.isCancelled else { return nil }
        return VoyageEarthBrush(width: fine, countries: scene.countries, on: machine)
    }

    /// Another page is in front, or memory runs short: only the pictures stay.
    func sleeps() {
        waking?.cancel()
        facing?.cancel()
        (waking, brush) = (nil, nil)
        // A picture of its layer stays where it is, until the page goes back to the photo.
        if share <= 0 { turned = 0 }
    }

    /// The line for the diagnostic report.
    static var reportLine: String {
        let kept = UserDefaults.standard
        return "\(kept.string(forKey: reportKey) ?? "earth not drawn yet"), turned: \(kept.string(forKey: turnKey) ?? "never")"
    }
}

/// The earth while it moves: its own layer over the still picture. It is drawn when the screen's next picture is put together, so it stands where the
/// page has it.
final class VoyageEarthLive: UIView, UIGestureRecognizerDelegate {
    let earth: VoyageEarth
    private let sheet = CAMetalLayer()
    /// How turning kept up so far.
    private(set) var pace = SilkPace()
    private var link: CADisplayLink?
    /// Points a second it still runs after the finger left.
    private var speed = 0.0
    private var isHeld = false

    init(_ earth: VoyageEarth) {
        self.earth = earth
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        accessibilityElementsHidden = true
        (sheet.pixelFormat, sheet.framebufferOnly, sheet.isOpaque, sheet.opacity) = (SilkMachine.format, true, false, 0)
        (sheet.presentsWithTransaction, sheet.colorspace) = (true, CGColorSpace(name: CGColorSpace.sRGB))
        layer.addSublayer(sheet)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pulled))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        earth.live = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Together with the still picture's going.
    func isSeen(_ seen: Bool) { withoutFading { sheet.opacity = seen ? 1 : 0 } }

    /// It stands otherwise: it is drawn with the screen's next picture, once.
    func changed() { layer.setNeedsDisplay() }

    override func display(_ layer: CALayer) { draw() }

    // MARK: Under the finger

    @objc private func tapped() { earth.opens?() }

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        if pinch.state == .ended, pinch.scale > 1.15 { earth.opens?() }
    }

    @objc private func pulled(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began: isTaken()
        case .changed:
            isTurned(by: pan.translation(in: self).x)
            pan.setTranslation(.zero, in: self)
        default: isLeft(at: pan.velocity(in: self).x)
        }
    }

    func isTaken() {
        guard earth.brush != nil else { return }
        (speed, isHeld) = (0, true)
        begins()
    }

    func isTurned(by way: Double) { if isHeld { earth.turns(by: way) } }

    /// The finger left it: it runs out. `speed`: points a second.
    func isLeft(at speed: Double) {
        isHeld = false
        self.speed = UIAccessibility.isReduceMotionEnabled ? 0 : min(max(speed, -2_400), 2_400)
    }

    private func begins() {
        guard link == nil else { return }
        let made = CADisplayLink(target: Beat(self), selector: #selector(Beat.beat(_:)))
        made.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        made.add(to: .main, forMode: .common)
        link = made
    }

    private func rests() {
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        pace.rests()
        UserDefaults.standard.set(pace.line, forKey: VoyageEarth.turnKey)
    }

    fileprivate func beat(_ link: CADisplayLink) {
        guard window != nil, isHeld || speed != 0 else { return rests() }
        pace.beats(at: link.timestamp, every: link.targetTimestamp - link.timestamp)
        guard speed != 0 else { return }
        let seconds = min(link.targetTimestamp - link.timestamp, 0.05)
        earth.turns(by: speed * seconds)
        speed *= exp(-seconds / 0.36)
        if abs(speed) < 4 { speed = 0 }
    }

    // MARK: Its picture

    private func draw() {
        let from = CACurrentMediaTime()
        guard let brush = earth.brush, var scene = earth.scene, let globe = earth.globe, bounds.width > 0, let window,
              UIApplication.shared.applicationState != .background else { return }
        let size = CGSize(width: (bounds.width * scene.scale).rounded(), height: (bounds.height * scene.scale).rounded())
        if sheet.drawableSize != size { (sheet.contentsScale, sheet.drawableSize) = (scene.scale, size) }
        let pass = MTLRenderPassDescriptor()
        guard let paper = sheet.nextDrawable(), let buffer = brush.machine.queue.makeCommandBuffer() else { return }
        pass.colorAttachments[0].texture = paper.texture
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let pen = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        // What still lies under the screen's foot is not worked out. It may be a little further up by the time the picture is seen.
        let low = min(max(convert(CGPoint(x: 0, y: window.bounds.height), from: window).y + 120, 1), bounds.height)
        pen.setScissorRect(MTLScissorRect(x: 0, y: 0, width: Int(size.width), height: min(Int((low * scene.scale).rounded(.up)), Int(size.height))))
        (scene.globe, scene.calm, scene.tied) = (globe, earth.calm, earth.tied)
        brush.draw(scene, with: pen)
        pen.endEncoding()
        buffer.commit()
        buffer.waitUntilScheduled()
        paper.present()
        pace.worked(CACurrentMediaTime() - from)
        earth.isDrawn()
    }

    private func withoutFading(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        withoutFading { sheet.frame = bounds }
    }

    /// Only sideways: up and down the page moves.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return super.gestureRecognizerShouldBegin(recognizer) }
        let speed = pan.velocity(in: self)
        return earth.brush != nil && abs(speed.x) > abs(speed.y)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { rests() } else if earth.isLive { changed() }
    }

    /// The display link holds its target: so not the view itself, which could never go.
    @MainActor
    private final class Beat: NSObject {
        private weak var view: VoyageEarthLive?

        init(_ view: VoyageEarthLive) { self.view = view }

        @objc func beat(_ link: CADisplayLink) {
            guard let view else { return link.invalidate() }
            view.beat(link)
        }
    }
}

struct VoyageEarthLiveView: UIViewRepresentable {
    let earth: VoyageEarth
    var isSeen: Bool

    func makeUIView(context: Context) -> VoyageEarthLive { VoyageEarthLive(earth) }
    func updateUIView(_ view: VoyageEarthLive, context: Context) { view.isSeen(isSeen) }
}
#endif
