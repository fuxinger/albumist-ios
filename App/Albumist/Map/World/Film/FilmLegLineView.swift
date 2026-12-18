import SwiftUI
import AlbumistMap

/// Flight metadata line (`Sprint B`): set in SF Pro with `.monospacedDigit()` over a soft bottom edge wash (keeping
/// Apple's bottom attribution strip clear) rather than a capsule toast pill.
struct FilmLegLineView: View {
    let player: FilmPlayer
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if let line = player.legLine, player.legWords.indices.contains(line.from) {
            let increased = contrast == .increased
            let light = player.map.isLight
            let ink = light ? (increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk) : FilmStyle.warmWhite
            let wash = light ? FilmStyle.paper : Color.black
            ZStack(alignment: .bottom) {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: wash.opacity(increased ? 0.72 : (light ? 0.58 : 0.44)), location: 0.52),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 112)
                .padding(.bottom, 22)

                Text(verbatim: player.legWords[line.from])
                    .font(.headline.weight(.medium))
                    .monospacedDigit()
                    .tracking(0.35)
                    .foregroundStyle(ink)
                    .shadow(color: wash.opacity(increased ? 0.95 : 0.72), radius: 8)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.bottom, 44)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .opacity(line.opacity)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}
