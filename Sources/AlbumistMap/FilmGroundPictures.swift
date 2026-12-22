import Foundation
import AlbumistCore

/// A picture of the ground taken before the film flies there, with the film's own camera a little farther away (the same
/// tilt and direction, so mountains stand as in the flight), and when the film needs it.
///
/// Why (Fuchs 22.12.2026: „immer noch Zuviel graue. Wie lässt sich das endlich optimieren?“): while the camera zooms,
/// Apple's map throws away the tiles of one zoom level before the next ones are there and shows bare grey for a frame or
/// more, even with everything loaded before (recording 50943558792: nine times, every time in a flight). The film's
/// flights therefore show these pictures over Apple's map, under its photos and lines.
public struct FilmGroundShot: Hashable, Sendable {
    public var camera: FilmCamera
    /// The picture's area in points: as wide as the screen, as high or up to twice as high (along the way of a level
    /// flight).
    public var lens: FilmLens
    /// The film's seconds from when to when it is the ground of the flight, and from when it fades in over the one before.
    public var from: Double
    public var until: Double
    public var fadesFrom: Double

    public init(camera: FilmCamera, lens: FilmLens, from: Double, until: Double, fadesFrom: Double? = nil) {
        self.camera = camera
        self.lens = lens
        self.from = from
        self.until = until
        self.fadesFrom = fadesFrom ?? from
    }
}

/// Where a `FilmGroundShot` lies on the screen for the film's camera: from a point of the picture (from its top left corner)
/// to the screen, `x' = (a x + b y + c) / (g x + h y + 1)`, `y' = (d x + e y + f) / (g x + h y + 1)`.
public struct FilmGroundPlace: Hashable, Sendable {
    public var a, b, c, d, e, f, g, h: Double
    /// How much larger than taken the picture shows in the middle of the screen.
    public var scale: Double

    /// The strip at the picture's foot that is never shown: Apple draws its logo and legal link there.
    public static let foot = 44.0

    /// `shot`'s place for `camera`; nil unless the picture covers the whole screen.
    public init?(shot: FilmCamera, taken: FilmLens, camera: FilmCamera, lens: FilmLens) {
        let corners = [(0.0, 0.0), (lens.width, 0.0), (lens.width, lens.height), (0.0, lens.height)]
        var at: [(x: Double, y: Double)] = []
        for corner in corners {
            guard let spot = Self.spot(of: corner, on: shot, taken: taken, camera: camera, lens: lens),
                  spot.x >= 0, spot.x <= taken.width, spot.y >= 0, spot.y <= taken.height - Self.foot else { return nil }
            at.append(spot)
        }
        // From the screen (its four corners) to the picture, then the other way round.
        let dx1 = at[1].x - at[2].x, dx2 = at[3].x - at[2].x, sx = at[0].x - at[1].x + at[2].x - at[3].x
        let dy1 = at[1].y - at[2].y, dy2 = at[3].y - at[2].y, sy = at[0].y - at[1].y + at[2].y - at[3].y
        let under = dx1 * dy2 - dx2 * dy1
        guard abs(under) > 1e-9 else { return nil }
        let gu = (sx * dy2 - dx2 * sy) / under, hv = (dx1 * sy - sx * dy1) / under
        let m = [(at[1].x - at[0].x + gu * at[1].x) / lens.width, (at[3].x - at[0].x + hv * at[3].x) / lens.height, at[0].x,
                 (at[1].y - at[0].y + gu * at[1].y) / lens.width, (at[3].y - at[0].y + hv * at[3].y) / lens.height, at[0].y,
                 gu / lens.width, hv / lens.height, 1]
        let one = m[0] * m[4] - m[1] * m[3]
        guard abs(one) > 1e-12 else { return nil }
        a = (m[4] - m[5] * m[7]) / one
        b = (m[2] * m[7] - m[1]) / one
        c = (m[1] * m[5] - m[2] * m[4]) / one
        d = (m[5] * m[6] - m[3]) / one
        e = (m[0] - m[2] * m[6]) / one
        f = (m[2] * m[3] - m[0] * m[5]) / one
        g = (m[3] * m[7] - m[4] * m[6]) / one
        h = (m[1] * m[6] - m[0] * m[7]) / one
        scale = 1
        let middle = (x: lens.width / 2, y: lens.height / 2)
        guard let one = Self.spot(of: middle, on: shot, taken: taken, camera: camera, lens: lens),
              let beside = Self.spot(of: (middle.x + 1, middle.y), on: shot, taken: taken, camera: camera, lens: lens) else { return nil }
        scale = 1 / max(hypot(beside.x - one.x, beside.y - one.y), 1e-9)
    }

