import AlbumistSunWidget
import Foundation

/// The sun widget's picture at one time of day (A254, E30-203), in three layers so that the widget can let the sun sink behind the land:
/// the photo in that light, the sun or the moon, and what stands before it. Worked out on the iPhone from the photo's points alone, the
/// photo itself is only read. Date and words are none of its business: the widget writes them itself, so that no old picture ever shows a
/// wrong day.
///
/// Everything wide and soft (glow, haze, rays, glare) is worked out in a small picture, a point per four of the large one.
public struct SunWidgetPicture: Sendable {
    /// A layer's points, each color times its opacity, and its place in the picture.
    public struct Layer: Sendable {
        public let x: Int, y: Int, width: Int, height: Int
        public let bytes: [UInt8]
    }

    public let back: Layer
    public let sun: Layer
    public let front: Layer

    /// The time of day as a mix of two looks, and where the sun stands (points of the widget).
    public struct Moment: Hashable, Sendable {
        public var from: SunWidgetLight.Look
        public var to: SunWidgetLight.Look
        public var share: Double
        public var place: SunWidgetSpot.Place
        /// Where the sun comes from or goes to with a tap: the front layer covers its way.
        public var other: SunWidgetSpot.Place?

        public init(_ from: SunWidgetLight.Look, to: SunWidgetLight.Look? = nil, share: Double = 0, at place: SunWidgetSpot.Place,
                    other: SunWidgetSpot.Place? = nil) {
            (self.from, self.to, self.share, self.place, self.other) = (from, to ?? from, share, place, other)
        }
    }

    /// `photo`: the part of the photo the widget shows, as large as the picture is to be. `land`: how much of each of its points stands
    /// before the sky (`SunWidgetSky.matte`). `moon`: the moon's face for the night (`SunWidgetMoon`), as wide and high as the sun.
    init?(photo: FilmPixels, land: FilmPlane, size: SunWidgetSpot.Size, moment: Moment, moon: FilmPlane? = nil) {
        guard land.width == photo.width, land.height == photo.height else { return nil }
        let painter = SunWidgetPainter(photo: photo, land: land, size: size, moment: moment, moon: moon)
        (back, sun, front) = painter.layers()
    }
}

/// The work behind `SunWidgetPicture`.
private struct SunWidgetPainter {
    typealias Light = SIMD3<Float>

    let photo: FilmPixels
    let land: FilmPlane
    let moment: SunWidgetPicture.Moment
    let moon: FilmPlane?
    let light: SunWidgetLight
    /// Points of the picture per point of the widget, and points of the widget per point of the small picture.
    let scale: Float, coarse: Float
    let columns: Int, rows: Int
    let radius: Float, x: Float, y: Float, high: Float, shade: Float
    /// The photo's bytes as light.
    static let table: [Float] = (0..<256).map { SunWidgetLight.linear(Float($0) / 255) }

    init(photo: FilmPixels, land: FilmPlane, size: SunWidgetSpot.Size, moment: SunWidgetPicture.Moment, moon: FilmPlane?) {
        (self.photo, self.land, self.moment, self.moon) = (photo, land, moment, moon)
        light = SunWidgetLight.look(moment.from).mixed(with: .look(moment.to), Float(moment.share))
        scale = Float(photo.width) / Float(size.points.width)
        columns = Int((size.points.width * 0.75).rounded())
        rows = Int((size.points.height * 0.75).rounded())
        coarse = Float(size.points.width) / Float(columns)
        (radius, x, y, high) = (Float(size.radius), Float(moment.place.x), Float(moment.place.y), Float(size.points.height))
        shade = Float(size.shade)
    }

    // MARK: The small picture

