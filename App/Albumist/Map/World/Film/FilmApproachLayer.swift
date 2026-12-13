import SwiftUI
import UIKit
import AlbumistMap

/// The combined film's name of the place the camera flies to (`FilmApproach`; Fuchs 4.12.2026, 20:13: „Einen dezenten
/// Zielnamen bereits während geeigneter Anflüge erproben“): small, just above the place's point on the map and going with
/// it, dark over Apple's light drawn map and light over the satellite map, on a soft patch of the map's own ground like
/// the flight's line (`FilmLegLineView`). It grows with the text and wraps between words. The photo's caption says the
/// place when it comes, so VoiceOver does not hear it twice.
struct FilmApproachLayer: View {
    let player: FilmPlayer
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 15

    /// The name's lower edge stays this far above the place's point; the box it may grow up in.
    static let above: CGFloat = 16
    static let box: CGFloat = 200

    var body: some View {
        GeometryReader { proxy in
            if let name = player.approach, let point = player.approachOrigin, player.captions.indices.contains(name.stop) {
                let increased = contrast == .increased
                let light = player.map.isLight
                let words = player.captions[name.stop].place
                let room = proxy.size.width - 2 * Theme.Spacing.xl
                let wide = min(Self.width(words, size: size) + 2 * Theme.Spacing.s + 2, room)
                let x = min(max(point.x, Theme.Spacing.xl + wide / 2), proxy.size.width - Theme.Spacing.xl - wide / 2)
                Text(verbatim: words)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(light ? (increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk) : FilmStyle.warmWhite)
                    .shadow(color: (light ? FilmStyle.paper : Color.black).opacity(increased ? 0.95 : 0.6), radius: 6)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, Theme.Spacing.s)
                    .padding(.vertical, 2)
                    .background {
                        Capsule()
                            .fill(light ? FilmStyle.paper : Color.black)
                            .opacity(increased ? 0.9 : (light ? 0.75 : 0.45))
                            .blur(radius: 6)
                    }
                    .frame(width: wide, height: Self.box, alignment: .bottom)
                    .position(x: x, y: point.y - Self.above - Self.box / 2)
                    .opacity(name.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The name's width on one line at `size`.
    static func width(_ words: String, size: CGFloat) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width)
    }
}
