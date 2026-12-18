import Foundation
import AlbumistCore

/// The film of one day in one town or at one place: „Ein Tag in deinem Leben“ (film review 4.12.2026, probe 1, A91; Fuchs
/// 4.12.2026, decision 8: no forced camera flights, also trips to one place). Today a trip that stays in one town gets no
/// film (`TripFilm`: a photo story under 8 km). Here the day's time leads instead of the way: its first photo with the
/// town and the date (0–3 s); the town's map with the points where the day's photos were taken, in no order, so it claims
/// no way between them (3–6 s); two early moments (6–12 s); the main photo of the middle of the day (12–18 s); a late
/// photo and maybe a second (18–24 s); a page of three of them with the day's real numbers and the buttons (24–30 s).
/// Never all of the day's photos: at most six. „Morgens“, „mittags“, „abends“ only where each photo's own clock is known
/// (its place's time zone, `LocalTime`) and every photo of the moment lies in that part of the day; otherwise the film
/// keeps the day's order and names no time. Nothing about ways, meals or people; no names of sights.
public struct CityDayFilm: Hashable, Sendable {
    /// One photo of the day as the film needs it: when it was taken (a real instant), on which clock (its place's time
    /// zone; nil where that is not known for sure), where, and its place in the day's showing order (`TripPhotos.preview`:
    /// favourites first, then the most beautiful; 0 is the best).
    public struct Photo: Hashable, Sendable {
        public var taken: Date
        public var zone: TimeZone?
        public var location: GeoCoordinate?
        public var rank: Int

        public init(taken: Date, zone: TimeZone?, location: GeoCoordinate?, rank: Int) {
            self.taken = taken
            self.zone = zone
            self.location = location
            self.rank = rank
        }

