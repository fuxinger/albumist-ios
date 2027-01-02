#if ALBUMIST_OWNER
import SwiftUI

/// What comes to the photo when the first opening is over (A299), one after the other as the draft has it: the place first, then when it was, the film,
/// and last the buttons in the corners and the earth's rim. One can touch them at once. Whoever left the opening early does not wait for them.
struct VoyageComes: ViewModifier {
    enum Turn: Double { case place = 0, when = 0.55, film = 0.95, rest = 1.3 }

    /// What the page knows of the first opening.
    struct Telling: Equatable {
        /// It has the page for itself.
        var isOn = false
        /// It went on to its end.
        var isWhole = false
    }

    /// So long one of them takes, and all of them.
    static let fade = 0.6, all = Turn.rest.rawValue + fade

    var turn: Turn
    @Environment(\.voyageTelling) private var telling

    func body(content: Content) -> some View {
        content
            .opacity(telling.isOn ? 0 : 1)
            .animation(.easeInOut(duration: Self.fade).delay(telling.isWhole && !telling.isOn ? turn.rawValue : 0), value: telling.isOn)
    }
}

/// A button of the bar: the bar is a new one after the first opening, and its buttons come last. `after`: so long after it; nil: they are there.
struct VoyageComesLast: ViewModifier {
    private let after: Double
    @State private var isHere: Bool

    init(after: Double?) { (self.after, _isHere) = (after ?? 0, State(initialValue: after == nil)) }

    func body(content: Content) -> some View {
        content
            .opacity(isHere ? 1 : 0)
            .onAppear {
                guard !isHere else { return }
                withAnimation(.easeInOut(duration: VoyageComes.fade).delay(after)) { isHere = true }
            }
    }
}

extension EnvironmentValues {
    @Entry var voyageTelling = VoyageComes.Telling()
}
#endif
