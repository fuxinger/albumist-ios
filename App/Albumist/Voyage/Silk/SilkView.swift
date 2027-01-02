#if ALBUMIST_OWNER
import QuartzCore
import UIKit

/// What is seen at a moment, and the photos of it in the chip's memory, by their names.
struct SilkScene {
    var picture = VoyagePicture()
    var prints: [String: SilkPrint] = [:]
}

/// The silk thread over a page: clear where it is not (A299). It draws one picture when it is told to (`show`), or one for every beat of the screen
/// while something moves (`move`), and nothing at all while the thread rests. With a floor it draws the photos there, for the same moment, and the light
/// that falls on them: both are drawn when the screen's next picture is put together, once, so the thread stands where the photo under it stands.
@MainActor
final class SilkView: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }

    private var metal: CAMetalLayer? { layer as? CAMetalLayer }
    private let machine: SilkMachine
    /// Where the photos are; nil: only silk is drawn.
    let floor: SilkFloor?
    private let chip = SilkChipTimes()
    private let field = SilkField()
    private var scene: @MainActor () -> SilkScene = { SilkScene() }
    private var step: (@MainActor (Double) -> Bool)?
    private var link: CADisplayLink?
    private var clock = SilkClock()
    private var measured = SilkPace()
    private var isTilted = false

    /// How it kept up so far.
    var pace: SilkPace {
        var made = measured
        chip.all.forEach { made.drew($0) }
        return made
    }

    init(_ machine: SilkMachine, over floor: SilkFloor? = nil) {
        (self.machine, self.floor) = (machine, floor)
        super.init(frame: .zero)
        metal?.belongs(to: machine, isSolid: false)
        stands()
        floor?.changed = { [weak self] in self?.changed() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Rests like this. `isTilted`: only the hand that holds the iPhone moved.
    func show(_ scene: SilkScene, isTilted: Bool = false) {
        stop()
        self.scene = { scene }
        self.isTilted = isTilted
        changed()
    }

    /// Asks `step` at every beat, with the seconds since the start (`SilkClock`), whether something still moves, and `scene` for the picture when it
    /// is drawn; false: it rests after one more picture.
    func move(_ step: @escaping @MainActor (Double) -> Bool, scene: @escaping @MainActor () -> SilkScene) {
        stop()
        (self.step, self.scene) = (step, scene)
        guard !Self.isTurnedByHand else { return }
        let link = CADisplayLink(target: SilkBeat(self), selector: #selector(SilkBeat.beat(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Whatever the thread hangs on moved before the next beat.
    func changed() { layer.setNeedsDisplay() }

    func stop() {
        link?.invalidate()
        (link, step, clock) = (nil, nil, SilkClock())
        measured.rests()
    }

    var isMoving: Bool { step != nil }
    /// What would be drawn now, for the tests' pictures.
    var now: SilkScene { scene() }
    /// The tests make a film of it: then no beat comes from the screen, they turn it on themselves (`beats`).
    static var isTurnedByHand = false

    fileprivate func beat(_ link: CADisplayLink) {
        guard step != nil else { return stop() }
        measured.beats(at: link.timestamp, every: link.targetTimestamp - link.timestamp)
        beats(at: link.targetTimestamp)
    }

    /// Everything as it is at this time.
    func beats(at time: Double) {
        guard let step else { return }
        clock.goes(to: time)
        if !step(clock.seconds) { stop() }
        layer.setNeedsDisplay()
    }

    override func display(_ layer: CALayer) { draw() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if metal?.fits(bounds.size, scale: traitCollection.displayScale) == true { changed() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { changed() }
    }

    private func draw() {
        guard let metal, window != nil, metal.drawableSize.width > 0, UIApplication.shared.applicationState != .background else { return }
        let from = CACurrentMediaTime(), scene = scene()
        let screen = SilkScreen(width: bounds.width, height: bounds.height, scale: metal.contentsScale, isWide: true)
        guard let buffer = machine.queue.makeCommandBuffer(), let sheet = metal.nextDrawable() else { return }
        let moment = machine.moment(scene, on: screen), ground = floor?.draws(moment, with: buffer)
        // Without a floor its light falls on its own sheet.
        let isAlone = floor == nil, light = isAlone ? machine.light(moment, in: field, with: buffer) : nil
        machine.pass(on: sheet.texture, with: buffer) { machine.draw(silkOf: moment, lit: light, isAlone: isAlone, with: $0) }
        // `@Sendable`: Metal calls it on a thread of its own.
        buffer.addCompletedHandler { @Sendable [chip] in chip.add($0.gpuEndTime - $0.gpuStartTime) }
        buffer.commit()
        buffer.waitUntilScheduled()
        ground?.present()
        sheet.present()
        measured.worked(CACurrentMediaTime() - from)
        if !isMoving { measured.drewOnce(tilted: isTilted) }
    }
}

/// The layer under everything on the page: the photos in the dark, the dark under the words and the silk's light on all of that, black where there is
/// nothing. It draws nothing itself: the silk's view does, and only when something on it changed.
@MainActor
final class SilkFloor: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }

    private var metal: CAMetalLayer? { layer as? CAMetalLayer }
    private let machine: SilkMachine
    /// It is new on the screen or has another size: it has to be drawn.
    fileprivate var changed: (() -> Void)?
    private var drawn: Drawn?
    private let field = SilkField()
    /// How often it was drawn so far, for the tests.
    private(set) var pictures = 0

    private struct Drawn: Equatable {
        var shots: [VoyagePicture.Shot]
        var shade: VoyageShade?
        /// Those of its photos that were there.
        var prints: [ObjectIdentifier]
        /// The silk's light: it moves with the silk.
        var lamps: [SilkLamp]
        var sparks: [SilkSpark]
    }

    init(_ machine: SilkMachine) {
        self.machine = machine
        super.init(frame: .zero)
        metal?.belongs(to: machine, isSolid: true)
        stands()
        (backgroundColor, isOpaque) = (.black, true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// nil: it stands there already as it should.
    fileprivate func draws(_ moment: SilkMachine.Moment, with buffer: any MTLCommandBuffer) -> (any CAMetalDrawable)? {
        guard let metal, window != nil, metal.drawableSize.width > 0 else { return nil }
        let screen = SilkScreen(width: bounds.width, height: bounds.height, scale: metal.contentsScale, isWide: true)
        let moment = screen == moment.screen ? moment : machine.moment(moment.scene, on: screen), picture = moment.scene.picture
        let prints = picture.shots.compactMap { moment.scene.prints[$0.photo].map(ObjectIdentifier.init) }
        let now = Drawn(shots: picture.shots, shade: picture.shade, prints: prints, lamps: moment.lamps, sparks: Array(moment.sparks))
        guard now != drawn, let sheet = metal.nextDrawable() else { return nil }
        (drawn, pictures) = (now, pictures + 1)
        let light = machine.light(moment, in: field, with: buffer)
        machine.pass(on: sheet.texture, isSolid: true, with: buffer) { machine.draw(photosOf: moment, lit: light, with: $0) }
        return sheet
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if metal?.fits(bounds.size, scale: traitCollection.displayScale) == true { isNew() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { isNew() }
    }

    /// The layer may have lost its picture.
    func isNew() {
        drawn = nil
        changed?()
    }
}

private extension UIView {
    /// Nothing one touches or hears.
    func stands() {
        (backgroundColor, isOpaque, isUserInteractionEnabled, isAccessibilityElement) = (.clear, false, false, false)
        accessibilityIgnoresInvertColors = true
    }
}

private extension CAMetalLayer {
    func belongs(to machine: SilkMachine, isSolid: Bool) {
        (device, pixelFormat, framebufferOnly, isOpaque) = (machine.device, SilkMachine.format, true, isSolid)
        colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        // In the same picture of the screen as what moves between the two.
        presentsWithTransaction = true
    }

    /// true: it has another size now.
    func fits(_ size: CGSize, scale: CGFloat) -> Bool {
        let scale = max(1, scale), pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard pixels.width > 0, pixels.height > 0, drawableSize != pixels || contentsScale != scale else { return false }
        (contentsScale, drawableSize) = (scale, pixels)
        return true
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
