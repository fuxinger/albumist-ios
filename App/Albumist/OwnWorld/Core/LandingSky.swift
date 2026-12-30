#if ALBUMIST_OWNER
import Foundation

/// The sky's mask, sharpened with the photo's own colours (A272). The network sees the photo at 200 points across, the rules want its ridge at 1,024.
/// The way of „GrabCut“ (Rother, Kolmogorov and Blake, 2004): what the network is sure of stays as it is; how the rest falls is asked of the colours
/// on either side and of the edges in the picture, three times over. The rules were learned with OpenCV's; this one gives the same answers.
struct LandingSky {
    /// The photo upright, its long side about 1,024 points: red, green, blue and one more for every point.
    struct Photo: Sendable {
        let width: Int
        let height: Int
        let colours: [UInt8]

        init?(width: Int, height: Int, colours: [UInt8]) {
            guard width >= 100, height >= 100, colours.count == width * height * 4 else { return nil }
            (self.width, self.height, self.colours) = (width, height, colours)
        }

        fileprivate func colour(_ point: Int) -> SIMD3<Double> {
            SIMD3(Double(colours[point * 4]), Double(colours[point * 4 + 1]), Double(colours[point * 4 + 2]))
        }
    }

    /// What is known of a point: 0 surely not sky, 1 surely sky, 2 probably not, 3 probably.
    private var marks: [UInt8]
    private let photo: Photo
    private let width: Int
    private let height: Int
    /// How much two neighbours of the same colour want to stay together.
    private static let hold = 50.0

    /// `kinds`: the network's picture, the sky first (`LandingPicture`).
    static func mask(_ photo: Photo, kinds: [UInt8], kindsWidth: Int) -> [UInt8] {
        let rows = kinds.count / max(1, kindsWidth * LandingPicture.Kind.allCases.count)
        guard rows > 1, kindsWidth > 1 else { return [] }
        let share = enlarged(kinds, from: (kindsWidth, rows), to: (photo.width, photo.height))
        var sky = LandingSky(photo, share: share)
        let sure = sky.marks.reduce(into: (rest: 0, sky: 0)) { count, mark in
            if mark == 0 { count.rest += 1 } else if mark == 1 { count.sky += 1 }
        }
        guard sure.rest >= 200, sure.sky >= 200 else { return share.map { $0 > 127.5 ? 1 : 0 } }
        for _ in 0..<3 { sky.settle() }
        return sky.marks.map { $0 & 1 }
    }

    private init(_ photo: Photo, share: [Float]) {
        (self.photo, width, height) = (photo, photo.width, photo.height)
        let reach = max(3, Int(0.012 * Double(max(width, height))))
        let sky = Self.worn(share.map { $0 > 153 }, width: width, height: height, by: reach)
        let rest = Self.worn(share.map { $0 < 102 }, width: width, height: height, by: reach)
        marks = share.indices.map { rest[$0] ? 0 : sky[$0] ? 1 : share[$0] > 127.5 ? 3 : 2 }
        colours = (LandingColours(photo, marks: marks, of: 0), LandingColours(photo, marks: marks, of: 1))
        bend = Self.bend(photo)
    }

    /// The colours of what is not sky and of the sky.
    private var colours: (rest: LandingColours, sky: LandingColours)
    /// How fast a difference in colour loosens two neighbours: by the photo's middle one.
    private let bend: Double

    /// Learns both sides' colours anew and cuts between them.
    private mutating func settle() {
        colours.rest.learn(photo, marks: marks, of: 0)
        colours.sky.learn(photo, marks: marks, of: 1)
        var place = [Int32](repeating: -1, count: marks.count), open: [Int] = []
        for point in marks.indices where marks[point] > 1 {
            place[point] = Int32(open.count)
            open.append(point)
        }
        var cut = LandingCut(count: open.count)
        for (index, point) in open.enumerated() {
            let colour = photo.colour(point)
            cut.lean(index, sky: Float(-log(max(colours.rest.share(colour), 1e-300))), rest: Float(-log(max(colours.sky.share(colour), 1e-300))))
            let column = point % width, row = point / width
            for (across, down) in [(1, 0), (0, 1), (1, 1), (-1, 1), (-1, 0), (0, -1), (-1, -1), (1, -1)] {
                guard (0..<width).contains(column + across), (0..<height).contains(row + down) else { continue }
                let other = point + down * width + across, off = colour - photo.colour(other)
                // Between two open ones once; what is sure pulls its neighbours to its side.
                guard marks[other] < 2 || other > point else { continue }
                let cost = Float(Self.hold / (across != 0 && down != 0 ? 2.0.squareRoot() : 1) * exp(-bend * (off * off).sum()))
                switch marks[other] {
                case 0: cut.lean(index, sky: 0, rest: cost)
                case 1: cut.lean(index, sky: cost, rest: 0)
                default: cut.join(index, Int(place[other]), cost)
                }
            }
        }
        for (index, isSky) in cut.sky().enumerated() { marks[open[index]] = isSky ? 3 : 2 }
    }

