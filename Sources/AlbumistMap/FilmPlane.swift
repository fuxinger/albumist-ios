import Foundation

/// One channel of a small picture, for the cut of a photo's subject (`FilmSkyCut`, `FilmCutout`).
struct FilmPlane: Sendable {
    let width: Int
    let height: Int
    var values: [Float]

    init(width: Int, height: Int, values: [Float]) {
        self.width = width
        self.height = height
        self.values = values
    }

    init(_ mask: [Bool], width: Int, height: Int) {
        self.init(width: width, height: height, values: mask.map { $0 ? 1 : 0 })
    }

    /// Twice the mean of a box `2 * radius + 1` points wide and high, of its points inside the picture.
    func blurred(_ radius: Int) -> FilmPlane {
        guard radius > 0 else { return self }
        var plane = self
        for _ in 0..<2 {
            plane.values = Self.lines(plane.values, count: height, length: width, step: 1, stride: width, radius: radius)
            plane.values = Self.lines(plane.values, count: width, length: height, step: width, stride: 1, radius: radius)
        }
        return plane
    }

    /// The running mean along `count` lines of `length` points: a point's neighbour lies `step` on, the next line `stride`.
    private static func lines(_ values: [Float], count: Int, length: Int, step: Int, stride: Int, radius: Int) -> [Float] {
        var out = values
        values.withUnsafeBufferPointer { from in
            out.withUnsafeMutableBufferPointer { to in
                for line in 0..<count {
                    let first = line * stride
                    var sum: Float = 0
                    for x in 0..<min(radius, length) { sum += from[first + x * step] }
                    for x in 0..<length {
                        if x + radius < length { sum += from[first + (x + radius) * step] }
                        if x - radius - 1 >= 0 { sum -= from[first + (x - radius - 1) * step] }
                        to[first + x * step] = max(sum, 0) / Float(min(x + radius, length - 1) - max(x - radius, 0) + 1)
                    }
                }
            }
        }
        return out
    }

    /// The value at a point `x`, `y` of this plane's grid, between its four neighbours.
    func value(_ x: Float, _ y: Float) -> Float {
        let cx = min(max(x, 0), Float(width - 1)), cy = min(max(y, 0), Float(height - 1))
        let x0 = Int(cx), y0 = Int(cy), x1 = min(x0 + 1, width - 1), y1 = min(y0 + 1, height - 1)
        let fx = cx - Float(x0), fy = cy - Float(y0)
        let top = values[y0 * width + x0] * (1 - fx) + values[y0 * width + x1] * fx
        let bottom = values[y1 * width + x0] * (1 - fx) + values[y1 * width + x1] * fx
        return top * (1 - fy) + bottom * fy
    }
}

/// A picture's points, red, green, blue and a fourth byte nobody reads, row by row from the top.
public struct FilmPixels: Sendable {
    public let width: Int
    public let height: Int
    public let bytes: [UInt8]

    public init?(width: Int, height: Int, bytes: [UInt8]) {
        guard width > 0, height > 0, bytes.count == width * height * 4 else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    func color(_ index: Int) -> SIMD3<Float> {
        SIMD3(Float(bytes[index * 4]), Float(bytes[index * 4 + 1]), Float(bytes[index * 4 + 2])) / 255
    }
}

extension SIMD3<Float> {
    /// The largest difference of a channel to `other`.
    func off(_ other: SIMD3<Float>) -> Float {
        let d = self - other
        return Swift.max(abs(d.x), abs(d.y), abs(d.z))
    }
}
