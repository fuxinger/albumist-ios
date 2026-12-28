import SwiftUI
import UIKit

/// Holds an album's canvas on a screen, as large as itself. From the start page (A204) the canvas goes over into the film's screen while it plays and
/// back again: UIKit moves a view at once, in the same picture, so nothing is seen of it.
@MainActor
final class TravelBookCanvasHost: UIView {
    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// It is on the screen and has its size.
    var isReady: Bool { window != nil && bounds.width > 0 && bounds.height > 0 }

    /// It lies exactly over the whole screen: only from there the canvas may go over.
    var fillsScreen: Bool {
        guard let window, isReady else { return false }
        let place = convert(bounds, to: window)
        return abs(place.minX) < 0.5 && abs(place.minY) < 0.5 && abs(place.width - window.bounds.width) < 0.5
            && abs(place.height - window.bounds.height) < 0.5
    }

    func take(_ canvas: TravelBookCanvas) {
        guard canvas.superview !== self else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if bounds.width > 0 { canvas.frame = bounds }
        addSubview(canvas)
        canvas.layoutIfNeeded()
        CATransaction.commit()
    }

    /// Nothing of an album is left here.
    func empty() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for view in subviews { view.removeFromSuperview() }
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        for view in subviews where view.frame != bounds { view.frame = bounds }
    }
}

/// An album's canvas on the film's screen. One that still plays on the start page comes over when its stage says so.
struct TravelBookCanvasView: UIViewRepresentable {
    let canvas: TravelBookCanvas
    var stage: TravelBookStage?

    func makeUIView(context: Context) -> TravelBookCanvasHost {
        let host = TravelBookCanvasHost()
        if let stage, stage.keeps(canvas) { stage.host = host } else { host.take(canvas) }
        return host
    }

    func updateUIView(_ view: TravelBookCanvasHost, context: Context) {}
}

/// Tells the stage when the film's screen is there, and whose view it is.
struct TravelBookScreenFinder: UIViewRepresentable {
    let stage: TravelBookStage

    func makeUIView(context: Context) -> Finder { Finder(stage: stage) }

    func updateUIView(_ view: Finder, context: Context) {}

    @MainActor
    final class Finder: UIView {
        private weak var stage: TravelBookStage?

        init(stage: TravelBookStage) {
            self.stage = stage
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            if let view = presented { return stage?.appeared(on: view) ?? () }
            // Not known yet as a screen over another one: a moment later, then it is simply seen.
            Task { [weak self] in self?.stage?.appeared(on: self?.presented) }
        }

        /// The whole of the film's screen.
        private var presented: UIView? {
            var next: UIResponder? = self
            while let responder = next {
                if let controller = responder as? UIViewController, controller.parent == nil, controller.presentingViewController != nil {
                    return controller.view
                }
                next = responder.next
            }
            return nil
        }
    }
}

/// The film's screen for its stage: found as soon as it is there, and nothing stays halfway when the app leaves it.
struct TravelBookStageScreen: ViewModifier {
    let stage: TravelBookStage?
    /// ✕ and „Fertig“.
    let close: @MainActor () -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .background { if let stage { TravelBookScreenFinder(stage: stage) } }
            .statusBarHidden(stage?.showsStatusBar != true)
            .onChange(of: scenePhase) { if scenePhase != .active { stage?.settle() } }
            #if DEBUG
            .onAppear { stage?.closeForTesting = close }
            #endif
    }
}

/// The film's own buttons come once the album has the screen, and go first.
struct TravelBookStageButtons: ViewModifier {
    let stage: TravelBookStage?

    func body(content: Content) -> some View { content.opacity(stage?.buttons ?? 1) }
}

/// The closing titles go while the photo grows back into the stage.
struct TravelBookStageTitles: ViewModifier {
    let stage: TravelBookStage?

    func body(content: Content) -> some View { content.opacity(stage?.titles ?? 1) }
}

extension EnvironmentValues {
    /// Of the film's screen only the closing titles are left (`TravelBookStage.isLeaving`): what lies under its last picture is gone.
    @Entry var filmIsLeaving = false
}

// MARK: - On the page

/// The place for an album's canvas on the start page. The page gives it its frame, the whole screen from its upper edge; a safe area that is added
/// here as well would move it (`TravelBookCanvasHost.fillsScreen`).
struct TravelBookSlotView: View {
    let host: TravelBookCanvasHost

    var body: some View {
        Slot(host: host)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private struct Slot: UIViewRepresentable {
        let host: TravelBookCanvasHost

        func makeUIView(context: Context) -> TravelBookCanvasHost { host }

        func updateUIView(_ view: TravelBookCanvasHost, context: Context) {}
    }
}

/// The photo on its way from the closing row back into the stage, over that place and in the same frame.
struct TravelBookGrowingView: View {
    let stage: TravelBookStage?

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                if let growing = stage?.growing {
                    let place = growing.place
                    Image(decorative: growing.picture, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: place.width, height: place.height)
                        .clipShape(.rect(cornerRadius: place.corner))
                        .opacity(growing.opacity)
                        .offset(x: place.x - place.width / 2, y: place.y - place.height / 2)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
