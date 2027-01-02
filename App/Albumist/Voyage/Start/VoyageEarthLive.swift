#if ALBUMIST_OWNER
import SwiftUI
import UIKit

/// The earth while it moves (A299): its own layer over the still picture. It is drawn when the screen's next picture is put together, so it stands where
/// the page and the silk have it. One finger takes it and turns it, two bring it nearer; a tap opens the large globe.
final class VoyageEarthLive: UIView, UIGestureRecognizerDelegate {
    let earth: VoyageEarth
    private let sheet = CAMetalLayer()
    /// How turning kept up so far.
    private(set) var pace = SilkPace()
    private var link: CADisplayLink?
    private var clock = SilkClock()
    private let pan = UIPanGestureRecognizer(), pinch = UIPinchGestureRecognizer()
    /// So many fingers lie on it.
    private var fingers = 0

    init(_ earth: VoyageEarth) {
        self.earth = earth
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        accessibilityElementsHidden = true
        (sheet.pixelFormat, sheet.framebufferOnly, sheet.isOpaque, sheet.opacity) = (SilkMachine.format, true, false, 0)
        (sheet.presentsWithTransaction, sheet.colorspace) = (true, CGColorSpace(name: CGColorSpace.sRGB))
        layer.addSublayer(sheet)
        pan.maximumNumberOfTouches = 2
        for hand in [pan, pinch] {
            hand.delegate = self
            hand.addTarget(self, action: #selector(handled))
            addGestureRecognizer(hand)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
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

    /// On the earth: the large globe. Beside the one in the hand: the words come back.
    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard let globe = earth.globe else { return }
        let spot = tap.location(in: self), out = hypot(spot.x - globe.centre.x, spot.y - globe.centre.y)
        if out < globe.radius + 8 { earth.opens?() } else { earth.lets(go: 1.1) }
    }

    @objc private func handled() {
        guard let hand = [pan, pinch].first(where: { $0.state == .began || $0.state == .changed }), hand.numberOfTouches > 0 else { return isLeft() }
        let spot = hand.location(in: self)
        // Another finger came or went: what lies between them now is held from here on.
        if hand.numberOfTouches != fingers { isTaken(at: spot, by: hand.numberOfTouches) }
        isMoved(to: spot, near: pinch.state == .changed ? pinch.scale : 1)
        pinch.scale = 1
    }

    func isTaken(at spot: CGPoint, by fingers: Int = 1) {
        guard earth.canBeTaken else { return }
        // One feels that one has it.
        if earth.isStill { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5) }
        self.fingers = fingers
        earth.isTaken(at: SIMD2(spot.x, spot.y))
        begins()
    }

    func isMoved(to spot: CGPoint, near: Double = 1) { if fingers > 0 { earth.isMoved(to: SIMD2(spot.x, spot.y), near: near) } }

    func isLeft() {
        guard fingers > 0 else { return }
        fingers = 0
        earth.isLeft()
    }

    /// It moves by itself: it goes into the hand, runs out under the finger, or goes back.
    func begins() {
        guard link == nil, !SilkView.isTurnedByHand else { return }
        let made = CADisplayLink(target: Beat(self), selector: #selector(Beat.beat(_:)))
        made.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        made.add(to: .main, forMode: .common)
        link = made
    }

    private func rests() {
        clock = SilkClock()
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        pace.rests()
        UserDefaults.standard.set(pace.line, forKey: VoyageEarth.turnKey)
    }

    fileprivate func beat(_ link: CADisplayLink) {
        guard window != nil else { return rests() }
        pace.beats(at: link.timestamp, every: link.targetTimestamp - link.timestamp)
        beats(at: link.targetTimestamp)
    }

    /// Everything as it is at this time.
    func beats(at time: Double) {
        let before = clock.seconds
        clock.goes(to: time)
        if earth.isStill || !earth.beats(clock.seconds - before) { rests() }
    }

    // MARK: Its picture

    private func draw() {
        let from = CACurrentMediaTime()
        guard let brush = earth.brush, let scene = earth.seen, bounds.width > 0, let window,
              UIApplication.shared.applicationState != .background else { return }
        let size = CGSize(width: (bounds.width * scene.scale).rounded(), height: (bounds.height * scene.scale).rounded())
        if sheet.drawableSize != size { (sheet.contentsScale, sheet.drawableSize) = (scene.scale, size) }
        let pass = MTLRenderPassDescriptor()
        guard let paper = sheet.nextDrawable(), let buffer = brush.machine.queue.makeCommandBuffer() else { return }
        pass.colorAttachments[0].texture = paper.texture
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let pen = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        // What lies above it, or still under the screen's foot, is not worked out. It may be a little further up by the time the picture is seen.
        let low = min(max(convert(CGPoint(x: 0, y: window.bounds.height), from: window).y + 120, 1), bounds.height)
        let top = min(max(Int(scene.dusk * scene.scale), 0), Int(size.height) - 1), foot = min(Int((low * scene.scale).rounded(.up)), Int(size.height))
        pen.setScissorRect(MTLScissorRect(x: 0, y: top, width: Int(size.width), height: max(foot - top, 1)))
        brush.draw(scene, with: pen)
        pen.endEncoding()
        buffer.commit()
        buffer.waitUntilScheduled()
        paper.present()
        pace.worked(CACurrentMediaTime() - from)
        earth.isDrawn(scene.globe)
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

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { rests() } else if earth.isLive { changed() }
    }

    // MARK: Beside the page's own movement

    /// It is taken sideways, or with two fingers: up and down the page moves. Once it is in the hand every way is its own.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === pan || recognizer === pinch else { return super.gestureRecognizerShouldBegin(recognizer) }
        let speed = pan.velocity(in: self)
        return earth.canBeTaken && (recognizer === pinch || earth.alone > 0.02 || pan.numberOfTouches > 1 || abs(speed.x) > abs(speed.y))
    }

    func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (one === pan || one === pinch) && (other === pan || other === pinch)
    }

    /// The page waits until this finger has shown where it goes.
    func gestureRecognizer(_ one: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        one === pan && other is UIPanGestureRecognizer && other.view is UIScrollView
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
