#if ALBUMIST_OWNER
import QuartzCore
import UIKit

/// The silk thread over a photo or over black: clear where it is not. It draws one picture when it is told to (`show`), or one for every beat of
/// the screen while something moves (`move`), and nothing at all while the thread rests.
@MainActor
final class SilkView: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }

    private var metal: CAMetalLayer? { layer as? CAMetalLayer }
    private let machine: SilkMachine
    private let chip = SilkChipTimes()
    private var strands: [SilkStrand] = []
    private var step: (@MainActor (Double) -> [SilkStrand]?)?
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
        self.strands = strands
        draw()
    }

    /// Asks `step` for the thread at every beat, with the seconds since the start; nil: it rests as it was drawn last.
    func move(_ step: @escaping @MainActor (Double) -> [SilkStrand]?) {
        stop()
        self.step = step
        let link = CADisplayLink(target: SilkBeat(self), selector: #selector(SilkBeat.beat(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        (link, step, began) = (nil, nil, nil)
        measured.rests()
    }

    var isMoving: Bool { link != nil }

    fileprivate func beat(_ link: CADisplayLink) {
        guard let step else { return stop() }
        measured.beats(at: link.timestamp, every: link.targetTimestamp - link.timestamp)
        let start = began ?? link.targetTimestamp
        began = start
        guard let next = step(link.targetTimestamp - start) else { return stop() }
        strands = next
        draw()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metal else { return }
        let scale = max(1, traitCollection.displayScale), size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width > 0, size.height > 0, metal.drawableSize != size || metal.contentsScale != scale else { return }
        (metal.contentsScale, metal.drawableSize) = (scale, size)
        draw()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { draw() }
    }

    private func draw() {
        guard let metal, window != nil, metal.drawableSize.width > 0, UIApplication.shared.applicationState != .background else { return }
        let from = CACurrentMediaTime(), scale = metal.contentsScale
        guard let picture = metal.nextDrawable(), let buffer = machine.queue.makeCommandBuffer() else { return }
        machine.draw(strands, on: picture.texture, SilkScreen(width: bounds.width, height: bounds.height, scale: scale), with: buffer)
        // `@Sendable`: Metal calls it on a thread of its own.
        buffer.addCompletedHandler { @Sendable [chip] in chip.add($0.gpuEndTime - $0.gpuStartTime) }
        buffer.commit()
        buffer.waitUntilScheduled()
        picture.present()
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
