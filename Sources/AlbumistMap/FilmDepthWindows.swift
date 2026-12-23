import Foundation

/// The depth of a whole photo from Apple's Core ML version of Depth Anything V2, which always looks at 518 x 392 points: once over
/// the whole photo, however it is shaped, then through windows of the model's own shape at its full sharpness. How near something is
/// each window tells in its own measure, so it is fitted to what the first look said there.
public struct FilmDepthWindows: Sendable {
    public static let modelWidth = 518, modelHeight = 392

    /// A part of the photo the model looks at, in its points.
    public struct Window: Hashable, Sendable {
        public var x: Int
        public var y: Int
        public var width: Int
        public var height: Int
    }

    public let width: Int
    public let height: Int
    /// The first is the whole photo.
    public let windows: [Window]

    /// Two windows beside each other share at least this part of them; over it one goes over into the other.
    private static let shared = 0.28

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
        let shape = Double(Self.modelWidth) / Double(Self.modelHeight), wide = Double(width), high = Double(height)
        // As large as the photo has room for.
        let columns = min(width, Int(min(wide, high * shape).rounded())), rows = min(height, Int(min(high, wide / shape).rounded()))
        func starts(_ whole: Int, _ part: Int) -> [Int] {
            guard part < whole else { return [0] }
            let steps = Int((Double(whole - part) / (Double(part) * (1 - Self.shared))).rounded(.up))
            return (0...steps).map { Int((Double((whole - part) * $0) / Double(steps)).rounded()) }
        }
        let parts = starts(height, rows).flatMap { y in starts(width, columns).map { Window(x: $0, y: y, width: columns, height: rows) } }
        // A photo of about the model's own shape is seen well enough at once.
        let same = Double(columns * rows) > 0.93 * wide * high
        windows = [Window(x: 0, y: 0, width: width, height: height)] + (same ? [] : parts)
    }

    /// How near each point of the photo is, 0 to 1: `seen`, what the model said about each window, `modelWidth` x `modelHeight` values.
    /// nil if one is missing or tells nothing.
    public func joined(_ seen: [[Float]]) -> [Float]? {
        guard seen.count == windows.count, seen.allSatisfy({ $0.count == Self.modelWidth * Self.modelHeight && $0.allSatisfy(\.isFinite) }) else { return nil }
        let whole = scaled(seen[0], to: windows[0])
        guard let most = whole.max(), most > 0 else { return nil }
        var out = whole
        if windows.count > 1 {
            var sum = [Float](repeating: 0, count: width * height), weight = sum
            for (window, values) in zip(windows, seen).dropFirst() {
                let part = scaled(values, to: window), first = (0..<window.height).flatMap { row -> ArraySlice<Float> in
                    let from = (window.y + row) * width + window.x
                    return whole[from..<from + window.width]
                }
                let fit = Self.fit(part, to: first)
                let across = Self.fade(from: window.x, count: window.width, of: width), down = Self.fade(from: window.y, count: window.height, of: height)
                for row in 0..<window.height {
                    for column in 0..<window.width {
                        let index = (window.y + row) * width + window.x + column, counts = across[column] * down[row] + 1e-4
                        sum[index] += (part[row * window.width + column] * fit.times + fit.plus) * counts
                        weight[index] += counts
                    }
                }
            }
            for index in out.indices { out[index] = sum[index] / weight[index] }
        }
        return out.map { min(max($0 / most, 0), 1) }
    }

    /// The same depth from 0 for the farthest to 1 for the nearest point, as `FilmSwingLayers` takes it.
    public static func stretched(_ depth: [Float]) -> [Float] {
        guard let low = depth.min(), let high = depth.max(), high > low else { return depth }
        return depth.map { ($0 - low) / (high - low) }
    }

    /// How much a window counts at each of its points in one direction: less toward an edge where another one goes on.
    private static func fade(from start: Int, count: Int, of whole: Int) -> [Float] {
        let over = Double(count) * shared
        return (0..<count).map { point in
            let left = start == 0 ? 1 : Double(point + 1) / over, right = start + count >= whole ? 1 : Double(count - point) / over
            return Float(min(max(min(left, right), 0), 1))
        }
    }

    /// The factor and the summand that bring `values` nearest to `wanted`; points far off (an edge the first look had elsewhere) do not
    /// count.
    static func fit(_ values: [Float], to wanted: [Float]) -> (times: Float, plus: Float) {
        let some = stride(from: 0, to: values.count, by: 7).map { (Double(values[$0]), Double(wanted[$0])) }
        var used = some, times = 1.0, plus = 0.0
        for _ in 0..<4 {
            let count = Double(max(used.count, 1)), x = used.reduce(0) { $0 + $1.0 } / count, y = used.reduce(0) { $0 + $1.1 } / count
            let wide = used.reduce(0) { $0 + ($1.0 - x) * ($1.0 - x) }, both = used.reduce(0) { $0 + ($1.0 - x) * ($1.1 - y) }
            // All of it the same (nothing but sky): only the summand.
            times = wide > 1e-9 * count ? max(both / wide, 0) : 0
            plus = y - times * x
            let off = some.map { abs(times * $0.0 + plus - $0.1) }, most = max(off.sorted()[off.count / 2] * 2.5, 0.01)
            used = zip(some, off).filter { $1 < most }.map(\.0)
        }
        return (Float(times), Float(plus))
    }

    /// The model's values over a window's own points, between their four neighbours.
    private func scaled(_ values: [Float], to window: Window) -> [Float] {
        let plane = FilmPlane(width: Self.modelWidth, height: Self.modelHeight, values: values)
        let sx = Float(Self.modelWidth) / Float(window.width), sy = Float(Self.modelHeight) / Float(window.height)
        return (0..<window.height).flatMap { row in
            (0..<window.width).map { plane.value((Float($0) + 0.5) * sx - 0.5, (Float(row) + 0.5) * sy - 0.5) }
        }
    }
}
