import SwiftUI
import UIKit
import AlbumistMap

/// Side-place postcard (`Sprint B`): frames the photo as a white-bordered editorial print with place name (`New York`
/// `.serif`) and tracked day (`SF Pro` `.monospacedDigit()`) integrated directly over a soft bottom photographic scrim,
/// eliminating detached `.regularMaterial` map toasts and sitting cleanly beside the route point.
struct FilmPostcardLayer: View {
    let player: FilmPlayer
    @ScaledMetric(relativeTo: .headline) private var placeSize: CGFloat = 17

    static let corner = 12.0
    static let top = 124.0

    var body: some View {
        GeometryReader { proxy in
            if let card = player.postcard, let origin = player.postcardOrigin, card.growth > 0 {
                let safeBottom = max(proxy.safeAreaInsets.bottom, player.map.view.safeAreaInsets.bottom)
                let bottomClear = Double(safeBottom + FilmAtmosphereView.attributionClearance + 8)
                let target = FilmPostcard.place(
                    origin: (x: Double(origin.x), y: Double(origin.y)),
                    left: card.left,
                    screen: (width: Double(proxy.size.width), height: Double(proxy.size.height)),
                    words: 0,
                    top: Self.top,
                    bottomClearance: bottomClear
                )
                let side = Double(FilmPictures.roundSide), grown = card.growth
                let rect = CGRect(
                    x: (Double(origin.x) - side / 2) * (1 - grown) + target.x * grown,
                    y: (Double(origin.y) - side / 2) * (1 - grown) + target.y * grown,
                    width: side + (target.width - side) * grown,
                    height: side + (target.height - side) * grown
                )
                let shape = RoundedRectangle(cornerRadius: side / 2 * (1 - grown) + Self.corner * grown, style: .continuous)
                let lines = player.postcardLines.indices.contains(card.stop) ? player.postcardLines[card.stop] : nil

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
                                .init(color: .clear, location: 0.36),
                                .init(color: .black.opacity(0.55), location: 0.68),
                                .init(color: .black.opacity(0.82), location: 1.0),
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
                        .opacity(card.caption)
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .clipShape(shape)
                .overlay(shape.strokeBorder(FilmStyle.paper, lineWidth: 2 + 1.5 * grown))
                .shadow(color: .black.opacity(0.38 * grown), radius: 5 + 10 * grown, y: 2 + 6 * grown)
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
