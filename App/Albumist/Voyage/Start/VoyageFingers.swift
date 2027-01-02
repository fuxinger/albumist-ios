#if ALBUMIST_OWNER
import SwiftUI
import UIKit

/// The fingers on the photos. One pulls at the thread there, while the photos follow it as always. Two take hold of the photo: together it sinks to the earth
/// under them, apart it rises again, always as large as they are apart (`VoyagePinch`).
struct VoyageFingers: UIViewRepresentable {
    let strip: VoyageStrip
    /// From one photo to the next, in points.
    var step: Double
    /// Reduce Motion: let go, the page is at its end at once.
    var isCalm: Bool

    func makeUIView(context: Context) -> VoyageFingersPlace { VoyageFingersPlace(strip) }
    func updateUIView(_ place: VoyageFingersPlace, context: Context) { (place.pinch.step, place.pinch.isCalm) = (step, isCalm) }
}

/// It lies behind the photos, as large as they are: only the fingers that come down in here mean them. They are heard where UIKit hears the page's own
/// finger, on its scroll view. As gestures that SwiftUI put on the photos two fingers were never heard (Mac proof 53299663514, 2 January 2027).
final class VoyageFingersPlace: UIView, UIGestureRecognizerDelegate {
    let pan = UIPanGestureRecognizer(), pinch = VoyagePinchRecognizer(step: 0)
    private let strip: VoyageStrip

