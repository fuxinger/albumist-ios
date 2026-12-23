import Foundation
import AlbumistCore

/// What the markers tell in one view of the hidden map (`FilmRelief`), without those that cannot stand where they were seen.
///
/// In recording 51170660442 single markers were read kilometres high and pulled the light far off the road: one that stays where it
/// stood in the view before looks like any other. So each has to pass: it is expected on the screen at all, it stands beside the
/// middle as far as its place does (its height moves it up and down, hardly sideways), and it is no cliff away from its neighbours.
public struct FilmReliefReading: Sendable {
    /// Metres above the ground the view looks at, by point.
    public private(set) var above: [Int: Double] = [:]
    /// Seen on the screen though their place lies outside this view.
    public private(set) var outside = 0
    /// How many points beside where they belong the others stood that did not count.
    public private(set) var beside: [Double] = []
    /// Too high or low for the ground around them.
    public private(set) var steep = 0

    /// Whether every marker this view should show stands where it can: else the map may still be moving them.
    public var isClear: Bool { beside.isEmpty && steep == 0 }

    /// Apple's lens and the film's agree to about 3 points (`FilmLens.apple`); so far sideways a marker may stand off.
    static let sideways = 6.0
    /// The ground rises at most so steeply from one marker to another (metres per metre), and as much more as a view can be off by, in
    /// points on its screen. Ground that does (over a tunnel) is no loss: the road goes on evenly between its neighbours.
    static let steepest = 0.5
    static let unsure = 3.0

    init(_ shown: [Int: (x: Double, y: Double)], points: [GeoCoordinate], camera: FilmCamera, lens: FilmLens) {
        for (index, at) in shown {
            guard let flat = lens.project(points[index], height: camera.aim, camera: camera),
                  (0...lens.width).contains(flat.x), (0...lens.height).contains(flat.y) else {
                outside += 1
                continue
            }
            guard let height = lens.height(of: points[index], shownAt: at.y, camera: camera),
                  let there = lens.project(points[index], height: camera.aim + height, camera: camera) else { continue }
            if abs(there.x - at.x) > Self.sideways { beside.append(hypot(flat.x - at.x, flat.y - at.y)) } else { above[index] = height }
        }
        dropCliffs(points, camera: camera, lens: lens)
    }

    /// Takes out, one by one, the marker that stands too high or low for most others around it.
    private mutating func dropCliffs(_ points: [GeoCoordinate], camera: FilmCamera, lens: FilmLens) {
        let plane = AzimuthalEquidistantProjection(center: camera.center), tilt = sin(max(camera.pitch, 1) * .pi / 180)
        let unsure = Self.unsure * FilmRoute.Leg.scale(camera, lens: lens) / tilt
        let indices = above.keys.sorted(), at = indices.map { plane.project(points[$0]) }, height = indices.map { above[$0] ?? 0 }
        // By how much two of them are too far apart in height (0: they are not).
        func cliff(_ one: Int, _ other: Int) -> Double {
            max(abs(height[one] - height[other]) - Self.steepest * hypot(at[one].x - at[other].x, at[one].y - at[other].y) - unsure, 0)
        }
        var left = Set(indices.indices), against = indices.indices.map { one in indices.indices.filter { cliff(one, $0) > 0 }.count }
        while let worst = left.max(by: { (against[$0], $0) < (against[$1], $1) }), against[worst] > 0 {
            left.remove(worst)
            above[indices[worst]] = nil
            steep += 1
            for other in left where cliff(worst, other) > 0 { against[other] -= 1 }
        }
    }
}
