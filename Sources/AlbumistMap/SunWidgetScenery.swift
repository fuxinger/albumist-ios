import AlbumistSunWidget
import Foundation

/// A photo made into a day of the sun widget (A254, E30-203): the part that shows, then its ten pictures one after the other.
public struct SunWidgetScenery: Sendable {
    public let size: SunWidgetSize
    public let spot: SunWidgetSpot
    private let sky: SunWidgetSky

    /// How long the longer side of the photo's small picture is.
    public static let smallSide = 384

    /// Nil where the photo has no room for the sun.
    public init?(small: FilmPixels, size: SunWidgetSize) {
        guard let sky = SunWidgetSky(small), let spot = SunWidgetSpot(sky: sky, size: size) else { return nil }
        (self.size, self.spot, self.sky) = (size, spot, sky)
    }

    /// Works out every picture and hands each on before the next begins, so that never two lie in the memory.
    /// - Parameters:
    ///   - part: the photo's part that shows (`spot`), as large as the pictures are to be.
    ///   - moon: the whole moon as light (`SunWidgetMoon.face`).
    ///   - night: the time the moon's phase is meant for.
    ///   - each: gets a picture's number, its layers and, by night, where on the moon the date is written dark: as large as the moon's layer.
    /// - Returns: where the sun and its layers lie in each, nil where `part` does not fit or `each` wants no more.
    public func pictures(part: FilmPixels, moon: SunWidgetMoonMap, night: Date,
                         each: (_ number: Int, _ picture: SunWidgetPicture, _ ink: SunWidgetPicture.Layer?) throws -> Bool
    ) rethrows -> [SunWidgetPlan.Picture]? {
        let land = sky.matte(part, spot: spot), sunk = spot.sunk(behind: land), age = SunWidgetMoon.age(on: night)
        let across = Int((size.radius * 2 * Double(part.width) / size.points.width).rounded())
        let face = SunWidgetMoon.face(map: moon.plane, age: age, points: across), ink = SunWidgetMoon.ink(age: age, points: across)
        let day = SunWidgetDay.pictures.map { picture in
            SunWidgetPicture.Moment(picture.from, to: picture.to, share: picture.share, at: spot.place(at: picture.way), others: [sunk])
        }
        var out: [SunWidgetPlan.Picture] = []
        // The sunk sun's land covers all the land of the pictures before a tap: those stay below it, and none may look out.
        let evenings = [SunWidgetLight.Look.dusk, .night].map { look in
            SunWidgetPicture.Moment(look, at: sunk, others: day.filter { ($0.from == .night) == (look == .night) }.map(\.place))
        }
        for (number, moment) in (day + evenings).enumerated() {
            let isNight = moment.from == .night
            guard let picture = SunWidgetPicture(photo: part, land: land, size: size, moment: moment, moon: isNight ? face : nil),
                  try each(number, picture, isNight ? inked(picture.sun, ink, at: moment.place, part.width) : nil) else { return nil }
            func box(_ layer: SunWidgetPicture.Layer) -> SunWidgetPlan.Box {
                let wide = Double(part.width), high = Double(part.height)
                return .init(x: Double(layer.x) / wide, y: Double(layer.y) / high, width: Double(layer.width) / wide, height: Double(layer.height) / high)
            }
            out.append(.init(x: moment.place.x / size.points.width, y: moment.place.y / size.points.height, sun: box(picture.sun), front: box(picture.front),
                             isNight: isNight))
        }
        return out
    }

    private func inked(_ moon: SunWidgetPicture.Layer, _ ink: FilmPlane, at place: SunWidgetSpot.Place, _ columns: Int) -> SunWidgetPicture.Layer {
        let scale = Double(columns) / size.points.width, left = (place.x - size.radius) * scale, top = (place.y - size.radius) * scale
        var bytes = [UInt8](repeating: 0, count: moon.width * moon.height * 4)
        for v in 0..<moon.height {
            for u in 0..<moon.width {
                let dark = UInt8(ink.value(Float(Double(moon.x + u) - left), Float(Double(moon.y + v) - top)) * 255 + 0.5), at = (v * moon.width + u) * 4
                for channel in 0..<4 { bytes[at + channel] = dark }
            }
        }
        return SunWidgetPicture.Layer(x: moon.x, y: moon.y, width: moon.width, height: moon.height, bytes: bytes)
    }
}

/// The whole moon as a picture: longitude across from -180 to 180 degrees, latitude down from the north pole.
public struct SunWidgetMoonMap: Sendable {
    let plane: FilmPlane

    public init(_ picture: FilmPixels) {
        plane = FilmPlane(width: picture.width, height: picture.height,
                          values: (0..<(picture.width * picture.height)).map { SunWidgetLight.linear(Float(picture.bytes[$0 * 4]) / 255) })
    }
}