    /// Where in `shot`'s picture the ground at the screen's `point` lies.
    private static func spot(of point: (Double, Double), on shot: FilmCamera, taken: FilmLens,
                             camera: FilmCamera, lens: FilmLens) -> (x: Double, y: Double)? {
        guard let ground = lens.ground(x: point.0, y: point.1, camera: camera) else { return nil }
        return taken.project(ground, height: camera.aim, camera: shot)
    }

    /// The same for a picture Apple took `zoom` times larger around its middle than the film's lens says, and that much
    /// beside it (`FilmSnapshotGround` measures both on the picture itself).
    public func adjusted(zoom: Double, beside: (x: Double, y: Double), taken: FilmLens) -> Self {
        guard zoom > 0 else { return self }
        let one = 1 / zoom
        let x = taken.width / 2 - (taken.width / 2 + beside.x) * one, y = taken.height / 2 - (taken.height / 2 + beside.y) * one
        let depth = g * x + h * y + 1
        guard depth > 0 else { return self }
        var place = self
        place.c = (a * x + b * y + c) / depth
        place.f = (d * x + e * y + f) / depth
        place.a = a * one / depth
        place.b = b * one / depth
        place.d = d * one / depth
        place.e = e * one / depth
        place.g = g * one / depth
        place.h = h * one / depth
        place.scale = scale * one
        return place
    }

    public func callAsFunction(x: Double, y: Double) -> (x: Double, y: Double) {
        let depth = g * x + h * y + 1
        return ((a * x + b * y + c) / depth, (d * x + e * y + f) / depth)
    }
}

extension FilmLens {
    /// The ground at the screen's point, at the height the camera looks at; nil in the sky.
    public func ground(x: Double, y: Double, camera: FilmCamera) -> GeoCoordinate? {
        let frame = CameraFrame(camera), focal = height / Self.extentPerDistance
        let ray = (frame.forward + frame.right * ((x - width / 2) / focal) + frame.up * ((height / 2 - y) / focal)).normalized
        let radius = GeoMath.earthRadiusMeters + camera.aim, along = frame.eye.dot(ray)
        // The square root's two parts as a product: from low above the ground their squares are nearly alike.
        let far = (frame.eye - ray * along).length
        guard along < 0, far < radius else { return nil }
        let p = frame.eye + ray * (-along - ((radius - far) * (radius + far)).squareRoot())
        return GeoCoordinate(latitude: asin(min(max(p.z / p.length, -1), 1)) * 180 / .pi, longitude: atan2(p.y, p.x) * 180 / .pi)
    }
}

extension TripFlight {
    /// The pictures cover flights only from this far up: nearer, houses stand up in Apple's map and a flat picture of them
    /// would lean the wrong way.
    static let groundFrom = 1_500.0
    /// How much larger than taken a picture may show: little while the camera glides, more the faster it zooms.
    static let groundScale = 1.5
    static let groundScalePerZoom = 0.9
    static let groundLargestScale = 5.0
    static let groundStep = 1.0 / 20
    static let groundMargin = 1.03
    /// The picture stays the ground this long after a flight: Apple's map draws the landing meanwhile (`FilmGroundCover`).
    static let groundStays = 0.8
    private static let groundShortest = 10

    /// The pictures of the ground for all of the film's flights, in the order the film needs them: each covers the screen as
    /// long as it can, then the next one does.
    public func groundShots() -> [FilmGroundShot] {
        guard edition == .journey, !calm else { return [] }
        var shots: [FilmGroundShot] = []
        let moments = groundMoments()
        var index = 0
        while index < moments.count {
            guard let now = moments[index], let best = bestShot(from: index, of: moments) else { index += 1; continue }
            let earlier = max(now.time - FilmGroundCover.fade, 0)
            let fits = groundPlace(best.camera, taken: best.lens, at: camera(at: earlier)) != nil
            let follows = shots.last.map { now.time - $0.until < Self.groundStep } ?? false
            // The next one takes over at the last moment this one covers: no gap in between.
            let next = max(best.last, index + 1)
            shots.append(FilmGroundShot(camera: best.camera, lens: best.lens, from: now.time, until: Double(next) * Self.groundStep,
                                        fadesFrom: follows && fits ? earlier : now.time))
            index = best.last + 1 < moments.count && moments[best.last + 1] != nil ? next : best.last + 1
        }
        return shots
    }

