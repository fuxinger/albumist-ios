import Foundation
import AlbumistCore

/// „Lichtbogen eines Tages“ (`Sprint C`, Decision 8): computes the real astronomical solar trajectory, factual photo
/// wall-clocks, map-spot daylight progression (with zero route lines or forced flights), 2.5D hero parallax, and the
/// day-page solar arc summary for `CityDayFilm`.
public struct CityDayLightArc: Hashable, Sendable {
    public struct ArcStop: Hashable, Sendable {
        public var photo: Int
        public var share: Double
        public var arcHeight: Double
        public var solar: FilmSolar

        public init(photo: Int, share: Double, arcHeight: Double, solar: FilmSolar) {
            self.photo = photo
            self.share = min(max(share, 0), 1)
            self.arcHeight = min(max(arcHeight, 0), 1)
            self.solar = solar
        }
    }

    public struct Summary: Hashable, Sendable {
        public var firstSolar: FilmSolar
        public var peakSolar: FilmSolar
        public var lastSolar: FilmSolar
        public var stops: [ArcStop]

        public init(firstSolar: FilmSolar, peakSolar: FilmSolar, lastSolar: FilmSolar, stops: [ArcStop]) {
            self.firstSolar = firstSolar
            self.peakSolar = peakSolar
            self.lastSolar = lastSolar
            self.stops = stops
        }
    }

    public struct Moment: Hashable, Sendable {
        public var solar: FilmSolar
        public var arcProgress: Double
        public var dialOpacity: Double
        public var activeClock: Date?
        public var pointGlows: [Double]
        public var photoParallax: [Int: Double]

        public static let neutral = Moment(
            solar: .neutral,
            arcProgress: 0,
            dialOpacity: 0,
            activeClock: nil,
            pointGlows: [],
            photoParallax: [:]
        )

        public init(
            solar: FilmSolar,
            arcProgress: Double,
            dialOpacity: Double,
            activeClock: Date?,
            pointGlows: [Double],
            photoParallax: [Int: Double]
        ) {
            self.solar = solar
            self.arcProgress = min(max(arcProgress, 0), 1)
            self.dialOpacity = min(max(dialOpacity, 0), 1)
            self.activeClock = activeClock
            self.pointGlows = pointGlows
            self.photoParallax = photoParallax
        }
    }

    struct PhotoEntry: Hashable, Sendable {
        var share: Double
        var solar: FilmSolar
        var wallClock: Date?
    }

    public let summary: Summary
    let entries: [PhotoEntry]
    let pointFirstShares: [Double]

    init(
        photos: [CityDayFilm.Photo],
        order: [Int],
        points: [GeoCoordinate],
        townCenter: GeoCoordinate?,
        shown: [Int],
        samePoint: Double
    ) {
        let opening = order.first ?? 0
        let closing = order.last ?? 0
        let start = photos.indices.contains(opening) ? photos[opening].taken : Date(timeIntervalSince1970: 0)
        let end = photos.indices.contains(closing) ? photos[closing].taken : start
        let span = max(end.timeIntervalSince(start), 0)
        let rankInOrder = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
        let allClocksKnown = photos.allSatisfy { $0.zone != nil }

        let builtEntries: [PhotoEntry] = photos.indices.map { index in
            let photo = photos[index]
            let share = span > 0
                ? min(max(photo.taken.timeIntervalSince(start) / span, 0), 1)
                : Double(rankInOrder[index] ?? 0) / Double(max(order.count - 1, 1))
            let coord = photo.location ?? townCenter
            let solar: FilmSolar
            if let coord, coord.isPlausible {
                solar = FilmSolar.position(at: coord, taken: photo.taken)
            } else if let hour = photo.hour {
                solar = Self.approximateSolar(forLocalHour: hour)
            } else {
                solar = .neutral
            }
            let clock = (allClocksKnown ? photo.zone : nil).map { LocalTime.wallClock(photo.taken, in: $0) }
            return PhotoEntry(share: share, solar: solar, wallClock: clock)
        }
        entries = builtEntries

        pointFirstShares = points.map { spot in
            var earliest = 1.0
            for index in order {
                guard let loc = photos[index].location, GeoMath.distance(spot, loc) < samePoint else { continue }
                earliest = min(earliest, builtEntries[index].share)
                break
            }
            return earliest
        }

        let firstSolar = builtEntries.indices.contains(opening) ? builtEntries[opening].solar : .neutral
        let lastSolar = builtEntries.indices.contains(closing) ? builtEntries[closing].solar : .neutral
        let peakSolar = order.map { builtEntries[$0].solar }.max(by: { $0.elevation < $1.elevation }) ?? firstSolar

        let elevations = shown.compactMap { builtEntries.indices.contains($0) ? builtEntries[$0].solar.elevation : nil }
        let minEl = elevations.min() ?? 0
        let maxEl = max((elevations.max() ?? 45), minEl + 8)

        let stops: [ArcStop] = shown.compactMap { index in
            guard builtEntries.indices.contains(index) else { return nil }
            let entry = builtEntries[index]
            let rawHeight = (entry.solar.elevation - minEl) / (maxEl - minEl)
            let arch = 0.20 + 0.80 * min(max(rawHeight, 0), 1)
            return ArcStop(photo: index, share: entry.share, arcHeight: arch, solar: entry.solar)
        }
        summary = Summary(firstSolar: firstSolar, peakSolar: peakSolar, lastSolar: lastSolar, stops: stops)
    }

