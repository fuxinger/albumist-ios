import Foundation
import AlbumistCore

/// Two photos of a stop (Fable's idea 5 „Zwei Fotos versetzt“; Fuchs 3.12.2026, 15:51: „Bau 5,6,7“): „Foto 1 steht 2,2 s
/// im Vollbild. 2,2 bis 3,0 s gleitet Foto 2 als etwas kleinerer Abzug mit hellem Rand versetzt darüber. 3,0 bis 5,5 s
/// stehen beide. Dann fallen sie nacheinander in den Punkt zurück. Zwei Querformat-Fotos stehen übereinander,
/// gegeneinander verschoben.“ Where idea 5 says nothing, his first round (T2a, T2b) says how: the print a little right of
/// and below the middle, „feiner heller Rand, weicher Schatten. Foto 1 bleibt am Rand sichtbar“; two landscape photos
/// „übereinander, das obere nach links, das untere nach rechts gerückt“, so both show almost whole (a portrait screen
/// shows only the middle third of a landscape photo).
public struct PhotoPair: Hashable, Sendable {
    /// Width over height of each photo, upright: the first (the stop's best) and the second.
    public var first: Double
    public var second: Double

    public init(first: Double, second: Double) {
        self.first = first
        self.second = second
    }

    public enum Form: Hashable, Sendable {
        /// The second as a slightly smaller print over the first, which fills the screen.
        case print
        /// Two landscape photos one above the other, the upper one to the left, the lower one to the right.
        case stacked
    }

    public var form: Form { first > 1 && second > 1 ? .stacked : .print }

    // MARK: Time, in seconds after the first photo fills the screen

    /// The second starts to glide in ...
    static let slideStart = 2.2
    /// ... and lies in its place.
    static let slideEnd = 3.0
    /// Both stand until the second goes back into the stop's point ...
    static let bothUntil = 5.5
    /// ... and the first follows it this much later („nacheinander“; the 0,4 s between the two of T2b).
    static let fallGap = 0.4

    // MARK: Where they stand

    /// A frame on the screen in points: its top left corner and its size.
    public struct Rect: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var midX: Double { x + width / 2 }
        public var midY: Double { y + height / 2 }
        public var maxX: Double { x + width }
        public var maxY: Double { y + height }

