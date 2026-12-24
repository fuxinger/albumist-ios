import SwiftUI
import UIKit
import AlbumistMap

/// The stage's photos in the seconds in which it moves, once a day when Albumist opens, over the title photo at rest. Drawn only while the
/// show runs: at rest the page costs nothing.
struct TravelStageShowView: View {
    let stage: TravelStageState
    var size: CGSize

    var body: some View {
        if let run = stage.run {
            TimelineView(.animation) { timeline in
                let moment = run.moment(at: timeline.date)
                ZStack {
                    ForEach(Self.layers(moment), id: \.shot.photo) { layer in
                        if stage.photos.indices.contains(layer.shot.photo) {
                            TravelStageShotView(photo: stage.photos[layer.shot.photo], depth: stage.depths[layer.shot.photo], shot: layer.shot, size: size)
                                .opacity(layer.opacity)
                        }
                    }
                }
                .opacity(run.presence(at: timeline.date))
                .onChange(of: moment.main) { _, main in stage.main = main }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    struct Layer {
        var shot: TravelStageShow.Shot
        var opacity: Double
    }

    /// What lies over what, from below; each photo once (`TravelStageShow.settled`: the title photo comes in at rest only where no other
    /// layer has it).
    static func layers(_ moment: TravelStageShow.Moment) -> [Layer] {
        var layers = [Layer(shot: moment.under, opacity: 1)]
        if let over = moment.over { layers.append(Layer(shot: over, opacity: moment.share)) }
        if moment.title > 0 { layers.append(Layer(shot: .rest, opacity: moment.title)) }
        return layers
    }
}

/// One photo of the show: in its depth where it has one, else gliding flat, over itself as it lies at rest.
private struct TravelStageShotView: View {
    var photo: TravelStagePhoto
    var depth: PhotoDepth?
    var shot: TravelStageShow.Shot
    var size: CGSize
    @State private var renderer: FilmSwingRenderer?

    var body: some View {
        let flat = shot.flat
        ZStack {
            Image(decorative: photo.picture, scale: 1)
                .resizable()
                .accessibilityIgnoresInvertColors()
                .frame(width: size.width, height: size.height)
                .scaleEffect(depth == nil ? flat.larger : 1)
                .offset(x: depth == nil ? flat.aside * size.width : 0)
            if let depth, let renderer {
                let lies = depth.swing.lies(on: (size.width, size.height), window: depth.window, shot: shot)
                FilmSwingLayerView(renderer: renderer) { renderer, scale in
                    let lines = depth.swing.lines(depth.swing.pose(shot), photo: lies, size: (size.width, size.height))
                    renderer.draw(depth.textures, lines, photo: lies.width / max(size.width, 1),
                                  largest: CGSize(width: size.width * scale, height: size.height * scale), withSubject: false)
                }
                .frame(width: size.width, height: size.height)
                // Its last breath goes over into the photo as it was taken, point for point.
                .opacity(min(shot.strength / 0.08, 1))
            }
        }
        .onAppear { if depth != nil, renderer == nil { renderer = PhotoDepth.renderer() } }
    }
}
