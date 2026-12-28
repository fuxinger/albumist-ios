import SwiftUI
import AlbumistCore

/// Whether a page may show the light of its photo (E30-148): only in dark mode, and not with Increase Contrast or Reduce
/// Transparency, which ask for a plain ground behind words.
@propertyWrapper
struct ShowsPageLight: DynamicProperty {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var wrappedValue: Bool { scheme == .dark && contrast != .increased && !reduceTransparency }
}

/// The light at one edge of a photo (`PageLight`), as wide as its place and `height` high; nothing where a page may not show it.
struct PageLightView: View {
    var image: CGImage?
    var edge: PageLight.Edge
    var height = CGFloat(PageLight.reach)
    @ShowsPageLight private var shows

    var body: some View {
        ZStack {
            if shows, let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    // Its first row lies at the photo.
                    .scaleEffect(y: edge == .top ? -1 : 1)
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// The photo this view draws shines onto its page, above and below it. The light belongs to the photo and scrolls with it;
    /// under a bar it stays a while longer (`PageLightBar`).
    func shinesOntoPage(_ colours: CoverColours?) -> some View {
        background(alignment: .bottom) { PageLightView(image: colours?.below, edge: .bottom).offset(y: PageLight.reach) }
            .background(alignment: .top) { PageLightView(image: colours?.above, edge: .top).offset(y: -PageLight.reach) }
    }
}

/// While the photo passes under the page's bar, the light above it stays there, with a soft lower edge, and leaves with the last
/// part of the photo (`PageLightWay`). Until then the system's own edge under the bar, which knows only the plain ground, is off;
/// from then on it is all there is, as on every page. On the scroll view itself, whose upper edge is the screen's.
struct PageLightBar: ViewModifier {
    var colours: CoverColours?
    /// Where the photo begins, under the bar.
    var top: CGFloat
    /// The photo's width to its height.
    var aspectRatio: CGFloat
    @ShowsPageLight private var shows
    @State private var way = PageLightWay()

    /// The soft lower edge.
    private static let soft: CGFloat = 20

    func body(content: Content) -> some View {
        let isOn = shows && colours?.above != nil && !way.isOver
        content
            .onScrollGeometryChange(for: PageLightWay.self) { [aspectRatio] page in
                PageLightWay(scrolled: page.contentOffset.y + page.contentInsets.top, photo: page.containerSize.width / max(aspectRatio, 0.1))
            } action: { _, now in way = now }
            .scrollEdgeEffectHidden(isOn, for: .top)
            .overlay(alignment: .top) {
                if isOn && way.isUnderBar {
                    ZStack(alignment: .bottom) {
                        Theme.background
                        PageLightView(image: colours?.above, edge: .top).opacity(1 - way.gone)
                    }
                    .frame(height: max(top, 0), alignment: .bottom)
                    .clipped()
                    .mask {
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.soft)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }
}
