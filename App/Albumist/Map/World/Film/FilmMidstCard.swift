import SwiftUI
import AlbumistMap

/// Fable's beginning B „Mitten hinein“ (FABLE-IDEEN.md, Phase 2, Schritt 5; the beginning of version 2 „Reisemagazin“,
/// Fuchs 3.12.2026, 18:24: „Ja“), instead of the title card: the bright paper the first place's region shows out of, the
/// trip's name large over the place, standing in the landscape where the film's camera shows it (`FilmMidstFrame`), and
/// the three lines that take turns at the bottom. Before the film is worked out, the paper alone. Not with Reduce Motion,
/// which keeps the title card (`FilmTitleCard`).
struct FilmMidstCard: View {
    let request: FilmRequest
    let player: FilmPlayer?
    @Environment(\.colorSchemeContrast) private var contrast
    /// Larger than the title card's name; it grows with the text up to `FilmStyle.largestType`, set where this card is
    /// shown (`TripFlightView`: a `@ScaledMetric` reads the size it is given, not one set inside it).
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 44

    var body: some View {
        let frame = player?.midst
        let paper = player == nil ? 1 : frame?.paper ?? 0
        if paper > 0 || frame != nil {
            let increased = contrast == .increased
            let parts = FilmTitleText.parts(title: request.title, when: request.when)
            let lines = FilmTexts.midstLines(request.facts)
            // Over Apple's light drawn map (version 2) the words are dark, like on the paper; over the satellite map light.
            let light = player?.map.isLight ?? true
            let ink = light ? (increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk) : FilmStyle.warmWhite
            let halo = (light ? FilmStyle.paper : Color.black).opacity(increased ? 0.95 : 0.75)
            ZStack {
                FilmStyle.paper
                    .opacity(paper)
                    .ignoresSafeArea()
                if let frame {
                    // Where the film's camera shows the name's point of the landscape, in the whole screen's points from
                    // its top left corner (`FilmLens`, as the film is worked out for the whole screen).
                    GeometryReader { proxy in
                        Text(verbatim: parts.name)
                            .font(.system(size: size, weight: .bold))
                            .foregroundStyle(ink)
                            .shadow(color: halo, radius: 10)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .frame(width: max(proxy.size.width - 2 * Theme.Spacing.xl, 0))
                            .position(x: frame.nameX, y: frame.nameY)
                            .opacity(frame.name)
                    }
                    .ignoresSafeArea()
                    // „Unten wechseln drei Zeilen im Takt“: one at a time, above Apple's logo.
                    Text(verbatim: lines[min(max(frame.line, 0), lines.count - 1)])
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ink)
                        .shadow(color: halo, radius: 8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, Theme.Spacing.xl * 2)
                        .opacity(frame.lineShows)
                }
            }
            .allowsHitTesting(false)
            // VoiceOver hears the trip's name, time and numbers at once, as with the title card.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: request.facts)))
            .accessibilityValue(player?.waitsForMap == true ? Text("Karte wird geladen") : Text(verbatim: ""))
            .accessibilityIdentifier("worldmap.film.title")
        }
    }
}
