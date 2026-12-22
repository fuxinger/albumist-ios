import SwiftUI

/// Cards one above the other that take no room while there are none: an empty stack between two others kept its place, and
/// the space round it stood twice over the start page's big trip (design review 22.12.2026, Z337: 49 instead of 25 pt).
struct StackIfAny<Content: View>: View {
    var spacing: CGFloat
    /// The space at both sides of the cards.
    var margin: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        Group(subviews: content) { cards in
            if !cards.isEmpty {
                VStack(spacing: spacing) {
                    ForEach(cards) { $0 }
                }
                .padding(.horizontal, margin)
            }
        }
    }
}