    // MARK: Beginning

    /// The network's sky at the photo's size, in between straight.
    private static func enlarged(_ kinds: [UInt8], from small: (Int, Int), to large: (Int, Int)) -> [Float] {
        func steps(_ count: Int, _ of: Int) -> [(at: Int, part: Float)] {
            (0..<count).map { step in
                let at = min(max((Double(step) + 0.5) * Double(of) / Double(count) - 0.5, 0), Double(of - 1)), first = min(Int(at), of - 2)
                return (first, Float(at - Double(first)))
            }
        }
        let across = steps(large.0, small.0)
        var share: [Float] = []
        share.reserveCapacity(large.0 * large.1)
        for down in steps(large.1, small.1) {
            let upper = down.at * small.0, lower = upper + small.0
            let row = (0..<small.0).map { Float(kinds[upper + $0]) * (1 - down.part) + Float(kinds[lower + $0]) * down.part }
            for step in across { share.append(row[step.at] * (1 - step.part) + row[step.at + 1] * step.part) }
        }
        return share
    }

    /// Only what has the same all round it, `reach` points wide; beyond the picture's edge nothing speaks against it.
    private static func worn(_ mask: [Bool], width: Int, height: Int, by reach: Int) -> [Bool] {
        let before = reach / 2, after = reach - 1 - before
        var rows = mask, result = mask
        for row in 0..<height {
            var missing = (0..<min(after, width)).count { !mask[row * width + $0] }
            for column in 0..<width {
                if column + after < width, !mask[row * width + column + after] { missing += 1 }
                if column - before - 1 >= 0, !mask[row * width + column - before - 1] { missing -= 1 }
                rows[row * width + column] = missing == 0
            }
        }
        for column in 0..<width {
            var missing = (0..<min(after, height)).count { !rows[$0 * width + column] }
            for row in 0..<height {
                if row + after < height, !rows[(row + after) * width + column] { missing += 1 }
                if row - before - 1 >= 0, !rows[(row - before - 1) * width + column] { missing -= 1 }
                result[row * width + column] = missing == 0
            }
        }
        return result
    }

    private static func bend(_ photo: Photo) -> Double {
        let width = photo.width, height = photo.height
        var sum = 0.0, count = 0.0
        for row in 0..<height {
            for column in 0..<width {
                let point = row * width + column, colour = photo.colour(point)
                for (across, down) in [(-1, 0), (-1, -1), (0, -1), (1, -1)] where row + down >= 0 && (0..<width).contains(column + across) {
                    let off = colour - photo.colour(point + down * width + across)
                    sum += (off * off).sum()
                    count += 1
                }
            }
        }
        return sum <= 0 ? 0 : 1 / (2 * sum / count)
    }
}

/// The colours of one side as five clouds.
struct LandingColours {
    private struct Cloud {
        var middle = SIMD3<Double>(), weight = 0.0, scale = 0.0
        /// The inverse of its spread: xx, yy, zz and xy, xz, yz.
        var along = SIMD3<Double>(), between = SIMD3<Double>()

        func far(_ colour: SIMD3<Double>) -> Double {
            let off = colour - middle
            return (off * off * along).sum() + 2 * (off.x * off.y * between.x + off.x * off.z * between.y + off.y * off.z * between.z)
        }
    }

    private var clouds = [Cloud](repeating: Cloud(), count: 5)

