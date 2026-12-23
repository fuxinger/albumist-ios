import SwiftUI
import UIKit
import AlbumistMap

/// A place's name, large over the map or behind its photo's subject (`FilmDepthStage.Name`).
struct FilmLargeNameView: View {
    let name: FilmLargeName
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let increased = contrast == .increased, font = FilmStyle.editorialUIFont(size: name.place.size, weight: .bold)
        Text(verbatim: name.words)
            .font(FilmStyle.editorialFont(size: name.place.size, weight: .bold))
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(increased ? 0.75 : 0.45), radius: 9)
            .shadow(color: .black.opacity(increased ? 0.65 : 0.35), radius: 2, y: 1)
            .lineLimit(1)
            .fixedSize()
            // The capitals' foot is the frame's lower edge.
            .position(x: name.place.frame.midX, y: name.place.frame.maxY - font.ascender + font.lineHeight / 2)
            .opacity(name.opacity)
            .accessibilityHidden(true)
    }

    /// How wide the film's font sets these words, and how high its capitals are, at one point of size.
    static func measured(_ words: String) -> FilmDepthStage.Words {
        let font = FilmStyle.editorialUIFont(size: 100, weight: .bold)
        let width = (words as NSString).size(withAttributes: [.font: font]).width
        return FilmDepthStage.Words(letters: words.count, width: Double(width) / 100, capital: Double(font.capHeight) / 100)
    }
}

/// The lead photo while it stands by itself, taken apart (`FilmCutoutPictures`): the sky in its card, the place's name over it, and
/// before both the subject, which comes out of the card's upper edge.
struct FilmDepthPrintCard: View {
    let pictures: FilmCutoutPictures
    let layers: FilmDepthLayers
    let card: FilmStopFanCard
    let name: FilmLargeName?
    /// How much of the depth there is (`FilmDepthLayers.Moment.depth`): the sky is darkened for the name with it.
    let depth: Double

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: card.cornerRadius, style: card.round > 0.5 ? .circular : .continuous)
        let edge = FilmStyle.warmWhite.opacity(0.75 + 0.25 * card.round), line = 1.5 + 0.5 * card.round
        ZStack {
            placed(layer(pictures.ground, at: layers.ground)
                .overlay(alignment: .top) { FilmNameShade(place: name?.place, card: card, depth: depth) }
                .clipShape(shape)
                .overlay(shape.strokeBorder(edge, lineWidth: line))
                .shadow(color: .black.opacity(0.42), radius: 14 - 11 * card.round, y: 7 - 6 * card.round))
            if let name { FilmLargeNameView(name: name) }
            placed(ZStack {
                layer(pictures.shadow, at: layers.subject).offset(y: 3).opacity(depth)
                layer(pictures.subject, at: layers.subject)
            }
            .clipShape(FilmOpenCard(radius: card.cornerRadius, pop: layers.pop))
            // The card's edge goes on before the subject at its foot, behind it at its head.
            .overlay(shape.strokeBorder(edge, lineWidth: line)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black, location: 0.6)], startPoint: .top, endPoint: .bottom))))
        }
        .accessibilityHidden(true)
    }

    private func layer(_ image: UIImage, at rect: PhotoPair.Rect) -> some View {
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .accessibilityIgnoresInvertColors()
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.x, y: rect.y)
            .frame(width: card.rect.width, height: card.rect.height, alignment: .topLeading)
    }

    private func placed(_ content: some View) -> some View {
        content
            .rotationEffect(.degrees(card.rotationDegrees))
            .opacity(card.opacity)
            .position(x: card.rect.midX, y: card.rect.midY)
    }
}

/// The darker sky behind the name in the photo's card, as far down as that and a little on (`FilmDepthStage.Name.shade`).
struct FilmNameShade: View {
    let place: FilmDepthStage.Name?
    let card: FilmStopFanCard
    let depth: Double

    var body: some View {
        if let place, place.shade > 0 {
            let foot = place.frame.maxY - card.rect.y, soft = 34.0
            LinearGradient(stops: [.init(color: .black.opacity(place.shade), location: 0),
                                   .init(color: .black.opacity(place.shade), location: max(foot, 1) / max(foot + soft, 1)),
                                   .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: max(foot + soft, 0))
                .opacity(depth)
        }
    }
}

/// The photo's card, open at its head by `pop` points: there the subject comes out of it.
struct FilmOpenCard: Shape {
    var radius: Double
    var pop: Double

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        if pop > 0 { path.addRect(CGRect(x: rect.minX, y: rect.minY - pop, width: rect.width, height: pop + rect.height / 2)) }
        return path
    }
}