    /// All the wide and soft light, in the small picture.
    struct Soft {
        var grade: SunWidgetGrade
        /// How bright the sky around each point is, how much cloud lies there, how much of the sun the clouds before it take.
        var near: FilmPlane, cloud: FilmPlane, cover: FilmPlane, veil: FilmPlane
        /// Light running through the haze, and the glare over everything, a plane per color.
        var rays: FilmPlane, glare: [FilmPlane]
        /// The moon's own light in the sky; empty by day.
        var halo: FilmPlane?
        /// The upper edge of the land in each column, in points.
        var ridge: [Float]
    }

    private func small() -> [Light] {
        let planes = (0..<3).map { channel -> [Float] in
            let own = (0..<(photo.width * photo.height)).map { Self.table[Int(photo.bytes[$0 * 4 + channel])] }
            return FilmPlane(width: photo.width, height: photo.height, values: own).scaled(to: columns, rows).values
        }
        return planes[0].indices.map { Light(planes[0][$0], planes[1][$0], planes[2][$0]) }
    }

    private func place(_ index: Int) -> (x: Float, y: Float, distance: Float) {
        let u = (Float(index % columns) + 0.5) * coarse, v = (Float(index / columns) + 0.5) * coarse
        return (u, v, hypot(u - x, v - y))
    }

    private func plane(_ values: [Float]) -> FilmPlane { FilmPlane(width: columns, height: rows, values: values) }
    /// Points of the widget as points of the small picture.
    private func soft(_ points: Double) -> Double { points / Double(coarse) }

    func soft() -> Soft {
        let colors = small(), before = land.scaled(to: columns, rows), open = before.values.map { $0 < 0.3 ? Float(1) : 0 }
        let bright = colors.map(SunWidgetLight.shade), grade = grade(colors, bright: bright, land: before.values)
        let around = plane(open).softened(soft(20)).values
        var near = plane(zip(bright, open).map { $0 * $1 }).softened(soft(20))
        for index in near.values.indices { near.values[index] /= around[index] + 0.001 }
        // The photo in this light, before any sun.
        var graded = [(sky: Light, land: Light)](), mixed = [Float]()
        graded.reserveCapacity(colors.count)
        for index in colors.indices {
            let at = place(index), both = self.graded(colors[index], grade: grade, near: near.values[index], distance: at.distance, y: at.y)
            graded.append(both)
            mixed.append(SunWidgetLight.shade(both.sky * (1 - before.values[index]) + both.land * before.values[index]))
        }
        let fine = plane(mixed).softened(soft(1.2)).values, wide = plane(mixed).softened(soft(30)).values, middle = plane(mixed).softened(soft(14)).values
        let cloud = plane(fine.indices.map { min(max(1.02 - fine[$0] / max(wide[$0], 0.001), 0), 0.5) * 2 })
        let veil = veils(), cover = banks(fine: fine, middle: middle), halo = halo()
        let rays = rays(before), ridge = ridge(before)
        var full = [Light]()
        full.reserveCapacity(colors.count)
        for index in colors.indices {
            let at = place(index), spot = Spot(x: at.x, y: at.y, distance: at.distance, cloud: cloud.values[index], cover: cover.values[index],
                                               veil: veil.values[index], rays: rays.values[index], halo: halo?.values[index], ridge: ridge[index % columns])
            let sky = self.sky(graded[index].sky, spot), disc = self.disc(spot, over: sky), part = share(spot.distance - radius, coarse: true)
            var behind = sky * (1 - part) + disc * part
            behind = behind * (1 - spot.cover * part) + self.bank(sky) * (spot.cover * part)
            full.append(simdMin(behind * (1 - before.values[index]) + self.haze(graded[index].land, spot) * before.values[index], 6))
        }
        let tint = Light(1.06, 0.95, 0.80) * light.glare
        let glare = (0..<3).map { channel -> FilmPlane in
            let own = plane(full.map { $0[channel] })
            let parts = zip([2.2, 7, 24, 60], [Float(0.050), 0.040, 0.034, 0.020]).map { (own.softened(soft($0)).values, $1) }
            return plane(own.values.indices.map { index in parts.reduce(Float(0)) { $0 + $1.0[index] * $1.1 } * tint[channel] })
        }
        return Soft(grade: grade, near: near, cloud: cloud, cover: cover, veil: veil, rays: rays, glare: glare, halo: halo, ridge: ridge)
    }

