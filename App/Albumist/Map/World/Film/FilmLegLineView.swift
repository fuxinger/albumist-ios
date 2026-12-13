import SwiftUI
import AlbumistMap

/// Fable's idea 8 in a flight (version 2 „Reisemagazin“: „Reiseflug; unten „Tag 3 · 84 km““; idea 8: „unten klein“, at
/// most one line, never over Apple's logo): the trip's own days and way (`FilmTexts.leg`) in the band of the photos'
/// captions, while no photo shows (`TripFlight.legLine`). Dark over Apple's light drawn map, light over the satellite map,
/// on a soft patch of the map's own ground: the film's line goes under the words, not through them, as Apple's map keeps
/// its roads off its names (blind critique 4.12.2026). VoiceOver hears it as an announcement (`FilmPlayer.speakLeg`).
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
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .dynamicTypeSize(...FilmStyle.largestType)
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
