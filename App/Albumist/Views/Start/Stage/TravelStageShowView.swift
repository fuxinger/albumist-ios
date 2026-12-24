import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// A photo of the stage in layers of how near its things are, for the seconds in which it moves (`TravelStageShow`).
struct TravelStageSwing: @unchecked Sendable {
    let swing: FilmSwing
    let textures: FilmSwingTextures
    /// The part of the photo the stage shows at rest.
    let window: PhotoPair.Rect

    /// Nil where the photo glides flat: it does not stand upright, has people in it, or its depth does not carry (`FilmSwing.carries`, the
    /// film's own rule). All of it on this iPhone, off the main thread. `stage`: how wide the stage is, in points.
    @concurrent
    nonisolated static func make(_ photo: TravelStagePhoto, stage: Double) async -> TravelStageSwing? {
        guard photo.whole.imageOrientation == .up, photo.whole.cgImage != nil, let pipeline = FilmSwingPipeline.shared,
              await TravelStageFaces.found(in: photo.whole)?.isEmpty == true, !Task.isCancelled,
              let (small, raw) = await FilmSwingMaker.shared.depth(of: photo.whole), !Task.isCancelled else { return nil }
        let near = FilmDepthWindows.stretched(raw)
        // Whether the depth carries is seen in the film's own layers; the stage shows the photo as one.
        guard let layers = FilmSwingLayers(photo: small, depth: near), FilmSwing(layers, depth: raw) != nil, !Task.isCancelled else { return nil }
        let point = Double(small.width) * photo.window.width / max(stage, 1)
        guard let whole = FilmSwingLayers(whole: small, depth: near, point: point), let swing = FilmSwing(stage: whole, depth: near),
              !Task.isCancelled, let textures = FilmSwingTextures(whole, photo: photo.whole, on: pipeline.device) else { return nil }
        let window = PhotoPair.Rect(x: photo.window.minX, y: photo.window.minY, width: photo.window.width, height: photo.window.height)
        return TravelStageSwing(swing: swing, textures: textures, window: window)
    }
}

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
                            TravelStageShotView(photo: stage.photos[layer.shot.photo], swing: stage.swings[layer.shot.photo], shot: layer.shot, size: size)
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
    var swing: TravelStageSwing?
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
                .scaleEffect(swing == nil ? flat.larger : 1)
                .offset(x: swing == nil ? flat.aside * size.width : 0)
            if let swing, let renderer {
                let lies = swing.swing.lies(on: (size.width, size.height), window: swing.window, shot: shot)
                FilmSwingLayerView(renderer: renderer) { renderer, scale in
                    let lines = swing.swing.lines(swing.swing.pose(shot), photo: lies, size: (size.width, size.height))
                    renderer.draw(swing.textures, lines, photo: lies.width / max(size.width, 1),
                                  largest: CGSize(width: size.width * scale, height: size.height * scale), withSubject: false)
                }
                .frame(width: size.width, height: size.height)
                // Its last breath goes over into the photo as it was taken, point for point.
                .opacity(min(shot.strength / 0.08, 1))
            }
        }
        .onAppear { if swing != nil, renderer == nil { renderer = FilmSwingRenderer() } }
    }
}