        /// Its time on its own clock in hours (8.5 is half past eight); nil without a known clock.
        var hour: Double? {
            guard let zone else { return nil }
            let seconds = LocalTime.wallClock(taken, in: zone).timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400)
            return (seconds < 0 ? seconds + 86_400 : seconds) / 3_600
        }
    }

    /// The part of the day a moment's word names („morgens“, „mittags“, „abends“), by the hours on the photos' own clocks:
    /// from 5 to half past 10, from half past 11 to half past 2, from 6 to 11 in the evening. Between them no word.
    public enum Daypart: String, Hashable, Sendable, CaseIterable {
        case morning, midday, evening

        public var hours: Range<Double> {
            switch self {
            case .morning: 5..<10.5
            case .midday: 11.5..<14.5
            case .evening: 18..<23
            }
        }

        /// The part of the day all of `photos` lie in on their own clocks; nil if one clock is not known or they differ.
        static func of(_ photos: [Photo]) -> Daypart? {
            let hours = photos.compactMap(\.hour)
            guard !hours.isEmpty, hours.count == photos.count else { return nil }
            return allCases.first { part in hours.allSatisfy { part.hours.contains($0) } }
        }
    }

    /// What the film shows in one part of its time. Photo numbers are indexes into the photos given.
    public enum Scene: Hashable, Sendable {
        /// The day's first photo, with the town and the date.
        case opening(Int)
        /// The town's map with the day's photo points (`points`).
        case map
        /// One or two photos of one part of the day, one after the other, with that part's word where it is sure.
        case moments([Int], Daypart?)
        /// The page of the day: three photos in the day's order, its numbers and the buttons. It stands until a tap.
        case page([Int])
    }

    public struct Timed: Hashable, Sendable {
        public var scene: Scene
        public var start: Double
        public var end: Double
    }

    /// The part of the town the map shows, in degrees.
    public struct Region: Hashable, Sendable {
        public var center: GeoCoordinate
        public var latitudeSpan: Double
        public var longitudeSpan: Double

        func scaled(_ factor: Double) -> Region {
            Region(center: center, latitudeSpan: latitudeSpan * factor, longitudeSpan: longitudeSpan * factor)
        }

        func contains(_ point: GeoCoordinate) -> Bool {
            abs(point.latitude - center.latitude) <= latitudeSpan / 2 && abs(point.longitude - center.longitude) <= longitudeSpan / 2
        }
    }

    public let scenes: [Timed]
    /// Where the day's photos were taken, each spot once (photos closer than `samePoint` metres are one point), in no order:
    /// the map claims no way between them.
    public let points: [GeoCoordinate]
    /// The part of the town the map settles on: all points with room around them, never narrower than `narrowest` metres.
    public let region: Region?
    /// How many photos the day has (all of them, not only those shown).
    public let count: Int
    /// The day's first and last photo on their own clocks (`LocalTime.wallClock`, read in UTC); nil where a clock is not
    /// known for sure: then the film says the date but no hours.
    public let firstClock: Date?
    public let lastClock: Date?
    /// The day's first photo's instant: its date where no clock is known (the app reads it as every other date of the trip).
    public let day: Date
    /// The calm version („Bewegung reduzieren“): photos cross-fade, the map stands, the page stands at once.
    public let calm: Bool

    /// Scene lengths in seconds (the table of the probe).
    static let openingSeconds = 3.0
    static let mapSeconds = 3.0
    static let momentSeconds = 3.0
    static let mainSeconds = 6.0
    static let lonelyLateSeconds = 4.0
    static let pageSeconds = 6.0
    /// Photos closer than this (metres) are one point on the map; the map is never narrower than `narrowest` metres; it
    /// leaves this much room around the points; it starts this much wider and settles in `mapSettles` seconds.
    static let samePoint = 40.0
    static let narrowest = 1_200.0
    static let room = 1.3
    static let widerStart = 1.35
    static let mapSettles = 2.4
    /// Two photos of one moment are at least this far apart in time (seconds), so the second shows something new.
    static let apart = 15.0 * 60
    /// The page comes over the last photo in `change` while its photos settle in their places in this long (gently
    /// arranged); the calm version's page stands at once.
    static let pageSettles = 1.2

    private init(scenes: [Timed], points: [GeoCoordinate], region: Region?, count: Int, firstClock: Date?, lastClock: Date?,
                 day: Date, calm: Bool) {
        self.scenes = scenes
        self.points = points
        self.region = region
        self.count = count
        self.firstClock = firstClock
        self.lastClock = lastClock
        self.day = day
        self.calm = calm
    }

    public init?(photos: [Photo], calm: Bool = false) {
        let order = photos.indices.sorted { photos[$0].taken != photos[$1].taken ? photos[$0].taken < photos[$1].taken : $0 < $1 }
        guard order.count >= 3, let opening = order.first, let closing = order.last else { return nil }
        let start = photos[opening].taken, span = photos[closing].taken.timeIntervalSince(start)
        // The day in three equal parts of its time (by order where all photos share one instant).
        func part(_ index: Int) -> Int {
            let share = span > 0 ? photos[index].taken.timeIntervalSince(start) / span
                : Double(order.firstIndex(of: index) ?? 0) / Double(max(1, order.count - 1))
            return min(2, Int(share * 3))
        }
        let partOf = Dictionary(uniqueKeysWithValues: order.map { ($0, part($0)) })
        let position = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
        func inTheDaysOrder(_ picked: [Int]) -> [Int] { picked.sorted { position[$0, default: 0] < position[$1, default: 0] } }
        func bestFirst(_ some: [Int]) -> [Int] { some.sorted { photos[$0].rank != photos[$1].rank ? photos[$0].rank < photos[$1].rank : $0 < $1 } }
        var used: Set<Int> = [opening]
        // The best photos of a part, at least `apart` from one another, in the day's order.
        func best(_ wanted: Int, of part: Int, apart: Double) -> [Int] {
            var picked: [Int] = []
            for candidate in bestFirst(order.filter { !used.contains($0) && partOf[$0] == part }) where picked.count < wanted {
                guard picked.allSatisfy({ abs(photos[$0].taken.timeIntervalSince(photos[candidate].taken)) >= apart }) else { continue }
                picked.append(candidate)
            }
            used.formUnion(picked)
            return inTheDaysOrder(picked)
        }
        let early = best(2, of: 0, apart: Self.apart)
        let main = best(1, of: 1, apart: 0)
        let late = best(2, of: 2, apart: Self.apart)
        let points = Self.points(order.compactMap { photos[$0].location })
        let region = Self.region(points)
        // One photo of each part of the day where it has one: the first, the main one, the late one; else the best left.
        var page = [opening] + main + late.prefix(1)
        page += bestFirst(order.filter { !page.contains($0) }).prefix(max(0, 3 - page.count))

        let moments = [(early, Double(early.count) * Self.momentSeconds), (main, Self.mainSeconds),
                       (late, late.count == 2 ? 2 * Self.momentSeconds : Self.lonelyLateSeconds)]
        self.scenes = Self.scenes(photos: photos, moments: moments, map: region != nil, ends: (opening: opening, page: inTheDaysOrder(page)))
        self.points = points
        self.region = region
        count = photos.count
        let clocks = (photos[opening].zone, photos[closing].zone)
        firstClock = clocks.0.map { LocalTime.wallClock(photos[opening].taken, in: $0) }
        lastClock = clocks.0 == nil ? nil : clocks.1.map { LocalTime.wallClock(photos[closing].taken, in: $0) }
        day = start
        self.calm = calm
    }

    /// Returns a copy of this city film configured for `calm` („Bewegung reduzieren“).
    public func withCalm(_ calm: Bool) -> CityDayFilm {
        guard self.calm != calm else { return self }
        return CityDayFilm(scenes: scenes, points: points, region: region, count: count, firstClock: firstClock,
                           lastClock: lastClock, day: day, calm: calm)
    }

    /// Which part of the film plays at `t`, for `FilmMeasurement`.
    public func part(at t: Double) -> FilmPart {
        for timed in scenes where t < timed.end {
            switch timed.scene {
            case .opening: return .intro
            case .map: return .flight
            case .moments: return .photo
            case .page: return .ending
            }
        }
        return .ending
    }

    /// The film's scenes one after the other: the first photo, the map (`map`), the moments of the day (`moments`: early,
    /// main, late, each with its seconds) with their words, and the page (`ends`: the first photo and the page's photos).
    static func scenes(photos: [Photo], moments: [(photos: [Int], seconds: Double)], map: Bool, ends: (opening: Int, page: [Int])) -> [Timed] {
        var scenes: [Timed] = []
        var time = 0.0
        func add(_ scene: Scene, _ seconds: Double) {
            scenes.append(Timed(scene: scene, start: time, end: time + seconds))
            time += seconds
        }
        add(.opening(ends.opening), Self.openingSeconds)
        if map { add(.map, Self.mapSeconds) }
        var said: Daypart?
        for (moment, seconds) in moments where !moment.isEmpty {
            // The same word twice in a row says nothing new.
            let word = Daypart.of(moment.map { photos[$0] }).flatMap { $0 == said ? nil : $0 }
            said = word ?? said
            add(.moments(moment, word), seconds)
        }
        add(.page(ends.page), Self.pageSeconds)
        return scenes
    }

    /// When the film's last scene, the page, has settled: it then stands until a tap.
    public var length: Double { scenes.last?.end ?? 0 }

    /// The photos the film shows, each once, in the order they come.
    public var shown: [Int] {
        var seen: [Int] = []
        for timed in scenes {
            switch timed.scene {
            case .opening(let photo): seen.append(photo)
            case .moments(let photos, _), .page(let photos): seen += photos.filter { !seen.contains($0) }
            case .map: break
            }
        }
        return seen
    }

    /// Where the map starts: a little wider than where it settles (`region`), or there at once in the calm version.
    public var mapStart: Region? { calm ? region : region?.scaled(Self.widerStart) }

    /// How fast one photo gives way to the next: a short change, in the calm version a slower cross-fade.
    public var change: Double { calm ? 0.8 : 0.4 }

    static func points(_ locations: [GeoCoordinate]) -> [GeoCoordinate] {
        var points: [GeoCoordinate] = []
        for location in locations where location.isPlausible {
            guard !points.contains(where: { GeoMath.distance($0, location) < samePoint }) else { continue }
            points.append(location)
        }
        return points
    }

    static func region(_ points: [GeoCoordinate]) -> Region? {
        guard let first = points.first else { return nil }
        var (south, north, west, east) = (first.latitude, first.latitude, first.longitude, first.longitude)
        for point in points.dropFirst() {
            (south, north) = (min(south, point.latitude), max(north, point.latitude))
            (west, east) = (min(west, point.longitude), max(east, point.longitude))
        }
        let center = GeoCoordinate(latitude: (south + north) / 2, longitude: (west + east) / 2)
        let metresPerDegree = 111_320.0, across = max(0.2, cos(center.latitude * .pi / 180))
        let latitudeSpan = max((north - south) * room, narrowest / metresPerDegree)
        let longitudeSpan = max((east - west) * room, narrowest / (metresPerDegree * across))
        return Region(center: center, latitudeSpan: latitudeSpan, longitudeSpan: longitudeSpan)
    }
}