    private func grade(_ colors: [Light], bright: [Float], land: [Float]) -> SunWidgetGrade {
        func middle(_ values: [Float], _ share: Double = 0.5) -> Float {
            let sorted = values.sorted()
            return sorted.isEmpty ? 0.2 : sorted[min(Int(Double(sorted.count) * share), sorted.count - 1)]
        }
        let open = colors.indices.filter { land[$0] < 0.3 }, close = open.filter { place($0).distance < 2.2 * radius }, sky = close.isEmpty ? open : close
        let front = colors.indices.filter { land[$0] > 0.7 }.map { bright[$0] }
        let red = middle(sky.map { colors[$0].x }), green = middle(sky.map { colors[$0].y }), blue = middle(sky.map { colors[$0].z })
        return SunWidgetGrade(sky: middle(sky.map { bright[$0] }), land: middle(front), highlights: middle(front, 0.95),
                              blue: (blue - red) / max((red + green + blue) / 3, 0.001), sunX: x, sunY: y, radius: radius, height: high)
    }

    private func graded(_ color: Light, grade: SunWidgetGrade, near: Float, distance: Float, y: Float) -> (sky: Light, land: Light) {
        let from = grade.graded(color, look: moment.from, near: near, distance: distance, y: y)
        guard moment.share > 0, moment.to != moment.from else { return from }
        let to = grade.graded(color, look: moment.to, near: near, distance: distance, y: y), share = Float(moment.share)
        return (from.sky * (1 - share) + to.sky * share, from.land * (1 - share) + to.land * share)
    }

    /// Long thin veils of cloud before the sun, longer and thicker near the horizon. They go with the sun, so that they lie well on every one.
    private func veils() -> FilmPlane {
        guard light.veil > 0 else { return plane(Array(repeating: 0, count: columns * rows)) }
        let veil = SunWidgetNoise.veil, grid = Float(veil.width) / (2.4 * radius)
        return plane((0..<(columns * rows)).map { index in
            let at = place(index), u = (at.x - x) * grid + Float(veil.width) / 2, v = (at.y - y) * grid + Float(veil.height) / 2
            return u < 0 || v < 0 || u > Float(veil.width) || v > Float(veil.height) ? 0 : veil.value(u - 0.5, v - 0.5)
        })
    }

    /// A bank of cloud before the sun's lower half at noon, drawn after the photo's own clouds.
    private func banks(fine: [Float], middle: [Float]) -> FilmPlane {
        guard light.bank > 0 else { return plane(Array(repeating: 0, count: columns * rows)) }
        let noise = SunWidgetNoise.plane(columns, rows, across: soft(15), down: soft(7), seed: 12).values
        return plane(fine.indices.map { index in
            let clouds = min(max((fine[index] / max(middle[index], 0.001) - 1) * 5 + 0.5, 0), 1), deep = self.deep(place(index).y)
            let rough = min(max(noise[index] * 0.20 + 0.5, 0), 1)
            return min(pow(min(max((deep - 0.42 + 0.34 * (rough - 0.5)) / 0.50, 0), 1), 0.9) * light.bank * (0.60 + 0.55 * clouds), 0.88)
        })
    }

