#if ALBUMIST_OWNER
import QuartzCore
import UIKit

/// The silk thread over a photo or over black: clear where it is not. It draws one picture when it is told to (`show`), or one for every beat of
/// the screen while something moves (`move`), and nothing at all while the thread rests. Drawn when the screen's next picture is put together, once,
/// so the thread stands where the photo under it stands.
@MainActor
final class SilkView: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }

    private var metal: CAMetalLayer? { layer as? CAMetalLayer }
    private let machine: SilkMachine
    private let chip = SilkChipTimes()
    /// The thread as it is now.
    private var picture: @MainActor () -> [SilkStrand] = { [] }
    private var step: (@MainActor (Double) -> Bool)?
    private var link: CADisplayLink?
    private var began: Double?
    private var measured = SilkPace()

    /// How it kept up so far.
    var pace: SilkPace {
        var made = measured
        chip.all.forEach { made.drew($0) }
        return made
    }

    init(_ machine: SilkMachine) {
        self.machine = machine
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityIgnoresInvertColors = true
        guard let metal else { return }
        metal.device = machine.device
        metal.pixelFormat = SilkMachine.format
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = false
        metal.framebufferOnly = true
        // In the same picture of the screen as the photo it lies in.
        metal.presentsWithTransaction = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Rests like this.
    func show(_ strands: [SilkStrand]) {
        stop()
        picture = { strands }
        layer.setNeedsDisplay()
    }

    /// Asks `step` at every beat, with the seconds since the start, whether the thread still moves, and `picture` for the thread when it is drawn;
    /// false: it rests after one more picture.
    func move(_ step: @escaping @MainActor (Double) -> Bool, picture: @escaping @MainActor () -> [SilkStrand]) {
        stop()
        (self.step, self.picture) = (step, picture)
        let link = CADisplayLink(target: SilkBeat(self), selector: #selector(SilkBeat.beat(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Whatever the thread hangs on moved before the next beat.
    func changed() { layer.setNeedsDisplay() }

    func stop() {
        link?.invalidate()
        (link, step, began) = (nil, nil, nil)
        measured.rests()
    }

    var isMoving: Bool { link != nil }
    /// The thread as it would be drawn now, for the tests' pictures.
    var strands: [SilkStrand] { picture() }

    fileprivate func beat(_ link: CADisplayLink) {
        guard let step else { return stop() }
        measured.beats(at: link.timestamp, every: link.targetTimestamp - link.timestamp)
        let start = began ?? link.targetTimestamp
        began = start
        if !step(link.targetTimestamp - start) { stop() }
        layer.setNeedsDisplay()
    }

    override func display(_ layer: CALayer) { draw() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metal else { return }
        let scale = max(1, traitCollection.displayScale), size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width > 0, size.height > 0, metal.drawableSize != size || metal.contentsScale != scale else { return }
        (metal.contentsScale, metal.drawableSize) = (scale, size)
        layer.setNeedsDisplay()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { layer.setNeedsDisplay() }
    }

    private func draw() {
        guard let metal, window != nil, metal.drawableSize.width > 0, UIApplication.shared.applicationState != .background else { return }
        let from = CACurrentMediaTime(), scale = metal.contentsScale
        guard let sheet = metal.nextDrawable(), let buffer = machine.queue.makeCommandBuffer() else { return }
        machine.draw(picture(), on: sheet.texture, SilkScreen(width: bounds.width, height: bounds.height, scale: scale), with: buffer)
        // `@Sendable`: Metal calls it on a thread of its own.
        buffer.addCompletedHandler { @Sendable [chip] in chip.add($0.gpuEndTime - $0.gpuStartTime) }
        buffer.commit()
        buffer.waitUntilScheduled()
        sheet.present()
        measured.worked(CACurrentMediaTime() - from)
        if !isMoving { measured.drewOnce() }
    }
}

/// The display link holds its target: so not the view itself, which could never go.
@MainActor
private final class SilkBeat: NSObject {
    private weak var view: SilkView?

    init(_ view: SilkView) { self.view = view }

    @objc func beat(_ link: CADisplayLink) {
        guard let view else { return link.invalidate() }
        view.beat(link)
    }
}

/// How long the graphics chip worked on each picture, told from a thread of Metal's.
private final class SilkChipTimes: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: [Double] = []

    func add(_ time: Double) {
        lock.lock()
        defer { lock.unlock() }
        if seconds.count < 20_000 { seconds.append(time) }
    }

    var all: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return seconds
    }
}
#endif
