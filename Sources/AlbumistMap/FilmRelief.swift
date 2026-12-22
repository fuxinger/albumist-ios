import Foundation
import AlbumistCore

/// How high the ground lies along the trip's roads and in the middle of each of the flights' pictures (`FilmGroundShot`), as Apple's
/// map draws it. The pictures are taken tilted: a road in a valley 100 m under the hill they look at lies 6 points beside its place on
/// flat ground from 16 km up, 23 from 4 km, and the light would run beside the road.
///
/// MapKit tells no heights, but it lifts every marker onto its ground. So while the hidden map stands still in a view, invisible
/// markers at `points` tell how much higher or lower each lies than the ground that view looks at (`FilmLens.height(of:)`); views
/// that see the same markers tell the rest (`read`).
public struct FilmRelief: Sendable {
    /// Where the app puts a marker: along each road, and in the middle of each picture.
    public let points: [GeoCoordinate]
    /// Per leg, the shares of the way of its points, and which of `points` is the first.
    private let shares: [[Double]]
    private let first: [Int]
    /// Per picture, which of `points` is its middle.
    private let middles: [Int]

    private struct View: Sendable {
        /// Metres above the ground the view looks at, by point.
        var above: [Int: Double]
        /// How much they count: a view from farther away tells heights less exactly.
        var weight: Double
        /// The ground it looks at, metres above that of the first view it hangs together with, and which views those are.
        var ground = 0.0
        var group = 0
    }

    private var views: [View] = []
    /// Per point its height as `View.ground`, and in which group of views it was seen; nil where none saw it.
    private var heights: [(height: Double, group: Int)?] = []

    /// The roads have a point about this often (metres), all together at most so many.
    static let spacing = 400.0
    static let mostPoints = 320

    public init(_ flight: TripFlight, shots: [FilmGroundShot]) {
        var points: [GeoCoordinate] = [], shares: [[Double]] = [], first: [Int] = []
        let whole = flight.route.legs.compactMap { $0.road?.length }.reduce(0, +), step = max(Self.spacing, whole / Double(Self.mostPoints))
        for leg in flight.route.legs {
            first.append(points.count)
            let pieces = leg.road.map { max(Int(($0.length / step).rounded(.up)), 2) }
            let along = pieces.map { count in (0...count).map { Double($0) / Double(count) } } ?? []
            shares.append(along)
            points += along.map { leg.point(along: $0) }
        }
        middles = shots.indices.map { $0 + points.count }
        self.points = whole > 0 ? points + shots.map(\.camera.center) : []
        self.shares = shares
        self.first = first
        heights = Array(repeating: nil, count: self.points.count)
    }

    /// The hidden map stood still in a view: `above`, how many metres above the ground it looks at each of `points` lies that shows
    /// there. `metres`: how many of them a point of the screen makes in the view's middle.
    public mutating func read(_ above: [Int: Double], metres: Double) {
        guard above.count >= 2, metres > 0 else { return }
        views.append(View(above: above, weight: 1 / (metres * metres)))
        solve()
    }

    /// How many metres higher than the ground in the middle of picture `shot` the road of leg `leg` lies `along` its way; nil where no
    /// view told it.
    public func above(leg: Int, along: Double, shot: Int) -> Double? {
        guard middles.indices.contains(shot), let middle = heights[middles[shot]] else { return nil }
        return height(leg: leg, along: along, group: middle.group).map { $0 - middle.height }
    }

    /// The road's height between the two points beside it that were seen in `group`.
    private func height(leg: Int, along: Double, group: Int) -> Double? {
        guard shares.indices.contains(leg), let last = shares[leg].indices.last else { return nil }
        let at = min(max(along, 0), 1) * Double(last), base = first[leg]
        func seen(_ index: Int) -> Double? { heights[base + index].flatMap { $0.group == group ? $0.height : nil } }
        func nearest(_ indices: StrideThrough<Int>) -> (at: Double, height: Double)? {
            indices.lazy.compactMap { index in seen(index).map { (Double(index), $0) } }.first
        }
        let before = nearest(stride(from: Int(at), through: 0, by: -1)), after = nearest(stride(from: Int(at.rounded(.up)), through: last, by: 1))
        guard let before, let after else { return before?.height ?? after?.height }
        return after.at > before.at ? before.height + (after.height - before.height) * (at - before.at) / (after.at - before.at) : before.height
    }

    /// How much of the roads the views told so far (0 ... 1).
    public var known: Double {
        let roads = shares.reduce(0) { $0 + $1.count }
        return roads > 0 ? Double(heights.prefix(roads).lazy.compactMap { $0 }.count) / Double(roads) : 0
    }

    // MARK: Working it out