    private func halo() -> FilmPlane? {
        guard let moon else { return nil }
        let across = 2 * radius / coarse, left = x / coarse - across / 2, top = y / coarse - across / 2
        var face = plane(Array(repeating: 0, count: columns * rows))
        for v in 0..<rows {
            for u in 0..<columns {
                let a = (Float(u) + 0.5 - left) / across, b = (Float(v) + 0.5 - top) / across
                guard a > 0, b > 0, a < 1, b < 1, hypot(a - 0.5, b - 0.5) < 0.5 else { continue }
                face.values[v * columns + u] = min(moon.value(a * Float(moon.width) - 0.5, b * Float(moon.height) - 0.5) * light.power, 1)
            }
        }
        // As wide as in the draft, which was worked out at three points per point.
        let close = face.softened(soft(9)).values, far = face.softened(soft(26)).values
        return plane(zip(close, far).map { $0 + 0.6 * $1 })
    }

    /// Light that runs away from the sun through the haze: the open sky, drawn again and again a little larger around the sun.
    private func rays(_ before: FilmPlane) -> FilmPlane {
        var out = plane(before.values.indices.map { (1 - before.values[$0]) * exp(-max(place($0).distance - radius, 0) / (0.9 * radius)) })
        guard light.haze > 0.1 else { return out }
        let cx = x / coarse - 0.5, cy = y / coarse - 0.5
        for step in 0..<5 {
            let zoom = 1 + 0.035 * Float(1 << step), last = out
            for index in out.values.indices {
                let u = cx + (Float(index % columns) - cx) / zoom, v = cy + (Float(index / columns) - cy) / zoom
                out.values[index] = 0.5 * (last.values[index] + last.value(u, v) * 0.949)
            }
        }
        return out.softened(1.2)
    }

    private func ridge(_ before: FilmPlane) -> [Float] {
        let edge = (0..<columns).map { u in Float((0..<rows).first { before.values[$0 * columns + u] > 0.5 } ?? rows) * coarse }
        return FilmPlane(width: columns, height: 1, values: edge).softened(soft(3)).values
    }

    // MARK: One point

    /// What is known of one point besides the photo.
    struct Spot {
        var x: Float, y: Float, distance: Float
        var cloud: Float, cover: Float, veil: Float, rays: Float, halo: Float?, ridge: Float
    }

    /// How far down in the sun a height lies: 0 its upper edge, 1 its lower.
    private func deep(_ height: Float) -> Float { min(max((height - (y - radius)) / (2 * radius), 0), 1) }

    /// The share of a point inside an edge `outside` points away.
    private func share(_ outside: Float, coarse small: Bool = false) -> Float { min(max(0.5 - outside * (small ? 1 / coarse : scale * light.edge), 0), 1) }

    /// The sky near the sun: its own clouds are lit, not covered.
    private func sky(_ color: Light, _ spot: Spot) -> Light {
        let away = max(spot.distance - radius, 0), glow = light.glow / max(light.glow.max(), 0.001)
        let lit = spot.halo ?? 1.05 * exp(-away / (0.16 * radius)) + 0.95 * exp(-away / (0.55 * radius)) + 0.55 * exp(-away / (1.9 * radius))
        let share = lit * light.shine
        return color * (Light(repeating: 1) + (Light(repeating: 0.45) + glow * 0.55) * (share * 1.15)) + glow * (share * 0.10 * (1 - 0.5 * spot.cloud))
    }

    /// The sun itself: darker towards its edge, warmer below, veiled by clouds. By night the moon's face.
    private func disc(_ spot: Spot, over sky: Light) -> Light {
        if let moon {
            let u = (spot.x - x) / (2 * radius) + 0.5, v = (spot.y - y) / (2 * radius) + 0.5
            return light.above * (moon.value(u * Float(moon.width) - 0.5, v * Float(moon.height) - 0.5) * light.power) + sky
        }
        let deep = deep(spot.y), t = pow(deep, 1.15), inside = min(spot.distance / radius, 1), rim = 1 - (1 - inside * inside).squareRoot()
        let veil = spot.veil * (0.10 + 0.90 * pow(deep, 1.5)), dim = (spot.cloud * 0.9 + veil * 0.40) * light.veil
        let through = Light(exp(-0.55 * dim), exp(-1.05 * dim), exp(-1.9 * dim))
        return (light.above * (1 - t) + light.below * t) * light.power * (Light(repeating: 1) - Light(0.22, 0.34, 0.52) * rim) * through + sky * 0.12
    }