    private struct GroundMoment {
        var time: Double
        var camera: FilmCamera
        var scale: Double
    }

    private struct GroundPick {
        var camera: FilmCamera
        var lens: FilmLens
        /// The last moment it covers.
        var last: Int
    }

    /// The film's cameras in its flights, every `groundStep`, and `groundStays` after each; nil in between.
    private func groundMoments() -> [GroundMoment?] {
        let speeds = (0...Int(duration / Self.groundStep)).map { groundSpeed(at: Double($0) * Self.groundStep) }
        let stays = Int(Self.groundStays / Self.groundStep)
        // A short turn at a stop is no flight.
        var flies = speeds.map { $0 != nil }, start = 0
        while start < flies.count {
            var end = start
            while end < flies.count, flies[end] == flies[start] { end += 1 }
            if flies[start], end - start < Self.groundShortest { for index in start..<end { flies[index] = false } }
            start = end
        }
        return speeds.indices.map { index in
            let time = Double(index) * Self.groundStep
            guard flies[max(index - stays, 0)...index].contains(true), canShowGround(at: time) else { return nil }
            return GroundMoment(time: time, camera: camera(at: time),
                                scale: min(Self.groundScale + Self.groundScalePerZoom * (speeds[index] ?? 0), Self.groundLargestScale))
        }
    }

    /// The picture that covers the screen longest from the moment `index` on, for the work it takes.
    private func bestShot(from index: Int, of moments: [GroundMoment?]) -> GroundPick? {
        var best: GroundPick?, most = 0.0
        for ahead in stride(from: 0, through: 120, by: 5) {
            guard index + ahead < moments.count, let then = moments[index + ahead] else { break }
            for (wide, tall) in [(1.0, 1.0), (1.0, 2.0), (1.7, 1.7)] {
                let taken = FilmLens(width: lens.width * wide, height: lens.height * tall)
                for wider in [1.12, 1.25, 1.4, 1.6, 1.85, 2.2, 2.7, 3.3, 4.0] {
                    let camera = Self.groundCamera(then.camera, wider: wider * tall)
                    var last = index - 1
                    while last + 1 < moments.count, let next = moments[last + 1],
                          let place = groundPlace(camera, taken: taken, at: next.camera), place.scale <= next.scale { last += 1 }
                    let worth = Double(last - index) / pow(wide * tall, 0.6)
                    if worth > most { best = GroundPick(camera: camera, lens: taken, last: last); most = worth }
                }
            }
        }
        return best
    }

    /// Where the picture lies, with a little more than the screen covered: the film turns its camera at a stop by a few
    /// points (`FilmAim`), and a corner must not come bare.
    private func groundPlace(_ shot: FilmCamera, taken: FilmLens, at camera: FilmCamera) -> FilmGroundPlace? {
        var wider = camera
        wider.distance *= Self.groundMargin
        guard FilmGroundPlace(shot: shot, taken: taken, camera: wider, lens: lens) != nil else { return nil }
        return FilmGroundPlace(shot: shot, taken: taken, camera: camera, lens: lens)
    }

    /// The film's camera `wider` times farther away, tilted no more than Apple's map tilts there.
    private static func groundCamera(_ camera: FilmCamera, wider: Double) -> FilmCamera {
        var camera = camera
        camera.distance *= wider
        camera.pitch = min(camera.pitch, max(FilmLens.maximumPitch(at: camera.distance) - 1, 0))
        return camera
    }

    /// How fast the camera zooms at `time`, in halvings or doublings per second, while it flies over a map that shows, high
    /// enough for pictures of the ground (`groundFrom`); nil else.
    func groundSpeed(at time: Double) -> Double? {
        guard canShowGround(at: time) else { return nil }
        let step = 0.05, now = camera(at: time)
        let before = camera(at: time - step), after = camera(at: time + step)
        let zoom = abs(log2(after.distance / before.distance)) / (2 * step)
        let along = GeoMath.distance(before.center, after.center) / (now.distance * FilmLens.extentPerDistance) / (2 * step)
        return zoom > 0.15 || along > 0.05 ? zoom : nil
    }

    private func canShowGround(at time: Double) -> Bool {
        (Self.groundFrom...FilmLens.headingLimit).contains(camera(at: time).distance) && frame(at: time).mapShows
    }
}
