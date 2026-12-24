import MetalKit
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The earth in SwiftUI: the view Metal draws in, Apple's map over it once the ground is near, and the fingers on both.
struct EarthSurface: UIViewRepresentable {
    let model: EarthModel
    /// „Orte online genauer bestimmen“ is on: Apple's map may load its pictures (docs/PRIVACY.md).
    var allowsMap: Bool
    var covers: [AlbumistID: AssetID]
    /// A tap on the photo in the middle.
    var onTrip: (AlbumistID) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func makeCoordinator() -> EarthFingers { EarthFingers(model: model) }

    func makeUIView(context: Context) -> EarthMetalView {
        let view = EarthMetalView(frame: .zero, device: nil)
        context.coordinator.attach(to: view)
        update(context.coordinator)
        return view
    }

    func updateUIView(_ view: EarthMetalView, context: Context) { update(context.coordinator) }

    private func update(_ fingers: EarthFingers) {
        fingers.onTrip = onTrip
        fingers.map.covers = covers
        fingers.map.isAllowed = allowsMap
        fingers.renderer.isDark = scheme == .dark
        fingers.renderer.highContrast = contrast == .increased
    }

    static func dismantleUIView(_ view: EarthMetalView, coordinator: EarthFingers) {
        coordinator.map.stop()
        coordinator.renderer.stop()
    }
}

/// Tells when a finger comes down: what moves stops at once, as in Apple's Maps.
final class EarthMetalView: MTKView {
    var onTouch: () -> Void = {}
    /// Apple's legal link on the map, which lies over the earth and leaves all other fingers to it.
    var link: (CGPoint, UIEvent?) -> UIView? = { _, _ in nil }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard super.hitTest(point, with: event) != nil else { return nil }
        return link(point, event) ?? self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onTouch()
        super.touchesBegan(touches, with: event)
    }
}

/// One finger pulls the earth round, two make it larger and turn it, a tap asks for a trip or a country, two taps bring it nearer, a tap with
/// two fingers takes it one step back.
@MainActor
final class EarthFingers: NSObject {
    private let model: EarthModel
    let renderer: EarthRenderer
    let map: EarthMap
    var onTrip: (AlbumistID) -> Void = { _ in }
    private weak var view: EarthMetalView?
    private let pinch = UIPinchGestureRecognizer(), rotation = UIRotationGestureRecognizer()

    init(model: EarthModel) {
        self.model = model
        renderer = EarthRenderer(model: model)
        map = EarthMap(model: model)
    }

    func attach(to view: EarthMetalView) {
        self.view = view
        view.isMultipleTouchEnabled = true
        view.onTouch = { [model] in model.touched() }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(turn(_:)))
        pan.maximumNumberOfTouches = 2
        pinch.addTarget(self, action: #selector(hold(_:)))
        rotation.addTarget(self, action: #selector(hold(_:)))
        let twice = UITapGestureRecognizer(target: self, action: #selector(tapTwice(_:)))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        once.require(toFail: twice)
        let back = UITapGestureRecognizer(target: self, action: #selector(tapWithTwo(_:)))
        back.numberOfTouchesRequired = 2
        for recognizer in [pan, pinch, rotation, twice, once, back] {
            recognizer.delegate = self
            view.addGestureRecognizer(recognizer)
        }
        renderer.attach(to: view)
        map.attach(to: view)
        view.link = { [weak map] point, event in map?.legalLink(at: point, with: event) }
    }

    @objc private func turn(_ pan: UIPanGestureRecognizer) {
        guard let view else { return }
        switch pan.state {
        case .began, .changed:
            let way = pan.translation(in: view)
            pan.setTranslation(.zero, in: view)
            model.turned(byX: way.x, y: way.y)
        case .ended:
            let speed = pan.velocity(in: view)
            model.letGo(x: speed.x, y: speed.y)
        case .cancelled, .failed:
            model.letGo(x: 0, y: 0)
        default: break
        }
    }

    /// Zooming and turning are one hold on the earth, whichever of the two iOS recognizes first. With one of the fingers up the other
    /// pulls the earth alone; when a second one is back, the hold begins anew there.
    @objc private func hold(_ recognizer: UIGestureRecognizer) {
        guard let view else { return }
        // Each counts from where it is recognized: the one that joins later never makes the earth jump.
        if recognizer.state == .began { if recognizer === pinch { pinch.scale = 1 } else { rotation.rotation = 0 } }
        let active = [pinch, rotation].filter { $0.state == .began || $0.state == .changed }
        guard !active.isEmpty else { return model.endGrip() }
        guard recognizer.numberOfTouches >= 2 else { return model.endGrip() }
        let point = recognizer.location(in: view), middle = EarthView.Point(x: point.x, y: point.y)
        if model.grip == nil {
            (pinch.scale, rotation.rotation) = (1, 0)
            model.gripped(at: middle)
        }
        model.held(at: middle, scale: active.contains(pinch) ? pinch.scale : 1, rotation: active.contains(rotation) ? rotation.rotation : 0)
    }

    @objc private func tap(_ tap: UITapGestureRecognizer) {
        guard let view else { return }
        let point = tap.location(in: view)
        if let trip = model.tap(atX: point.x, y: point.y) { onTrip(trip) }
    }

    @objc private func tapTwice(_ tap: UITapGestureRecognizer) {
        guard let view else { return }
        let point = tap.location(in: view)
        model.doubleTap(atX: point.x, y: point.y)
    }

    @objc private func tapWithTwo(_ tap: UITapGestureRecognizer) { model.step(nearer: false) }
}

extension EarthFingers: @preconcurrency UIGestureRecognizerDelegate {
    /// Two fingers turn and zoom at once.
    func gestureRecognizer(_ own: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        own.view === other.view && !(own is UITapGestureRecognizer) && !(other is UITapGestureRecognizer)
    }

    /// A tap on Apple's legal link is the map's.
    func gestureRecognizer(_ own: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(own is UITapGestureRecognizer) || touch.view === own.view
    }

    /// The page opens out of its tile, and iOS closes such a page with a pull down or two fingers: on the earth those turn and zoom it.
    /// The swipe from the left edge still goes back.
    func gestureRecognizer(_ own: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard own.view !== other.view, !(own is UITapGestureRecognizer) else { return false }
        return !(other is UIScreenEdgePanGestureRecognizer) && (other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer
            || other is UIRotationGestureRecognizer)
    }
}
