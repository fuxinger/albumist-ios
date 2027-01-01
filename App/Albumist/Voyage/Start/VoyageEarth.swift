#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The earth under the photo (A299, Fuchs 31.12.2026: „Wir nehmen unsere Weltkugel“, „Die Erde lässt sich dann auch drehen?“). At rest it is one
/// sharp picture; what it was drawn with is let go of. While the page with it is up, it can be turned: then it is drawn anew for every beat.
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

        /// So much of the glow over the rim is in the picture.
        static let glow = 60.0
        var top: Double { sky.rim - Self.glow }
    }

    /// Between the photo and the earth, for the report.
    static let reportKey = "voyage.earth"
    static let turnKey = "voyage.earthPace"

    /// The picture for `scene`, turned to the newest trip.
    private(set) var still: UIImage?
    /// It is turned, or was left so: the still picture is not seen.
    private(set) var isTurned = false
    /// The newest trip's place and how far in front it is, in points of the page.
    @ObservationIgnored var moved: (@MainActor (VoyageGlobe.Sight?) -> Void)?
    /// A tap on it, or two fingers apart: the large globe.
    @ObservationIgnored var opens: (@MainActor () -> Void)?
    @ObservationIgnored private(set) var scene: VoyageEarthScene?
    @ObservationIgnored private(set) var brush: VoyageEarthBrush?
    @ObservationIgnored private(set) var bundles: [SilkBundle?] = []
    @ObservationIgnored weak var live: VoyageEarthLive?
    @ObservationIgnored private var order: Order?
    @ObservationIgnored private var waking: Task<Void, Never>?

    // MARK: At rest

    func draw(_ order: Order) async {
        guard order != self.order || still == nil else { return }
        let scene = VoyageEarthScene(globe: VoyageGlobe(showing: order.places.last, width: order.width, sky: order.sky).seen(from: order.top),
                                     web: VoyageWeb(through: order.places), countries: order.countries, highContrast: order.highContrast,
                                     size: CGSize(width: order.width, height: order.height - order.top), scale: order.scale)
        let clock = ContinuousClock(), began = clock.now
        guard let machine = await SilkMachine.shared.value, let drawn = await Self.drawn(scene, on: machine), !Task.isCancelled else { return }
        UserDefaults.standard.set("earth \(Int((clock.now - began) / .milliseconds(1))) ms, \(drawn.megabytes) MB", forKey: Self.reportKey)
        sleeps()
        (self.order, self.scene, still) = (order, scene, UIImage(cgImage: drawn.image, scale: order.scale, orientation: .up))
        tells(scene.globe)
    }

    @concurrent
    nonisolated private static func drawn(_ scene: VoyageEarthScene, on machine: SilkMachine) async -> (image: CGImage, megabytes: Int)? {
        guard !Task.isCancelled, let brush = VoyageEarthBrush(width: 4_096, countries: scene.countries, on: machine), !Task.isCancelled,
              let image = brush.picture(scene) else { return nil }
        return (image, brush.textures.megabytes)
    }

    private func tells(_ globe: VoyageGlobe) {
        guard let order, let newest = scene?.web.stops.first else {
            moved?(nil)
            return
        }
        var sight = globe.sight(on: newest)
        sight.y += order.top
        moved?(sight)
    }

    // MARK: Under the finger

    /// The page with the earth is up: what turning needs is made ready, about 50 MB.
    func wakes() {
        guard brush == nil, waking == nil, let scene else { return }
        waking = Task { [weak self] in
            let made = await Self.woken(scene)
            guard !Task.isCancelled, let self else { return }
            waking = nil
            guard let made else { return }
            (brush, bundles) = (made.brush, made.bundles)
        }
    }

    @concurrent
    nonisolated private static func woken(_ scene: VoyageEarthScene) async -> (brush: VoyageEarthBrush, bundles: [SilkBundle?])? {
        guard let machine = await SilkMachine.shared.value, !Task.isCancelled,
              let brush = VoyageEarthBrush(width: 2_700, countries: scene.countries, on: machine) else { return nil }
        return (brush, brush.bundles(scene))
    }

    /// The photo is seen again: the earth stands as it stood, and nothing of it stays in memory but the picture.
    func sleeps() {
        guard waking != nil || brush != nil || isTurned else { return }
        waking?.cancel()
        (waking, brush, bundles, isTurned) = (nil, nil, [], false)
        live?.stands(as: nil)
        if let scene { tells(scene.globe) }
    }

    /// Turned to `globe` now: the thread from the photo goes along.
    func turns(to globe: VoyageGlobe) { tells(globe) }

    /// The first beat is drawn: it takes the still picture's place.
    func isCovered() { isTurned = true }

    /// The line for the diagnostic report.
    static var reportLine: String {
        let kept = UserDefaults.standard
        return "\(kept.string(forKey: reportKey) ?? "earth not drawn yet"), turned: \(kept.string(forKey: turnKey) ?? "never")"
    }
}

