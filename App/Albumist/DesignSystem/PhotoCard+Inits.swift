import SwiftUI
import AlbumistCore

extension PhotoCard where Actions == EmptyView, MenuItems == EmptyView, MenuPreview == EmptyView {
    /// A card without buttons (an album, a cover to look at).
    init(coverIDs: [AssetID], title: Text, subtitle: Text?, badge: CardBadge? = nil, hidesPreview: Bool = false,
         aspectRatio: CGFloat = 4.0 / 3.0, style: PhotoCardStyle = .compact, placeholderSymbol: String? = nil,
         onCoverOutcome: (@MainActor (CoverOutcome) -> Void)? = nil, onOpen: (@MainActor () -> Void)? = nil) {
        self.init(coverIDs: coverIDs, title: title, subtitle: subtitle, badge: badge, hidesPreview: hidesPreview,
                  aspectRatio: aspectRatio, style: style, placeholderSymbol: placeholderSymbol,
                  onCoverOutcome: onCoverOutcome, onOpen: onOpen, actions: { EmptyView() }, menu: { EmptyView() },
                  preview: { EmptyView() })
    }
}

/// What a card of the start page and the passport adds to its cover and texts.
extension PhotoCard {
    /// A small button on the cover's upper trailing corner, such as "▶" on a trip of the start page that plays its
    /// film: up there the tab bar's glass never lies over it on the iPhone SE (E30-84, critique 1, K6); a button of its
    /// own, after the card's body for assistive technologies. Cards of the `.tile` style have none.
    func coverAccessory(_ accessory: AnyView?) -> Self {
        var card = self
        card.coverAccessory = accessory
        return card
    }

    /// One line each for the name and the line under it, so the cards of a shelf stand on one base line (Fuchs 23.12.2026,
    /// E30-139: „sitzen alle Karten im horizontalen Scroll auf einer exakt durchgehenden Grundlinie“). `lines`: the line under
    /// the name, shorter and shorter, the first that fits is shown. A long name is written a little smaller, then cut: `spoken`
    /// says all of it. At the accessibility sizes the card wraps as every other.
    func singleLines(_ lines: [String], spoken: Text) -> Self {
        var card = self
        card.singleLines = lines
        card.spoken = spoken
        return card
    }

    /// The line under the name in shorter words, for the one line that a name of two lines leaves it: the first of `lines` that fits whole
    /// is shown instead of a cut one. Empty: the line is cut as every other.
    func shorterSubtitles(_ lines: [String]) -> Self {
        var card = self
        card.shorterSubtitles = lines
        return card
    }

    /// The passport's stamp on the cover's upper leading corner (`TripStamp`), a button of its own like `coverAccessory`. Only for
    /// a card without a badge, which stands there.
    func coverStamp(_ stamp: AnyView?) -> Self {
        var card = self
        card.coverStamp = stamp
        return card
    }
}

/// The line under a card's name, cut where it is longer than its room (`CardTextMetrics.subtitleRoom`); with `shorter` words for it the
/// first that is there whole. By the height alone: a line too long wraps, and is then too high.
struct CardSubtitle: View {
    var whole: Text
    var shorter: [String]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if shorter.isEmpty || typeSize.isAccessibilitySize {
            whole.compactLineLimit(2)
        } else {
            ViewThatFits(in: .vertical) {
                whole
                ForEach(shorter.dropLast(), id: \.self) { line in Text(verbatim: line) }
                Text(verbatim: shorter.last ?? "").lineLimit(1).minimumScaleFactor(CardTextMetrics.smallestSingleLine)
            }
        }
    }
}
