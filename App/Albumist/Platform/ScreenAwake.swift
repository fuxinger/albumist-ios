import SwiftUI

/// Keeps the iPhone from locking itself: while a film or the Zeitreise plays, and while Albumist writes to Photos. Each has a hold of its
/// own (`ScreenHold`), so the end of one does not let the screen go dark over another that still runs.
@MainActor
final class ScreenAwake {
    static let shared = ScreenAwake()

    private(set) var holds: Set<ObjectIdentifier> = []

    fileprivate func set(_ hold: ScreenHold, _ isOn: Bool) {
        if isOn { holds.insert(ObjectIdentifier(hold)) } else { holds.remove(ObjectIdentifier(hold)) }
        let awake = !holds.isEmpty
        if UIApplication.shared.isIdleTimerDisabled != awake { UIApplication.shared.isIdleTimerDisabled = awake }
    }
}

/// One of those that keep the screen on. It must be off before it goes.
@MainActor
final class ScreenHold {
    var isOn = false {
        didSet { if isOn != oldValue { ScreenAwake.shared.set(self, isOn) } }
    }
}

extension View {
    /// Like a video (finding Z628): the iPhone does not lock itself while `plays`, and may again as soon as it stands still, is over or is
    /// gone from the screen. Off the screen both films stand still by themselves.
    func keepsScreenAwake(while plays: Bool) -> some View { modifier(KeepsScreenAwake(plays: plays)) }
}

private struct KeepsScreenAwake: ViewModifier {
    var plays: Bool
    @State private var hold = ScreenHold()

    func body(content: Content) -> some View {
        content
            .onChange(of: plays, initial: true) { _, plays in hold.isOn = plays }
            .onDisappear { hold.isOn = false }
    }
}
