import SwiftUI
import AlbumistMap

/// The combined film's first seconds (film review 4.12.2026, „Gesamtfilm“, „Foto als Tür“: `FilmColdOpen`): the first
/// place's photo fills the screen and breathes a little towards what the eye goes to first (`FilmPictures.focus`), then
/// draws back into a warm point of light where that place lies on the paper, where the light then starts to draw the
/// route (`FilmOpeningCard`, under it). Dark before the film is worked out and until the film is warm and the photo has
/// come (`FilmPlayer.coldOpenAppear`); a place without a photo draws back dark.
struct FilmColdOpenLayer: View {
    let player: FilmPlayer?

    /// The photo's side as it reaches its point, and the point's glow, in points.
    static let pointSide: CGFloat = 14
    static let glowRadius: CGFloat = 26
    /// The photo fades in this long along the film's clock once the film is warm and the photo has come.
    static let arrives = 0.3

    var body: some View {
        Group {
            if let player {
                if let cold = player.coldOpen {
                    GeometryReader { proxy in
                        shown(cold, player: player, in: proxy)
                    }
                }
            } else {
                FilmStyle.cover
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func shown(_ cold: FilmColdOpen, player: FilmPlayer, in proxy: GeometryProxy) -> some View {
        let size = proxy.size
        let origin = proxy.frame(in: .global).origin
        // Where the first place lies on the paper, in the window's points like the paper's line (`FilmPaperRoute`); the
        // middle of the screen without it.
        let first = player.paperRoute.flatMap { route in route.stops.first.flatMap { route.points.indices.contains($0) ? route.points[$0] : nil } }
        let point = first.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) } ?? CGPoint(x: size.width / 2, y: size.height / 2)
        let back = CGFloat(cold.retreat)
        let width = size.width + (Self.pointSide - size.width) * back
        let height = size.height + (Self.pointSide - size.height) * back
        ZStack {
            if cold.photo > 0 {
                FilmColdOpenPhoto(image: player.pictures.large[0], focus: player.pictures.focus[0] ?? .center,
                                  scale: 1 + TripFlight.coldBreath * cold.breath, appear: player.coldOpenAppear)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: min(width, height) / 2 * back, style: .continuous))
                    .position(x: size.width / 2 + (point.x - size.width / 2) * back, y: size.height / 2 + (point.y - size.height / 2) * back)
                    // It becomes the point of light in the last quarter of its way.
                    .opacity(1 - Self.smoothstep((cold.retreat - 0.75) / 0.25))
            }
            if cold.glow > 0 {
                Circle()
                    .fill(RadialGradient(stops: [.init(color: FilmStyle.warmWhite, location: 0), .init(color: FilmStyle.warmWhite, location: 0.2),
                                                 .init(color: FilmStyle.warm.opacity(0.9), location: 0.38),
                                                 .init(color: FilmStyle.paperLine.opacity(0.28), location: 0.62),
                                                 .init(color: FilmStyle.paperLine.opacity(0), location: 1)],
                                         center: .center, startRadius: 0, endRadius: Self.glowRadius))
                    .frame(width: Self.glowRadius * 2, height: Self.glowRadius * 2)
                    .position(point)
                    .opacity(cold.glow)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    static func smoothstep(_ x: Double) -> Double {
        let k = min(max(x, 0), 1)
        return k * k * (3 - 2 * k)
    }
}

/// The first photo, cut to the screen's shape (`FilmPictures.large`), coming a little closer towards its focus; dark
/// until the film is warm and the photo has come, then fading in along the film's own clock without implicit animations.
private struct FilmColdOpenPhoto: View {
    let image: UIImage?
    let focus: UnitPoint
    let scale: Double
    let appear: Double

    var body: some View {
        ZStack {
            FilmStyle.cover
            if let image, appear > 0 {
                Image(uiImage: image)
                    .resizable()
                    .accessibilityIgnoresInvertColors()
                    .scaledToFill()
                    .scaleEffect(scale, anchor: focus)
                    .opacity(appear)
            }
        }
        .clipped()
    }
}
