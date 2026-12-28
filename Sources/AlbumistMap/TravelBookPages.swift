import Foundation
import AlbumistCore

/// A trip as the album takes it: its name, its time and its photos, best first, never a screenshot, a document or a hidden photo
/// (`TripPhotos.film`, A70).
public struct TravelBookTrip: Hashable, Sendable {
    public var id: AlbumistID
    public var title: String
    public var start: Date
    public var end: Date
    public var photos: [AssetID]
    public var looks: [AssetID: PhotoPair.Look]
    /// Where they were taken: what the place sounds like (`FilmSoundTrip`).
    public var places: [AssetID: GeoCoordinate]

    public init(id: AlbumistID, title: String, start: Date, end: Date, photos: [AssetID], looks: [AssetID: PhotoPair.Look],
                places: [AssetID: GeoCoordinate] = [:]) {
        (self.id, self.title, self.start, self.end, self.photos, self.looks, self.places) = (id, title, start, end, photos, looks, places)
    }

    /// So many of a trip's best photos are enough for the album.
    static let most = 160

    /// Out of everything known of the trip's photos: the ones the film may show by itself, best first, none taken at home. `alike`: what
    /// this trip's film leaves out because it shows a better one of the same (E30-117); nil for the other trips.
    public init(id: AlbumistID, title: String, start: Date, end: Date, facts: [AssetFacts], alike: Set<AssetID>? = nil) {
        let shown = TripPhotos.filmPhotos(facts, most: Self.most, alike: alike)
        let wanted = Set(shown.photos)
        let places = facts.lazy.filter { wanted.contains($0.asset.id) }.compactMap { fact in fact.asset.location.map { (fact.asset.id, $0) } }
        self.init(id: id, title: title, start: start, end: end, photos: shown.photos, looks: shown.looks,
                  places: Dictionary(Array(places), uniquingKeysWith: { first, _ in first }))
    }
}

/// A photo on an album page, in the page's own points (`TravelBookPage.width` x `height`).
public struct TravelBookPrint: Hashable, Sendable {
    public var photo: AssetID
    /// Its middle, its size without the white rim, and how far it is turned (radians).
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var turn: Double
    /// It comes up a little while the page is looked at.
    public var lives: Bool
    /// It is a video or a Live Photo: what comes up is its motion.
    public var moves: Bool
}

public struct TravelBookPage: Hashable, Sendable {
    public static let width = 1_240.0
    public static let height = 1_800.0
    /// The white rim of a photo.
    public static let rim = 24.0

    /// The trip it shows (an index into the trips given); its name and time stand on its first page only.
    public var trip: AlbumistID
    public var hasTitle: Bool
    public var prints: [TravelBookPrint]
}

/// What stands on the album's pages before the trip itself: pages of up to four other trips, in the order they were made, and last the
/// trip's own page, across from which its country rises (`TravelBookOpening`).
public struct TravelBookPages: Hashable, Sendable {
    /// The front (right) of each leaf, and its back (left); the last leaf's back is empty.
    public let right: [TravelBookPage]
    public let left: [TravelBookPage]
    /// The years on the cover: the first and the last of all trips.
    public let years: ClosedRange<Int>

    public var leaves: Int { right.count }

    /// A trip's page shows at most so many photos, its second page two.
    static let most = 3
    static let mostSecond = 2
    /// Out of the best so many trips three are taken, others for each trip.
    static let mostAsked = 8

    /// `others`: every other trip of the library. `version`: the short one turns only the trip's own page.
    public init(trip: TravelBookTrip, others: [TravelBookTrip], version: TravelBookScore.Version, calendar: Calendar) {
        let years = (others + [trip]).flatMap { [calendar.component(.year, from: $0.start), calendar.component(.year, from: $0.end)] }
        self.years = (years.min() ?? 0)...(years.max() ?? 0)
        let own = Self.page(trip, Array(Self.chosen(trip, most: Self.most).prefix(Self.most)), hasTitle: true)
        let before = version == .short ? [] : Self.pages(of: Self.picked(others.filter { $0.id != trip.id }, for: trip))
        right = stride(from: 0, to: before.count, by: 2).map { before[$0] } + [own]
        left = stride(from: 1, to: before.count, by: 2).map { before[$0] }
    }

    // MARK: Which trips

    private struct Shown {
        var trip: TravelBookTrip, photos: [AssetID], worth: Double
    }

