#if ALBUMIST_OWNER
import SwiftUI
import UIKit

/// Two fingers on the photo: together it sinks to the earth under them, apart it rises again, always as large as they are apart (`VoyagePinch`).
struct VoyageTwoFingers: UIGestureRecognizerRepresentable {
    /// From one photo to the next, in points.
    var step: Double
    /// Reduce Motion: let go, the page is at its end at once.
    var isCalm: Bool

    func makeUIGestureRecognizer(context: Context) -> VoyagePinchRecognizer {
        let pinch = VoyagePinchRecognizer()
        pinch.delegate = pinch
        (pinch.step, pinch.isCalm) = (step, isCalm)
        return pinch
    }

    func updateUIGestureRecognizer(_ recognizer: VoyagePinchRecognizer, context: Context) { (recognizer.step, recognizer.isCalm) = (step, isCalm) }

    func handleUIGestureRecognizerAction(_ recognizer: VoyagePinchRecognizer, context: Context) { recognizer.acts() }
}

/// It moves the page that lies under the fingers, as a finger that pulls it up does: everything that hangs on that page goes along (`VoyageStart.pulled`).
final class VoyagePinchRecognizer: UIPinchGestureRecognizer, UIGestureRecognizerDelegate {
    var step = 0.0
    var isCalm = false
    private weak var page: UIScrollView?
    private var pinch: VoyagePinch?
    private var run: (out: VoyagePinch.RunOut, since: CFTimeInterval)?
    private var link: CADisplayLink?
    /// Where it put the page last. Lies that elsewhere, somebody else has moved it.
    private var put: CGFloat?

    func acts() {
        // Once a finger is gone the speed may be no number at all.
        let scale = Double(scale), speed = velocity.isFinite ? Double(velocity) : 0
        switch state {
        case .began:
            begins()
            follows(scale)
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
        for scroll in [page] + Self.scrolls(in: page) {
            // One finger came a moment before the other and has moved the page or the photos already: they let go of it now.
            let pan = scroll.panGestureRecognizer
            if pan.state == .began || pan.state == .changed {
                pan.isEnabled = false
                pan.isEnabled = true
            }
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

    /// The scroll view around the photos that goes upwards. SwiftUI puts the recogniser on a view inside that one or on one around it.
    static func page(around view: UIView?) -> UIScrollView? {
        guard let view else { return nil }
        func isPage(_ scroll: UIScrollView) -> Bool { scroll.bounds.height > 0 && scroll.contentSize.height > scroll.bounds.height * 1.5 }
        let above = sequence(first: view, next: \.superview).compactMap { $0 as? UIScrollView }.first { isPage($0) }
        return above ?? scrolls(in: view).first { isPage($0) }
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
