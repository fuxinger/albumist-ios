import Foundation
import AlbumistCore

/// A picture of the ground from straight above, north up, that lies on Apple's map under the screen's lower edge while the camera goes
/// on down over a sight (`FilmDive`).
///
/// Why: on the way down the map changes to its next finer pictures, and while the camera moves one of them can stay away and show bare
/// grey. Over Siena it was the same piece, 40 m wide, in every recording, for 0.3 s from 1,116 m on (51219005303); loading more of the
/// map before the film did not help (51253711699), and Apple's still pictures have the piece (51246431289: same place, same colours).
/// The flights show such stills over the map (`FilmGroundShot`); here the camera tilts and turns, so this one lies on the ground itself.
public struct FilmGroundPatch: Hashable, Sendable {
    public var stop: Int
    public var middle: GeoCoordinate
    /// Metres from its left edge to its right one and from its top to its bottom.
    public var side: Double
    /// The film's seconds in which it lies there: from the flight before on, so the map has drawn it by the landing, until the photos
    /// cover the map.
    public var shows: ClosedRange<Double>

    /// So long before the landing it is laid on the map, seconds.
    static let before = 6.0
    /// Metres of ground a pixel shows: about as fine as Apple's pictures under a camera 1,000 m away.
    static let fineness = 0.15
    /// So much of its side, at each edge, goes over into the map.
    public static let soft = 0.06
    /// How much of the screen's height it lies under, from the lower edge up: there the ground is nearest, and the map changes first.
    static let share = 0.2

    /// Pixels along each side.
    public var pixels: Int { min(Int((side / Self.fineness).rounded(.up)), 2_400) }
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

    /// The ground at the screen's lower edge from the landing on until the camera is as far down as it goes.
    private func groundPatch(at index: Int) -> FilmGroundPatch? {
        let visit = visits[index], lens = self.lens.apple, plane = AzimuthalEquidistantProjection(center: landing(at: index))
        var before = Double.infinity, east: [Double] = [], north: [Double] = []
        for time in stride(from: visit.arrival, to: visit.shrink, by: 1.0 / 15) {
            let camera = time < visit.dark ? self.camera(at: time) : openCamera(after: index, at: time) ?? self.camera(at: time)
            guard camera.distance < before - 0.5 else { break }
            before = camera.distance
            for (across, down) in [(0, 1), (0.5, 1), (1, 1), (0, 1 - FilmGroundPatch.share), (1, 1 - FilmGroundPatch.share)] {
                guard let ground = lens.ground(x: lens.width * across, y: lens.height * down, camera: camera) else { continue }
                let at = plane.project(ground)
                east.append(at.x)
                north.append(at.y)
            }
        }
        guard let left = east.min(), let right = east.max(), let bottom = north.min(), let top = north.max() else { return nil }
        let middle = plane.unproject(x: (left + right) / 2, y: (bottom + top) / 2)
        return FilmGroundPatch(stop: index, middle: middle, side: max(right - left, top - bottom) / (1 - 2 * FilmGroundPatch.soft),
                               shows: (visit.arrival - FilmGroundPatch.before)...visit.dark)
    }
}
