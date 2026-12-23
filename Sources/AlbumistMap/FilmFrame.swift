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
    /// The bright veil of a time jump over a long leg (0 ... 1, `FilmJump`), and the jump with its line while the veil
    /// is there.
    public var veil: Double = 0
    public var jumpLine: FilmJumpLine?
    /// The second photo of a stop with two (Fable's idea 5, `PhotoPair`).
    public var second: FilmSecondPhoto?
    /// Beginning A's paper while it shows (Fable's idea 7, `FilmOpening.signature`).
    public var opening: FilmOpeningFrame?
    /// The light running along the whole line at the end (Fable's idea 9, `FilmEnding.lightRun`).
    public var run: FilmRun?
    /// The closing titles' three lines (the time, the name, the numbers), each from 0 to 1 within `endCard`: one after
    /// the other in Fable's idea 9, else all with the card.
    public var endRows: [Double] = [1, 1, 1]
    /// Beginning B while its paper, name and lines show (Fable's „Mitten hinein“, `FilmOpening.midst`).
    public var midst: FilmMidstFrame?
    /// The album hides the map: before it opens the film, and once the map has become its page (`FilmOpening.album`, `FilmEnding.album`).
    public var isUnderAlbum = false
    /// The line in a flight from the trip's own days (Fable's idea 8, `FilmLegLine`).
    public var legLine: FilmLegLine?
    /// Fable's version 2, its finale (`TripFlight.lineupPhotos`): how far each stop's photo has gone from its stem into
    /// the row above the closing titles (none in every other film), and how strongly the last photo shows behind them.
    public var lineup: [Double] = []
    public var finalPhoto = 0.0
    /// The light the camera rides from the trip's name to the first stop (Fuchs 4.12.2026, `TripFlight.ride`).
    public var ride: FilmRideLight?
    /// A side place's postcard while the camera passes it (film review 4.12.2026, probe „Streiflicht“, `FilmPostcard`).
    public var postcard: FilmPostcard?
    /// The combined film's first seconds: the first place's photo drawing back into the paper (`TripFlight.coldOpen`).
    public var coldOpen: FilmColdOpen?
    /// The combined film's name of the place it flies to, shortly before the landing (`TripFlight.approach`).
    public var approach: FilmApproach?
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
    /// Its small photo standing up on a fine stem (Fable's idea 9, `TripFlight.lift(_:at:)`): 0 lying in its place,
    /// 1 standing, a little over 1 as it springs.
    public var lift: Double

    public init(kind: Kind, opacity: Double, lift: Double = 0) {
        self.kind = kind
        self.opacity = opacity
        self.lift = lift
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
    /// How far it stands above its place: 1 the small card of two beats (`PhotoBloom.twoBeats`) just above it.
    public var lift: Double = 0
    /// Stacked with a second photo (`PhotoPair.Form.stacked`): 0 the whole screen, 1 its place above the second.
    public var pair: Double = 0
    /// Fable's version 2, Ort 1 („das Foto steht erst ganz auf seinem Farbton, dann füllt es das Bild“, T1d): 1 the whole
    /// photo standing uncut over its soft tone in the middle of the screen (`wholePlace`), 0 filling the screen.
    public var whole: Double = 0

    public init(stop: Int, growth: Double, opacity: Double, scale: Double, caption: Double, lift: Double = 0, pair: Double = 0,
                whole: Double = 0) {
        self.stop = stop
        self.growth = growth
        self.opacity = opacity
        self.scale = scale
        self.caption = caption
        self.lift = lift
        self.pair = pair
        self.whole = whole
    }
}

extension FilmFrame {
    /// Whether the map shows: not under the dark cover or beginning A's paper at the start, nor under the black of a
    /// photo, nor under the veil of a time jump.
    public var mapShows: Bool { !isUnderAlbum && cover < 0.999 && (opening?.paper ?? 0) < 0.999 && mapDim < 0.999 && veil < 0.999 }
}

extension FilmPhoto {
    /// Points between the lower edge of two beats' small card and the top of the round photo it grew from (`side`
    /// points wide at its place); to the place's dot under the card, 7 points in radius, about 20 points.
    public static let liftGap = 10.0

