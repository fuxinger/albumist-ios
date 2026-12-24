import Foundation
import AlbumistCore

/// Where a place of the trip shows while the pictures of the ground lie over Apple's map (`FilmGroundCover`): on those
/// pictures, not where the map hidden under them has it. That map finds its own ground while it loads and is led after the
/// film's camera (`FilmAim`, `FilmFollow`): in recording 51056235669 its markers swung up to 21 points against the ground that
/// showed, at all six stops (Fuchs 22.12.2026: „Und der Ziel Punkt wackelt“).
///
/// The pictures lie on the plane at the height the film's camera looks at (`FilmGroundPlace`). A place put on that plane moves
/// with them, whatever Apple's map does.
public struct FilmGroundHold: Hashable, Sendable {
    /// The film's own camera, the one the pictures lie by in this frame.
    public let camera: FilmCamera
    /// The screen as Apple's map shows it (`FilmLens.apple`).
    public let lens: FilmLens
    /// How much the pictures show over the map now (`FilmGroundCover.share`), 0 ... 1.
    public let share: Double
    /// Those pictures, the lowest first: what lies along a road goes by the ground they show (`FilmRoadPlace`).
    public let sheets: [FilmGroundSheet]

    public init(camera: FilmCamera, lens: FilmLens, share: Double, sheets: [FilmGroundSheet] = []) {
        self.camera = camera
        self.lens = lens.apple
        self.share = min(max(share, 0), 1)
        self.sheets = sheets
    }

    /// Where `place` shows on the screen; nil behind the camera. `apple`: where Apple's map has it, nil where it does not say.
    /// As the pictures go into the map the place goes from the one to the other with them, softly at both ends.
    public func point(_ place: GeoCoordinate, apple: (x: Double, y: Double)?) -> (x: Double, y: Double)? {
        into(apple, from: lens.project(place, height: camera.aim, camera: camera))
    }

    /// How far apart the pictures and Apple's map have a place while both show; nil while only one of them does.
    public func apart(_ held: (x: Double, y: Double)?, apple: (x: Double, y: Double)?) -> Double? {
        guard share > 0, share < 1, let held, let apple else { return nil }
        return hypot(held.x - apple.x, held.y - apple.y)
    }

    /// Where the pictures alone have `place`; nil behind the camera.
    public func onPictures(_ place: GeoCoordinate) -> (x: Double, y: Double)? { lens.project(place, height: camera.aim, camera: camera) }

    /// How much of the screen the pictures cover, 0 ... 1: where they come and go and at their soft edges Apple's map shows through.
    public static func covers(_ sheets: [FilmGroundSheet], share: Double, lens: FilmLens) -> Double {
        guard share > 0, !sheets.isEmpty else { return 0 }
        let columns = 5, rows = 9
        var covered = 0.0
        for row in 0..<rows {
            for column in 0..<columns {
                let x = lens.width * Double(column) / Double(columns - 1), y = lens.height * Double(row) / Double(rows - 1)
                covered += 1 - sheets.reduce(1) { $0 * (1 - $1.strength(x: x, y: y)) }
            }
        }
        return min(share, 1) * covered / Double(columns * rows)
    }

    /// From its place on the pictures into the one on Apple's map as the pictures go.
    func into(_ apple: (x: Double, y: Double)?, from held: (x: Double, y: Double)?) -> (x: Double, y: Double)? {
        guard share > 0 else { return apple }
        guard let held else { return share < 1 ? apple : nil }
        guard share < 1, let apple else { return held }
        let much = FlightPace.smoothstep(share)
        return (apple.x + (held.x - apple.x) * much, apple.y + (held.y - apple.y) * much)
    }
}
