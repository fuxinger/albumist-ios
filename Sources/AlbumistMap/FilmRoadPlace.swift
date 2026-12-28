import Foundation
import AlbumistCore

/// One of the pictures of the ground as it lies on the screen now, for what has to lie right on the ground it shows.
public struct FilmGroundSheet: Hashable, Sendable {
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

    /// A place in the picture, and how much of the picture shows there.
    struct Spot { var x: Double, y: Double, strength: Double }

    /// Where the picture shows the ground at `coordinate`, `above` metres higher than in its middle; nil behind the camera.
    func point(_ coordinate: GeoCoordinate, above: Double) -> Spot? {
        let taken = shot.lens
        guard let spot = taken.project(coordinate, height: shot.camera.aim + above, camera: shot.camera),
              place.g * spot.x + place.h * spot.y + 1 > 0.01 else { return nil }
        let at = place(x: spot.x, y: spot.y), across = abs(spot.x / (taken.width / 2) - 1)
        let along = abs(spot.y / ((taken.height - FilmGroundPlace.foot) / 2) - 1)
        let strength = opacity * FilmGroundPlace.opacity(towardsEdge: across) * FilmGroundPlace.opacity(towardsEdge: along)
        return Spot(x: at.x, y: at.y, strength: strength)
    }

    /// How much of the picture shows at the screen's point.
    func strength(x: Double, y: Double) -> Double { opacity * place.opacity(x: x, y: y, taken: shot.lens) }

