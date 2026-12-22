import SwiftUI
import AlbumistMap

/// How much of the passport's pages is printed already while a moment runs (`PassportMomentView`): the photo's engraving from the
/// top, the words, the stamps, and the number as far as it is counted. Without it a page stands there whole, as in the book.
struct PassportPrinting: Equatable {
    /// A stamp comes down from above the page, presses in and springs back.
    enum Stamp: Equatable { case above, pressed, dry }

    var count: Int
    /// The share of the photo's engraving that is printed, from the top.
    var engraved = 1.0
    var words = 1.0
    /// The stamps page of the first moment shows these: the newest, a page full.
    var page: [Passport.Country] = []
    /// By country; the others are still to come.
    var stamps: [String: Stamp] = [:]

    func stamp(_ code: String) -> Stamp { stamps[code] ?? .above }
}

extension EnvironmentValues {
    @Entry var passportPrinting: PassportPrinting?
}

/// A stamp that comes down on its page; on a page that stands there whole it lies where it is.
struct StampLanding: ViewModifier {
    var code: String
    /// The one big stamp of a new country falls from higher up than one of a page full.
    var isBig = false
    @Environment(\.passportPrinting) private var printing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let stamp = printing?.stamp(code) ?? .dry
        content
            .scaleEffect(reduceMotion ? 1 : scale(stamp))
            .offset(y: isBig && stamp == .above && !reduceMotion ? -26 : 0)
            .opacity(stamp == .above ? 0 : 1)
    }

    private func scale(_ stamp: PassportPrinting.Stamp) -> CGFloat {
        switch stamp {
        case .above: isBig ? 2.5 : 1.75
        case .pressed: isBig ? 0.9 : 0.95
        case .dry: 1
        }
    }
}

/// The engraving as it comes out of the press, with the light line where it prints.
struct EngravingPress: ViewModifier, Animatable {
    var printed: Double
    var ink: Color

    nonisolated var animatableData: Double {
        get { printed }
        set { printed = newValue }
    }

    func body(content: Content) -> some View {
        content
            .mask(alignment: .top) { Rectangle().scaleEffect(y: min(max(printed, 0), 1), anchor: .top) }
            .overlay(alignment: .top) {
                if printed > 0, printed < 1 {
                    GeometryReader { space in
                        LinearGradient(colors: [ink.opacity(0), ink.opacity(0.35), ink.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 14)
                            .offset(y: space.size.height * printed - 7)
                    }
                    .allowsHitTesting(false)
                }
            }
    }
}
