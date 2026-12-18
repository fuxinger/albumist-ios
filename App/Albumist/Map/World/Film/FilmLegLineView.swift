import SwiftUI
import AlbumistMap

struct FilmLegLineView: View {
    let player: FilmPlayer
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if let line = player.legLine, player.legWords.indices.contains(line.from) {
            let increased = contrast == .increased
            let light = player.map.isLight
            let ink = light ? (increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk) : FilmStyle.warmWhite
            Text(verbatim: player.legWords[line.from])
                .font(.title3.weight(.semibold))
                .foregroundStyle(ink)
                .shadow(color: (light ? FilmStyle.paper : Color.black).opacity(increased ? 0.95 : 0.6), radius: 8)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.xs)
                .background {
                    Capsule()
                        .fill(light ? FilmStyle.paper : Color.black)
                        .opacity(increased ? 0.9 : (light ? 0.75 : 0.45))
                        .blur(radius: 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.bottom, 40)
                .opacity(line.opacity)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }
}