    /// The trips worth a page, the most beautiful ones first; out of the first `mostAsked` others for each trip that is watched.
    private static func picked(_ others: [TravelBookTrip], for trip: TravelBookTrip) -> [Shown] {
        let worth = others.compactMap { other -> Shown? in
            let photos = chosen(other, most: most + mostSecond)
            guard !photos.isEmpty else { return nil }
            let shown = photos.prefix(most).map { other.looks[$0] }
            let beauty = shown.map { ($0?.beauty ?? 0) + ($0?.favorite == true ? 0.4 : 0) + ($0?.moves == true ? 0.25 : 0) }.reduce(0, +)
            return Shown(trip: other, photos: photos, worth: beauty + Double(min(photos.count, most)) * 0.5)
        }.sorted { $0.worth != $1.worth ? $0.worth > $1.worth : $0.trip.id.rawValue < $1.trip.id.rawValue }
        var asked = Array(worth.prefix(mostAsked)), taken: [Shown] = []
        var dice = TravelBookDice(trip.id.rawValue.utf8.reduce(7) { ($0 &* 31 &+ Int($1)) & 0xFFFFFFF })
        // Two pages for one of three trips; without a trip that has the photos for it, four trips.
        let count = min(asked.count, 3)
        for _ in 0..<count {
            taken.append(asked.remove(at: min(Int(dice.roll() * Double(asked.count)), asked.count - 1)))
        }
        if count == 3, !taken.contains(where: { $0.photos.count >= 4 }), let one = asked.first { taken.append(one) }
        return taken.sorted { $0.trip.start != $1.trip.start ? $0.trip.start < $1.trip.start : $0.trip.id.rawValue < $1.trip.id.rawValue }
    }

    /// An even number of pages, so that the trip's own page lies on the right: four, else two, else none.
    private static func pages(of trips: [Shown]) -> [TravelBookPage] {
        let twice = trips.indices.filter { trips[$0].photos.count >= 2 }.sorted { trips[$0].photos.count > trips[$1].photos.count }
        let room = trips.count + twice.count >= 4 ? 4 : trips.count + twice.count >= 2 ? 2 : 0
        let shown = Array(trips.prefix(room)), doubled = Set(twice.filter { $0 < shown.count }.prefix(room - shown.count))
        guard shown.count + doubled.count == room else { return [] }
        return shown.indices.flatMap { index -> [TravelBookPage] in
            let trip = shown[index].trip, photos = shown[index].photos
            guard doubled.contains(index) else { return [page(trip, Array(photos.prefix(most)), hasTitle: true)] }
            let first = min(most, max(photos.count - mostSecond, 1))
            return [page(trip, Array(photos.prefix(first)), hasTitle: true), page(trip, Array(photos.dropFirst(first).prefix(mostSecond)), hasTitle: false)]
        }
    }

    // MARK: Which photos

    /// The trip's best photos, none that shows the same as one before it a moment later; one that moves comes first if it is among the best.
    static func chosen(_ trip: TravelBookTrip, most: Int) -> [AssetID] {
        var taken: [AssetID] = []
        for photo in trip.photos.prefix(80) where taken.count < most + 3 {
            let look = trip.looks[photo]
            let isNew = taken.allSatisfy { other in
                guard let look, let before = trip.looks[other] else { return true }
                guard let a = look.taken, let b = before.taken else { return true }
                return abs(a.timeIntervalSince(b)) > 120 && (abs(a.timeIntervalSince(b)) > 1_800 || look.keywords.isDisjoint(with: before.keywords)
                    || look.keywords.symmetricDifference(before.keywords).count > look.keywords.intersection(before.keywords).count)
            }
            if isNew { taken.append(photo) }
        }
        if let first = taken.firstIndex(where: { trip.looks[$0]?.moves == true }), first > 0 { taken.insert(taken.remove(at: first), at: 0) }
        return Array(taken.prefix(most))
    }

    // MARK: Where on the page

    private struct Place {
        var x: Double, y: Double, width: Double, height: Double, turn: Double

        init(_ numbers: [Double]) { (x, y, width, height, turn) = (numbers[0], numbers[1], numbers[2], numbers[3], numbers[4]) }
    }

    /// The ways to lay so many photos on a page.
    private static func templates(_ count: Int, hasTitle: Bool) -> [[Place]] { ways(count, hasTitle: hasTitle).map { $0.map(Place.init) } }