    /// Begins with five middles that lie far apart, always the same for the same photo. `side`: 0 or 1 (`LandingSky.marks`).
    init(_ photo: LandingSky.Photo, marks: [UInt8], of side: UInt8) {
        let all = marks.indices.filter { marks[$0] & 1 == side }, step = max(1, all.count / 20_000)
        let some = stride(from: 0, to: all.count, by: step).map { Self.colour(photo, all[$0]) }
        guard var middles = some.first.map({ [$0] }) else { return }
        var near = some.map { Self.far($0, middles[0]) }
        // Always the colour that a tenth of what is left lies beyond: the very furthest is often a single speck.
        while middles.count < 5 {
            let order = near.indices.sorted { near[$0] > near[$1] }, next = some[order[min(order.count / 10, order.count - 1)]]
            middles.append(next)
            for index in some.indices { near[index] = min(near[index], Self.far(some[index], next)) }
        }
        for _ in 0..<10 {
            var sums = [(sum: SIMD3<Double>, count: Double)](repeating: (.zero, 0), count: 5)
            for colour in some {
                let nearest = Self.nearest(middles, colour)
                sums[nearest].sum += colour
                sums[nearest].count += 1
            }
            for index in 0..<5 where sums[index].count > 0 { middles[index] = sums[index].sum / sums[index].count }
        }
        learn(photo, marks: marks, of: side) { Self.nearest(middles, $0) }
    }

    mutating func learn(_ photo: LandingSky.Photo, marks: [UInt8], of side: UInt8) {
        let clouds = clouds
        learn(photo, marks: marks, of: side) { colour in
            var best = 0, most = -1.0
            for index in 0..<5 where clouds[index].weight > 0 {
                let share = clouds[index].scale * exp(-0.5 * clouds[index].far(colour))
                if share > most { (best, most) = (index, share) }
            }
            return best
        }
    }

    /// How well a colour fits this side.
    func share(_ colour: SIMD3<Double>) -> Double {
        clouds.reduce(0) { $1.weight > 0 ? $0 + $1.weight * $1.scale * exp(-0.5 * $1.far(colour)) : $0 }
    }

    private mutating func learn(_ photo: LandingSky.Photo, marks: [UInt8], of side: UInt8, by cloud: (SIMD3<Double>) -> Int) {
        var sums = [Sums](repeating: Sums(), count: 5), all = 0.0
        for point in marks.indices where marks[point] & 1 == side {
            let colour = Self.colour(photo, point)
            sums[cloud(colour)].add(colour)
            all += 1
        }
        for index in 0..<5 { clouds[index] = sums[index].cloud(of: all) }
    }

    private struct Sums {
        var count = 0.0, sum = SIMD3<Double>(), along = SIMD3<Double>(), between = SIMD3<Double>()

        mutating func add(_ colour: SIMD3<Double>) {
            count += 1
            sum += colour
            along += colour * colour
            between += SIMD3(colour.x * colour.y, colour.x * colour.z, colour.y * colour.z)
        }

        func cloud(of all: Double) -> Cloud {
            guard count > 0 else { return Cloud() }
            let middle = sum / count
            var along = along / count - middle * middle
            let between = between / count - SIMD3(middle.x * middle.y, middle.x * middle.z, middle.y * middle.z)
            func size() -> Double {
                along.x * (along.y * along.z - between.z * between.z) - between.x * (between.x * along.z - between.z * between.y)
                    + between.y * (between.x * between.z - along.y * between.y)
            }
            // One single colour has no spread: a little noise gives it one.
            if size() <= 1e-6 { along += SIMD3(repeating: 0.01) }
            let size = size()
            guard size > 0 else { return Cloud() }
            return Cloud(middle: middle, weight: count / all, scale: 1 / size.squareRoot(),
                         along: SIMD3(along.y * along.z - between.z * between.z, along.x * along.z - between.y * between.y,
                                      along.x * along.y - between.x * between.x) / size,
                         between: SIMD3(between.y * between.z - between.x * along.z, between.x * between.z - between.y * along.y,
                                        between.x * between.y - along.x * between.z) / size)
        }
    }

    private static func colour(_ photo: LandingSky.Photo, _ point: Int) -> SIMD3<Double> {
        SIMD3(Double(photo.colours[point * 4]), Double(photo.colours[point * 4 + 1]), Double(photo.colours[point * 4 + 2]))
    }

    private static func far(_ one: SIMD3<Double>, _ other: SIMD3<Double>) -> Double {
        let off = one - other
        return (off * off).sum()
    }

    private static func nearest(_ middles: [SIMD3<Double>], _ colour: SIMD3<Double>) -> Int {
        var best = 0, least = Double.infinity
        for index in middles.indices {
            let off = far(middles[index], colour)
            if off < least { (best, least) = (index, off) }
        }
        return best
    }
}
#endif
