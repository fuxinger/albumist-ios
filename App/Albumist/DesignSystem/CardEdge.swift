import SwiftUI
import UIKit
import AlbumistCore

/// The edge of a card on the page's ground (`Theme.card`). With Increase Contrast a line all round: white on light grey is only
/// 1.1:1. In dark mode a fine edge of light, strongest at the top, where light falls on it (E30-148). Else none.
struct CardEdge<Edge: InsettableShape>: View {
    var shape: Edge
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if contrast == .increased {
                shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
            } else if scheme == .dark {
                shape.strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
                shape.strokeBorder(Color.white.opacity(0.11), lineWidth: 0.75)
                    .mask(alignment: .top) { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension UIColor {
    convenience init(_ color: SRGB) {
        self.init(red: color.red, green: color.green, blue: color.blue, alpha: 1)
    }
}

extension View {
    /// A list or form on the app's own ground (`Theme.background`) instead of the system's, which is black in dark mode. Its rows have their
    /// symbol above the words at the accessibility text sizes: beside it the system begins the words in what is left of the line and gives
    /// the row too few lines, so „Dein Zuhause“ was one letter and „…“ (BEFUNDE Z701).
    func onPageGround() -> some View {
        symbolAboveRowWords().scrollContentBackground(.hidden).background(Theme.background)
    }

    /// A row's symbol above its words at the accessibility text sizes (`onPageGround`). A switch, a row with a value and one that opens
    /// give their label the system's look again, so there it stands on the `Label` itself: with the list's alone „Dein Zuhause“, the areas
    /// and „Selbsttest“ stayed cut (BEFUNDE Z701, Mac run 52281241222).
    func symbolAboveRowWords() -> some View { labelStyle(WholeWordsLabelStyle(alignment: .leading)) }
}
