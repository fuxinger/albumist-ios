import Foundation
import AlbumistCore

/// Everything the trip film (`TripFlight`) shows at one moment.
public struct FilmFrame: Sendable {
    public var camera: FilmCamera
    /// How far each leg of `TripFlight.route` is drawn: the share of its way (0 not begun, 1 whole).
    public var lineTips: [Double]
    /// How much each leg shows (the calm version fades them in).
    public var lineOpacities: [Double]
    /// The pen at the end of the line while a leg grows (not in the calm version).
    public var pen: GeoCoordinate?
    /// One per stop.
    public var markers: [FilmMarker]
    /// How much the house shows (only in views 300 to 3,000 km wide, `MapHome.showsHouse`).
    public var house: Double
    public var photo: FilmPhoto?
    /// Black over the map, under the photo (0 ... 1): no map without Apple's logo (blind check 6, M5).
    public var mapDim: Double
    /// The dark cover at the start (0 ... 1).
    public var cover: Double
    /// The title card with the trip's numbers on the cover (0 ... 1).
    public var title: Double
    /// The closing titles under the whole trip, and the buttons under them (0 ... 1).
    public var endCard: Double
    public var endButtons: Double
}

/// A stop on the film's map: a dot before its visit, its photo small and round after it.
public struct FilmMarker: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// Where the line goes next.
        case dot
        /// The stop's photo, small and round, after its visit.
        case photo
    }

    public var kind: Kind
    public var opacity: Double

    public init(kind: Kind, opacity: Double) {
        self.kind = kind
        self.opacity = opacity
    }
}

/// The photo of the stop being visited, growing out of its place on the map.
public struct FilmPhoto: Hashable, Sendable {
    public var stop: Int
    /// 0 at the stop's place on the map, 1 filling the screen (already eased).
    public var growth: Double
    /// 1 while it grows; the calm version fades it.
    public var opacity: Double
    /// Slowly closer while it fills the screen (1 ... 1 + `TripFlight.photoPush`).
    public var scale: Double
    /// The place's name and day on the photo.
    public var caption: Double
}
