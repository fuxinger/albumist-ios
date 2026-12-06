import SwiftUI

/// A row of cards that scrolls sideways (the start page's trips, the albums Albumist made), and
/// one column at the accessibility text sizes (design rule 4: rows become one column, nothing is
/// cut off).
///
/// Each card gets `count` cards' share of the width, a little less, so the next card shows at the
/// edge and it is clear there are more (draft E1: two cards of 172 pt on a 393 pt screen, the third
/// one peeking in); the cards snap to the leading edge. The page's margin (16 pt) stays left and
/// right; at the accessibility sizes the cards are full width under each other. Content: the cards,
/// each one view (`ForEach` over the suggestions, or single cards); the shelf sizes them.
///
/// A card never gets narrower than `CardShelfMetrics.minimumCardWidth`, which grows with the text:
/// with larger text the shelf shows fewer, wider cards (two of 172 pt on the 393 pt iPhone at the
/// standard size, one of 356 pt from the next size on), so a long German word ("Weihnachtsmarkt")
/// stays on one line of the title and every button word fits. Compact `PhotoCard`s are all equally
/// high (each keeps three text lines), so the row neither stands ragged nor jumps when a taller
/// card scrolls in; give the cards of one shelf the same `aspectRatio` and the same kind of actions.
struct CardShelf<Content: View>: View {
    var count: Int = 2
    /// Instead of `count`: each card takes this share of the width between the margins (the start page's trips, about
    /// 0.72: one big card and the next one peeking in, draft 1 of A95), never narrower than the minimum.
    var share: CGFloat?
    var spacing: CGFloat = Theme.Spacing.m
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var minimumCardWidth: CGFloat = CardShelfMetrics.minimumCardWidth
    /// The shelf's own width (the scroll view's, margins included), measured once per change. It
    /// does not depend on the cards, so their height cannot feed back into it (finding Z7).
    /// Starts at the last shelf's width (`CardShelfMetrics.lastShelfWidth`): a shelf the page's
    /// lazy stack makes again (scrolled back to it) has its cards at their width from the first
    /// pass, not first at `containerRelativeFrame`'s (UI run 46179044148: 192, then 176 pt).
    @State private var shelfWidth: CGFloat = CardShelfMetrics.lastShelfWidth
    @State private var watchToken = UUID()

    var body: some View {
        let count = self.count, share = self.share, spacing = self.spacing, minimum = minimumCardWidth
        let shelf = shelfWidth
        let watchToken = self.watchToken // for the transform, off the main actor
        if typeSize.isAccessibilitySize {
            LazyVStack(alignment: .leading, spacing: spacing) {
                content
            }
            .padding(.horizontal, Theme.Spacing.l)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(subviews: content) { card in
                        if shelf > 0 {
                            card.frame(width: share.map { CardShelfMetrics.cardWidth(shelf: shelf, margin: Theme.Spacing.l, share: $0,
                                                                                     minimum: minimum) }
                                       ?? CardShelfMetrics.cardWidth(shelf: shelf, margin: Theme.Spacing.l, count: count,
                                                                     spacing: spacing, minimum: minimum))
                        } else {
                            // Before the first shelf of the app measured itself only.
                            card.containerRelativeFrame(.horizontal) { width, _ in
                                share.map { CardShelfMetrics.cardWidth(container: width, share: $0, minimum: minimum) }
                                    ?? CardShelfMetrics.cardWidth(container: width, count: count, spacing: spacing, minimum: minimum)
                            }
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, Theme.Spacing.l, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("CardShelf.width", of: watchToken, $0.size.width) } action: { width in
                GeometryCycleWatch.note("CardShelf.width", of: watchToken, width)
                shelfWidth = width
                CardShelfMetrics.lastShelfWidth = width
            }
        }
    }
}

/// The widths of a `CardShelf`'s cards, apart from the view so they can be checked in tests.
enum CardShelfMetrics {
    /// The narrowest card at the standard text size (the shelf scales it with the headline
    /// style): a 15-letter word in the compact card's title ("Weihnachtsmarkt", about 140 pt of
    /// SF Pro semibold at 17 pt) fits between its 10 pt margins. Two cards still fit on the small
    /// iPhone (163 pt each); from the next text size on the 393 pt iPhone shows one card.
    static let minimumCardWidth: CGFloat = 162

    /// The width the last shelf measured, where the next shelf starts (`CardShelf.shelfWidth`).
    @MainActor static var lastShelfWidth: CGFloat = 0

    /// The width of each card: `count` cards, or fewer when they would be narrower than `minimum`
    /// (at least one), and the spaces between them fill `container` (the shelf's width without
    /// its margins), each 5 pt narrower than its share so the next one peeks in from the edge;
    /// whole points, at least one.
    /// The width of each card on a shelf `shelf` wide with `margin` left and right: the cards share
    /// the width between the margins (`cardWidth(container:)`). Finding Z7: `containerRelativeFrame`
    /// inside the margins sometimes gave the width with them (375 instead of 343 pt on the small
    /// iPhone), so a card swung between 163 and 179 pt, its cover's height by 10.7 pt, and the page
    /// under it moved with it ("Geometry action is cycling", UI run 46166921644).
    static func cardWidth(shelf: CGFloat, margin: CGFloat, count: Int, spacing: CGFloat, minimum: CGFloat = 0) -> CGFloat {
        cardWidth(container: shelf - 2 * margin, count: count, spacing: spacing, minimum: minimum)
    }

    /// The width of each card that takes `share` of the width between the margins: whole points, at least `minimum`,
    /// at most that width.
    static func cardWidth(shelf: CGFloat, margin: CGFloat, share: CGFloat, minimum: CGFloat = 0) -> CGFloat {
        cardWidth(container: shelf - 2 * margin, share: share, minimum: minimum)
    }

    static func cardWidth(container: CGFloat, share: CGFloat, minimum: CGFloat = 0) -> CGFloat {
        guard container.isFinite, container > 0, share.isFinite, share > 0 else { return 1 }
        return max(1, min(container, max(minimum, (container * share).rounded(.down))))
    }

    static func cardWidth(container: CGFloat, count: Int, spacing: CGFloat, minimum: CGFloat = 0) -> CGFloat {
        guard container.isFinite, container > 0 else { return 1 }
        func width(_ shown: Int) -> CGFloat {
            ((container - spacing * CGFloat(shown - 1) - 5) / CGFloat(shown)).rounded(.down)
        }
        var shown = min(max(count, 1), 50)
        while shown > 1, width(shown) < minimum { shown -= 1 }
        return max(1, width(shown))
    }
}