    /// The cloud before the sun.
    private func bank(_ sky: Light) -> Light { simdMax(sky * 0.92, Light(0.52, 0.515, 0.504)) }

    /// The land: dark against the light, haze glows over its far edge, rays run through it.
    private func haze(_ color: Light, _ spot: Spot) -> Light {
        let away = max(spot.distance - radius, 0), far = exp(-max(spot.y - spot.ridge, 0) / light.hazeDepth), glow = light.glow / max(light.glow.max(), 0.001)
        let mist = far * exp(-away / (0.75 * radius)) * 0.50 + far * exp(-away / (2.6 * radius)) * 0.10 + spot.rays * 0.30 * (0.35 + 0.65 * far)
        return color * (1 + 0.55 * exp(-away / (1.6 * radius)) * light.shine) + glow * Light(1, 0.80, 0.62) * (mist * light.haze)
    }

    // MARK: The large picture

    func layers() -> (SunWidgetPicture.Layer, SunWidgetPicture.Layer, SunWidgetPicture.Layer) {
        let soft = soft(), width = photo.width, height = photo.height, disc = box(x, y)
        let other = moment.other.map { box(Float($0.x), Float($0.y)) } ?? disc
        let way = (left: min(disc.left, other.left), top: min(disc.top, other.top), right: max(disc.right, other.right), bottom: max(disc.bottom, other.bottom))
        let across = disc.right - disc.left, wide = way.right - way.left
        var back = [UInt8](repeating: 255, count: width * height * 4)
        var sun = [UInt8](repeating: 0, count: across * (disc.bottom - disc.top) * 4), front = [UInt8](repeating: 0, count: wide * (way.bottom - way.top) * 4)
        let wobble = SunWidgetNoise.line(height, seed: 5), grain = SunWidgetNoise.grain, tone = SunWidgetTone.shared
        var line = SoftLine(columns: width)
        for v in 0..<height {
            let down = (Float(v) + 0.5) / scale
            line.read(soft, y: down / coarse - 0.5, scale: 1 / (scale * coarse))
            let foot = footShade(down)
            for u in 0..<width {
                let at = v * width + u, side = (Float(u) + 0.5) / scale, share = land.values[at], distance = hypot(side - x, down - y)
                let color = Light(Self.table[Int(photo.bytes[at * 4])], Self.table[Int(photo.bytes[at * 4 + 1])], Self.table[Int(photo.bytes[at * 4 + 2])])
                let both = graded(color, grade: soft.grade, near: line.near[u], distance: distance, y: down)
                let spot = Spot(x: side, y: down, distance: distance, cloud: line.cloud[u], cover: line.cover[u], veil: line.veil[u], rays: line.rays[u],
                                halo: soft.halo == nil ? nil : line.halo[u], ridge: line.ridge[u])
                let glare = Light(line.red[u], line.green[u], line.blue[u]), sky = share < 1 ? self.sky(both.sky, spot) : Light()
                let noise = grain[(v & 127) * 128 + (u & 127)]
                let before = share > 0 ? haze(both.land, spot) : Light()
                func shown(_ light: Light) -> SIMD3<Float> { tone.shown((light * (1 - 0.0792 * self.light.glare) + glare) * foot, noise) }
                write(shown(sky * (1 - share) + before * share), 1, into: &back, at)
                if u >= disc.left, u < disc.right, v >= disc.top, v < disc.bottom {
                    let edge = wobble[v] * 0.20 * deep(down) * (side < x ? -1 : 1) * light.veil
                    let outside = hypot(side - x + edge, (down - y) / light.flat) - radius, part = self.share(outside)
                    // The cloud belongs to the sun: the date is written over it, and only the land comes before both.
                    if part > 0 {
                        let veiled = self.disc(spot, over: sky) * (1 - spot.cover) + bank(sky) * spot.cover
                        write(shown(veiled), part, into: &sun, (v - disc.top) * across + u - disc.left)
                    }
                }
                guard share > 0, u >= way.left, u < way.right, v >= way.top, v < way.bottom else { continue }
                write(shown(before), share, into: &front, (v - way.top) * wide + u - way.left)
            }
        }
        return (SunWidgetPicture.Layer(x: 0, y: 0, width: width, height: height, bytes: back),
                SunWidgetPicture.Layer(x: disc.left, y: disc.top, width: across, height: disc.bottom - disc.top, bytes: sun),
                SunWidgetPicture.Layer(x: way.left, y: way.top, width: wide, height: way.bottom - way.top, bytes: front))
    }

