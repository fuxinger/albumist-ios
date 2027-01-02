#if ALBUMIST_OWNER
import SwiftUI

/// The launch screen's light goes out, as in a cinema before the film: once for each start of the app, over whatever page is there by then. With an
/// iPhone in dark mode the launch screen is black, and there is nothing to see of it. (The page alone came with a flash: white, and then black.)
struct VoyageDusk: ViewModifier {
    private static let takes = 0.5
    private static var began: ContinuousClock.Instant?
    /// Seconds since the app's first page; nil: there was none yet.
    static var since: Double? { began.map { (ContinuousClock.now - $0) / .seconds(1) } }
    /// Seconds until it is dark: what is to be seen from its first moment waits for that.
    static var left: Double { since.map { min(max(takes - $0, 0), takes) } ?? 0 }
    /// How much of the light was left when this page came: the one before it may have begun.
    @State private var light: Double
    @State private var isLit: Bool

    init() {
        let left = Self.began.map { max(0, 1 - (ContinuousClock.now - $0) / .seconds(Self.takes)) } ?? 1
        _light = State(initialValue: left)
        _isLit = State(initialValue: left > 0)
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if isLit {
                    Color("LaunchBackground").opacity(light).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true).transition(.opacity)
                }
            }
            .onAppear {
                if Self.began == nil { Self.began = .now }
                withAnimation(.easeOut(duration: Self.takes * light)) { isLit = false }
            }
    }
}

/// While the library opens: dark from the first moment, as the page that comes. Only where it takes long there is a wheel.
struct VoyageWaits: View {
    @State private var takesLong = false

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .overlay { if takesLong { ProgressView().controlSize(.large).accessibilityHidden(true).transition(.opacity) } }
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Albumist wird geladen"))
            .modifier(VoyageDusk())
            .task {
                guard (try? await Task.sleep(for: .seconds(1.2))) != nil else { return }
                withAnimation { takesLong = true }
            }
    }
}
#endif
