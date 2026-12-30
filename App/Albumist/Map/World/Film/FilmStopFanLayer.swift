import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Two-stage spatial photo fan over the orbiting 3D map (`FilmStopFanLayout`), preserving accessibility (`O6`),
/// large-text contrast scrims (`M5`), and Apple Maps bottom attribution clearance (`O9`).
struct FilmStopFanLayer: View {
    let player: FilmPlayer
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            let name = player.motion.largeName
            if let photo = player.motion.photo, let time = player.motion.fanTime,
               photo.pair == 0,
               player.usesOrbitFan(for: photo.stop),
               player.flight.visits.indices.contains(photo.stop) {
                let stop = photo.stop
                let visit = player.flight.visits[stop]
                let screen = (width: Double(proxy.size.width), height: Double(proxy.size.height))
                let rawAnchor = player.map.leadPoint(ofStop: stop) ?? player.motion.photoOrigin
                    ?? CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                // Where a mountain hides the place, the photo comes out of the middle: no point of light marks it either.
                let soft = player.softLandings[stop]
                let anchor = soft == false ? (x: screen.width / 2, y: screen.height / 2) : (x: Double(rawAnchor.x), y: Double(rawAnchor.y))
                // Leaving, the lead photo flies into the place's own round photo, where the map shows it.
                let round = player.map.point(ofStop: stop).flatMap { CGRect(origin: .zero, size: proxy.size).contains($0) ? $0 : nil }
                let count = player.pictures.fanPhotoCount(for: stop)
                let showcase3D = player.flight.stops.indices.contains(stop) && player.flight.stops[stop].hasDetailed3D
                let aspects = player.pictures.fanAspects(for: stop), depth = player.showcases[stop]?.depth
                // The ground shows the photo itself (`FilmMap.exactStops`).
                let isExact = player.exactLandings.contains(stop)
                if !isExact, let state = FilmStopFanLayout.evaluateStop(
                    stop: stop,
                    time: time,
                    visit: visit,
                    photoGrowth: photo.growth,
                    availableCount: count,
                    showcase3D: showcase3D,
                    aspects: aspects,
                    anchor: anchor,
                    marker: round.map { (x: Double($0.x), y: Double($0.y)) },
                    stage: depth?.card,
                    softly: soft != nil,
                    screen: screen
                ) {
                    let safeBottom = max(proxy.safeAreaInsets.bottom, player.map.view.safeAreaInsets.bottom)
                    let clearBottom = safeBottom + FilmAtmosphereView.attributionClearance
                    ZStack {
                        FilmAttributionSafeVeil(opacity: state.mapVeilOpacity, bottomClearance: clearBottom)
                            .ignoresSafeArea()
                        if state.anchorOpacity > 0.01, !player.map.groundDrawsLine {
                            FilmSpotAnchorPin(point: rawAnchor, opacity: state.anchorOpacity)
                        }
                        if let swing = player.swing(stop), let lead = state.cards.first {
                            FilmSwingPrintCard(pictures: swing, renderer: player.swingRenderer, state: state, card: lead, name: name,
                                               most: count == 1 ? 1.25 : 1)
                            FilmCardLight(card: lead)
                            prints(state.cards.dropFirst(), of: stop)
                        } else if let depth, let cut = player.pictures.cutouts[stop], let lead = state.cards.first, state.lead.depth > 0 {
                            let focus = player.pictures.fanAsset(0, for: stop).focus
                            FilmDepthPrintCard(pictures: cut, layers: FilmDepthLayers(stage: depth, aspect: cut.aspect, focus: (focus.x, focus.y),
                                                                                      card: lead.rect, moment: state.lead),
                                               card: lead, name: name, depth: state.lead.depth)
                            FilmCardLight(card: lead)
                            prints(state.cards.dropFirst(), of: stop)
                        } else {
                            if let name { FilmLargeNameView(name: name) }
                            prints(state.cards[...], of: stop)
                        }
                        let caption = photo.caption * player.captionShare(stop)
                        if caption > 0.001 {
                            Group {
                                if typeSize.isAccessibilitySize {
                                    FilmScrim()
                                } else {
                                    FilmJourneyBottomScrim(bottomClearance: clearBottom, height: proxy.size.height)
                                }
                            }
                            .opacity(caption)
                            .ignoresSafeArea()
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .opacity(photo.opacity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Foto"))
                    .accessibilityValue(Text(verbatim: spokenCaption(stop)))
                    .accessibilityIdentifier("worldmap.film.station")
                } else if isExact {
                    words(name, caption: photo.caption * player.captionShare(stop), height: proxy.size.height)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Foto"))
                        .accessibilityValue(Text(verbatim: spokenCaption(stop)))
                        .accessibilityIdentifier("worldmap.film.station")
                } else if count == 0 {
                    // No photo came for this place: its name and its line over the map (`FilmPlayer.decideFan`).
                    words(name, caption: photo.caption * player.captionShare(stop), height: proxy.size.height)
                }
            } else if let name {
                FilmLargeNameView(name: name)
            }
        }
        .allowsHitTesting(false)
    }

    /// The place's name and, behind its line, the shade.
    private func words(_ name: FilmLargeName?, caption: Double, height: CGFloat) -> some View {
        ZStack {
            FilmJourneyBottomScrim(height: height).opacity(caption).ignoresSafeArea()
            if let name { FilmLargeNameView(name: name) }
        }
    }

    private func prints(_ cards: ArraySlice<FilmStopFanCard>, of stop: Int) -> some View {
        ForEach(cards, id: \.index) { card in
            let asset = player.pictures.fanAsset(card.index, for: stop)
            FilmFanPrintCard(image: asset.image, focus: asset.focus, card: card)
        }
    }

    private func spokenCaption(_ stop: Int) -> String {
        player.captions.indices.contains(stop) ? player.captions[stop].spoken : ""
    }
}

/// Keeps Apple's bottom-left/bottom-right Maps logo & Legal attribution uncovered while gently veiling the upper map (`O9`).
private struct FilmAttributionSafeVeil: View {
    let opacity: Double
    let bottomClearance: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let h = max(proxy.size.height, 1)
            let fadeEnd = max(min(Double((h - bottomClearance) / h), 0.96), 0.55)
            let fadeStart = max(fadeEnd - 0.08, 0.45)
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(opacity), location: 0.0),
                    .init(color: .black.opacity(opacity), location: fadeStart),
                    .init(color: .clear, location: fadeEnd),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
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
        .accessibilityHidden(true)
    }
}

