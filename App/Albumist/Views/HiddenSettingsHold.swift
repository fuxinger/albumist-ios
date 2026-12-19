import SwiftUI

/// The settings' version row opens the hidden sections of Fuchs' own builds (`HiddenSettingsStore`) two ways: five taps
/// in a row, each within `tapPause` of the one before, or holding it for `holdSeconds`. On Fuchs' iPhone (build 72, Z233)
/// the hold alone did not open it; taps need neither a still finger nor a count of seconds. The iPhone taps back once
/// (haptic) when the sections open. One tap does nothing, and nothing on the row hints at it. The film's own switch
/// „Reisefilm (Test)“ (E30-42) went with E30-94 („Neuer Film wird Standard“).
struct HiddenSettingsHold: ViewModifier {
    /// How long the version row is held before the sections show.
    static let holdSeconds = 3.0
    /// Taps in a row that open the section.
    static let taps = 5
    /// The longest pause between two of them.
    static let tapPause: Duration = .seconds(1)
    @State private var row = TapsInARow()

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: Self.holdSeconds) { HiddenSettingsStore.shared.revealed = true }
            .simultaneousGesture(TapGesture().onEnded {
                if row.tap(at: .now, within: Self.tapPause) >= Self.taps { HiddenSettingsStore.shared.revealed = true }
            })
            .sensoryFeedback(.success, trigger: HiddenSettingsStore.shared.revealed) { _, shown in shown }
    }
}

/// Taps in a row (`HiddenSettingsHold`): a tap within the pause after the one before counts on, a later one starts again
/// at one.
struct TapsInARow {
    private var count = 0
    private var last: ContinuousClock.Instant?

    /// The taps in a row, this one included.
    mutating func tap(at now: ContinuousClock.Instant, within pause: Duration) -> Int {
        count = last.map { now - $0 <= pause } == true ? count + 1 : 1
        last = now
        return count
    }
}
