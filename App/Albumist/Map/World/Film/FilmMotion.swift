import CoreGraphics
import Observation
import SwiftUI
import AlbumistMap

/// High-frequency 60-Hz frame properties separated from `FilmPlayer`'s low-frequency scene state (`H3`, `Sprint C`),
/// so `FilmStage` and `FilmCaption` are not invalidated on every frame during a photo's 4.5-second zoom & 2.5D hold.
@MainActor @Observable
final class FilmMotion {
    var photo: FilmPhoto?
    var second: FilmSecondPhoto?
    var photoOrigin: CGPoint?
    var parallax: FilmParallaxSample = .zero
    var highlightBeat: FilmHighlightBeat?
    var mapDim = 0.0
    var cover = 1.0
    /// Caption opacity (`0 ... 1`), updated only while fading in or out so `FilmCaption` rests at 0 Hz during holds.
    var captionOpacity = 0.0
}

/// Cancellation-safe press-and-hold gesture („Finger hält die Zeit an“, `Sprint D`): `@GestureState` automatically resets
/// to `false` even if iOS interrupts the touch (Control Center, Notification Center, app switch, or multitouch), and
/// `GestureMask.subviews` disables the recognizer completely in `.today` and on closing cards.
struct FilmHoldToInspectModifier: ViewModifier {
    let enabled: Bool
    let isRunning: () -> Bool
    @Binding var isHolding: Bool
    let onPause: () -> Void
    let onResume: () -> Void

    @GestureState private var isPressing = false
    @State private var holdTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressing) { _, state, _ in
                        state = true
                    },
                including: enabled ? .all : .subviews
            )
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.45), trigger: isHolding) { _, active in active }
            .onChange(of: isPressing) { _, pressing in
                if pressing {
                    beginPressIfRunning()
                } else {
                    releaseHold()
                }
            }
            .onChange(of: enabled) { _, active in
                if !active { releaseHold() }
            }
            .onDisappear { releaseHold() }
    }

    private func beginPressIfRunning() {
        holdTask?.cancel()
        holdTask = nil
        guard enabled, isRunning() else { return }
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, isPressing, enabled, isRunning() else { return }
            isHolding = true
            onPause()
        }
    }

    private func releaseHold() {
        holdTask?.cancel()
        holdTask = nil
        if isHolding {
            isHolding = false
            onResume()
        }
    }
}

extension View {
    func filmHoldToInspect(enabled: Bool, isRunning: @escaping () -> Bool, isHolding: Binding<Bool>,
                           onPause: @escaping () -> Void, onResume: @escaping () -> Void) -> some View {
        modifier(FilmHoldToInspectModifier(enabled: enabled, isRunning: isRunning, isHolding: isHolding,
                                           onPause: onPause, onResume: onResume))
    }
}
