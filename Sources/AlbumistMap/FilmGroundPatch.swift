import Foundation
import AlbumistCore

/// A picture of the ground from straight above, north up, that lies on Apple's map under the screen's lower edge while the camera goes
/// on down over a sight (`FilmDive`).
///
/// Why: on the way down the map changes to its next finer pictures, and while the camera moves one of them can stay away and show bare
/// grey. Over Siena it was the same piece, 40 m wide, in every recording, for 0.3 s from 1,102 m on (51219005303); loading more of the
/// map before the film did not help (51253711699), and Apple's still pictures have the piece (51246431289: same place, same colours).
/// The flights show such stills over the map (`FilmGroundShot`); here the camera tilts and turns, so this one lies on the ground itself.
/// There it is a little softer than the map (51260783132), so it shows only around the change and only at the edge it happens at.
public struct FilmGroundPatch: Hashable, Sendable {
    public var stop: Int
    public var middle: GeoCoordinate
    /// Metres from its left edge to its right one and from its top to its bottom.
    public var side: Double
    /// The camera's distance at which the map changes to its finer pictures here, metres.
    public var change: Double
    /// The film's seconds in which it lies there: from the flight before on, so the map has drawn it by the landing, until the photos
    /// cover the map.
    public var shows: ClosedRange<Double>

    /// So long before the landing it is laid on the map, seconds.
    static let before = 6.0
    /// Metres of ground a pixel shows: finer than the screen does from there, as the map draws it once more.
    static let fineness = 0.12
    /// So much of its side, at each edge, goes over into the map.
    public static let soft = 0.06
    /// How much of the screen's height it lies under, from the lower edge up: there the ground is nearest, and the map changes first.
    static let share = 0.15
    /// It comes in and goes out again between these distances of the camera, as parts of `change`: `whole` in between.
    static let reach = 0.78...1.25, whole = 0.88...1.12

    /// Where Apple's map changes under a camera looking down at `latitude`: measured over Siena on an iPhone 18 Pro (874 points high). Its
    /// pictures cover less ground towards the poles; that a lower screen changes nearer is assumed, not measured.
    static func change(at latitude: Double, height: Double) -> Double { 1_102 * cos(latitude * .pi / 180) / cos(43.32 * .pi / 180) * height / 874 }

    /// Pixels along each side.
    public var pixels: Int { min(Int((side / Self.fineness).rounded(.up)), 2_400) }

    /// How much of it shows while the camera is so far away.
    public func opacity(at distance: Double) -> Double {
        let part = distance / change, reach = Self.reach, whole = Self.whole
        let inside = min((reach.upperBound - part) / (reach.upperBound - whole.upperBound),
                         (part - reach.lowerBound) / (whole.lowerBound - reach.lowerBound))
        return min(max(inside, 0), 1)
    }
}

extension TripFlight {
    /// One for each stop the camera goes on down over where Apple's map is a picture from above on its ground; houses in 3D stand on
    /// theirs and would be covered. None in the calm film: there the map stands still.
    public func groundPatches() -> [FilmGroundPatch] {
        guard edition == .journey, !calm else { return [] }
        return visits.indices.compactMap { index in
            visits[index].show == nil || stops[index].hasDetailed3D ? nil : groundPatch(at: index)
        }
    }

    /// The ground at the screen's lower edge while the camera goes down through the change; nil where it does not get there.
    private func groundPatch(at index: Int) -> FilmGroundPatch? {
        let visit = visits[index], lens = self.lens.apple, plane = AzimuthalEquidistantProjection(center: landing(at: index))
        let change = FilmGroundPatch.change(at: landing(at: index).latitude, height: lens.height)
        var before = Double.infinity, east: [Double] = [], north: [Double] = []
        for time in stride(from: visit.arrival, to: visit.shrink, by: 1.0 / 60) {
            let camera = time < visit.dark ? self.camera(at: time) : openCamera(after: index, at: time) ?? self.camera(at: time)
            guard camera.distance < before - 0.1 else { break }
            before = camera.distance
            guard FilmGroundPatch.reach.contains(camera.distance / change) else { continue }
            for (across, down) in [(0, 1), (0.5, 1), (1, 1), (0, 1 - FilmGroundPatch.share), (1, 1 - FilmGroundPatch.share)] {
                guard let ground = lens.ground(x: lens.width * across, y: lens.height * down, camera: camera) else { continue }
                let at = plane.project(ground)
                east.append(at.x)
                north.append(at.y)
            }
        }
        guard let left = east.min(), let right = east.max(), let bottom = north.min(), let top = north.max() else { return nil }
        let middle = plane.unproject(x: (left + right) / 2, y: (bottom + top) / 2)
        return FilmGroundPatch(stop: index, middle: middle, side: max(right - left, top - bottom) / (1 - 2 * FilmGroundPatch.soft), change: change,
                               shows: (visit.arrival - FilmGroundPatch.before)...visit.dark)
    }
}
