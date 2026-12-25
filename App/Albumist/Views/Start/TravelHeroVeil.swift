import SwiftUI
import AlbumistCore

/// The dark veil over the photo of a trip's card on the map (`EarthCards`; draft 1 of A95, over the start page's big trip until its
/// stage, A204, whose shade is worked out from the photo, `TravelStageShade`), so its white words keep their contrast on any photo (at
/// least 4.5:1 where the small words stand, Apple's audit in the contrast run); darker with Increase Contrast. It begins above the
/// words, which the card measures, and goes up with a taller block of words or larger text (`TravelHero.veil`; second check of the
/// purchase screens 9.12.2026, K5).
struct TravelHeroVeil: View {
    /// The words over the photo with their padding, as measured; 0 before the first measure (then draft 1's veil).
    var wordsHeight: CGFloat
    /// The padding round the words, a part of `wordsHeight`: the veil is at full strength from their first line on, the
    /// small golden one.
    var padding: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { proxy in
            let top = proxy.size.height > 0 && wordsHeight > 0 ? Double(1 - (wordsHeight - padding) / proxy.size.height) : 0.5
            let stops = TravelHero.veil(wordsTop: top, stronger: contrast == .increased)
            // Darker by as much as the photo under the words may be brighter than white (A194).
            let light = PhotoLightNow.shared.light(at: .underWords, contrast: contrast)
            LinearGradient(stops: stops.map { Gradient.Stop(color: .black.opacity(light.veil($0.opacity)), location: CGFloat($0.location)) },
                           startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
}
