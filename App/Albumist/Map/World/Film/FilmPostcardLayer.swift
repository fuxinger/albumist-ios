import SwiftUI
import UIKit
import AlbumistMap

/// A side place's postcard (film review 4.12.2026, probe „Streiflicht“, `FilmPostcard`): the place's photo grows out of
/// its dot on the map into a landscape postcard beside the light line, the place and its day under it, and goes back
/// into the dot, where its round photo then lies. VoiceOver hears the place as its words come (`FilmPlayer`).
struct FilmPostcardLayer: View {
    let player: FilmPlayer
    /// The words' height under the postcard, the place over its day, with the text's size.
    @ScaledMetric(relativeTo: .headline) private var words: CGFloat = 56

    /// The postcard's corners, and the room kept free at the top for the film's buttons.
    static let corner = 14.0
    static let top = 130.0
    /// The corners of the words' background.
    static let wordsCorner = 12.0

    var body: some View {
        GeometryReader { proxy in
            if let card = player.postcard, let origin = player.postcardOrigin, card.growth > 0 {
                let target = FilmPostcard.place(origin: (x: Double(origin.x), y: Double(origin.y)), left: card.left,
                                                screen: (width: Double(proxy.size.width), height: Double(proxy.size.height)),
                                                words: Double(words), top: Self.top)
                let side = Double(FilmPictures.roundSide), grown = card.growth
                // Out of the place's dot (its round photo's square) into the postcard, every edge straight.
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
                    // The place on one line, its day on the next: a long name never breaks the day apart (second check of
                    // #120, 4.12.2026: „Castellina in Chianti · Tag“ over a lonely „18“).
                    VStack(spacing: 2) {
                        Text(verbatim: place)
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if lines.count > 1 {
                            Text(verbatim: lines[1])
                                .font(.subheadline)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Self.wordsCorner, style: .continuous))
                    .frame(maxWidth: target.width)
                    .position(x: target.x + target.width / 2, y: target.y + target.height + 8 + Double(words) / 2)
                    .opacity(card.caption)
                    .dynamicTypeSize(...FilmStyle.largestType)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
