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
        var camera: FilmCamera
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

    /// The roads have a point about this often (metres), closer together towards the stops, where the film looks at them from low down;
    /// all together at most about so many.
    static let spacing = 400.0
    static let nearest = 60.0
    static let widening = 0.35
    static let mostPoints = 320

    public init(_ flight: TripFlight, shots: [FilmGroundShot]) {
        var points: [GeoCoordinate] = [], shares: [[Double]] = [], first: [Int] = []
        let whole = flight.route.legs.compactMap { $0.road?.length }.reduce(0, +), step = max(Self.spacing, whole / Double(Self.mostPoints))
        for leg in flight.route.legs {
            first.append(points.count)
            let along = leg.road.map { Self.shares(length: $0.length, step: step) } ?? []
            shares.append(along)
            points += along.map { leg.point(along: $0) }
        }
        middles = shots.indices.map { $0 + points.count }
        self.points = whole > 0 ? points + shots.map(\.camera.center) : []
        self.shares = shares
        self.first = first
        survey = flight.route.legs.compactMap { $0.surveyView(lens: flight.lens) }
        heights = Array(repeating: nil, count: self.points.count)
    }

    /// Where a road of `length` metres has its points: every `step` metres, closer together towards both ends.
    private static func shares(length: Double, step: Double) -> [Double] {
        var half = [0.0]
        while let last = half.last, last < length / 2 { half.append(last + min(max(last * widening, nearest), step)) }
        // The last one goes to the middle itself, so both halves meet there.
        half = half.dropLast().filter { $0 < length / 2 - nearest / 2 } + [length / 2]
        return half.map { $0 / length } + half.dropLast().reversed().map { 1 - $0 / length }
    }

    /// The views that show a whole road each (`FilmRoute.Leg.surveyView`), for the hidden map's list.
    let survey: [FilmCamera]

    /// Whether standing still in this view tells something new: a whole road, or the ground around a stop from low down.
    public func wants(_ camera: FilmCamera) -> Bool {
        guard !points.isEmpty, camera.pitch >= Self.tiltedEnough, !views.contains(where: { TripFlight.isNear($0.camera, camera) }) else { return false }
        return camera.distance <= TripFlight.aheadFarthest || survey.contains { TripFlight.isNear($0, camera) }
    }

    /// The hidden map stood still in the view of `camera`: `shown`, where on the screen it had the marker of each of `points`. Tells
    /// which of them it believed (`FilmReliefReading`).
    @discardableResult
    public mutating func read(_ shown: [Int: (x: Double, y: Double)], camera: FilmCamera, lens: FilmLens) -> FilmReliefReading {
        let reading = reading(shown, camera: camera, lens: lens), metres = FilmRoute.Leg.scale(camera, lens: lens.apple)
        guard reading.above.count >= 2, metres > 0 else { return reading }
        views.append(View(camera: camera, above: reading.above, weight: 1 / (metres * metres)))
        solve()
        return reading
    }

    /// What the markers in a view tell, without those that cannot stand where they were seen (see `FilmReliefReading`).
    public func reading(_ shown: [Int: (x: Double, y: Double)], camera: FilmCamera, lens: FilmLens) -> FilmReliefReading {
        FilmReliefReading(shown, points: points, camera: camera, lens: lens.apple)
    }

    /// Looking straighter down than this the markers hardly move with the height of their ground (degrees).
    private static let tiltedEnough = 15.0

    /// How many metres higher than the ground in the middle of picture `shot` the road of leg `leg` lies `along` its way; nil where no
    /// view told it.
    public func above(leg: Int, along: Double, shot: Int) -> Double? {
        guard middles.indices.contains(shot), let middle = heights[middles[shot]] else { return nil }
        return height(leg: leg, along: along, group: middle.group).map { $0 - middle.height }
    }

    /// How many metres higher the road of leg `leg` lies `along` its way than at `other`; nil where no view told it.
    public func rise(leg: Int, along: Double, over other: Double) -> Double? {
        guard shares.indices.contains(leg), !shares[leg].isEmpty else { return nil }
        let near = place(other, in: shares[leg]), seen = heights[first[leg] + near] ?? heights[first[leg] + min(near + 1, shares[leg].count - 1)]
        guard let seen, let here = height(leg: leg, along: along, group: seen.group),
              let there = height(leg: leg, along: other, group: seen.group) else { return nil }
        return here - there
    }

    /// The road's height between the two points beside it that were seen in `group`.
    private func height(leg: Int, along: Double, group: Int) -> Double? {
        guard shares.indices.contains(leg), !shares[leg].isEmpty else { return nil }
        let shares = shares[leg], low = place(along, in: shares), base = first[leg]
        func seen(_ indices: StrideThrough<Int>) -> (at: Double, height: Double)? {
            indices.lazy.compactMap { index in heights[base + index].flatMap { $0.group == group ? (shares[index], $0.height) : nil } }.first
        }
        let before = seen(stride(from: low, through: 0, by: -1)), after = seen(stride(from: low + 1, through: shares.count - 1, by: 1))
        guard let before, let after else { return before?.height ?? after?.height }
        return before.height + (after.height - before.height) * min(max((along - before.at) / (after.at - before.at), 0), 1)
    }

    /// The last of `shares` at or before `along`, never the very last.
    private func place(_ along: Double, in shares: [Double]) -> Int {
        var low = 0, high = shares.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if shares[middle] <= along { low = middle } else { high = middle }
        }
        return low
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
        struct Sum { var height = 0.0, weight = 0.0, group = -1 }
        var sums = Array(repeating: Sum(), count: points.count)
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

