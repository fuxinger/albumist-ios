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

    /// The film's last picture as the screen shows it but for the places' marks (`marks`): Apple's still or the last picture of a ground of its own,
    /// the sky's light and the dots over it. It is numbers and one picture, so it may be drawn off the main thread. The line the album draws itself
    /// (`TravelBookShader`).
    ///
    /// Everything is drawn here, layer by layer. A copy of the screen (`drawHierarchy`) of a view the graphics chip draws, like the light, is a
    /// black sheet over all that lies below it: so the map lay black in the album in recording 51310716013.
    struct Picture: @unchecked Sendable {
        let ground: CGImage
        /// The screen's, in its points.
        let size: CGSize
        let sky: [FilmSkyGlow]
        let dots: [Dot]

        var width: Int { ground.width }
        var height: Int { ground.height }

        /// A place of the screen in this picture's own points.
        func place(_ place: CGRect) -> CGRect {
            let across = CGFloat(width) / size.width, down = CGFloat(height) / size.height
            return CGRect(x: place.minX * across, y: place.minY * down, width: place.width * across, height: place.height * down)
        }

        /// `context` counts its points from the upper left corner. `standing` draws what stands on the ground, in the screen's points (`draw(_:in:)`).
        func draw(in context: CGContext, standing: (CGContext) -> Void = { _ in }) {
            context.saveGState()
            context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
            TravelBookPress.put(ground, in: CGRect(origin: .zero, size: size), of: context)
            standing(context)
            for glow in sky { glow.draw(in: context) }
            for dot in dots {
                context.setFillColor(dot.colour)
                context.fillEllipse(in: CGRect(x: dot.place.x - dot.radius, y: dot.place.y - dot.radius, width: dot.radius * 2, height: dot.radius * 2))
            }
            context.restoreGState()
        }
    }

    struct Dot {
        let place: CGPoint, radius: CGFloat, colour: CGColor
    }

    /// What stands on the map at a place, and where on the screen.
    @MainActor struct Mark {
        let layer: CALayer, place: CGRect
        /// All it draws: its photo stands up out of its own frame, with a shadow around it.
        let reach: CGRect

        init(layer: CALayer, place: CGRect) {
            (self.layer, self.place) = (layer, place)
            reach = Self.reach(of: layer).offsetBy(dx: place.minX - layer.bounds.minX, dy: place.minY - layer.bounds.minY).insetBy(dx: -12, dy: -12)
        }

        private static func reach(of layer: CALayer) -> CGRect {
            (layer.sublayers ?? []).filter { !$0.isHidden }.reduce(layer.bounds) { $0.union(layer.convert(reach(of: $1), from: $1)) }
        }
    }

    static func picture(_ ground: CGImage, of map: FilmMap) -> Picture? {
        let size = map.view.bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        // A ground that draws the line itself has no dots, and the light still knows those from before.
        let dots = map.groundDrawsLine ? [] : map.light.cachedDots.solid.map { map.view.convert($0, from: map.light) }
        return Picture(ground: ground, size: size, sky: map.atmosphere.glows, dots: Self.dots(dots, tint: map.light.darkCore ?? FilmStyle.warmLine))
    }

    /// Each with its bright rim, as the light draws them (`FilmLightView`).
    static func dots(_ places: [CGPoint], tint: UIColor) -> [Dot] {
        places.flatMap { place in
            [Dot(place: place, radius: FilmLightView.dotRadius + 1.5, colour: FilmStyle.warmWhiteLine.cgColor),
             Dot(place: place, radius: FilmLightView.dotRadius, colour: tint.cgColor)]
        }
    }

    /// Only those that reach into what the context takes on just now (`TravelBookPress.again`).
    static func draw(_ marks: [Mark], in context: CGContext) {
        for mark in marks where mark.reach.intersects(context.boundingBoxOfClipPath) {
            context.saveGState()
            context.translateBy(x: mark.place.minX, y: mark.place.minY)
            mark.layer.render(in: context)
            context.restoreGState()
        }
    }

    static func marks(on map: FilmMap) -> [Mark] { map.standing.map { Mark(layer: $0.layer, place: $0.convert($0.bounds, to: map.view)) } }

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