/// The light a photo comes out of and goes back into (`FilmSoftLanding`), on a card that draws itself.
private struct FilmCardLight: View {
    let card: FilmStopFanCard

    var body: some View {
        if card.bright > 0.001 {
            RoundedRectangle(cornerRadius: card.cornerRadius, style: .continuous)
                .fill(.white.opacity(card.bright))
                .frame(width: card.rect.width, height: card.rect.height)
                .rotationEffect(.degrees(card.rotationDegrees))
                .opacity(card.opacity)
                .position(x: card.rect.midX, y: card.rect.midY)
                .accessibilityHidden(true)
        }
    }
}

private struct FilmFanPrintCard: View {
    let image: UIImage?
    let focus: UnitPoint
    let card: FilmStopFanCard

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: card.cornerRadius, style: card.round > 0.5 ? .circular : .continuous)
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
        // As the round photo on the map at the end (`FilmStopView`).
        .overlay(shape.strokeBorder(FilmStyle.warmWhite.opacity(0.75 + 0.25 * card.round), lineWidth: 1.5 + 0.5 * card.round))
        .overlay(shape.fill(.white.opacity(card.bright)))
        .shadow(color: .black.opacity(0.42), radius: 14 - 11 * card.round, y: 7 - 6 * card.round)
        .rotationEffect(.degrees(card.rotationDegrees))
        .opacity(card.opacity)
        .position(x: card.rect.midX, y: card.rect.midY)
        .accessibilityHidden(true)
    }
}

/// Bottom-only text scrim (`0.72 ... 1.0`) for `.journey`, keeping the upper ~72 % of photos at full sunlit brightness.
struct FilmJourneyBottomScrim: View {
    var bottomClearance: CGFloat = 0
    var height: CGFloat = 0
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let increased = contrast == .increased
        let clearsAttribution = bottomClearance > 0 && height > 200
        let endLoc = clearsAttribution ? max(min(Double((height - bottomClearance + 8) / height), 0.96), 0.86) : 1.0
        let stops: [Gradient.Stop] = clearsAttribution
            ? [
                .init(color: .clear, location: 0.70),
                .init(color: .black.opacity(increased ? 0.66 : 0.52), location: 0.82),
                .init(color: .black.opacity(increased ? 0.76 : 0.62), location: max(endLoc - 0.04, 0.84)),
                .init(color: .clear, location: endLoc),
            ]
            : [
                .init(color: .clear, location: 0.73),
                .init(color: .black.opacity(increased ? 0.55 : 0.42), location: 0.86),
                .init(color: .black.opacity(increased ? 0.82 : 0.68), location: 1.0),
            ]
        LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}
