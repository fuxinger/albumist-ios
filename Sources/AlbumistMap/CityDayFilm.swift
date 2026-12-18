import Foundation
import AlbumistCore

/// The film of one day in one town or at one place: „Ein Tag in deinem Leben“ / „Lichtbogen eines Tages“ (film review
/// 4.12.2026, probe 1, A91; Fuchs 4.12.2026, decision 8 & `Sprint C`: no forced camera flights, no claimed route lines).
/// The day's time and real astronomical sunlight (`lightArc`) lead from the first photo (0–3 s) across the town's map
/// (3–6 s) and the day's early, midday and evening moments (6–24 s) into the editorial day page (24–30 s).
public struct CityDayFilm: Hashable, Sendable {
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

        var hour: Double? {
            guard let zone else { return nil }
            let seconds = LocalTime.wallClock(taken, in: zone).timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400)
            return (seconds < 0 ? seconds + 86_400 : seconds) / 3_600
        }
    }

    public enum Daypart: String, Hashable, Sendable, CaseIterable {
        case morning, midday, evening

        public var hours: Range<Double> {
            switch self {
            case .morning: 5..<10.5
            case .midday: 11.5..<14.5
            case .evening: 18..<23
            }
        }

        static func of(_ photos: [Photo]) -> Daypart? {
            let hours = photos.compactMap(\.hour)
            guard !hours.isEmpty, hours.count == photos.count else { return nil }
            return allCases.first { part in hours.allSatisfy { part.hours.contains($0) } }
        }
    }

    public enum Scene: Hashable, Sendable {
        case opening(Int)
        case map
        case moments([Int], Daypart?)
        case page([Int])
    }

    public struct Timed: Hashable, Sendable {
        public var scene: Scene
        public var start: Double
        public var end: Double
    }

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
    public let points: [GeoCoordinate]
    public let region: Region?
    public let count: Int
    public let firstClock: Date?
    public let lastClock: Date?
    public let day: Date
    public let calm: Bool
    /// Astronomical and temporal light-arc („Lichtbogen eines Tages“, `Sprint C`).
    public let lightArc: CityDayLightArc

    static let openingSeconds = 3.0
    static let mapSeconds = 3.0
    static let momentSeconds = 3.0
    static let mainSeconds = 6.0
    static let lonelyLateSeconds = 4.0
    static let pageSeconds = 6.0
    static let samePoint = 40.0
    static let narrowest = 1_200.0
    static let room = 1.3
    static let widerStart = 1.35
    static let mapSettles = 2.4
    static let apart = 15.0 * 60
    static let pageSettles = 1.2

    private init(
        scenes: [Timed],
        points: [GeoCoordinate],
        region: Region?,
        count: Int,
        firstClock: Date?,
        lastClock: Date?,
        day: Date,
        calm: Bool,
        lightArc: CityDayLightArc
    ) {
        self.scenes = scenes
        self.points = points
        self.region = region
        self.count = count
        self.firstClock = firstClock
        self.lastClock = lastClock
        self.day = day
        self.calm = calm
        self.lightArc = lightArc
    }

    public init?(photos: [Photo], calm: Bool = false) {
        let order = photos.indices.sorted { photos[$0].taken != photos[$1].taken ? photos[$0].taken < photos[$1].taken : $0 < $1 }
        guard order.count >= 3, let opening = order.first, let closing = order.last else { return nil }
        let start = photos[opening].taken, span = photos[closing].taken.timeIntervalSince(start)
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
        var page = [opening] + main + late.prefix(1)
        page += bestFirst(order.filter { !page.contains($0) }).prefix(max(0, 3 - page.count))

        let moments = [(early, Double(early.count) * Self.momentSeconds), (main, Self.mainSeconds),
                       (late, late.count == 2 ? 2 * Self.momentSeconds : Self.lonelyLateSeconds)]
        let builtScenes = Self.scenes(photos: photos, moments: moments, map: region != nil, ends: (opening: opening, page: inTheDaysOrder(page)))
        self.scenes = builtScenes
        self.points = points
        self.region = region
        count = photos.count
        let clocks = (photos[opening].zone, photos[closing].zone)
        firstClock = clocks.0.map { LocalTime.wallClock(photos[opening].taken, in: $0) }
        lastClock = clocks.0 == nil ? nil : clocks.1.map { LocalTime.wallClock(photos[closing].taken, in: $0) }
        day = start
        self.calm = calm
        let shownIndices = Self.shownIndices(in: builtScenes)
        lightArc = CityDayLightArc(
            photos: photos,
            order: order,
            points: points,
            townCenter: region?.center,
            shown: shownIndices,
            samePoint: Self.samePoint
        )
    }

    public func withCalm(_ calm: Bool) -> CityDayFilm {
        guard self.calm != calm else { return self }
        return CityDayFilm(
            scenes: scenes,
            points: points,
            region: region,
            count: count,
            firstClock: firstClock,
            lastClock: lastClock,
            day: day,
            calm: calm,
            lightArc: lightArc
        )
    }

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
            let word = Daypart.of(moment.map { photos[$0] }).flatMap { $0 == said ? nil : $0 }
            said = word ?? said
            add(.moments(moment, word), seconds)
        }
        add(.page(ends.page), Self.pageSeconds)
        return scenes
    }

    public var length: Double { scenes.last?.end ?? 0 }

    public var shown: [Int] { Self.shownIndices(in: scenes) }

    private static func shownIndices(in scenes: [Timed]) -> [Int] {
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

    public var mapStart: Region? { calm ? region : region?.scaled(Self.widerStart) }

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
    public struct FramePhoto: Hashable, Sendable {
        public var photo: Int
        public var opacity: Double
        public var rise: Double
    }

    public struct Frame: Hashable, Sendable {
        public var photos: [FramePhoto] = []
        public var map = 0.0
        public var mapSettled = 1.0
        public var title = 0.0
        public var words: Daypart?
        public var wordsOpacity = 0.0
        public var page = 0.0
        public var pageSettled = 1.0
        public var light = CityDayLightArc.Moment.neutral
    }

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
        let titleEnds = scenes.first { $0.scene == .map }?.end ?? scenes[0].end
        frame.title = Self.ramp(t, from: 0.5, seconds: 0.6) * (1 - Self.ramp(t, from: titleEnds - 0.6, seconds: 0.5))
        frame.light = lightArc.evaluate(
            at: t,
            scenes: scenes,
            framePhotos: frame.photos,
            mapOpacity: frame.map,
            mapSettled: frame.mapSettled,
            pageOpacity: frame.page,
            change: change,
            calm: calm
        )
        return frame
    }

    static let risesBy = 0.04

    static func ramp(_ t: Double, from start: Double, seconds: Double) -> Double {
        seconds <= 0 ? (t >= start ? 1 : 0) : min(1, max(0, (t - start) / seconds))
    }

    static func eased(_ x: Double) -> Double { x * x * (3 - 2 * x) }
}