        /// `self` at `share` 1, `other` at 0, edge by edge.
        func toward(_ other: Rect, share: Double) -> Rect {
            Rect(x: other.x + (x - other.x) * share, y: other.y + (y - other.y) * share,
                 width: other.width + (width - other.width) * share, height: other.height + (height - other.height) * share)
        }
    }

    /// The print's light border and its corners, in points (T2a: „feiner heller Rand“).
    public static let border = 4.0
    public static let corner = 3.0

    /// The print form: the second fits a box this share of the screen wide and high ...
    static let printWidth = 0.82
    static let printHeight = 0.56
    /// ... whose middle lies this share of the screen right of and below the screen's (T2a: „nach unten rechts gerückt“).
    static let printRight = 0.06
    static let printDown = 0.03

    /// Stacked: each photo this share of the screen wide, shifted this share left (the upper) or right (the lower) ...
    static let stackWidth = 0.84
    static let stackShift = 0.05
    /// ... the lower one lying over this share of the upper one's height ...
    static let stackOverlap = 0.06
    /// ... both between these shares of the screen's height: below the pause button, above the place's name.
    static let stackTop = 0.16
    static let stackBottom = 0.8

    /// The first photo where it stands with the second: the whole screen, or stacked the upper photo.
    public func firstPlace(width: Double, height: Double) -> Rect {
        guard form == .stacked else { return Rect(x: 0, y: 0, width: width, height: height) }
        return stack(width: width, height: height).upper
    }

    /// The second photo in its place.
    public func secondPlace(width: Double, height: Double) -> Rect {
        guard form == .print else { return stack(width: width, height: height).lower }
        let boxWidth = width * Self.printWidth, boxHeight = height * Self.printHeight
        let aspect = max(second, 0.01)
        let w = min(boxWidth, boxHeight * aspect), h = w / aspect
        let midX = width * (0.5 + Self.printRight), midY = height * (0.5 + Self.printDown)
        return Rect(x: midX - w / 2, y: midY - h / 2, width: w, height: h)
    }

    /// Where the second starts to glide in from: off the screen to the right, a little lower.
    public func secondStart(width: Double, height: Double) -> Rect {
        let place = secondPlace(width: width, height: height)
        var start = place
        start.x = width + 0.04 * width
        start.y = place.y + 0.06 * height
        return start
    }

    /// The two stacked photos, as large as fits between `stackTop` and `stackBottom`.
    func stack(width: Double, height: Double) -> (upper: Rect, lower: Rect) {
        let a1 = max(first, 0.01), a2 = max(second, 0.01)
        var w = width * Self.stackWidth
        func total(_ w: Double) -> Double { w / a1 + w / a2 - Self.stackOverlap * min(w / a1, w / a2) }
        let band = height * (Self.stackBottom - Self.stackTop)
        if total(w) > band { w *= band / total(w) }
        let h1 = w / a1, h2 = w / a2
        let top = height * Self.stackTop + (band - total(w)) / 2
        let upper = Rect(x: width * (0.5 - Self.stackShift) - w / 2, y: top, width: w, height: h1)
        let lower = Rect(x: width * (0.5 + Self.stackShift) - w / 2, y: upper.maxY - Self.stackOverlap * min(h1, h2), width: w, height: h2)
        return (upper, lower)
    }

    /// The first photo's frame on `stage`'s screen: from the whole screen to its place in the pair (`share`, stacked
    /// only), then back into its round marker (`growth` 1 ... 0).
    public func firstFrame(share: Double, growth: Double, stage: FilmPhotoStage) -> Rect {
        let screen = Rect(x: 0, y: 0, width: stage.width, height: stage.height)
        let standing = firstPlace(width: stage.width, height: stage.height).toward(screen, share: min(max(share, 0), 1))
        return standing.toward(Self.marker(origin: stage.origin, side: stage.side), share: min(max(growth, 0), 1))
    }

    /// The second photo's frame on `stage`'s screen: gliding in (`slide` 0 ... 1), then back into the round marker
    /// (`growth` 1 ... 0).
    public func secondFrame(slide: Double, growth: Double, stage: FilmPhotoStage) -> Rect {
        let place = secondPlace(width: stage.width, height: stage.height)
        let gliding = place.toward(secondStart(width: stage.width, height: stage.height), share: min(max(slide, 0), 1))
        return gliding.toward(Self.marker(origin: stage.origin, side: stage.side), share: min(max(growth, 0), 1))
    }

    static func marker(origin: (x: Double, y: Double), side: Double) -> Rect {
        Rect(x: origin.x - side / 2, y: origin.y - side / 2, width: side, height: side)
    }

    /// The part of a photo `aspect` wide (over its height) that shows in a frame `frameAspect` wide: as large as fits, its
    /// middle between `from` (a share of the photo's width and height) at `share` 0 and the photo's middle at 1, inside the
    /// photo; then closer by `scale` towards `focus`. In shares of the photo's width and height. The first photo's
    /// screen-sized cut (`FilmPictures`) is this part at `share` 0 with the frame as the screen; at 1 in a frame of its
    /// own shape the whole photo shows.
    public static func window(aspect: Double, frameAspect: Double, from: (x: Double, y: Double), share: Double, scale: Double = 1,
                              focus: (x: Double, y: Double) = (0.5, 0.5)) -> Rect {
        let a = max(aspect, 0.001), f = max(frameAspect, 0.001)
        let w = f >= a ? 1 : f / a, h = f >= a ? a / f : 1
        let p = min(max(share, 0), 1)
        let cx = from.x + (0.5 - from.x) * p, cy = from.y + (0.5 - from.y) * p
        let x = min(max(cx - w / 2, 0), 1 - w), y = min(max(cy - h / 2, 0), 1 - h)
        let s = max(scale, 1)
        return Rect(x: focus.x - (focus.x - x) / s, y: focus.y - (focus.y - y) / s, width: w / s, height: h / s)
    }
}

/// The second photo of a stop while it shows (`FilmFrame.second`).
public struct FilmSecondPhoto: Hashable, Sendable {
    public var stop: Int
    public var pair: PhotoPair
    /// 0 off the screen, 1 in its place (already eased).
    public var slide: Double
    /// 1 in its place, 0 back in its stop's point.
    public var growth: Double
    public var opacity: Double