    init(_ strip: VoyageStrip) {
        self.strip = strip
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        pinch.place = self
        (pan.delegate, pan.maximumNumberOfTouches, pan.cancelsTouchesInView) = (self, 1, false)
        pan.addTarget(self, action: #selector(pulled))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        joins()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        joins()
    }

    /// The page they lie on hears them, as long as it is there.
    private func joins() {
        let page = window == nil ? nil : VoyagePinchRecognizer.page(around: self)
        for hand in [pan, pinch] where hand.view !== page {
            hand.view?.removeGestureRecognizer(hand)
            page?.addGestureRecognizer(hand)
        }
    }

    /// The thread there gives way to the finger.
    @objc private func pulled() { strip.touch = pan.state == .began || pan.state == .changed ? pan.location(in: self) : nil }

    func isHere(_ touch: UITouch) -> Bool { bounds.contains(touch.location(in: self)) }

    func gestureRecognizer(_ one: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { isHere(touch) }
    func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// It moves the page that lies under the fingers, as a finger that pulls it up does: everything that hangs on that page goes along (`VoyageStart.pulled`).
final class VoyagePinchRecognizer: UIPinchGestureRecognizer, UIGestureRecognizerDelegate {
    /// From one photo to the next, in points.
    var step: Double
    var isCalm = false
    /// Where the photos lie.
    weak var place: VoyageFingersPlace?
    private weak var page: UIScrollView?
    private var pinch: VoyagePinch?
    private var run: (out: VoyagePinch.RunOut, since: CFTimeInterval)?
    private var link: CADisplayLink?
    /// Where it put the page last. Lies that elsewhere, somebody else has moved it.
    private var put: CGFloat?

    init(step: Double) {
        self.step = step
        super.init(target: nil, action: nil)
        delegate = self
        addTarget(self, action: #selector(acts))
    }

    @objc private func acts() {
        // Once a finger is gone the speed may be no number at all.
        let scale = Double(scale), speed = velocity.isFinite ? Double(velocity) : 0
        switch state {
        case .began:
            // It has waited until they moved a little: from there on the photo goes along with them, and nothing jumps.
            self.scale = 1
            begins()
        case .changed: follows(scale)
        case .ended: letsGo(at: scale, speed: speed)
        case .cancelled, .failed: letsGo(at: scale, speed: 0)
        default: break
        }
    }

    // MARK: While the fingers are there

    func begins() {
        stops()
        guard let page = Self.page(around: view) else { return }
        self.page = page
        let scrolls = [page] + Self.scrolls(in: page)
        // One finger came a moment before the other and has moved the page, the photos or the thread already: they let go of it now.
        for pan in scrolls.map(\.panGestureRecognizer) + [place?.pan].compactMap({ $0 }) where pan.state == .began || pan.state == .changed {
            pan.isEnabled = false
            pan.isEnabled = true
        }
        for scroll in scrolls {
            // And the photos go back to where they were.
            let place = Double(scroll.contentOffset.x), rests = step > 0 ? (place / step).rounded() * step : place
            if scroll !== page, scroll.contentSize.width > scroll.bounds.width, abs(place - rests) > 0.5 {
                scroll.setContentOffset(CGPoint(x: rests, y: scroll.contentOffset.y), animated: !isCalm)
            }
        }
        pinch = VoyagePinch(height: Double(page.bounds.height), from: Double(page.contentOffset.y + page.adjustedContentInset.top))
    }

    func follows(_ scale: Double) {
        guard let pinch else { return }
        pulls(to: pinch.way(at: scale))
    }

    func letsGo(at scale: Double, speed: Double) {
        guard let out = pinch?.lets(go: scale, speed: speed) else { return }
        pinch = nil
        guard !isCalm else { return pulls(to: out.to) }
        run = (out, CACurrentMediaTime())
        let link = CADisplayLink(target: VoyagePinchBeat(self), selector: #selector(VoyagePinchBeat.beat(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func pulls(to way: Double) {
        guard let page else { return }
        page.contentOffset.y = CGFloat(way) - page.adjustedContentInset.top
        put = page.contentOffset.y
    }

    // MARK: After they let go

    fileprivate func goesOn(at time: CFTimeInterval) {
        // A finger that moves the page has it, and so has a button that sends it somewhere; a finger that only lies there holds it.
        guard let page, let run, let put, !page.isDragging, abs(page.contentOffset.y - put) < 1 else { return stops() }
        guard !page.isTracking else {
            self.run = (VoyagePinch.RunOut(from: Double(page.contentOffset.y + page.adjustedContentInset.top), to: run.out.to), time)
            return
        }
        let gone = max(time - run.since, 0), isOver = run.out.isOver(after: gone)
        pulls(to: isOver ? run.out.to : run.out.way(after: gone))
        if isOver { stops() }
    }

    private func stops() {
        link?.invalidate()
        (link, run, put) = (nil, nil, nil)
    }

    // MARK: Which page

    /// The scroll view around the photos, which goes upwards.
    static func page(around view: UIView?) -> UIScrollView? {
        guard let view else { return nil }
        return sequence(first: view, next: \.superview).lazy.compactMap { $0 as? UIScrollView }.first
    }

    private static func scrolls(in view: UIView) -> [UIScrollView] {
        var (found, all) = ([UIScrollView](), view.subviews)
        while !all.isEmpty {
            let next = all.removeFirst()
            if let scroll = next as? UIScrollView { found.append(scroll) }
            all += next.subviews
        }
        return found
    }

    // MARK: Beside the other gestures

    func gestureRecognizer(_ one: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { place?.isHere(touch) == true }

    /// Photos that a finger is moving sideways go on with that.
    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard step > 0, let page = Self.page(around: view) else { return false }
        return Self.scrolls(in: page).allSatisfy { scroll in
            let place = Double(scroll.contentOffset.x) / step
            return scroll.contentSize.width <= scroll.bounds.width || abs(place - place.rounded()) < 0.06
        }
    }

    /// Until it begins the page and the photos may move under one of the two fingers, then not any more.
    func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        state == .possible || !(other.view is UIScrollView)
    }
}

/// So the beat does not keep the recogniser alive.
@MainActor
private final class VoyagePinchBeat: NSObject {
    private weak var pinch: VoyagePinchRecognizer?

    init(_ pinch: VoyagePinchRecognizer) { self.pinch = pinch }

    @objc func beat(_ link: CADisplayLink) {
        guard let pinch else { return link.invalidate() }
        pinch.goesOn(at: link.targetTimestamp)
    }
}
#endif