    /// The points of the picture a sun with its middle there may touch.
    private func box(_ x: Float, _ y: Float) -> (left: Int, top: Int, right: Int, bottom: Int) {
        let reach = radius + 2
        return (max(Int((x - reach) * scale), 0), max(Int((y - reach) * scale), 0), min(Int((x + reach) * scale) + 1, photo.width),
                min(Int((y + reach) * scale) + 1, photo.height))
    }

    /// Darker ground under the words.
    private func footShade(_ y: Float) -> Float {
        let t = min(max((y - (high - shade)) / shade, 0), 1)
        return 1 - 0.62 * t * t * (3 - 2 * t)
    }

    private func write(_ color: SIMD3<Float>, _ share: Float, into bytes: inout [UInt8], _ at: Int) {
        let whole = color * (share * 255) + SIMD3(repeating: 0.5)
        bytes[at * 4] = UInt8(whole.x)
        bytes[at * 4 + 1] = UInt8(whole.y)
        bytes[at * 4 + 2] = UInt8(whole.z)
        bytes[at * 4 + 3] = UInt8(share * 255 + 0.5)
    }

    /// The soft planes along one line of the large picture.
    private struct SoftLine {
        var near: [Float], cloud: [Float], cover: [Float], veil: [Float], rays: [Float], halo: [Float], ridge: [Float]
        var red: [Float], green: [Float], blue: [Float]

        init(columns: Int) {
            let none = [Float](repeating: 0, count: columns)
            (near, cloud, cover, veil, rays, red, green, blue, halo, ridge) = (none, none, none, none, none, none, none, none, none, none)
        }

        mutating func read(_ soft: Soft, y: Float, scale: Float) {
            Self.read(soft.near, y, scale, &near)
            Self.read(soft.cloud, y, scale, &cloud)
            Self.read(soft.cover, y, scale, &cover)
            Self.read(soft.veil, y, scale, &veil)
            Self.read(soft.rays, y, scale, &rays)
            Self.read(soft.glare[0], y, scale, &red)
            Self.read(soft.glare[1], y, scale, &green)
            Self.read(soft.glare[2], y, scale, &blue)
            if let moon = soft.halo { Self.read(moon, y, scale, &halo) }
            Self.read(FilmPlane(width: soft.ridge.count, height: 1, values: soft.ridge), 0, scale, &ridge)
        }

        private static func read(_ plane: FilmPlane, _ y: Float, _ scale: Float, _ out: inout [Float]) {
            let at = min(max(y, 0), Float(plane.height - 1)), first = Int(at), next = min(first + 1, plane.height - 1), down = at - Float(first)
            plane.values.withUnsafeBufferPointer { from in
                for u in out.indices {
                    let x = min(max((Float(u) + 0.5) * scale - 0.5, 0), Float(plane.width - 1))
                    let left = Int(x), right = min(left + 1, plane.width - 1), across = x - Float(left)
                    let upper = from[first * plane.width + left] * (1 - across) + from[first * plane.width + right] * across
                    let lower = from[next * plane.width + left] * (1 - across) + from[next * plane.width + right] * across
                    out[u] = upper * (1 - down) + lower * down
                }
            }
        }
    }
}

