import SwiftUI
import UIKit
import AlbumistMap

/// The combined film's opening seconds (`FilmColdOpen`): displays a dynamic 3-photo staggered fan collage when at least
/// two opening highlights are available, retreating smoothly into the first stop's glowing point on the paper.
struct FilmColdOpenLayer: View {
    let player: FilmPlayer?

    static let pointSide: CGFloat = 14
    static let glowRadius: CGFloat = 26
    static let arrives = 0.25

    var body: some View {
        ZStack {
            if let player {
                if let cold = player.coldOpen {
                    GeometryReader { proxy in
                        shown(cold, player: player, in: proxy)
                    }
                }
            } else {
                FilmStyle.cover
            }
            if player?.waitsForMap ?? true { FilmWaitSign() }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func shown(_ cold: FilmColdOpen, player: FilmPlayer, in proxy: GeometryProxy) -> some View {
        let size = proxy.size
        let origin = proxy.frame(in: .global).origin
        let first = player.paperRoute.flatMap { route in
            route.stops.first.flatMap { route.points.indices.contains($0) ? route.points[$0] : nil }
        }
        let point = first.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
            ?? CGPoint(x: size.width / 2, y: size.height / 2)
        let trio = player.pictures.coldTrio
        ZStack {
            if trio.count >= 2, cold.photo > 0 {
                let since = max(player.playback.time - player.flight.start, 0)
                let cards = FilmStopFanLayout.openingTrio(
                    count: trio.count,
                    cold: cold,
                    since: since,
                    screen: (width: Double(size.width), height: Double(size.height)),
                    targetPoint: (x: Double(point.x), y: Double(point.y))
                )
                FilmStyle.cover
                    .opacity(1 - Self.smoothstep((cold.retreat - 0.55) / 0.45))
                ForEach(cards, id: \.slot) { card in
                    let img = trio[card.slot]
                    let foc = player.pictures.coldTrioFocus.indices.contains(card.slot)
                        ? player.pictures.coldTrioFocus[card.slot] : .center
                    let back = CGFloat(cold.retreat)
                    let radius = 14 * (1 - back) + min(CGFloat(card.rect.width), CGFloat(card.rect.height)) / 2 * back
                    FilmColdOpenTrioCard(image: img, focus: foc, rect: card.rect, scale: card.scale, cornerRadius: radius)
                        .opacity(card.opacity * max(player.coldOpenAppear, 0.85))
                }
            } else if cold.photo > 0 {
                let back = CGFloat(cold.retreat)
                let width = size.width + (Self.pointSide - size.width) * back
                let height = size.height + (Self.pointSide - size.height) * back
                let hasDedicated = player.pictures.coldLarge != nil
                let openImage = player.pictures.coldLarge ?? player.pictures.large[0]
                let openFocus = hasDedicated ? (player.pictures.coldFocus ?? .center) : (player.pictures.focus[0] ?? .center)
                FilmColdOpenPhoto(image: openImage, focus: openFocus,
                                  scale: 1 + TripFlight.coldBreath * cold.breath,
                                  appear: player.coldOpenAppear)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: min(width, height) / 2 * back, style: .continuous))
                    .position(x: size.width / 2 + (point.x - size.width / 2) * back,
                              y: size.height / 2 + (point.y - size.height / 2) * back)
                    .opacity(1 - Self.smoothstep((cold.retreat - 0.75) / 0.25))
            }
            if cold.glow > 0 {
                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: FilmStyle.warmWhite, location: 0),
                        .init(color: FilmStyle.warmWhite, location: 0.2),
                        .init(color: FilmStyle.warm.opacity(0.9), location: 0.38),
                        .init(color: FilmStyle.paperLine.opacity(0.28), location: 0.62),
                        .init(color: FilmStyle.paperLine.opacity(0), location: 1),
                    ], center: .center, startRadius: 0, endRadius: Self.glowRadius))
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

/// The film is still worked out, or its map loads: roads and pictures from Apple's map can take seconds on a slow network, and until then the
/// screen was only dark (second check of 23.12.2026). Not for a film that is there in a moment. VoiceOver hears it from the card under it
/// (`FilmOpeningCard`).
private struct FilmWaitSign: View {
    static let after = Duration.milliseconds(800)
    @State private var isLate = false

    var body: some View {
        ProgressView()
            .controlSize(.large)
            .tint(FilmStyle.warmWhite)
            .accessibilityHidden(true)
            .opacity(isLate ? 1 : 0)
            .task {
                try? await Task.sleep(for: Self.after)
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.3)) { isLate = true }
            }
    }
}

private struct FilmColdOpenTrioCard: View {
    let image: UIImage
    let focus: UnitPoint
    let rect: PhotoPair.Rect
    let scale: Double
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let box = CGSize(width: max(rect.width, 1), height: max(rect.height, 1))
        let placement = CoverLoader.placement(imageSize: image.size, focus: focus, filling: box)
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .accessibilityIgnoresInvertColors()
            .frame(width: placement.width, height: placement.height)
            .offset(x: placement.minX, y: placement.minY)
            .frame(width: box.width, height: box.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: focus)
            .clipped()
            .clipShape(shape)
            .overlay(shape.strokeBorder(FilmStyle.warmWhite.opacity(0.75), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
            .position(x: rect.midX, y: rect.midY)
    }
}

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
