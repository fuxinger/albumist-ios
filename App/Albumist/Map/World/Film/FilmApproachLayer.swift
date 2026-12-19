import SwiftUI
import UIKit
import AlbumistMap

/// Destination name during approaches (`Sprint B`): set in `New York` (`.serif`) over a feathered radial ground glow
/// without a boxy UI pill.
struct FilmApproachLayer: View {
    let player: FilmPlayer
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 16

    static let above: CGFloat = 22
    static let box: CGFloat = 200

    var body: some View {
        GeometryReader { proxy in
            if let name = player.approach, let point = player.approachOrigin, player.captions.indices.contains(name.stop) {
                let increased = contrast == .increased
                let light = player.map.isLight
                let words = player.captions[name.stop].place
                let room = proxy.size.width - 2 * Theme.Spacing.xl
                let wide = min(Self.width(words, size: size) + 2 * Theme.Spacing.m + 4, room)
                let x = min(max(point.x, Theme.Spacing.xl + wide / 2), proxy.size.width - Theme.Spacing.xl - wide / 2)
                let bottomY = min(max(point.y - Self.above, FilmStyle.controlsClearance + 34), max(proxy.size.height - 96, 120))
                let bloomCutoff = max(1.0 - (player.motion.photo?.growth ?? 0) * 12.0, 0)
                let baseColor = light ? FilmStyle.paper : Color.black
                Text(verbatim: words)
                    .font(FilmStyle.editorialFont(size: size, weight: .semibold))
                    .foregroundStyle(light ? (increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk) : FilmStyle.warmWhite)
                    .shadow(color: baseColor.opacity(increased ? 0.95 : 0.78), radius: 8)
                    .shadow(color: baseColor.opacity(increased ? 0.85 : 0.55), radius: 2)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, Theme.Spacing.s)
                    .padding(.vertical, 3)
                    .background {
                        Ellipse()
                            .fill(baseColor.opacity(increased ? 0.82 : (light ? 0.62 : 0.36)))
                            .blur(radius: 12)
                    }
                    .frame(width: wide, height: Self.box, alignment: .bottom)
                    .position(x: x, y: bottomY - Self.box / 2)
                    .opacity(name.opacity * bloomCutoff)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func width(_ words: String, size: CGFloat) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: FilmStyle.editorialUIFont(size: size, weight: .semibold)]).width)
    }
}
