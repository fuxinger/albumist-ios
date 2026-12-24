import Foundation

extension FilmSwingLayers {
    /// The whole photo as one layer over a depth that never jumps, for the start page's stage (A204), where a photo stands large and
    /// still afterwards: near things keep their outline, for the largest depth close by is taken, and what lies behind them gives way
    /// over a soft band. Nothing is cut out and nothing has to be painted behind it, so no edge can show, however large it stands
    /// (blind review of the draft: roofs and trees were cut). For half of the film's swing at most: farther the band would bend.
    ///
    /// `depth`: per point of `photo`, 0 (farthest) to 1 (nearest). `point`: how many of the photo's points one of the screen has.
    public init?(whole photo: FilmPixels, depth: [Float], point: Double) {
        guard photo.width > 40, photo.height > 40, depth.count == photo.width * photo.height, point > 0, point.isFinite else { return nil }
        let soft = Self.soft(depth, width: photo.width, height: photo.height, near: Int((5 * point).rounded()), band: Int((4 * point).rounded()))
        var own = photo.bytes
        for index in 0..<depth.count { own[index * 4 + 3] = 255 }
        var depths = [UInt16](repeating: 0, count: depth.count * 2)
        for (index, value) in soft.enumerated() {
            let near = UInt16(min(max(value, 0), 1) * 65_535)
            depths[index * 2] = near
            depths[index * 2 + 1] = near
        }
        self.init(width: photo.width, height: photo.height, own: own, ground: own, depths: depths, subject: [],
                  quality: Quality(hidden: 0, edges: 0, busy: 0))
    }

    /// How near the things in `part` of the photo (shares of its width and height) are: the middle value, every fifth point is enough.
    public func near(in part: PhotoPair.Rect) -> Double {
        func points(_ from: Double, _ share: Double, _ count: Int) -> StrideTo<Int> {
            let low = min(max(Int(from * Double(count)), 0), count - 1), high = min(max(Int((from + share) * Double(count)), low + 1), count)
            return stride(from: low, to: high, by: 5)
        }
        let some = points(part.y, part.height, height).flatMap { y in points(part.x, part.width, width).map { depths[(y * width + $0) * 2] } }.sorted()
        return Double(some[some.count / 2]) / 65_535
    }

    /// The largest value within `near` points, then three times the mean within `band` points: close to a bell curve.
    static func soft(_ depth: [Float], width: Int, height: Int, near: Int, band: Int) -> [Float] {
        var values = lines(depth, width: width, height: height) { largest($0, within: near) }
        for _ in 0..<3 { values = lines(values, width: width, height: height) { mean($0, within: band) } }
        return values
    }

    /// `work` on every row, then on every column.
    private static func lines(_ values: [Float], width: Int, height: Int, _ work: ([Float]) -> [Float]) -> [Float] {
        var out = values
        for y in 0..<height { out.replaceSubrange(y * width..<(y + 1) * width, with: work(Array(out[y * width..<(y + 1) * width]))) }
        var column = [Float](repeating: 0, count: height)
        for x in 0..<width {
            for y in 0..<height { column[y] = out[y * width + x] }
            for (y, value) in work(column).enumerated() { out[y * width + x] = value }
        }
        return out
    }

    private static func largest(_ line: [Float], within reach: Int) -> [Float] {
        guard reach > 0 else { return line }
        // The places that can still be the largest, falling: each is looked at twice at most, whatever the reach.
        var out = line, waiting: [Int] = [], first = 0
        for end in 0..<line.count + reach {
            if end < line.count {
                while waiting.count > first, line[waiting[waiting.count - 1]] <= line[end] { waiting.removeLast() }
                waiting.append(end)
            }
            let middle = end - reach
            guard middle >= 0 else { continue }
            while waiting[first] < middle - reach { first += 1 }
            out[middle] = line[waiting[first]]
        }
        return out
    }

    private static func mean(_ line: [Float], within reach: Int) -> [Float] {
        guard reach > 0, let last = line.last else { return line }
        func at(_ place: Int) -> Double { Double(place < 0 ? line[0] : place < line.count ? line[place] : last) }
        var out = line, sum = (-reach...reach).reduce(0.0) { $0 + at($1) }
        for place in 0..<line.count {
            out[place] = Float(sum / Double(2 * reach + 1))
            sum += at(place + reach + 1) - at(place - reach)
        }
        return out
    }
}