/// The earth while it is turned: its own layer over the still picture, clear until the finger comes.
final class VoyageEarthLive: UIView, UIGestureRecognizerDelegate {
    let earth: VoyageEarth
    private let sheet = CAMetalLayer()
    /// How it stands now; nil: as in the still picture.
    private(set) var globe: VoyageGlobe?
    /// How turning kept up so far.
    private(set) var pace = SilkPace()
    private var link: CADisplayLink?
    /// Points a second it still runs after the finger left.
    private var speed = 0.0
    private var isHeld = false
    private var drawn: VoyageGlobe?

    init(_ earth: VoyageEarth) {
        self.earth = earth
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        accessibilityElementsHidden = true
        (sheet.pixelFormat, sheet.framebufferOnly, sheet.isOpaque, sheet.isHidden) = (SilkMachine.format, true, false, true)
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

    /// nil: the still picture is seen again.
    func stands(as globe: VoyageGlobe?) {
        (self.globe, drawn, speed) = (globe, nil, 0)
        rests()
        sheet.isHidden = globe == nil
    }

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
        guard earth.brush != nil, let scene = earth.scene else { return }
        (globe, speed, isHeld) = (globe ?? scene.globe, 0, true)
        begins()
    }

    func isTurned(by way: Double) {
        guard isHeld, let now = globe?.turned(by: way) else { return }
        globe = now
        earth.turns(to: now)
    }

    /// The finger left it: it runs out. `speed`: points a second.
    func isLeft(at speed: Double) {
        isHeld = false
        self.speed = UIAccessibility.isReduceMotionEnabled ? 0 : min(max(speed, -2_400), 2_400)
    }

    private func begins() {
        guard link == nil else { return }
        let made = CADisplayLink(target: Beat(self), selector: #selector(Beat.beat(_:)))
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
        guard let now = globe, window != nil else { return rests() }
        pace.beats(at: link.timestamp, every: link.targetTimestamp - link.timestamp)
        if speed != 0 {
            let seconds = min(link.targetTimestamp - link.timestamp, 0.05), next = now.turned(by: speed * seconds)
            speed *= exp(-seconds / 0.36)
            if abs(speed) < 4 { speed = 0 }
            globe = next
            earth.turns(to: next)
        }
        guard let globe, globe != drawn else { return isHeld || speed != 0 ? () : rests() }
        draw(globe)
    }

    private func draw(_ globe: VoyageGlobe) {
        let from = CACurrentMediaTime()
        guard let brush = earth.brush, var scene = earth.scene, bounds.width > 0,
              UIApplication.shared.applicationState != .background else { return }
        let size = CGSize(width: (bounds.width * scene.scale).rounded(), height: (bounds.height * scene.scale).rounded())
        if sheet.drawableSize != size { (sheet.contentsScale, sheet.drawableSize) = (scene.scale, size) }
        let pass = MTLRenderPassDescriptor()
        guard let paper = sheet.nextDrawable(), let buffer = brush.machine.queue.makeCommandBuffer() else { return }
        pass.colorAttachments[0].texture = paper.texture
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let pen = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        scene.globe = globe
        brush.draw(scene, earth.bundles, with: pen)
        pen.endEncoding()
        buffer.present(paper)
        buffer.commit()
        pace.worked(CACurrentMediaTime() - from)
        drawn = globe
        if sheet.isHidden {
            withoutFading { sheet.isHidden = false }
            earth.isCovered()
        }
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
        if window == nil { rests() }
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

    func makeUIView(context: Context) -> VoyageEarthLive { VoyageEarthLive(earth) }
    func updateUIView(_ view: VoyageEarthLive, context: Context) {}
}
#endif