extension CityDayFilm {
    /// A photo on the screen and how much (`Frame.photos`): its opacity, and how far it still lies below its place in
    /// shares of the screen's height while it comes (the short change; never in the calm version).
    public struct FramePhoto: Hashable, Sendable {
        public var photo: Int
        public var opacity: Double
        public var rise: Double
    }

    /// What shows at one moment of the film.
    public struct Frame: Hashable, Sendable {
        /// Bottom first.
        public var photos: [FramePhoto] = []
        public var map = 0.0
        /// The map's way from `mapStart` (0) to `region` (1).
        public var mapSettled = 1.0
        /// The town and the date.
        public var title = 0.0
        public var words: Daypart?
        public var wordsOpacity = 0.0
        /// The page of the day: how much it shows (it comes over the last photo as that one goes) and how far its photos
        /// have settled in their places (at once in the calm version).
        public var page = 0.0
        public var pageSettled = 1.0
    }

    /// The film's frame at `t` seconds.
    public func frame(at t: Double) -> Frame {
        var frame = Frame()
        let half = change / 2
        for (index, timed) in scenes.enumerated() {
            let isFirst = index == 0
            let fadeIn = isFirst ? Self.ramp(t, from: 0, seconds: 0.4) : Self.ramp(t, from: timed.start - half, seconds: change)
            let fadeOut = index == scenes.count - 1 ? 1 : 1 - Self.ramp(t, from: timed.end - half, seconds: change)
            switch timed.scene {
            case .opening(let photo):
                frame.photos.append(FramePhoto(photo: photo, opacity: fadeIn * fadeOut, rise: 0))
            case .map:
                frame.map = fadeIn * fadeOut
                frame.mapSettled = calm ? 1 : Self.eased(Self.ramp(t, from: timed.start, seconds: Self.mapSettles))
            case .moments(let photos, let word):
                let each = (timed.end - timed.start) / Double(photos.count)
                for (number, photo) in photos.enumerated() {
                    let start = timed.start + Double(number) * each, end = start + each
                    let comes = number == 0 ? fadeIn : Self.ramp(t, from: start - half, seconds: change)
                    let goes = number == photos.count - 1 ? fadeOut : 1 - Self.ramp(t, from: end - half, seconds: change)
                    let rise = calm ? 0 : Self.risesBy * (1 - Self.eased(Self.ramp(t, from: start - half, seconds: change + 0.3)))
                    if comes * goes > 0 { frame.photos.append(FramePhoto(photo: photo, opacity: comes * goes, rise: rise)) }
                }
                if let word {
                    let shows = Self.ramp(t, from: timed.start + 0.3, seconds: 0.4) * (1 - Self.ramp(t, from: timed.end - 0.7, seconds: 0.4))
                    if shows > 0 { (frame.words, frame.wordsOpacity) = (word, shows) }
                }
            case .page:
                frame.page = fadeIn
                frame.pageSettled = calm ? 1 : Self.eased(Self.ramp(t, from: timed.start - half, seconds: Self.pageSettles))
            }
        }
        frame.photos.removeAll { $0.opacity <= 0 }
        // The town and the date stand over the first photo and the map, then go before the first moment.
        let titleEnds = scenes.first { $0.scene == .map }?.end ?? scenes[0].end
        frame.title = Self.ramp(t, from: 0.5, seconds: 0.6) * (1 - Self.ramp(t, from: titleEnds - 0.6, seconds: 0.5))
        return frame
    }

    /// A photo that comes rises from this far below its place, in shares of the screen's height (the short change).
    static let risesBy = 0.04

    static func ramp(_ t: Double, from start: Double, seconds: Double) -> Double {
        seconds <= 0 ? (t >= start ? 1 : 0) : min(1, max(0, (t - start) / seconds))
    }

    static func eased(_ x: Double) -> Double { x * x * (3 - 2 * x) }
}