    /// The photo's frame on `stage`'s screen at `growth` and `lift`, growing out of its round marker: the marker's square
    /// at 0, the whole screen at 1. Lifted, it stands higher by the small card's half height and the marker's, plus
    /// `liftGap`: the card's lower edge just above the marker. As two beats grow on, growth and lift change together, and
    /// every edge goes straight to the screen's (none overshoots).
    public static func frame(growth: Double, lift: Double, stage: FilmPhotoStage) -> PhotoPair.Rect {
        let side = stage.side, origin = stage.origin
        let g = min(max(growth, 0), 1), up = min(max(lift, 0), 1)
        let w = side + (stage.width - side) * g, h = side + (stage.height - side) * g
        let card = side + (stage.height - side) * PhotoBloom.cardGrowth
        return PhotoPair.Rect(x: (origin.x - side / 2) * (1 - g), y: (origin.y - side / 2) * (1 - g) - up * (card / 2 + side / 2 + liftGap),
                              width: w, height: h)
    }

    /// Fable's version 2, Ort 1 (T1d: „Das Foto steht zuerst ungeschnitten über seinem eigenen weichen Farbton …, dann
    /// schiebt es sich zum bildfüllenden Ausschnitt. Ein Querformat-Foto sieht man so einmal ganz.“): the whole photo
    /// keeps this far from the screen's sides ...
    public static let wholeMargin = 16.0
    /// ... and from its top and bottom, clear of the film's buttons and of Apple's logo under its soft tone.
    public static let wholeTop = 110.0

    /// Where the whole photo, `aspect` wide over its height, stands on a screen `width` × `height` points: as large as the
    /// room inside `wholeMargin` and `wholeTop` takes it uncut, in the middle.
    public static func wholePlace(aspect: Double, width: Double, height: Double) -> PhotoPair.Rect {
        let shape = max(aspect, 0.1)
        let roomWidth = max(width - 2 * wholeMargin, 1), roomHeight = max(height - 2 * wholeTop, 1)
        let w = min(roomWidth, roomHeight * shape), h = w / shape
        return PhotoPair.Rect(x: (width - w) / 2, y: (height - h) / 2, width: w, height: h)
    }

    /// The frame of a photo that stands whole first (`whole`): out of its round marker into its whole place, lifted as
    /// two beats' small card on the way like every photo (`frame(growth:lift:stage:)`), then on to the whole screen as
    /// `whole` goes from 1 to 0, and back into its marker from there. At `whole` 0 it is the frame of every other photo.
    public static func frame(growth: Double, lift: Double, whole: Double, aspect: Double, stage: FilmPhotoStage) -> PhotoPair.Rect {
        let side = stage.side, origin = stage.origin
        let screen = PhotoPair.Rect(x: 0, y: 0, width: stage.width, height: stage.height)
        let target = wholePlace(aspect: aspect, width: stage.width, height: stage.height).toward(screen, share: min(max(whole, 0), 1))
        let g = min(max(growth, 0), 1), up = min(max(lift, 0), 1)
        let card = side + (target.height - side) * PhotoBloom.cardGrowth
        return PhotoPair.Rect(x: (origin.x - side / 2) * (1 - g) + target.x * g,
                              y: (origin.y - side / 2) * (1 - g) + target.y * g - up * (card / 2 + side / 2 + liftGap),
                              width: side + (target.width - side) * g, height: side + (target.height - side) * g)
    }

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

/// Where a stop's photo grows out of and goes back into (`FilmPhoto.frame`, `PhotoPair.firstFrame`,
/// `PhotoPair.secondFrame`): its round marker `side` points wide at `origin`, on a screen `width` × `height` points.
public struct FilmPhotoStage: Sendable {
    public var origin: (x: Double, y: Double)
    public var side: Double
    public var width: Double
    public var height: Double

    public init(origin: (x: Double, y: Double), side: Double, width: Double, height: Double) {
        self.origin = origin
        self.side = side
        self.width = width
        self.height = height
    }
}