    /// Where the pictures `sheets` (the lowest first) show the ground at `coordinate`: as they lie over one another, so it goes from one
    /// picture to the next as softly as they do. `above`: how much higher it lies there than in the middle of each (`FilmRelief`).
    public static func point(_ coordinate: GeoCoordinate, on sheets: [FilmGroundSheet], above: (FilmGroundSheet) -> Double)
        -> (x: Double, y: Double)? {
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

extension FilmGroundHold {
    /// Where the pictures show the road of leg `leg` at `place`, `along` its way: right on the ground they show there, however much
    /// higher or lower than their middle it lies (`FilmRelief`); as `point(_:apple:)` where the film does not know its height.
    public func point(_ place: GeoCoordinate, leg: Int, along: Double, relief: FilmRelief, apple: (x: Double, y: Double)?)
        -> (x: Double, y: Double)? {
        if let ground { return onGround(place, height: ground.height(leg: leg, along: along)) }
        guard share > 0, !sheets.isEmpty else { return point(place, apple: apple) }
        return into(apple, from: onPictures(place, leg: leg, along: along, relief: relief))
    }

    /// Where the pictures alone have it.
    func onPictures(_ place: GeoCoordinate, leg: Int, along: Double, relief: FilmRelief) -> (x: Double, y: Double)? {
        guard !sheets.isEmpty else { return onPictures(place) }
        return FilmGroundSheet.point(place, on: sheets) { relief.above(leg: leg, along: along, shot: $0.index) ?? 0 }
    }
}

/// Where the screen has a point `along` its way (0 to 1).
public struct FilmRoadMarker: Sendable {
    public var along: Double
    public var x: Double
    public var y: Double

    public init(along: Double, x: Double, y: Double) {
        self.along = along
        self.x = x
        self.y = y
    }
}

/// The line along a road as one frame shows it: on the pictures of the ground (`FilmGroundHold`), on Apple's map (`follow(_:)`), and
/// between the two as the pictures go into the map.
public struct FilmRoadPlace: Sendable {
    private let index: Int
    private let leg: FilmRoute.Leg
    private let relief: FilmRelief
    private let hold: FilmGroundHold?
    private let lens: FilmLens
    /// The camera Apple's map shows its ground with now, and the end of the road it looks at: heights count from there.
    private let camera: FilmCamera
    private let near: Double
    /// Metres a point of the screen shows.
    private let scale: Double
    private var markers: [FilmRoadMarker] = []

    /// `camera`: the film's own; `shown`: the one Apple's map is set to, which keeps its ground in the middle (`FilmAim`).
    public init(_ index: Int, of flight: TripFlight, relief: FilmRelief, hold: FilmGroundHold?, camera: FilmCamera, shown: FilmCamera) {
        self.index = index
        leg = flight.route.legs[index]
        self.relief = relief
        self.hold = hold
        lens = flight.lens.apple
        self.camera = shown
        near = GeoMath.distance(shown.center, leg.from) <= GeoMath.distance(shown.center, leg.to) ? 0 : 1
        scale = FilmRoute.Leg.scale(camera, lens: lens)
    }

    /// Whether Apple's map shows through, so the line needs to know where it has its ground (`follow(_:)`).
    public var needsMarkers: Bool { (hold?.share ?? 0) < 1 }

    /// Apple's map has these points of the way at these places of the screen now, in the order of the way: between two of them the
    /// line lies where the ground rises and falls from the one to the other.
    public mutating func follow(_ seen: [FilmRoadMarker]) {
        markers = seen.compactMap { marker in
            model(leg.point(along: marker.along), along: marker.along).map {
                FilmRoadMarker(along: marker.along, x: marker.x - $0.x, y: marker.y - $0.y)
            }
        }
    }

    /// Where the line shows `along` its way; nil behind the camera.
    public func point(_ along: Double) -> (x: Double, y: Double)? {
        let place = leg.shown(along: along, scale: scale), onMap = onMap(place, along: along)
        return hold?.point(place, leg: index, along: along, relief: relief, apple: onMap) ?? onMap
    }

    /// How far apart the pictures and Apple's map have the line there while both show (`FilmLineWatch`).
    public func apart(at along: Double) -> Double? {
        guard let hold, hold.share > 0, hold.share < 1 else { return nil }
        let place = leg.shown(along: along, scale: scale)
        return hold.apart(hold.onPictures(place, leg: index, along: along, relief: relief), apple: onMap(place, along: along))
    }

    /// Where Apple's map has it; nil while only the pictures show.
    private func onMap(_ place: GeoCoordinate, along: Double) -> (x: Double, y: Double)? {
        guard needsMarkers, let model = model(place, along: along) else { return nil }
        let off = apart(along)
        return (model.x + off.x, model.y + off.y)
    }

    /// Where Apple's map would have it if it stood right where it was set to.
    private func model(_ place: GeoCoordinate, along: Double) -> (x: Double, y: Double)? {
        lens.project(place, height: camera.aim + (relief.rise(leg: index, along: along, over: near) ?? 0), camera: camera)
    }

    /// How far off that it has the road there, between the markers around it.
    private func apart(_ along: Double) -> (x: Double, y: Double) {
        guard let first = markers.first, let last = markers.last else { return (0, 0) }
        guard along > first.along else { return (first.x, first.y) }
        guard along < last.along else { return (last.x, last.y) }
        var low = 0, high = markers.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if markers[middle].along <= along { low = middle } else { high = middle }
        }
        let a = markers[low], b = markers[high], much = b.along > a.along ? (along - a.along) / (b.along - a.along) : 0
        return (a.x + (b.x - a.x) * much, a.y + (b.y - a.y) * much)
    }
}

extension TripFlight {
    /// The end of a road at stop `index`, and at home without one: which leg it is, and which of its ends. Nil where no road ends.
    public func roadEnd(atStop index: Int?) -> (leg: Int, along: Double)? {
        guard let index else { return home != nil && route.legs.first?.road != nil ? (0, 0) : nil }
        let after = index + (home == nil ? 0 : 1)
        if route.legs.indices.contains(after - 1), route.legs[after - 1].road != nil { return (after - 1, 1) }
        return route.legs.indices.contains(after) && route.legs[after].road != nil ? (after, 0) : nil
    }
}
