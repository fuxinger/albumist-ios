import MapKit
import UIKit
import AlbumistMap

/// Apple's own stills of its map for the album: the country on the page (`TravelBookLand`), and what the film's last map shows
/// (`TravelBookFarewellPlayer`).
@MainActor
enum TravelBookStill {
    /// Nil without an answer within `limit`, or when nobody waits for it any more.
    static func taken(_ options: MKMapSnapshotter.Options, within limit: Duration) async -> CGImage? {
        let snapshotter = MKMapSnapshotter(options: options), answer = FilmFirstAnswer<CGImage?>()
        let picture: CGImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                answer.wait(continuation)
                snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in answer.give(snapshot?.image.cgImage) }
                Task {
                    try? await Task.sleep(for: limit)
                    answer.give(nil)
                }
            }
        } onCancel: {
            answer.give(nil)
        }
        // Neither the time limit nor a cancelled task stops the snapshotter by itself.
        if picture == nil { snapshotter.cancel() }
        return picture
    }

    private static let timeLimit = Duration.seconds(9)

    /// Exactly what the map shows as the film ends. A picture of the map's own view would be black: the graphics chip draws the map, and no copy
    /// of a view holds that (recording 51295351566).
    static func last(of flight: TripFlight, on map: FilmMap) async -> CGImage? {
        guard let camera = flight.lens.still(of: flight.camera(at: flight.farewell ?? flight.duration)) else { return nil }
        let size = CGSize(width: flight.lens.width, height: flight.lens.height), scale = min(max(Double(map.view.traitCollection.displayScale), 1), 2)
        return await taken(FilmSnapshotGround.options(camera, size: size, scale: scale, drawn: !map.light.isSatellite), within: timeLimit)
    }

    /// The film's last picture as the screen shows it: Apple's still with the places' marks on it and the sky's light over them. The line the
    /// album draws itself (`TravelBookShader`).
    static func whole(_ ground: CGImage, of map: FilmMap) -> CGImage? {
        let marks = map.standing.map { (layer: $0.layer, place: $0.convert($0.bounds, to: map.view)) }
        let tint = map.light.darkCore ?? FilmStyle.warmLine
        let dots = map.light.cachedDots.solid.map { (place: map.view.convert($0, from: map.light), tint: tint) }
        return whole(ground, size: map.view.bounds.size, marks: marks, sky: map.atmosphere.layer, dots: dots)
    }

    /// Everything is drawn here, layer by layer. A copy of the screen (`drawHierarchy`) of a view the graphics chip draws, like the light, is a
    /// black sheet over all that lies below it: so the map lay black in the album in recording 51310716013.
    static func whole(_ ground: CGImage, size: CGSize, marks: [(layer: CALayer, place: CGRect)], sky: CALayer,
                      dots: [(place: CGPoint, tint: UIColor)]) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (CGFloat(ground.width) / size.width, true, .standard)
        return UIGraphicsImageRenderer(size: size, format: format).image { drawing in
            let context = drawing.cgContext
            UIImage(cgImage: ground).draw(in: CGRect(origin: .zero, size: size))
            for mark in marks {
                context.saveGState()
                context.translateBy(x: mark.place.minX, y: mark.place.minY)
                mark.layer.render(in: context)
                context.restoreGState()
            }
            sky.render(in: context)
            for dot in dots {
                for (radius, colour) in [(FilmLightView.dotRadius + 1.5, FilmStyle.warmWhiteLine), (FilmLightView.dotRadius, dot.tint)] {
                    context.setFillColor(colour.cgColor)
                    context.fillEllipse(in: CGRect(x: dot.place.x - radius, y: dot.place.y - radius, width: radius * 2, height: radius * 2))
                }
            }
        }.cgImage
    }

    /// Whether most of the picture is black; nil where it cannot be read.
    static func isBlack(_ picture: CGImage) -> Bool? {
        guard let points = FilmSoftPicture.points(picture, width: 20, height: 40) else { return nil }
        let dark = stride(from: 0, to: points.count, by: 4).count { max(points[$0], points[$0 + 1], points[$0 + 2]) < 12 }
        return dark * 8 > points.count
    }
}

private extension FilmMap {
    /// What stands on the map at the trip's places, as it shows now.
    var standing: [UIView] {
        if isOwn { return marks.subviews.filter { !$0.isHidden && $0.alpha > 0.01 } }
        return view.annotations.compactMap { view.view(for: $0) }.filter { ($0 is FilmStopView || $0 is FilmHouseView) && !$0.isHidden && $0.alpha > 0.01 }
    }
}
