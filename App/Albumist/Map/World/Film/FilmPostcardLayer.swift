import SwiftUI
import UIKit
import AlbumistMap

/// Side-place Boomerang print (`FilmStopFanLayout.boomerangPose`): sweeps out of its place along a curved arc on the convex
/// free side away from both route branches, hovers cleanly with its `New York` serif title and tracked day on a thin glowing
/// stem, and flies back into its place, where it becomes the round photo on the map.
struct FilmPostcardLayer: View {
    let player: FilmPlayer
    @ScaledMetric(relativeTo: .headline) private var placeSize: CGFloat = 17

    static let top = 112.0

    var body: some View {
        GeometryReader { proxy in
            if let card = player.postcard, let origin = player.postcardOrigin, card.growth > 0 {
                let safeBottom = max(proxy.safeAreaInsets.bottom, player.map.view.safeAreaInsets.bottom)
                let bottomClear = Double(safeBottom + FilmAtmosphereView.attributionClearance + 12)
                let screen = (width: Double(proxy.size.width), height: Double(proxy.size.height))
                let freeNormal = player.map.passFreeNormal(
                    ofStop: card.stop,
                    origin: origin,
                    preferLeft: card.left,
                    screen: proxy.size
                )
                let pose = FilmStopFanLayout.boomerangPose(
                    progress: card.progress,
                    into: card.into,
                    origin: (x: Double(origin.x), y: Double(origin.y)),
                    freeNormal: freeNormal,
                    above: player.map.passHoversAbove(ofStop: card.stop, origin: origin, screen: proxy.size),
                    screen: screen,
                    clear: (top: Self.top, bottom: bottomClear)
                )
                let rect = CGRect(x: pose.rect.x, y: pose.rect.y, width: pose.rect.width, height: pose.rect.height)
                let shape = RoundedRectangle(cornerRadius: pose.cornerRadius, style: pose.round > 0.5 ? .circular : .continuous)
                let lines = player.postcardLines.indices.contains(card.stop) ? player.postcardLines[card.stop] : nil
                // In its place it looks as the round photo on the map does there (`FilmStopView`).
                let paper = FilmStyle.paper.opacity(1 - pose.round), white = FilmStyle.warmWhite.opacity(pose.round)
                let border: CGFloat = 2.5 - 0.5 * pose.round
                let shade: (radius: CGFloat, y: CGFloat) = (12 - 9 * pose.round, 6 - 5 * pose.round)
                // Its words are set for the hovering print and only shrink with it, never broken anew on its way.
                let whole = CGSize(width: pose.wholeWidth, height: pose.wholeHeight), wordsScale: CGFloat = rect.width / whole.width

                ZStack {
                    if pose.tetherOpacity > 0.01 {
                        Path { path in
                            path.move(to: origin)
                            path.addLine(to: CGPoint(x: pose.tetherX, y: pose.tetherY))
                        }
                        .stroke(
                            FilmStyle.warmWhite.opacity(0.75 * pose.tetherOpacity),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                        )
                    }

                    ZStack(alignment: .bottomLeading) {
                        if let image = player.pictures.whole[card.stop] ?? player.pictures.large[card.stop] {
                            let foc = player.pictures.focus[card.stop] ?? .center
                            let box = CGSize(width: max(rect.width, 1), height: max(rect.height, 1))
                            let placement = CoverLoader.placement(imageSize: image.size, focus: foc, filling: box)
                            Image(uiImage: image)
                                .resizable()
                                .interpolation(.high)
                                .accessibilityIgnoresInvertColors()
                                .frame(width: placement.width, height: placement.height)
                                .offset(x: placement.minX, y: placement.minY)
                                .frame(width: box.width, height: box.height, alignment: .topLeading)
                        } else {
                            FilmStyle.cover
                        }
                        if let lines, let place = lines.first, card.caption > 0.001 {
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.42),
                                    .init(color: .black.opacity(0.54), location: 0.72),
                                    .init(color: .black.opacity(0.80), location: 1.0),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .opacity(card.caption)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: place)
                                    .font(FilmStyle.editorialFont(size: placeSize, weight: .semibold))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.55)
                                if lines.count > 1 {
                                    Text(verbatim: lines[1])
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .textCase(.uppercase)
                                        .tracking(1.1)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .opacity(0.88)
                                }
                            }
                            .foregroundStyle(FilmStyle.warmWhite)
                            .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)
                            .frame(width: whole.width, height: whole.height, alignment: .bottomLeading)
                            .scaleEffect(wordsScale, anchor: .bottomLeading)
                            .opacity(card.caption)
                        }
                    }
                    .frame(width: rect.width, height: rect.height, alignment: .bottomLeading)
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(paper, lineWidth: border)
                        shape.strokeBorder(white, lineWidth: border)
                    }
                    .shadow(color: .black.opacity(0.38 * pose.opacity), radius: shade.radius, y: shade.y)
                    .rotation3DEffect(.degrees(pose.mapTiltDegrees), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
                    .rotationEffect(.degrees(pose.bankDegrees))
                    .opacity(pose.opacity)
                    .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