extension FilmRoute.Leg {
    /// From where the hidden map shows the whole road at once, so all its points tell their height in one view (`FilmRelief`): along the
    /// way, as far away as it takes, tilted as far as Apple's map goes there. Nil without a road.
    func surveyView(lens: FilmLens) -> FilmCamera? {
        guard let road else { return nil }
        let heading = FlightPath.bearing(from: from, to: to), turn = heading * .pi / 180
        let plane = AzimuthalEquidistantProjection(center: from), places = (0...Self.surveyed).map { road.point(Double($0) / Double(Self.surveyed)) }
        let seen = places.map { place in
            let at = plane.project(place)
            return (ahead: at.x * sin(turn) + at.y * cos(turn), right: at.x * cos(turn) - at.y * sin(turn))
        }
        let ahead = seen.map(\.ahead), right = seen.map(\.right)
        guard let nearest = ahead.min(), let farthest = ahead.max(), let left = right.min(), let rightmost = right.max() else { return nil }
        func camera(_ distance: Double) -> FilmCamera {
            let pitch = FilmLens.maximumPitch(at: distance)
            // Tilted, more ground shows above the middle of the screen than below it.
            let half = atan(FilmLens.extentPerDistance / 2), tilt = pitch * .pi / 180
            let below = tan(tilt) - tan(tilt - half), above = tan(tilt + half) - tan(tilt)
            let forward = nearest + (farthest - nearest) * below / (below + above), side = (left + rightmost) / 2
            let center = plane.unproject(x: forward * sin(turn) + side * cos(turn), y: forward * cos(turn) - side * sin(turn))
            return FilmCamera(center: center, distance: distance, pitch: pitch, heading: heading)
        }
        func shows(_ camera: FilmCamera) -> Bool {
            places.allSatisfy { place in
                guard let at = lens.apple.project(place, camera: camera) else { return false }
                return (0.05...0.95).contains(at.x / lens.width) && (0.05...0.95).contains(at.y / lens.height)
            }
        }
        var low = log(Self.surveyNearest), high = log(Self.surveyFarthest)
        for _ in 0..<16 {
            let middle = (low + high) / 2
            if shows(camera(exp(middle))) { high = middle } else { low = middle }
        }
        return camera(exp(high))
    }

    private static let surveyed = 48
    private static let surveyNearest = 3_000.0
    private static let surveyFarthest = 1_000_000.0
}
