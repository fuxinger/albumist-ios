import SwiftUI
import UIKit
import AlbumistMap

/// The first photo of the fan while it swings (`FilmSwing`): in its card the photo, seen from a little to the left and then to the
/// right, and where it carries that (`FilmDepthStage`) the place's name behind its subject, which comes out of the card's upper edge.
struct FilmSwingPrintCard: View {
    let pictures: FilmSwingPictures
    let renderer: FilmSwingRenderer
    let state: FilmStopFanState
    let card: FilmStopFanCard
    let name: FilmLargeName?
    /// So many times as large as by itself the card can become.
    let most: Double

    var body: some View {
        let moment = state.lead, pose = pictures.swing.pose(moment.since, strength: moment.swing), photo = photo
        let pop = pictures.stage.map { FilmDepthLayers(stage: $0, aspect: pictures.aspect, focus: pictures.focus, card: card.rect, moment: moment).pop } ?? 0
        // In the fan the photo is one again, and lies over whatever is left of the name.
        let stands = pictures.stage != nil && moment.depth > 0
        let shape = RoundedRectangle(cornerRadius: card.cornerRadius, style: card.round > 0.5 ? .circular : .continuous)
        let edge = FilmStyle.warmWhite.opacity(0.75 + 0.25 * card.round), line = 1.5 + 0.5 * card.round
        ZStack {
            if !stands, let name { FilmLargeNameView(name: name) }
            placed(layer(FilmSwingLayerView(renderer: renderer) { renderer, scale in draw(renderer, scale, photo, pose, withSubject: stands) })
                .overlay(alignment: .top) { FilmNameShade(place: name?.place, card: card, depth: moment.depth) }
                .clipShape(shape)
                .overlay(shape.strokeBorder(edge, lineWidth: line))
                .background(shape.fill(FilmStyle.cover).shadow(color: .black.opacity(0.42), radius: 14 - 11 * card.round, y: 7 - 6 * card.round)))
            if stands {
                if let name { FilmLargeNameView(name: name) }
                placed(ZStack {
                    if let shadow = pictures.shadow {
                        Image(uiImage: shadow)
                            .resizable()
                            .accessibilityIgnoresInvertColors()
                            .frame(width: photo.width, height: photo.height)
                            .offset(x: photo.x + pictures.swing.goes(pictures.near, at: pose) * photo.width, y: photo.y + 3)
                            .frame(width: card.rect.width, height: card.rect.height, alignment: .topLeading)
                            .opacity(moment.depth)
                    }
                    layer(FilmSwingLayerView(renderer: renderer, isSubject: true))
                }
                .clipShape(FilmOpenCard(radius: card.cornerRadius, pop: pop))
                // The card's edge goes on before the subject at its foot, behind it at its head.
                .overlay(shape.strokeBorder(edge, lineWidth: line)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black, location: 0.6)],
                                         startPoint: .top, endPoint: .bottom))))
            }
        }
        .accessibilityHidden(true)
    }

    private var head: Double { pictures.stage.map(FilmDepthLayers.head) ?? 0 }

    /// Where the whole photo lies, from the card's upper left corner.
    private var photo: PhotoPair.Rect {
        let rect = card.rect
        if let stage = pictures.stage {
            return FilmDepthLayers(stage: stage, aspect: pictures.aspect, focus: pictures.focus, card: rect, moment: state.lead).ground
        }
        let lies = pictures.swing.lies(in: (rect.width, rect.height), window: pictures.window, focus: pictures.focus, strength: state.lead.swing)
        // It grows a little all the time, as every other print.
        let more = max(card.scale, 1), middle = (x: rect.width / 2, y: rect.height / 2)
        return PhotoPair.Rect(x: middle.x + (lies.x - middle.x) * more, y: middle.y + (lies.y - middle.y) * more,
                              width: lies.width * more, height: lies.height * more)
    }

    private func draw(_ renderer: FilmSwingRenderer, _ scale: CGFloat, _ photo: PhotoPair.Rect, _ pose: FilmSwing.Pose, withSubject: Bool) {
        let width = max(card.rect.width, 1), height = max(card.rect.height, 1) + head
        let lines = pictures.swing.lines(pose, photo: PhotoPair.Rect(x: photo.x, y: photo.y + head, width: photo.width, height: photo.height),
                                         size: (width, height))
        let largest = CGSize(width: state.alone.width * most * scale, height: (state.alone.height + head) * most * scale)
        renderer.draw(pictures.textures, lines, photo: photo.width / width, largest: largest, withSubject: withSubject)
    }

    /// One of the two layers, which reach over the card's upper edge by the subject's room.
    private func layer(_ view: FilmSwingLayerView) -> some View {
        view
            .frame(width: card.rect.width, height: card.rect.height + head)
            .frame(width: card.rect.width, height: card.rect.height, alignment: .bottom)
    }

    private func placed(_ content: some View) -> some View {
        content
            .rotationEffect(.degrees(card.rotationDegrees))
            .opacity(card.opacity)
            .position(x: card.rect.midX, y: card.rect.midY)
    }
}
