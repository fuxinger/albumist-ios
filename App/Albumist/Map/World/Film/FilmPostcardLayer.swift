import SwiftUI
import UIKit
import AlbumistMap

struct FilmPostcardLayer: View {
    let player: FilmPlayer
    @ScaledMetric(relativeTo: .headline) private var words: CGFloat = 56

    static let corner = 14.0
    static let top = 130.0
    static let wordsCorner = 12.0

    var body: some View {
        GeometryReader { proxy in
            if let card = player.postcard, let origin = player.postcardOrigin, card.growth > 0 {
                let wordsRoom = min(Double(words), max(Double(proxy.size.height) * 0.24, 56))
                let target = FilmPostcard.place(origin: (x: Double(origin.x), y: Double(origin.y)), left: card.left,
                                                screen: (width: Double(proxy.size.width), height: Double(proxy.size.height)),
                                                words: wordsRoom, top: Self.top)
                let side = Double(FilmPictures.roundSide), grown = card.growth
                let rect = CGRect(x: (Double(origin.x) - side / 2) * (1 - grown) + target.x * grown,
                                  y: (Double(origin.y) - side / 2) * (1 - grown) + target.y * grown,
                                  width: side + (target.width - side) * grown, height: side + (target.height - side) * grown)
                let shape = RoundedRectangle(cornerRadius: side / 2 * (1 - grown) + Self.corner * grown, style: .continuous)
                Group {
                    if let image = player.pictures.whole[card.stop] ?? player.pictures.large[card.stop] {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .accessibilityIgnoresInvertColors()
                            .scaledToFill()
                    } else {
                        Rectangle().fill(Color(white: 0.16))
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .clipShape(shape)
                .overlay(shape.strokeBorder(FilmStyle.warmWhite, lineWidth: 2 + 2 * grown))
                .shadow(color: .black.opacity(0.35 * grown), radius: 4 + 8 * grown, y: 2 + 5 * grown)
                .position(x: rect.midX, y: rect.midY)
                if let lines = player.postcardLines.indices.contains(card.stop) ? player.postcardLines[card.stop] : nil, let place = lines.first {
                    VStack(spacing: 2) {
                        Text(verbatim: place)
                            .font(.headline)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.5)
                        if lines.count > 1 {
                            Text(verbatim: lines[1])
                                .font(.subheadline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Self.wordsCorner, style: .continuous))
                    .frame(maxWidth: target.width)
                    .position(x: target.x + target.width / 2, y: target.y + target.height + 8 + wordsRoom / 2)
                    .opacity(card.caption)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
