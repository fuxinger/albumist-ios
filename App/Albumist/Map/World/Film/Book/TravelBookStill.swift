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

    /// The film's last picture as the screen shows it: Apple's still, the places' marks on it and the light over it.
    static func whole(_ ground: CGImage, of map: FilmMap) -> CGImage? {
        let bounds = map.view.bounds, format = UIGraphicsImageRendererFormat()
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        (format.scale, format.opaque) = (CGFloat(ground.width) / bounds.width, true)
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { drawing in
            UIImage(cgImage: ground).draw(in: bounds)
            for mark in map.standing {
                let place = mark.convert(mark.bounds, to: map.view)
                drawing.cgContext.saveGState()
                drawing.cgContext.translateBy(x: place.minX, y: place.minY)
                mark.layer.render(in: drawing.cgContext)
                drawing.cgContext.restoreGState()
            }
            for view in [map.atmosphere, map.light] as [UIView] { _ = view.drawHierarchy(in: bounds, afterScreenUpdates: false) }
        }.cgImage
    }
}

private extension FilmMap {
    /// What stands on the map at the trip's places, as it shows now.
    var standing: [UIView] {
        view.annotations.compactMap { view.view(for: $0) }.filter { ($0 is FilmStopView || $0 is FilmHouseView) && !$0.isHidden && $0.alpha > 0.01 }
    }
}
