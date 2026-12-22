import MetalKit
import SwiftUI
import UIKit
import AlbumistCore

/// The earth in SwiftUI: the view Metal draws in, and the fingers on it.
struct EarthSurface: UIViewRepresentable {
    let model: EarthModel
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
        fingers.renderer.isDark = scheme == .dark
        fingers.renderer.highContrast = contrast == .increased
    }

    static func dismantleUIView(_ view: EarthMetalView, coordinator: EarthFingers) { coordinator.renderer.stop() }
}

/// Tells when a finger comes down: what moves stops at once, as in Apple's Maps.
final class EarthMetalView: MTKView {
    var onTouch: () -> Void = {}

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onTouch()
        super.touchesBegan(touches, with: event)
    }
}

/// One finger turns the earth, two make it larger, a tap asks for a trip or a country, two taps bring it nearer.
@MainActor
final class EarthFingers: NSObject {
    private let model: EarthModel
    let renderer: EarthRenderer
    var onTrip: (AlbumistID) -> Void = { _ in }
    private weak var view: EarthMetalView?
    private var radius = 0.0

    init(model: EarthModel) {
        self.model = model
        renderer = EarthRenderer(model: model)
    }

    func attach(to view: EarthMetalView) {
        self.view = view
        view.isMultipleTouchEnabled = true
        view.onTouch = { [model] in model.touched() }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(turn(_:)))
        pan.maximumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(zoom(_:)))
        let twice = UITapGestureRecognizer(target: self, action: #selector(tapTwice(_:)))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        once.require(toFail: twice)
        for recognizer in [pan, pinch, twice, once] {
            recognizer.delegate = self
            view.addGestureRecognizer(recognizer)
        }
        renderer.attach(to: view)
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

    @objc private func zoom(_ pinch: UIPinchGestureRecognizer) {
        switch pinch.state {
        case .began: radius = model.motion.aim.radius
        case .changed: model.pinched(to: radius * pinch.scale)
        case .ended, .cancelled, .failed: model.endPinch()
        default: break
        }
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
}

extension EarthFingers: @preconcurrency UIGestureRecognizerDelegate {
    /// Two fingers turn and zoom at once.
    func gestureRecognizer(_ own: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        own.view === other.view && !(own is UITapGestureRecognizer) && !(other is UITapGestureRecognizer)
    }

    /// The page opens out of its tile, and iOS closes such a page with a pull down or two fingers: on the earth those turn and zoom it.
    /// The swipe from the left edge still goes back.
    func gestureRecognizer(_ own: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard own.view !== other.view, !(own is UITapGestureRecognizer) else { return false }
        return !(other is UIScreenEdgePanGestureRecognizer) && (other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer)
    }
}