private func simdMin(_ a: SIMD3<Float>, _ most: Float) -> SIMD3<Float> { a.replacing(with: most, where: a .> SIMD3(repeating: most)) }
private func simdMax(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { a.replacing(with: b, where: b .> a) }

/// From light to the screen like a film: the photo's tones stay, what is brighter bends softly, orange turns yellow and yellow white.
struct SunWidgetTone: Sendable {
    static let shared = SunWidgetTone()
    /// Screen values for light from 0 to 4, denser in the dark.
    private let values: [Float]

    private init() {
        values = (0...4096).map { step in
            let root = Float(step) / 4096 * 2, light = root * root, knee: Float = 0.62
            return SunWidgetLight.screen(light < knee ? light : knee + (1 - knee) * (1 - exp(-(light - knee) / (1 - knee) * 0.92)))
        }
    }

    func shown(_ light: SIMD3<Float>, _ grain: Float) -> SIMD3<Float> {
        let color = SIMD3(value(light.x), value(light.y), value(light.z)), bright = SunWidgetLight.shade(color)
        let noise = grain * 0.004 * (0.45 + 1.1 * max(bright * (1.02 - bright), 0).squareRoot())
        return (color + SIMD3(repeating: noise)).clamped(lowerBound: SIMD3(repeating: 0), upperBound: SIMD3(repeating: 1))
    }

    private func value(_ light: Float) -> Float {
        let at = min(max(light, 0).squareRoot() * 2048, 4095.99), first = Int(at), part = at - Float(first)
        return values[first] * (1 - part) + values[first + 1] * part
    }
}

/// Even random numbers around 0 with a spread of 1, always the same ones.
enum SunWidgetNoise {
    static let grain: [Float] = values(128 * 128, seed: 9)
    /// The veils before the sun, 1.2 times as wide and high as the sun itself.
    static let veil = veils(seed: 40)

    static func veils(seed: UInt64) -> FilmPlane {
        let long = plane(96, 96, across: 17, down: 1.2, seed: seed).values, wide = plane(96, 96, across: 30, down: 2.7, seed: seed + 1).values
        return FilmPlane(width: 96, height: 96, values: long.indices.map { min(max(long[$0] * 0.6 + wide[$0] * 0.7 - 0.25, 0), 2.2) })
    }

    static func values(_ count: Int, seed: UInt64) -> [Float] {
        var state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 0x1234_5678_9ABC_DEF1
        func next() -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (Float(state >> 40) + 0.5) / Float(1 << 24)
        }
        return (0..<count).map { _ in (-2 * log(next())).squareRoot() * cos(2 * .pi * next()) }
    }

    static func line(_ count: Int, seed: UInt64) -> [Float] {
        let raw = values(count, seed: seed)
        return raw.indices.map { raw[max($0 - 1, 0)] * 0.25 + raw[$0] * 0.5 + raw[min($0 + 1, count - 1)] * 0.25 }
    }

    /// Random clouds, `across` and `down` points large.
    static func plane(_ width: Int, _ height: Int, across: Double, down: Double, seed: UInt64) -> FilmPlane {
        // Softened in one direction at a time: a plane squeezed so that both are alike.
        let narrow = max(Int((Double(width) * down / across).rounded(.up)), 4)
        var plane = FilmPlane(width: narrow, height: height, values: values(narrow * height, seed: seed)).softened(down).scaled(to: width, height)
        let middle = plane.values.reduce(0, +) / Float(plane.values.count)
        let spread = (plane.values.reduce(0) { $0 + ($1 - middle) * ($1 - middle) } / Float(plane.values.count)).squareRoot()
        for index in plane.values.indices { plane.values[index] = (plane.values[index] - middle) / max(spread, 0.0001) }
        return plane
    }
}