    /// Each photo's middle, size and turn.
    private static func ways(_ count: Int, hasTitle: Bool) -> [[[Double]]] {
        switch (count, hasTitle) {
        case (1, true):
            [[[620, 900, 1_000, 750, 0.018]], [[620, 1_030, 880, 1_170, 0.014]], [[620, 920, 1_040, 500, -0.012]], [[620, 960, 960, 960, -0.016]]]
        case (1, false):
            [[[620, 900, 1_010, 760, -0.018]], [[620, 900, 960, 1_290, 0.012]], [[620, 900, 1_050, 500, 0.012]], [[620, 900, 1_000, 1_000, 0.016]]]
        case (2, true):
            [[[620, 730, 950, 630, -0.02], [640, 1_410, 900, 580, 0.022]], [[620, 710, 940, 600, -0.018], [620, 1_380, 500, 610, 0.026]],
             [[338, 940, 490, 680, -0.02], [900, 1_060, 490, 680, 0.024]], [[620, 660, 980, 480, -0.014], [620, 1_320, 860, 640, 0.02]]]
        case (2, false):
            [[[620, 520, 980, 700, 0.02], [620, 1_270, 940, 640, -0.022]], [[620, 490, 970, 660, 0.018], [620, 1_265, 560, 720, -0.026]],
             [[338, 830, 490, 700, -0.02], [900, 980, 490, 700, 0.024]], [[620, 1_290, 970, 650, -0.02], [620, 500, 540, 700, 0.024]]]
        default:
            [[[620, 760, 960, 640, -0.02], [390, 1_390, 420, 540, 0.03], [860, 1_400, 480, 500, -0.03]],
             [[620, 750, 960, 630, -0.018], [352, 1_370, 500, 390, 0.028], [902, 1_390, 480, 400, -0.026]],
             [[372, 1_020, 540, 800, -0.02], [912, 790, 460, 390, 0.026], [902, 1_290, 480, 430, -0.024]],
             [[620, 1_350, 960, 560, 0.018], [350, 730, 440, 560, -0.028], [890, 720, 440, 540, 0.022]]]
        }
    }

    /// The photos on the page the way that cuts the least of them away, the best (first) one as large as may be.
    private static func page(_ trip: TravelBookTrip, _ photos: [AssetID], hasTitle: Bool) -> TravelBookPage {
        guard !photos.isEmpty else { return TravelBookPage(trip: trip.id, hasTitle: hasTitle, prints: []) }
        let shapes = photos.map { min(max(trip.looks[$0]?.aspect ?? 4.0 / 3, 0.3), 4) }
        var best: (places: [Place], order: [Int])?, least = Double.infinity
        for places in templates(photos.count, hasTitle: hasTitle) {
            let largest = places.map { $0.width * $0.height }.max() ?? 1
            for order in orders(photos.count) {
                var cost = 0.0
                for (place, photo) in zip(places, order) {
                    cost += abs(log(place.width / place.height / shapes[photo]))
                    if photo == 0 { cost += (1 - place.width * place.height / largest) * 0.35 }
                }
                if cost < least - 0.000_1 { (best, least) = ((places, order), cost) }
            }
        }
        guard let best else { return TravelBookPage(trip: trip.id, hasTitle: hasTitle, prints: []) }
        let moving = photos.indices.filter { trip.looks[photos[$0]]?.moves == true }
        // At most two come alive at once, on a page with a title only one, as in the draft: the eye has one place to go. Where none has a
        // motion of its own the best one comes nearer.
        let alive = moving.isEmpty ? [0] : Set(moving.prefix(hasTitle ? 1 : 2))
        return TravelBookPage(trip: trip.id, hasTitle: hasTitle, prints: zip(best.places, best.order).map { place, photo in
            TravelBookPrint(photo: photos[photo], x: place.x, y: place.y, width: place.width, height: place.height, turn: place.turn,
                            lives: alive.contains(photo), moves: moving.contains(photo))
        })
    }

    private static func orders(_ count: Int) -> [[Int]] {
        switch count {
        case 1: [[0]]
        case 2: [[0, 1], [1, 0]]
        default: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        }
    }

    /// A part of a photo as shares of it.
    public struct Window: Hashable, Sendable {
        public var left: Double, top: Double, width: Double, height: Double
    }

    /// The part of a photo that shows in a place of the shape `place`. Of a tall photo a little more above, where faces are.
    public static func window(photo: Double, place: Double) -> Window {
        guard photo > 0, place > 0 else { return Window(left: 0, top: 0, width: 1, height: 1) }
        let width = min(place / photo, 1), height = min(photo / place, 1)
        return Window(left: (1 - width) / 2, top: (1 - height) * 0.42, width: width, height: height)
    }
}
