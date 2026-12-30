import Foundation

/// The last picture of a trip that was shared, for the diagnostic report: counts and times only, no name, no place, no photo.
public struct TripPictureMeasurement: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case route, town, none }
    public enum Photo: String, Codable, Sendable { case none, offered, chosen }

    public var kind = Kind.none
    public var stops = 0
    public var names = 0
    public var photo = Photo.none
    /// The photo's longer side in pixels on the picture before it was drawn.
    public var pixels = 0
    public var milliseconds = 0
    public var kilobytes = 0

    public init() {}

    public init(_ way: TripPicture.Way, drawing: TripPictureDrawing) {
        switch way {
        case .route(let stops, _): (kind, self.stops) = (.route, stops.count)
        case .town: (kind, stops) = (.town, 1)
        case .none: break
        }
        names = drawing.names.count
    }

    public var line: String {
        let way = switch kind {
        case .route: "route, \(stops) places, \(names) named"
        case .town: "one town"
        case .none: "no place"
        }
        let shown = switch photo {
        case .none: "no photo"
        case .offered: "photo offered (\(pixels) px)"
        case .chosen: "photo out of all (\(pixels) px)"
        }
        return "Trip picture shared: \(way); \(shown); \(kilobytes) KB in \(milliseconds) ms"
    }
}
