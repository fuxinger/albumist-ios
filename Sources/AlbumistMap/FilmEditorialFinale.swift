import Foundation
import AlbumistCore

/// One portrait editorial print slot in the single-row finale gallery above `FilmEndCard` (`Decision 10`, `Sprint B`).
public struct FilmEditorialPrintSlot: Hashable, Sendable {
    public var stop: Int
    public var order: Int
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(stop: Int, order: Int, x: Double, y: Double, width: Double, height: Double) {
        self.stop = stop
        self.order = order
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// „Konstellation + Filmstreifen“ finale layout (`Sprint B`, `Decision 10`, `A8a`).
public struct FilmEditorialFinale: Hashable, Sendable {
    public static let maxPrints = 5
    public static let printAspect = 0.78
    public static let maxPrintWidth = 66.0
    public static let gap = 10.0
    public static let margin = 18.0
    public static let aboveTitles = 18.0
    public static let minStemSeparation = 62.0
    public static let maxMapStems = 0
    public static let actTwoDelay = 0.55
    public static let stagger = 0.14
    public static let fadeSeconds = 0.55
    public static let twilightMax = 0.36

    public let selectedStops: [Int]
    public let prints: [FilmEditorialPrintSlot]
    public let mapStemStops: Set<Int>
    public let keepsMapVisible: Bool

    public init(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        highlight: Int?,
        pairs: Set<Int>,
        lens: FilmLens,
        titlesTop: Double?,
        finaleCamera: FilmCamera,
        keepsMapVisible: Bool
    ) {
        let chosen = Self.selectPrints(
            stopCount: stops.count,
            passing: passing,
            highlight: highlight,
            pairs: pairs,
            maxPrints: Self.maxPrints
        )
        selectedStops = chosen
        prints = Self.layoutPrints(selectedStops: chosen, lens: lens, titlesTop: titlesTop)
        mapStemStops = Self.selectMapStems(
            stops: stops,
            passing: passing,
            highlight: highlight,
            finaleCamera: finaleCamera,
            lens: lens
        )
        self.keepsMapVisible = keepsMapVisible
    }

    public static func selectPrints(
        stopCount: Int,
        passing: Set<Int>,
        highlight: Int?,
        pairs: Set<Int>,
        maxPrints: Int = maxPrints
    ) -> [Int] {
        guard stopCount > 0 else { return [] }
        let limit = max(min(maxPrints, stopCount), 1)
        guard stopCount > limit else { return Array(0..<stopCount) }

        var chosen: Set<Int> = [0, stopCount - 1]
        if let highlight, (0..<stopCount).contains(highlight), chosen.count < limit {
            chosen.insert(highlight)
        }

        let landings = (0..<stopCount).filter { !passing.contains($0) && !chosen.contains($0) }
        let sideStops = (0..<stopCount).filter { passing.contains($0) && !chosen.contains($0) }

        for pool in [landings, sideStops] {
            while chosen.count < limit {
                let remaining = pool.filter { !chosen.contains($0) }
                guard !remaining.isEmpty else { break }
                let best = remaining.max { a, b in
                    let scoreA = Self.arcSpacingScore(candidate: a, chosen: chosen, paired: pairs.contains(a))
                    let scoreB = Self.arcSpacingScore(candidate: b, chosen: chosen, paired: pairs.contains(b))
                    return scoreA != scoreB ? scoreA < scoreB : a > b
                }
                guard let best else { break }
                chosen.insert(best)
            }
        }
        return chosen.sorted()
    }

    private static func arcSpacingScore(candidate: Int, chosen: Set<Int>, paired: Bool) -> Double {
        let nearest = chosen.map { abs($0 - candidate) }.min() ?? 0
        return Double(nearest) + (paired ? 0.35 : 0.0)
    }

    public static func galleryReserveShare(stopCount: Int, lens: FilmLens) -> Double {
        let count = max(min(maxPrints, stopCount), 1)
        let availableWidth = max(lens.width - 2 * margin, 1)
        let rawWidth = (availableWidth - Double(count - 1) * gap) / Double(count)
        let width = max(min(maxPrintWidth, rawWidth), 1)
        let height = width / printAspect
        return (aboveTitles + height + 8.0) / max(lens.height, 1)
    }

    public static func layoutPrints(selectedStops: [Int], lens: FilmLens, titlesTop: Double?) -> [FilmEditorialPrintSlot] {
        guard !selectedStops.isEmpty else { return [] }
        let count = selectedStops.count
        let availableWidth = max(lens.width - 2 * margin, 1)
        let rawWidth = (availableWidth - Double(count - 1) * gap) / Double(count)
        let width = max(min(maxPrintWidth, rawWidth), 1)
        let height = width / printAspect
        let rowWidth = Double(count) * width + Double(count - 1) * gap
        let startX = (lens.width - rowWidth) / 2 + width / 2
        let bottom = (titlesTop ?? lens.height * 0.62) - aboveTitles
        let centerY = bottom - height / 2

        return selectedStops.enumerated().map { order, stop in
            FilmEditorialPrintSlot(
                stop: stop,
                order: order,
                x: startX + Double(order) * (width + gap),
                y: centerY,
                width: width,
                height: height
            )
        }
    }

    public static func selectMapStems(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        highlight: Int?,
        finaleCamera: FilmCamera,
        lens: FilmLens
    ) -> Set<Int> {
        guard !stops.isEmpty else { return [] }
        let projected = stops.map { lens.project($0.coordinate, camera: finaleCamera) }

        var priority: [Int] = []
        if let highlight, stops.indices.contains(highlight) { priority.append(highlight) }
        if !priority.contains(0) { priority.append(0) }
        if stops.count > 1, !priority.contains(stops.count - 1) { priority.append(stops.count - 1) }
        for index in stops.indices where !passing.contains(index) && !priority.contains(index) {
            priority.append(index)
        }
        for index in stops.indices where !priority.contains(index) {
            priority.append(index)
        }

        var kept: [Int] = []
        for candidate in priority where kept.count < maxMapStems {
            guard let point = projected[candidate] else { continue }
            let clear = kept.allSatisfy { existing in
                guard let other = projected[existing] else { return true }
                return hypot(point.x - other.x, point.y - other.y) >= minStemSeparation
            }
            if clear { kept.append(candidate) }
        }
        return Set(kept)
    }

    public func printOpacity(slot order: Int, at t: Double, lineupStart: Double?) -> Double {
        guard let start = lineupStart, (0..<prints.count).contains(order) else { return 0 }
        let begin = start + Self.actTwoDelay + Double(order) * Self.stagger
        return FlightPace.smoothstep((t - begin) / Self.fadeSeconds)
    }

    public func constellationDim(at t: Double, lineupStart: Double?) -> Double {
        guard keepsMapVisible, let start = lineupStart else { return 0 }
        return Self.twilightMax * FlightPace.smoothstep((t - start) / 1.1)
    }
}

extension TripFlight {
    public var editorialFinale: FilmEditorialFinale {
        FilmEditorialFinale(
            stops: stops,
            passing: passing,
            highlight: highlight,
            pairs: Set(pairs.keys),
            lens: lens,
            titlesTop: titles,
            finaleCamera: camera(at: duration),
            keepsMapVisible: combined && lineupPhotos
        )
    }
}