    /// Hangs the views together by the points they share, then evens out what they tell, each as exactly as it saw.
    private mutating func solve() {
        for index in views.indices { views[index].group = -1 }
        for start in views.indices where views[start].group < 0 {
            views[start].group = start
            views[start].ground = 0
            var open = [start]
            while let view = open.popLast() {
                for other in views.indices where views[other].group < 0 {
                    let both = views[view].above.compactMap { point, above in views[other].above[point].map { above - $0 } }
                    guard both.count >= Self.fewestShared else { continue }
                    views[other].group = start
                    views[other].ground = views[view].ground + both.sorted()[both.count / 2]
                    open.append(other)
                }
            }
        }
        for _ in 0..<Self.rounds {
            meanHeights()
            for index in views.indices {
                let apart = views[index].above.compactMap { point, above in heights[point].map { $0.height - above } }
                views[index].ground = apart.reduce(0, +) / Double(max(apart.count, 1))
            }
        }
        meanHeights()
    }

    /// Each point's height as the views of its group saw it; seen in two groups, that of the nearer view.
    private mutating func meanHeights() {
        var sums: [(height: Double, weight: Double, group: Int, best: Double)] = Array(repeating: (0, 0, -1, 0), count: points.count)
        for view in views.sorted(by: { $0.weight > $1.weight }) {
            for (point, above) in view.above {
                if sums[point].group < 0 { sums[point].group = view.group }
                guard sums[point].group == view.group else { continue }
                sums[point].height += (view.ground + above) * view.weight
                sums[point].weight += view.weight
            }
        }
        heights = sums.map { $0.weight > 0 ? ($0.height / $0.weight, $0.group) : nil }
    }

    /// Two views hang together from so many points on, and the evening out takes so many rounds.
    private static let fewestShared = 2
    private static let rounds = 12
}

extension FilmLens {
    /// How many metres above the ground `camera` looks at `place` lies, if it shows `y` points from the top of the screen; nil where
    /// the camera looks too straight down to tell.
    public func height(of place: GeoCoordinate, shownAt y: Double, camera: FilmCamera) -> Double? {
        var above = 0.0
        for _ in 0..<2 {
            guard let here = project(place, height: camera.aim + above, camera: camera),
                  let higher = project(place, height: camera.aim + above + 100, camera: camera), here.y - higher.y > 0.2 else { return nil }
            above += (here.y - y) / (here.y - higher.y) * 100
        }
        return above.isFinite ? above : nil
    }
}

/// One of the pictures of the ground as it lies on the screen now, for what has to lie right on the ground it shows.
public struct FilmGroundSheet: Sendable {
    /// The picture's number, how it was taken, where it lies and how much of it shows.
    public let index: Int
    let shot: FilmGroundShot
    let place: FilmGroundPlace
    let opacity: Double

    public init(index: Int, shot: FilmGroundShot, place: FilmGroundPlace, opacity: Double) {
        self.index = index
        self.shot = shot
        self.place = place
        self.opacity = opacity
    }

    /// Where the picture shows the ground at `coordinate`, `above` metres higher than in its middle, and how much of the picture shows
    /// there; nil behind the camera.
    func point(_ coordinate: GeoCoordinate, above: Double) -> (x: Double, y: Double, strength: Double)? {
        let taken = shot.lens
        guard let spot = taken.project(coordinate, height: shot.camera.aim + above, camera: shot.camera),
              place.g * spot.x + place.h * spot.y + 1 > 0.01 else { return nil }
        let at = place(x: spot.x, y: spot.y), across = abs(spot.x / (taken.width / 2) - 1)
        let along = abs(spot.y / ((taken.height - FilmGroundPlace.foot) / 2) - 1)
        return (at.x, at.y, opacity * FilmGroundPlace.opacity(towardsEdge: across) * FilmGroundPlace.opacity(towardsEdge: along))
    }

    /// Where the pictures `sheets` (the lowest first) show the ground at `coordinate`: as they lie over one another, so it goes from one
    /// picture to the next as softly as they do. `above`: how much higher it lies there than in the middle of each (`FilmRelief`).
    public static func point(_ coordinate: GeoCoordinate, on sheets: [FilmGroundSheet], above: (FilmGroundSheet) -> Double) -> (x: Double, y: Double)? {
        var x = 0.0, y = 0.0, left = 1.0, lowest: (x: Double, y: Double)?
        for sheet in sheets.reversed() {
            guard let at = sheet.point(coordinate, above: above(sheet)) else { continue }
            x += at.x * at.strength * left
            y += at.y * at.strength * left
            left *= 1 - at.strength
            lowest = (at.x, at.y)
            if left < 1e-3 { break }
        }
        return lowest.map { (x + $0.x * left, y + $0.y * left) }
    }
}
