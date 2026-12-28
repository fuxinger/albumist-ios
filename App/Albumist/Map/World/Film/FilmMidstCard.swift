import SwiftUI
import AlbumistMap

struct FilmMidstCard: View {
    let request: FilmRequest
    let player: FilmPlayer?
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 44

    var body: some View {
        let frame = player?.midst
        let paper = player == nil ? 1 : frame?.paper ?? 0
        if paper > 0 || frame != nil {
            let increased = contrast == .increased
            let parts = FilmTitleText.parts(title: request.title, when: request.when)
            let lines = FilmTexts.midstLines(request.facts)
            let light = player?.map.isLight ?? true
            let ink = light ? (increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk) : FilmStyle.warmWhite
            let halo = (light ? FilmStyle.paper : Color.black).opacity(increased ? 0.95 : 0.75)
            ZStack {
                FilmStyle.paper
                    .opacity(paper)
                    .ignoresSafeArea()
                if let frame {
                    GeometryReader { proxy in
                        Text(verbatim: parts.name)
                            .font(FilmStyle.editorialFont(size: size, weight: .bold))
                            .foregroundStyle(ink)
                            .shadow(color: halo, radius: 10)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.5)
                            .frame(width: max(proxy.size.width - 2 * Theme.Spacing.xl, 0))
                            .position(x: frame.nameX, y: frame.nameY)
                            .opacity(frame.name)
                    }
                    .ignoresSafeArea()
                    Text(verbatim: lines[min(max(frame.line, 0), lines.count - 1)])
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .shadow(color: halo, radius: 8)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, Theme.Spacing.xl * 2)
                        .opacity(frame.lineShows)
                }
            }
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: request.facts)))
            .accessibilityValue(player?.waitsForMap ?? true ? Text("Karte wird geladen") : Text(verbatim: ""))
            .accessibilityIdentifier("worldmap.film.title")
        }
    }
}