    public init(stop: Int, pair: PhotoPair, slide: Double, growth: Double, opacity: Double) {
        self.stop = stop
        self.pair = pair
        self.slide = slide
        self.growth = growth
        self.opacity = opacity
    }
}

// MARK: Which stops show two

extension PhotoPair {
    /// What the rule knows of a photo, from the analysis on the iPhone: when it was taken, what was seen in it (the
    /// keywords the search finds it by, `AssetFacts.keywords`), and its shape (width over height, upright). For the new
    /// film's direction (`FilmDirection`) also whether it is a favourite and how beautiful the analysis found it
    /// (`AssetFacts.aestheticsScore`, -1 ... 1; nil: not looked at yet). Only in the iPhone's memory, never stored.
    public struct Look: Hashable, Sendable {
        public var taken: Date?
        public var keywords: Set<String>
        public var aspect: Double
        public var favorite: Bool
        public var beauty: Double?
        /// A video or a Live Photo: it can come alive in the travel album (`TravelBookPages`).
        public var moves: Bool

        public init(taken: Date?, keywords: Set<String>, aspect: Double, favorite: Bool = false, beauty: Double? = nil, moves: Bool = false) {
            self.taken = taken
            self.keywords = keywords
            self.aspect = aspect
            self.favorite = favorite
            self.beauty = beauty
            self.moves = moves
        }
    }

    /// A stop of the film for the rule: how many photos it has, how long the stay was (its first photo to its last),
    /// and its best photos, best first (the film's choices, `TripPhotos.best`); nil where nothing is known of one.
    public struct Station: Hashable, Sendable {
        public var photos: Int
        public var stay: TimeInterval
        public var looks: [Look?]

        public init(photos: Int, stay: TimeInterval, looks: [Look?]) {
            self.photos = photos
            self.stay = stay
            self.looks = looks
        }
    }

    /// „wirklich anders“, first: taken at least this far apart („mindestens 10 Minuten Abstand“) ...
    public static let minimumGap: TimeInterval = 10 * 60
    /// ... and of another kind („andere Bildart“: „Totale und Nahaufnahme, Landschaft und Menschen“): the two share at
    /// most this share of all their keywords. Untested on real trips, as Fable says: his test is that the rule finds a
    /// pair at 30 to 60 % of the stops of ten real trips, which only the iPhone's report can show (`FilmMeasurement`).
    public static let mostShared = 1.0 / 3
    /// Two photos only at the main stops (T2d: „viele Fotos, langer Aufenthalt“): the half with the most photos, the
    /// longer stay first among equals, at most this many (Fable, Schritt 3: „nur an höchstens 5 wichtigen Orten“).
    public static let mostStops = 5

    /// Per stop, which of its photos shows second (an index into its `looks`), nil for one photo: only at a main stop,
    /// only one that is really different from the first, never more than two (Fable, Nr. 42).
    public static func choose(_ stations: [Station]) -> [Int?] {
        let main = mainStops(stations)
        return stations.indices.map { index in
            let looks = stations[index].looks
            guard main.contains(index), let first = looks.first ?? nil else { return nil }
            return looks.indices.dropFirst().first { looks[$0].map { differs(first, $0) } ?? false }
        }
    }

    /// The main stops: the half (rounded up) with the most photos, at most `mostStops`.
    static func mainStops(_ stations: [Station]) -> Set<Int> {
        let ranked = stations.indices.sorted { a, b in
            if stations[a].photos != stations[b].photos { return stations[a].photos > stations[b].photos }
            if stations[a].stay != stations[b].stay { return stations[a].stay > stations[b].stay }
            return a < b
        }
        return Set(ranked.prefix(min((stations.count + 1) / 2, mostStops)))
    }

    /// Really different: taken at least `minimumGap` apart and sharing at most `mostShared` of their keywords. What is not
    /// known (no time, nothing seen yet) is not different: then the stop keeps one photo.
    static func differs(_ a: Look, _ b: Look) -> Bool {
        guard let first = a.taken, let second = b.taken, abs(first.timeIntervalSince(second)) >= minimumGap else { return false }
        guard !a.keywords.isEmpty, !b.keywords.isEmpty else { return false }
        let shared = a.keywords.intersection(b.keywords).count, all = a.keywords.union(b.keywords).count
        return Double(shared) <= mostShared * Double(all) + 1e-9
    }
}
