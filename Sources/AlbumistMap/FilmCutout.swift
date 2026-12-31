import Foundation

/// A photo taken apart for the film's depth effect (Fuchs 22.12.2026): what stands in front of the sky by itself, clean to its
/// edge, and the sky behind it, filled up where the subject stood. Between the two the film writes the place's name, and the
/// subject comes out of its card (`FilmDepthCard`).
///
/// Worked out on the iPhone from the photo's points alone, kept only in memory while its stop is near; the photo itself is
/// only read.
public struct FilmCutout: Sendable {
    /// Both layers' size, the photo's own.
    public let width: Int
    public let height: Int
    /// The subject alone, each colour times its opacity (premultiplied), and the sky behind it.
    public let subject: [UInt8]
    public let ground: [UInt8]
    public let quality: Quality
    /// Where the sky is, in a small picture of the photo.
    let sky: [Bool]
    let skyWidth: Int
    let skyHeight: Int
    /// How light the sky is in each row of that picture (relative luminance, 0 black to 1 white); nil where there is none.
    let light: [Double?]

    /// What a photo has to offer for the effect, all measured in its small picture.
    public struct Quality: Hashable, Sendable {
        /// The sky's share of the photo, and of its upper edge.
        public var sky: Double
        public var top: Double
        /// How far the sky's points lie from a smooth sky on average (clouds at sunset: 0.12, a clear one 0.01).
        public var unrest: Double
        /// The share of the edge where subject and sky differ clearly.
        public var clear: Double

        /// Whether the photo carries the effect; every other photo stays as it is (Fuchs: „Natürlich nur Bilder bei denen es
        /// passt“). Held against the 22 free photos of the film's proof: Siena's cathedral, the Ponte Vecchio, Nyhavn,
        /// Lisbon in the morning and a row of cypresses carry it, the sunset over the Arno does not.
        public var carries: Bool { sky >= 0.12 && sky <= 0.62 && top >= 0.8 && unrest <= 0.05 && clear >= 0.85 }
    }

    /// `photo`: the layers' size. `small`: the same photo, `FilmSkyCut.longSide` points long. nil where it has no sky, or does
    /// not carry the effect.
    public init?(photo: FilmPixels, small: FilmPixels, judged: Bool = true) {
        let cut = FilmSkyCut(small)
        // A strip flatter than 256 to 1 has one row of points, and what is above the edge needs two (Z834).
        guard cut.width >= 2, cut.height >= 2 else { return nil }
        guard cut.sky.contains(true), cut.sky.contains(false) else { return nil }
        let quality = Self.quality(cut)
        guard !judged || quality.carries else { return nil }
        self.quality = quality
        width = photo.width
        height = photo.height
        sky = cut.sky
        skyWidth = cut.width
        skyHeight = cut.height
        light = (0..<cut.height).map { row in
            let points = (0..<cut.width).map { row * cut.width + $0 }.filter { cut.sky[$0] }
            return points.isEmpty ? nil : points.reduce(0) { $0 + Self.luminance(cut.colors[$1]) } / Double(points.count)
        }
        (subject, ground) = Self.layers(photo, cut: cut)
    }

    /// The longer side of the small picture `init` wants.
    public static var smallSide: Int { FilmSkyCut.longSide }

    /// The subject's share of a box, in shares of the photo's width and height from its upper left corner.
    public func covered(x: ClosedRange<Double>, y: ClosedRange<Double>) -> Double {
        let left = max(Int((x.lowerBound * Double(skyWidth)).rounded()), 0), right = min(Int((x.upperBound * Double(skyWidth)).rounded()), skyWidth)
        let top = max(Int((y.lowerBound * Double(skyHeight)).rounded()), 0), bottom = min(Int((y.upperBound * Double(skyHeight)).rounded()), skyHeight)
        guard left < right, top < bottom else { return 0 }
        var count = 0
        for v in top..<bottom {
            for u in left..<right where !sky[v * skyWidth + u] { count += 1 }
        }
        return Double(count) / Double((right - left) * (bottom - top))
    }

