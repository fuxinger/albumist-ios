import Foundation
import AlbumistCore

/// From the globe of „Deine Welt“ down to a street (E30-133, Fuchs 23.12.2026: „Mann muss viel weiter rein zoomen können“): nearer than
/// the earth's own picture is sharp, Apple's map comes over it, at the same place, as large and turned the same way, and from
/// `landed` on it is all there is. One camera leads both (`EarthMotion`), whichever way it goes, so nothing jumps where they meet.
extension EarthFrame {
    /// From here on Apple's map alone is seen.
    public var landed: Double { closest * 1.6 }
    /// A town and what lies round it, about 40 km from side to side: as near as a trip chosen on the map is shown.
    public var town: Double { radius(across: 40_000) }
    /// Nearer than this the places of a trip stand for themselves, farther one photo stands for the trip.
    public var places: Double { radius(across: MapPins.tripWidthMeters) }
    /// As near as a tap goes to bring photos apart that stand for several: two trips to one town, whose middles a tap would else have followed
    /// down into any side street between them (critique 24.12.2026, M2). The places of one trip are farther apart than that.
    public var apart: Double { radius(across: 20_000) }
    /// The nearest: a stretch of a street.
    public var street: Double { radius(across: 250) }

    /// The size of the earth at which the screen is so many metres wide on the ground.
    public func radius(across meters: Double) -> Double { width / meters * GeoMath.earthRadiusMeters }
    /// How many metres of ground the screen is wide then.
    public func meters(_ radius: Double) -> Double { width / radius * GeoMath.earthRadiusMeters }

    /// How much of Apple's map is seen over the earth, 0 to 1.
    public func landing(_ radius: Double) -> Double { EarthView.smooth(log(closest), log(landed), log(max(radius, 1))) }

    /// Between the globe and the map nothing rests: on the way down it goes on to the map, on the way up back to the globe; what
    /// had hardly begun goes back.
    public func settled(_ radius: Double, down: Bool) -> Double {
        guard radius > closest, radius < landed else { return radius }
        return down && radius > closest * 1.06 || radius > landed * 0.96 ? landed : closest
    }

    /// The veil that keeps the title readable: how strong it is at which height, from the top down. Over the globe it runs out already under
    /// the title. Apple's map blurs itself as far as the title's bar reaches, and is cut off there right across the screen (Mac proof
    /// 51496397766: with labels cut in half): over it the veil covers that edge and only then runs out.
    public static func veil(under title: Double, landing: Double) -> [(y: Double, strength: Double)] {
        let end = title + 34, bend = end * 0.62
        let globe = [(0, 0.94)] + (0...4).map { (bend + (end - bend) * Double($0) / 4, 0.88 * (1 - Double($0) / 4)) }
        let map = [(0, 0.98), (title + 2, 0.98), (title + 12, 0.8), (title + 24, 0.42), (title + 36, 0.13), (title + 48, 0)]
        // The edge comes with the map: covered by the time half of that is seen.
        let share = min(1, max(0, landing * 2))
        return zip(globe, map).map { ($0.0 + ($1.0 - $0.0) * share, $0.1 + ($1.1 - $0.1) * share) }
    }

    // MARK: The same camera

    /// Apple's map is seen from an eye this many points over the ground, whatever its size (`FilmLens.appleFieldOfView`, measured).
    var eyeHeight: Double { height / 2 / tan(FilmLens.appleFieldOfView / 2 * .pi / 180) }

    /// On its way to the map the globe rolls out as flat as that is: towards the edge of the screen the ground would lie elsewhere, and the
    /// two pictures would not cover each other. Far up, on Svalbard, a flat map as large as the screen would reach round to the back of the
    /// earth: there the globe stays round until it is near enough.
    func flat(_ radius: Double, at middle: GeoCoordinate) -> Double {
        guard radius > near else { return 0 }
        let up = min(85, abs(middle.latitude)) * .pi / 180, wide = radius * cos(up)
        // The corner of the flat map that lies farthest round, towards the equator: how far in front the globe has it.
        let corner = tanh(atanh(sin(up)) - max(middleY, height - middleY) / wide)
        let front = sin(up) * corner + cos(up) * (1 - corner * corner).squareRoot() * cos(min(.pi, width / 2 / wide))
        return EarthView.smooth(near, closest, radius) * EarthView.smooth(0, 0.45, front)
    }

    /// The camera of Apple's map that shows what the globe shows at `aim`: the map is as large as the screen, and its free part the
    /// globe's (`top` to `bottom`), in whose middle it shows the place it looks at.
    public func mapCamera(_ aim: Aim) -> FilmCamera {
        let slant = atan((height / 2 - middleY) / eyeHeight), ground = GeoMath.earthRadiusMeters * Self.flattening(at: aim.middle.latitude)
        return FilmCamera(center: aim.middle, distance: ground * eyeHeight / max(aim.radius, 1) / cos(slant), pitch: 0, heading: aim.heading)
    }

    /// Apple's map counts its distance on the real earth, which is a little flatter at the poles: without this it was 0.6 % too small in
    /// Bangkok and 0.14 % too large in Reykjavik (Mac proof 51449028313), three points at the edge of the screen.
    static func flattening(at latitude: Double) -> Double {
        let squared = 0.006_694_38, up = sin(latitude * .pi / 180)
        return (1 - squared) / pow(1 - squared * up * up, 1.5)
    }

    // MARK: Which way is up

    /// So far away Apple's map always has north up (`FilmLens.headingLimit`, measured): from here on it can be turned.
    var turns: Double { GeoMath.earthRadiusMeters * eyeHeight / FilmLens.headingLimit }

    /// How much of a turn is left at `radius`: the globe is upright before the map comes over it, and the map turns only near.
    func turning(_ radius: Double) -> Double {
        radius < turns ? 1 - EarthView.smooth(log(near), log(closest * 0.98), log(max(radius, 1)))
            : EarthView.smooth(log(turns * 1.02), log(turns * 1.7), log(radius))
    }
}
