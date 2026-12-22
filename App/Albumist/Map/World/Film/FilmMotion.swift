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
    /// The film's time while a stop's photos lie over the map: they move with it in every frame (`FilmStopFanLayer`).
    var fanTime: Double?
    /// The place's large name at a landing that takes its time (`FilmPlayer.showShowcase`).
    var largeName: FilmLargeName?
}

/// Structured, cancellation-safe press-and-hold gesture („Finger hält die Zeit an“, `v6.2`): `@GestureState` resets
/// automatically on any system interruption while `.task(id: activePress)` cancels the 180-ms timer immediately on release.
struct FilmHoldToInspectModifier: ViewModifier {
    let enabled: Bool
    let isRunning: () -> Bool
    @Binding var isHolding: Bool
    let onPause: () -> Void
    let onResume: () -> Void

    @GestureState private var isPressing = false

    func body(content: Content) -> some View {
        let activePress = enabled && isPressing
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
            .task(id: activePress) {
                if activePress {
                    guard isRunning() else { return }
                    try? await Task.sleep(for: .milliseconds(180))
                    guard !Task.isCancelled, enabled, isRunning() else { return }
                    isHolding = true
                    onPause()
                } else if isHolding {
                    isHolding = false
                    onResume()
                }
            }
            .onDisappear {
                if isHolding {
                    isHolding = false
                    onResume()
                }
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