    /// How much of each point of a smaller picture of the photo the subject has, 0 to 255, for its swing (`FilmSwingLayers`).
    public func share(width small: Int, height low: Int) -> [UInt8] {
        guard small > 0, low > 0 else { return [] }
        func part(_ index: Int, _ count: Int, _ of: Int) -> Range<Int> {
            let from = min(index * of / count, of - 1)
            return from..<max(min((index + 1) * of / count, of), from + 1)
        }
        var out = [UInt8](repeating: 0, count: small * low)
        for y in 0..<low {
            let rows = part(y, low, height)
            for x in 0..<small {
                let columns = part(x, small, width)
                var sum = 0
                for v in rows { for u in columns { sum += Int(subject[(v * width + u) * 4 + 3]) } }
                out[y * small + x] = UInt8(sum / (rows.count * columns.count))
            }
        }
        return out
    }

    /// How light the sky is between two heights, in shares from the photo's upper edge; nil without any there.
    public func skyLight(_ y: ClosedRange<Double>) -> Double? {
        let rows = light.indices.filter { y.contains((Double($0) + 0.5) / Double(skyHeight)) }.compactMap { light[$0] }
        return rows.isEmpty ? nil : rows.reduce(0, +) / Double(rows.count)
    }

    private static func luminance(_ color: SIMD3<Float>) -> Double {
        func linear(_ c: Float) -> Double { c <= 0.04045 ? Double(c) / 12.92 : pow((Double(c) + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
    }

    /// How far down the subject begins at `x` (share of the width), as a share of the height; 1 where it does not.
    public func skyline(_ x: Double) -> Double {
        let u = min(max(Int(x * Double(skyWidth)), 0), skyWidth - 1)
        let first = (0..<skyHeight).first { !sky[$0 * skyWidth + u] }
        return first.map { Double($0) / Double(skyHeight) } ?? 1
    }

    /// The subject's soft shadow on what is behind it: black, with this opacity in its middle, as large as the small picture
    /// (premultiplied).
    public func shadow(_ opacity: Double) -> FilmPixels? {
        let soft = FilmPlane(sky.map { !$0 }, width: skyWidth, height: skyHeight).blurred(3).values
        var bytes = [UInt8](repeating: 0, count: soft.count * 4)
        for index in soft.indices { bytes[index * 4 + 3] = UInt8(min(max(soft[index] * Float(opacity) * 255, 0), 255)) }
        return FilmPixels(width: skyWidth, height: skyHeight, bytes: bytes)
    }

    // MARK: - Its measures

    private static func quality(_ cut: FilmSkyCut) -> Quality {
        let width = cut.width, height = cut.height, count = Double(width * height)
        let share = Double(cut.sky.lazy.filter { $0 }.count)
        let top = (0..<width).filter { cut.sky[$0] || cut.sky[width + $0] }.count
        let smooth = cut.fitted()
        let unrest = cut.sky.indices.reduce(0.0) { cut.sky[$1] ? $0 + Double(cut.colors[$1].off(smooth[$1])) : $0 } / max(share, 1)
        let behind = FilmFill(cut, of: true, radii: [6]), front = FilmFill(cut, of: false, radii: [6])
        let nearSky = FilmPlane(cut.sky, width: width, height: height).blurred(1).values
        var edge = 0, clear = 0
        for index in nearSky.indices where nearSky[index] > 1e-6 && nearSky[index] < 1 - 1e-6 {
            guard behind.weight[index] > 0.02, front.weight[index] > 0.02 else { continue }
            edge += 1
            let d = front.colors[index] - behind.colors[index]
            if (d * d).sum() > 0.22 * 0.22 { clear += 1 }
        }
        return Quality(sky: share / count, top: Double(top) / Double(width), unrest: unrest, clear: edge > 0 ? Double(clear) / Double(edge) : 0)
    }

    // MARK: - Its layers

    private static func layers(_ photo: FilmPixels, cut: FilmSkyCut) -> (subject: [UInt8], ground: [UInt8]) {
        let behind = FilmFill(cut, of: true), front = FilmFill(cut, of: false)
        let mask = FilmPlane(cut.sky, width: cut.width, height: cut.height)
        let near = mask.blurred(3), wide = mask.blurred(2)
        var subject = [UInt8](repeating: 0, count: photo.bytes.count), ground = subject
        let sx = Float(cut.width) / Float(photo.width), sy = Float(cut.height) / Float(photo.height)
        for y in 0..<photo.height {
            let v = (Float(y) + 0.5) * sy - 0.5
            for x in 0..<photo.width {
                let u = (Float(x) + 0.5) * sx - 0.5, index = y * photo.width + x, color = photo.color(index), back = behind.color(u, v)
                let sky = near.value(u, v)
                var opacity: Float = sky < 0.04 ? 1 : 0, own = color
                if sky >= 0.04, sky <= 0.96 {
                    // Between the two colours of its edge: how much of the subject's is in it.
                    let there = front.color(u, v), way = there - back
                    let share = ((color - back) * way).sum() / max((way * way).sum(), 1e-4)
                    opacity = min(max((min(max(share, 0), 1) - 0.12) / 0.76, 0), 1)
                    if opacity > 0.02 { own = ((color - back * (1 - opacity)) / opacity).clamped(lowerBound: .zero, upperBound: .one) }
                }
                write(own * opacity, opacity, to: &subject, at: index)
                let open = min(max((wide.value(u, v) - 0.6) / 0.38, 0), 1)
                write(color * open + back * (1 - open), 1, to: &ground, at: index)
            }
        }
        return (subject, ground)
    }

    private static func write(_ color: SIMD3<Float>, _ opacity: Float, to bytes: inout [UInt8], at index: Int) {
        let c = (color * 255 + 0.5).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255))
        bytes[index * 4] = UInt8(c.x)
        bytes[index * 4 + 1] = UInt8(c.y)
        bytes[index * 4 + 2] = UInt8(c.z)
        bytes[index * 4 + 3] = UInt8(min(max(opacity * 255 + 0.5, 0), 255))
    }
}

/// The colour of the sky (or of the subject) as it would go on where the other one is: from its points around, the nearest
/// first. Points nearer than three to the edge do not count, they have something of both.
private struct FilmFill {
    let colors: [SIMD3<Float>]
    /// How much of it lay around each point, in the first circle.
    let weight: [Float]
    private let width: Int
    private let height: Int

