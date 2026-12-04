import SwiftUI
import AlbumistCore

extension PhotoCard where MenuItems == EmptyView, MenuPreview == EmptyView {
    /// A card with buttons and no long-press menu.
    init(coverIDs: [AssetID], title: Text, subtitle: Text?, badge: CardBadge? = nil, hidesPreview: Bool = false,
         aspectRatio: CGFloat = 4.0 / 3.0, style: PhotoCardStyle = .compact, placeholderSymbol: String? = nil,
         onCoverOutcome: (@MainActor (CoverOutcome) -> Void)? = nil, onOpen: (@MainActor () -> Void)? = nil,
         @ViewBuilder actions: () -> Actions) {
        self.init(coverIDs: coverIDs, title: title, subtitle: subtitle, badge: badge, hidesPreview: hidesPreview,
                  aspectRatio: aspectRatio, style: style, placeholderSymbol: placeholderSymbol,
                  onCoverOutcome: onCoverOutcome, onOpen: onOpen, actions: actions, menu: { EmptyView() }, preview: { EmptyView() })
    }
}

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