    func evaluate(
        at t: Double,
        scenes: [CityDayFilm.Timed],
        framePhotos: [CityDayFilm.FramePhoto],
        mapOpacity: Double,
        mapSettled: Double,
        pageOpacity: Double,
        change: Double,
        calm: Bool
    ) -> Moment {
        let half = change * 0.5
        let dominant = framePhotos.max(by: { $0.opacity < $1.opacity })
        let dominantEntry = dominant.flatMap { entries.indices.contains($0.photo) ? entries[$0.photo] : nil }

        var progress = dominantEntry?.share ?? (pageOpacity > 0.5 ? 1.0 : 0.0)
        var solar = dominantEntry?.solar ?? summary.lastSolar
        if framePhotos.count >= 2 {
            let first = framePhotos[0], second = framePhotos[1]
            if entries.indices.contains(first.photo), entries.indices.contains(second.photo) {
                let total = max(first.opacity + second.opacity, 1e-4)
                let mix = second.opacity / total
                progress = entries[first.photo].share + (entries[second.photo].share - entries[first.photo].share) * mix
                solar = FilmSolar.blended(from: entries[first.photo].solar, to: entries[second.photo].solar, share: mix)
            }
        } else if mapOpacity > 0.5 {
            let sweep = calm ? 0.5 : mapSettled
            progress = sweep
            solar = FilmSolar.blended(from: summary.firstSolar, to: summary.lastSolar, share: sweep)
        } else if pageOpacity > 0.5 {
            progress = 1.0
            solar = summary.lastSolar
        }

        let pointGlows: [Double] = pointFirstShares.map { spotShare in
            guard mapOpacity > 0.001 else { return 0 }
            if calm { return 1.0 }
            let threshold = spotShare * 0.78
            return FlightPace.smoothstep((mapSettled - threshold + 0.22) / 0.28)
        }

        var parallax: [Int: Double] = [:]
        if !calm {
            for timed in scenes {
                switch timed.scene {
                case .opening(let photo):
                    if framePhotos.contains(where: { $0.photo == photo }) {
                        let u = CityDayFilm.ramp(t, from: 0, seconds: timed.end - timed.start)
                        parallax[photo] = 2 * CityDayFilm.eased(u) - 1
                    }
                case .moments(let group, _):
                    let each = (timed.end - timed.start) / Double(max(group.count, 1))
                    for (number, photo) in group.enumerated() where framePhotos.contains(where: { $0.photo == photo }) {
                        let start = timed.start + Double(number) * each
                        let u = CityDayFilm.ramp(t, from: start - half, seconds: each + change)
                        let sign = number.isMultiple(of: 2) ? 1.0 : -1.0
                        parallax[photo] = sign * (2 * CityDayFilm.eased(u) - 1)
                    }
                case .map, .page:
                    break
                }
            }
        }

        let dialOpacity = max(0, min(1, (1 - mapOpacity) * (1 - pageOpacity) * CityDayFilm.ramp(t, from: 0.35, seconds: 0.45)))
        let activeClock = (mapOpacity < 0.5 && pageOpacity < 0.5) ? dominantEntry?.wallClock : nil

        return Moment(
            solar: solar,
            arcProgress: progress,
            dialOpacity: dialOpacity,
            activeClock: activeClock,
            pointGlows: pointGlows,
            photoParallax: parallax
        )
    }

    private static func approximateSolar(forLocalHour hour: Double) -> FilmSolar {
        let clamped = min(max(hour, 0), 24)
        let dayAngle = ((clamped - 6.2) / 12.6) * .pi
        let elevation = -14.0 + 58.0 * sin(min(max(dayAngle, -0.45 * .pi), 1.45 * .pi))
        let azimuth = FilmCamera.normalized(90.0 + (clamped - 6.0) * 15.0)
        return FilmSolar(elevation: elevation, azimuth: azimuth)
    }
}