    init(_ cut: FilmSkyCut, of sky: Bool, radii: [Int] = [3, 8, 20, 60]) {
        width = cut.width
        height = cut.height
        let count = width * height
        let mask = FilmSkyCut.narrowed(sky ? cut.sky : cut.sky.map { !$0 }, width: width, height: height)
        var sum = Array(repeating: SIMD3<Float>.zero, count: count), have = [Float](repeating: 0, count: count), first: [Float] = []
        for radius in radii {
            let around = FilmPlane(mask, width: width, height: height).blurred(radius).values
            let channels = (0..<3).map { channel in
                FilmPlane(width: cut.width, height: cut.height, values: mask.indices.map { mask[$0] ? cut.colors[$0][channel] : 0 }).blurred(radius).values
            }
            if first.isEmpty { first = around }
            for index in 0..<count where around[index] > 1e-6 && have[index] < 1 {
                let more = min(around[index] * 20, 1) * (1 - have[index])
                sum[index] += SIMD3(channels[0][index], channels[1][index], channels[2][index]) / around[index] * more
                have[index] += more
            }
        }
        // Farther from it than the last circle: its mean.
        var all = SIMD3<Float>.zero, points: Float = 0
        for index in mask.indices where mask[index] {
            all += cut.colors[index]
            points += 1
        }
        let mean = points > 0 ? all / points : .zero
        colors = (0..<count).map { sum[$0] + mean * (1 - min(have[$0], 1)) }
        weight = first
    }

    /// The colour at a point of the small picture's grid, between its four neighbours.
    func color(_ x: Float, _ y: Float) -> SIMD3<Float> {
        let cx = min(max(x, 0), Float(width - 1)), cy = min(max(y, 0), Float(height - 1))
        let x0 = Int(cx), y0 = Int(cy), x1 = min(x0 + 1, width - 1), y1 = min(y0 + 1, height - 1)
        let fx = cx - Float(x0), fy = cy - Float(y0)
        let top = colors[y0 * width + x0] * (1 - fx) + colors[y0 * width + x1] * fx
        let bottom = colors[y1 * width + x0] * (1 - fx) + colors[y1 * width + x1] * fx
        return top * (1 - fy) + bottom * fy
    }
}
