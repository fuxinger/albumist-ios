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
    /// Covers the map under the photo (0 ... 1): no map without Apple's logo (blind check 6, M5). The app covers it with
    /// the photo's own colours, soft (`FilmPictures.soft`), black only until those are ready.
    public var mapDim: Double
    /// The dark cover at the start (0 ... 1).
    public var cover: Double
    /// The title card with the trip's numbers on the cover (0 ... 1).
    public var title: Double
    /// The closing titles under the whole trip, and the buttons under them (0 ... 1).
    public var endCard: Double
    public var endButtons: Double
    /// Wow draft 3, at the end: how far the light has run over each leg of `TripFlight.route` (0 ... 1; empty before it
    /// starts and in the calm version), the light's spark, and how far the closing titles' numbers have counted (0 ... 1).
    public var lightTips: [Double] = []
    public var lightPen: GeoCoordinate?
    public var endCount = 1.0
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
    /// How big it is (1: as on the way); wow draft 3: a round photo springs up as the light at the end passes it.
    public var scale: Double

    public init(kind: Kind, opacity: Double, scale: Double = 1) {
        self.kind = kind
        self.opacity = opacity
        self.scale = scale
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
    /// Wow draft 3: which of the place's photos shows (0 first), and how far its slow move has come (0 ... 1) ...
    public var shot = 0
    public var motion = 0.0
    /// ... the next one coming over it (and how far), and how much of the bottom stays clear while the photo comes over
    /// the landscape (Apple's logo and legal link there show through until the map is covered).
    public var incoming: Int?
    public var incomingOpacity = 0.0
    public var incomingMotion = 0.0
    public var clearBottom = 0.0
}

extension FilmFrame {
    /// Whether the map shows: not under the dark cover at the start, nor under the black of a photo.
    public var mapShows: Bool { cover < 0.999 && mapDim < 0.999 }
}

extension FilmPhoto {
    /// Up to this share of the map's height from its middle a growing photo starts at its stop's marker as the map draws
    /// it (lifted onto its mountain, where the line ends) ...
    public static let markerTrusted = 0.03
    /// ... and from this share on at the middle, where the film's camera puts each stop as it arrives; in between it
    /// moves smoothly from the one to the other. On the Mac in the cloud each marker began 85 to 790 points above the
    /// middle and came there only seconds later, once the map had loaded the mountain's height (Mac proof 2.12.2026,
    /// run 46894411639): the photo grew out of the top of the screen, once from above it (Fuchs' acceptance list,
    /// point 9).
    public static let markerIgnored = 0.08

    /// Where a growing photo starts on a map `width` × `height` points: at `marker` (its stop's marker as the map draws
    /// it; nil when the map shows none) while that lies near the middle, else at the middle. A shrinking photo goes back
    /// into its marker as drawn (the map has had the whole photo to load meanwhile).
    public static func growthOrigin(marker: (x: Double, y: Double)?, width: Double, height: Double) -> (x: Double, y: Double) {
        let middle = (x: width / 2, y: height / 2)
        guard let marker, marker.x.isFinite, marker.y.isFinite, height > 0 else { return middle }
        let off = hypot(marker.x - middle.x, marker.y - middle.y) / height
        let share = 1 - FlightPace.smoothstep((off - markerTrusted) / (markerIgnored - markerTrusted))
        return (middle.x + (marker.x - middle.x) * share, middle.y + (marker.y - middle.y) * share)
    }
}
