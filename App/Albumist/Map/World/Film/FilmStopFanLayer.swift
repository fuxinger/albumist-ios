import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Two-stage spatial photo fan over the orbiting 3D map (`FilmStopFanLayout`):
/// 1. Spot anchor + vertical light needle at `leadCoordinate` with the lead photo floating above the visible 3D buildings.
/// 2. Smooth staggered fan-out into 2–4 unshielded, sunlit prints with face-safe crops.
struct FilmStopFanLayer: View {
    let player: FilmPlayer

    var body: some View {
        GeometryReader { proxy in
            if player.flight.edition == .journey,
               let photo = player.motion.photo,
               photo.pair == 0,
               player.flight.wholeFirst != photo.stop,
               player.flight.visits.indices.contains(photo.stop),
               player.pictures.fanPhotoCount(for: photo.stop) >= 2 {
                let stop = photo.stop
                let visit = player.flight.visits[stop]
                let screen = (width: Double(proxy.size.width), height: Double(proxy.size.height))
                let rawAnchor = player.map.leadPoint(ofStop: stop) ?? player.motion.photoOrigin
                    ?? CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                let anchor = (x: Double(rawAnchor.x), y: Double(rawAnchor.y))
                let count = player.pictures.fanPhotoCount(for: stop)
                let aspects = player.pictures.fanAspects(for: stop)
                if let state = FilmStopFanLayout.evaluateStop(
                    stop: stop,
                    time: player.playback.time,
                    visit: visit,
                    availableCount: count,
                    aspects: aspects,
                    anchor: anchor,
                    screen: screen
                ) {
                    ZStack {
                        Color.black.opacity(state.mapVeilOpacity)
                            .ignoresSafeArea()
                        if state.anchorOpacity > 0.01 {
                            FilmSpotAnchorPin(point: rawAnchor, opacity: state.anchorOpacity)
                        }
                        ForEach(state.cards, id: \.index) { card in
                            let asset = player.pictures.fanAsset(card.index, for: stop)
                            FilmFanPrintCard(
                                image: asset.image,
                                focus: asset.focus,
                                card: card
                            )
                        }
                        if photo.caption > 0.001 {
                            FilmJourneyBottomScrim()
                                .opacity(photo.caption)
                                .ignoresSafeArea()
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FilmSpotAnchorPin: View {
    let point: CGPoint
    let opacity: Double

    var body: some View {
        ZStack {
            Circle()
                .fill(FilmStyle.warm.opacity(0.32))
                .frame(width: 28, height: 28)
                .position(point)
            Circle()
                .fill(FilmStyle.warmWhite)
                .frame(width: 8, height: 8)
                .overlay(Circle().stroke(FilmStyle.warm, lineWidth: 2))
                .position(point)
            Capsule()
                .fill(LinearGradient(
                    colors: [FilmStyle.warmWhite, FilmStyle.warm.opacity(0.15)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .frame(width: 2, height: 28)
                .position(x: point.x, y: point.y - 16)
        }
        .opacity(opacity)
    }
}

private struct FilmFanPrintCard: View {
    let image: UIImage?
    let focus: UnitPoint
    let card: FilmStopFanCard

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Group {
            if let image {
                let placement = CoverLoader.placement(
                    imageSize: image.size,
                    focus: focus,
                    filling: CGSize(width: card.rect.width, height: card.rect.height)
                )
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .accessibilityIgnoresInvertColors()
                    .frame(width: placement.width, height: placement.height)
                    .offset(x: placement.minX, y: placement.minY)
                    .frame(width: card.rect.width, height: card.rect.height, alignment: .topLeading)
                    .scaleEffect(card.scale, anchor: focus)
            } else {
                FilmStyle.cover
            }
        }
        .frame(width: card.rect.width, height: card.rect.height)
        .clipped()
        .clipShape(shape)
        .overlay(shape.strokeBorder(FilmStyle.warmWhite.opacity(0.72), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.42), radius: 14, y: 7)
        .rotationEffect(.degrees(card.rotationDegrees))
        .opacity(card.opacity)
        .position(x: card.rect.midX, y: card.rect.midY)
    }
}

/// Bottom-only text scrim (`0.73 ... 1.0`) for `.journey`, keeping the upper ~73 % of every photo at 100 % sunlit brightness.
struct FilmJourneyBottomScrim: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let increased = contrast == .increased
        // The largest text sizes need the tall scrim of `FilmScrim`: their lines reach far above the lowest quarter
        // (second check of the film update 21.12.2026, M5).
        let stops: [Gradient.Stop] = typeSize.isAccessibilitySize
            ? [.init(color: .clear, location: 0.1),
               .init(color: .black.opacity(increased ? 0.7 : 0.55), location: 0.35),
               .init(color: .black.opacity(increased ? 0.85 : 0.75), location: 0.6)]
            : [.init(color: .clear, location: 0.73),
               .init(color: .black.opacity(increased ? 0.55 : 0.42), location: 0.86),
               .init(color: .black.opacity(increased ? 0.82 : 0.68), location: 1.0)]
        LinearGradient(
            stops: stops,
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
