import SwiftUI
import UIKit
import AlbumistMap

struct FilmDepthPhotoRepresentable: UIViewRepresentable {
    let image: UIImage
    let depth: FilmDepthMap
    let targetPoints: CGSize
    let viewSize: CGSize
    let scale: Double
    let anchor: UnitPoint
    let parallax: FilmParallaxSample
    var bloom: Double = 1.0
    var gauge: FilmGauge?

    func makeUIView(context: Context) -> FilmDepthPhotoUIView {
        let view = FilmDepthPhotoUIView(frame: CGRect(origin: .zero, size: viewSize))
        view.gauge = gauge
        view.configure(image: image, depth: depth, targetPoints: targetPoints, viewSize: viewSize,
                       scale: scale, anchor: anchor, parallax: parallax, bloom: bloom)
        return view
    }

    func updateUIView(_ view: FilmDepthPhotoUIView, context: Context) {
        view.configure(image: image, depth: depth, targetPoints: targetPoints, viewSize: viewSize,
                       scale: scale, anchor: anchor, parallax: parallax, bloom: bloom)
    }
}
