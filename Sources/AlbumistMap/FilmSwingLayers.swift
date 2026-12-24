import Foundation

/// A photo taken apart by its depth, so the film can swing it a little as if one stood there (Fuchs 22.12.2026: „Das Foto evtl ein
/// bisschen schwenken, so das es aussieht als wäre man dort?“): the photo itself, cut where something stands in front of something
/// farther away, and the ground behind it, which goes on where it was hidden with what lies beside the edge.
///
/// Worked out on the iPhone from the photo and its depth (`FilmDepthWindows`), kept only in memory; the photo itself is only read.
public struct FilmSwingLayers: Sendable {
    public let width: Int
    public let height: Int
    /// The photo, each colour times its opacity (premultiplied): see-through only at its edges.
    public let own: [UInt8]
    /// What lies behind it.
    public let ground: [UInt8]
    /// How near each point of the two is, 0 (farthest) to 65,535 (nearest), one after the other.
    public let depths: [UInt16]
    /// How much of each point of the two belongs to the photo's subject, one after the other; empty without one.
    public let subject: [UInt8]
    public let quality: Quality

    /// Two points beside each other farther apart in depth than this belong to two things, one before the other.
    public static let jump: Float = 0.05
    /// So far behind an edge the ground goes on where the nearest thing stands before the farthest, in points: a little farther than
    /// it ever comes to light (`FilmSwing.aside`). Where it ended sooner, its last points were drawn out to streaks.
    static let reach: Float = 90
    /// The longer side of the photo it is worked out for; the edges' measures below are made for this size.
    public static let longSide = 900

    /// What a photo has to offer, all shares of its points.
    public struct Quality: Hashable, Sendable {
        /// How much can come to light behind its edges, and how much belongs to the edges themselves.
        public var hidden: Double
        public var edges: Double
        /// How much fine detail lies in what can come to light where that is not far away: before a house or a street a fault shows,
        /// before the sky or far hills it does not.
        public var busy: Double
    }

    /// `depth`: per point of `photo`, 0 (farthest) to 1 (nearest). `subject`: how much of it belongs to what stands before the sky
    /// (`FilmCutout`), where the place's name comes between the two.
    public init?(photo: FilmPixels, depth: [Float], subject: [UInt8]? = nil) {
        guard photo.width > 40, photo.height > 40, depth.count == photo.width * photo.height else { return nil }
        width = photo.width
        height = photo.height
        let colors = depth.indices.map { photo.color($0) }
        let subject = subject?.count == colors.count ? subject : nil
        var near = Self.crisp(FilmPlane(width: photo.width, height: photo.height, values: depth.map { min(max($0, 0), 1) }))
        if let subject { near = Self.whole(near, subject) }
        var cut = Cut(colors: colors, depth: near)
        cut.takeApart()
        quality = Quality(hidden: Double(cut.behind.lazy.filter { $0 }.count) / Double(colors.count),
                          edges: Double(cut.solid.lazy.filter { $0 < 1 }.count) / Double(colors.count), busy: cut.busy)
        var own = [UInt8](repeating: 255, count: colors.count * 4), ground = own, depths = [UInt16](repeating: 0, count: colors.count * 2)
        for index in colors.indices {
            Self.write(cut.own[index] * cut.solid[index], cut.solid[index], to: &own, at: index)
            Self.write(cut.ground[index], 1, to: &ground, at: index)
            depths[index * 2] = UInt16(min(max(cut.ownDepth[index], 0), 1) * 65_535)
            depths[index * 2 + 1] = UInt16(min(max(cut.groundDepth[index], 0), 1) * 65_535)
        }
        (self.own, self.ground, self.depths) = (own, ground, depths)
        self.subject = subject.map { cut.shared($0) } ?? []
    }

    /// Layers worked out elsewhere (`init(whole:depth:point:)`).
    init(width: Int, height: Int, own: [UInt8], ground: [UInt8], depths: [UInt16], subject: [UInt8], quality: Quality) {
        (self.width, self.height, self.own, self.ground) = (width, height, own, ground)
        (self.depths, self.subject, self.quality) = (depths, subject, quality)
    }

    private static func write(_ color: SIMD3<Float>, _ opacity: Float, to bytes: inout [UInt8], at index: Int) {
        let c = (color * 255 + 0.5).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255))
        bytes[index * 4] = UInt8(c.x)
        bytes[index * 4 + 1] = UInt8(c.y)
        bytes[index * 4 + 2] = UInt8(c.z)
        bytes[index * 4 + 3] = UInt8(min(max(opacity * 255 + 0.5, 0), 255))
    }

    /// The model's soft ramps at an edge become a step: each point there takes the depth of the side it is nearer to. Ground that
    /// only rises steeply stays as it is: its spread goes on growing farther out, that of a step does not.
    static func crisp(_ depth: FilmPlane) -> FilmPlane {
        let low = depth.smallest(4), high = depth.largest(4), wide = depth.spread(11)
        var ramp = [Bool](repeating: false, count: depth.values.count), steps = depth
        for index in ramp.indices {
            let spread = high.values[index] - low.values[index]
            guard spread > jump, wide.values[index] < 1.7 * spread || spread > 4 * jump else { continue }
            ramp[index] = true
            steps.values[index] = depth.values[index] - low.values[index] > spread / 2 ? high.values[index] : low.values[index]
        }
        let around = grown(ramp, 1, width: depth.width, height: depth.height)
        var out = steps
        for index in around.indices where around[index] { out.values[index] = steps.middle(at: index) }
        // Away from the steps between two things, each of them is smooth: no small steps of its own.
        return out.calmed(step: jump * 1.6)
    }

    /// How near the sky and what is as far away reaches, as the subject leaves it.
    static func sky(_ depth: FilmPlane, _ subject: [UInt8]) -> Float {
        let sky = subject.indices.filter { subject[$0] == 0 }.map { depth.values[$0] }.sorted()
        return (sky.isEmpty ? 0 : sky[sky.count * 9 / 10]) + jump
    }

    /// Thin things before the sky, a pole or the tip of a tower, which the depth does not know but the subject does: they are as near
    /// as the part of it they stand on. Else they stayed in the sky as all the rest went aside.
    static func whole(_ depth: FilmPlane, _ subject: [UInt8]) -> FilmPlane {
        let far = sky(depth, subject), has = subject.indices.map { subject[$0] > 100 }
        let rest = has.indices.map { has[$0] && depth.values[$0] > far }
        guard rest.contains(true) else { return depth }
        let nearest = FilmNearest(rest, width: depth.width, height: depth.height)
        var out = depth
        for index in has.indices where has[index] && !rest[index] && nearest.distance[index] < 16 {
            out.values[index] = depth.values[Int(nearest.index[index])]
        }
        return out
    }

    static func grown(_ mask: [Bool], _ radius: Int, width: Int, height: Int) -> [Bool] {
        FilmPlane(mask, width: width, height: height).largest(radius).values.map { $0 > 0 }
    }
}

/// The work in between: one array for each thing known about a point.
private struct Cut {
    let width: Int
    let height: Int
    let colors: [SIMD3<Float>]
    let depth: FilmPlane
    private(set) var own: [SIMD3<Float>]
    private(set) var ownDepth: [Float]
    private(set) var solid: [Float]
    private(set) var ground: [SIMD3<Float>]
    private(set) var groundDepth: [Float]
    private(set) var behind: [Bool]

    /// An edge is so many points soft to each side.
    private let jump = FilmSwingLayers.jump, soft = 2
    /// For each hidden point the place beside the edge its ground goes on from, and how far away that is.
    private var from: [Int32]
    private var way: [Float]

    init(colors: [SIMD3<Float>], depth: FilmPlane) {
        self.colors = colors
        self.depth = depth
        (width, height) = (depth.width, depth.height)
        (own, ground) = (colors, colors)
        (ownDepth, groundDepth) = (depth.values, depth.values)
        solid = [Float](repeating: 1, count: colors.count)
        behind = [Bool](repeating: false, count: colors.count)
        from = [Int32](repeating: -1, count: colors.count)
        way = [Float](repeating: 1e6, count: colors.count)
    }

    private func grown(_ mask: [Bool], _ radius: Int) -> [Bool] { FilmSwingLayers.grown(mask, radius, width: width, height: height) }
    private func plane(_ values: [Float]) -> FilmPlane { FilmPlane(width: width, height: height, values: values) }

    mutating func takeApart() {
        let edge = depth.spread(1).values.map { $0 > jump }
        guard edge.contains(true) else { return }
        let d = depth.values, near5 = grown(edge, soft + 3), above = depth.largest(soft + 3).values
        // The far side's own first clean points along the edge; what lies hidden goes on from there, mirrored. (Not a slope of the
        // near side that only falls off a little toward its edge.)
        let beyond = depth.largest(soft + 5).values, wide = grown(edge, soft + 5), below = depth.smallest(soft + 5).values
        let rim = d.indices.map { !near5[$0] && wide[$0] && beyond[$0] - d[$0] > jump * 0.6 && d[$0] - below[$0] < jump }
        guard rim.contains(true) else { return }
        look(rim)
        // The mixed points on the far side itself take their ground from the nearest clean one there.
        let nearest = FilmNearest(rim, width: width, height: height)
        for index in d.indices {
            let its = nearest.index[index]
            if near5[index], d[index] - below[index] < jump, above[index] - d[index] > jump * 0.6, abs(d[index] - d[Int(its)]) < jump * 0.8 {
                (from[index], way[index], behind[index]) = (its, nearest.distance[index], true)
            } else {
                behind[index] = from[index] >= 0 && way[index] < opens(index, before: from[index])
            }
        }
        fill(clean: near5.map { !$0 })
        tidy()
        for index in d.indices where behind[index] { groundDepth[index] = min(d[Int(from[index])], d[index]) }
        cutOut(edge)
    }

    /// The nearest place at the edges no nearer to the eye than `level` says, in steps of depth, for each point that has one.
    private mutating func pick(_ rim: [Bool], _ level: [Int32], step: Float) {
        for wanted in Set(level).sorted() where wanted >= 0 {
            let most = Float(wanted) * step + 1e-3
            let found = FilmNearest(rim.indices.map { rim[$0] && depth.values[$0] <= most }, width: width, height: height)
            guard found.index[0] >= 0 else { continue }
            for index in level.indices where level[index] == wanted { (from[index], way[index]) = (found.index[index], found.distance[index]) }
        }
    }

    /// So far from an edge the ground behind a point can come to light, as far as the two lie apart in depth.
    private func opens(_ index: Int, before place: Int32) -> Float {
        min(FilmSwingLayers.reach * (depth.values[index] - depth.values[Int(place)]) + 10, FilmSwingLayers.reach)
    }

    private mutating func look(_ rim: [Bool]) {
        let d = depth.values, step = jump * 0.5, reach = FilmSwingLayers.reach
        // Only what clearly lies behind the point itself.
        pick(rim, d.map { Int32(($0 / step - 1).rounded(.down)) }, step: step)
        // Something in between (a second tree) goes on behind the first one only where nothing far away is about as near, or could
        // come to light there as the camera goes aside: else the edge of what lies in between drew itself out into the sky.
        let (first, firstWay) = (from, way)
        pick(rim, from.map { place in
            // As far away as the sky, which seldom lies at 0 itself.
            guard place >= 0, d[Int(place)] > 3 * jump else { return -1 }
            return d[Int(place)] > 10 * jump ? 6 : d[Int(place)] > 6 * jump ? 3 : 1
        }, step: step)
        for index in from.indices where from[index] >= 0 && first[index] >= 0 {
            let open = min(max(2.2 * firstWay[index] + 8, opens(index, before: from[index])), reach)
            if way[index] >= open { (from[index], way[index]) = (first[index], firstWay[index]) }
        }
        // A few points must not bring something else behind the edge than all those around them.
        for side in [41, 21] {
            let seen = from.indices.map { from[$0] >= 0 && way[$0] < reach ? d[Int(from[$0])] : d[$0] }, usual = plane(seen).usual(side).values
            pick(rim, from.indices.map {
                from[$0] >= 0 && seen[$0] > usual[$0] + step && d[$0] > usual[$0] + jump ? Int32((usual[$0] / step).rounded(.up)) : -1
            }, step: step)
        }
    }

    /// Fills the hidden points from their place beside the edge, mirrored there; farther in calmer, and no seam where two such meet.
    private mutating func fill(clean: [Bool]) {
        let d = depth.values
        var fill = colors, weight = [Float](repeating: 0, count: colors.count)
        for index in colors.indices where behind[index] {
            let its = Int(from[index]), x = Float(index % width), y = Float(index / width), u = Float(its % width), v = Float(its / width)
            weight[index] = 1
            fill[index] = colors[its]
            for share in [Float(1), 0.7, 0.45, 0.25, 0.1] {
                let column = Int((u + (u - x) * share).rounded()), row = Int((v + (v - y) * share).rounded())
                guard column >= 0, column < width, row >= 0, row < height, clean[row * width + column],
                      abs(d[row * width + column] - d[its]) < jump * 0.8 else { continue }
                fill[index] = colors[row * width + column]
                break
            }
        }
        let calm = FilmPullPush.filled(fill, weight, width: width, height: height), red = plane(calm.map(\.x)).soft(2).values
        let green = plane(calm.map(\.y)).soft(2).values, blue = plane(calm.map(\.z)).soft(2).values
        var seam = [Float](repeating: 0, count: colors.count)
        for y in 0..<height {
            for x in 0..<width where behind[y * width + x] {
                let index = y * width + x, here = max(Int(from[index]), 0)
                var bend = (0, 0)
                for other in [index - (x > 0 ? 1 : 0), index + (x < width - 1 ? 1 : 0), index - (y > 0 ? width : 0), index + (y < height - 1 ? width : 0)] {
                    let there = max(Int(from[other]), 0)
                    bend = (bend.0 + there % width - here % width, bend.1 + there / width - here / width)
                }
                if abs(bend.0) + abs(bend.1) > 8 { seam[index] = 1 }
            }
        }
        seam = plane(seam).largest(1).soft(1.2).values
        for index in colors.indices where behind[index] {
            let share = min(max(seam[index] + min(max(way[index] / FilmSwingLayers.reach - 0.5, 0), 0.5), 0), 1)
            ground[index] = fill[index] * (1 - share) + SIMD3(red[index], green[index], blue[index]) * share
        }
    }

    /// Single points that do not belong (a spire's tip the model took for sky) go; where the ground has a grain, it stays.
    private mutating func tidy() {
        let near = grown(behind, 6)
        for side in [31, 15] {
            let red = plane(ground.map(\.x)).usual(side).values, green = plane(ground.map(\.y)).usual(side).values
            let blue = plane(ground.map(\.z)).usual(side).values
            let off = ground.indices.map { ground[$0].off(SIMD3(red[$0], green[$0], blue[$0])) }, grain = plane(off).usual(side).values
            let odd = grown(off.indices.map { near[$0] && off[$0] > 4 * grain[$0] + 0.045 }, 1)
            for index in odd.indices where odd[index] && near[index] && grain[index] < 0.03 && depth.values[max(Int(from[index]), 0)] < 0.5 {
                ground[index] = SIMD3(red[index], green[index], blue[index])
            }
        }
    }

    /// The near side reaches a little over its edge, as solid as each point shows it.
    private mutating func cutOut(_ edge: [Bool]) {
        let d = depth.values, upper = depth.largest(soft).values, lower = depth.smallest(soft).values
        let near = grown(edge, soft), wide = grown(edge, 9), beside = grown(edge, soft + 1), rimAbove = depth.largest(soft + 2).values
        let mixed = d.indices.map { near[$0] && upper[$0] - lower[$0] > jump }
        let inside = d.indices.map { mixed[$0] && d[$0] > (upper[$0] + lower[$0]) / 2 }
        let core = d.indices.map { d[$0] > lower[$0] + jump * 0.5 && !mixed[$0] && wide[$0] ? Float(1) : 0 }
        let front = FilmPullPush.filled(colors, core, width: width, height: height), noise = noise(of: colors)
        let plain = FilmPlane(inside, width: width, height: height).soft(0.7).values, above = depth.largest(3).values
        for index in d.indices {
            if mixed[index] {
                let apart = Self.size(front[index] - ground[index]), shown = Self.size(colors[index] - ground[index])
                let sure = min(max((apart / max(noise[index], 0.02) - 2) / 2, 0), 1), guess = min(max(shown / max(apart, 0.05), 0), 1)
                let share = guess * sure + (inside[index] ? max(plain[index], 0.75) : plain[index] * 0.8) * (1 - sure)
                ownDepth[index] = upper[index]
                solid[index] = share
                own[index] = (ground[index] + (colors[index] - ground[index]) / max(share, 0.4)).clamped(lowerBound: .zero, upperBound: .one)
            } else if beside[index], rimAbove[index] - d[index] > jump * 0.6 {
                // Beyond the edge nothing shows; the near side's depth goes on there, so its cliff lies where nobody sees it.
                solid[index] = 0
                ownDepth[index] = above[index] - d[index] > jump * 0.6 ? above[index] : d[index]
            }
        }
    }

    /// `subject` for the photo and for the ground behind it. At an edge the near side's opacity is in the photo's own already.
    func shared(_ subject: [UInt8]) -> [UInt8] {
        let around = plane(subject.map(Float.init)).largest(soft + 1).values
        // As far away as the sky, or hardly nearer: nothing of that comes before the name.
        let far = FilmSwingLayers.sky(depth, subject)
        let ground = subject.indices.map { index -> Float in
            guard groundDepth[index] > far else { return 0 }
            return Float(behind[index] ? subject[max(Int(from[index]), 0)] : solid[index] < 1 ? 0 : subject[index])
        }
        // (Nor a few points by themselves.)
        let calm = plane(ground).smallest(4).largest(3).values
        var out = [UInt8](repeating: 0, count: subject.count * 2)
        for index in subject.indices {
            let its = solid[index] == 1 ? Float(subject[index]) : depth.values[index] > far ? around[index] : 0
            out[index * 2] = UInt8(min(max(its, 0), 255))
            out[index * 2 + 1] = UInt8(calm[index])
        }
        return out
    }

    private static func size(_ color: SIMD3<Float>) -> Float { (color * color).sum().squareRoot() }

    var busy: Double {
        let noise = noise(of: ground)
        return behind.indices.reduce(0) { $0 + (behind[$1] && groundDepth[$1] > 0.15 ? Double(noise[$1]) : 0) } / Double(max(behind.count, 1))
    }

    /// How much a picture's points differ from each other, around each one.
    private func noise(of colors: [SIMD3<Float>]) -> [Float] {
        let red = plane(colors.map(\.x)).soft(3).values, green = plane(colors.map(\.y)).soft(3).values, blue = plane(colors.map(\.z)).soft(3).values
        let off = colors.indices.map { index -> Float in
            let d = colors[index] - SIMD3(red[index], green[index], blue[index])
            return (d * d).sum()
        }
        return plane(off).soft(4).values.map { max($0, 0).squareRoot() }
    }
}

/// Fills a picture's empty points from those around them, near ones counting most: ever smaller pictures of it, and back.
enum FilmPullPush {
    static func filled(_ colors: [SIMD3<Float>], _ weight: [Float], width: Int, height: Int) -> [SIMD3<Float>] {
        var levels = [Level(width: width, height: height, points: colors.indices.map { SIMD4(colors[$0] * weight[$0], weight[$0]) })]
        while let last = levels.last, min(last.width, last.height) > 2 { levels.append(last.smaller()) }
        var out = levels.removeLast().settled()
        while let level = levels.popLast() { out = level.filled(from: out) }
        return out.points.map { SIMD3($0.x, $0.y, $0.z) }
    }

    private struct Level {
        var width: Int
        var height: Int
        /// A colour times how much it counts, and that.
        var points: [SIMD4<Float>]

        func smaller() -> Level {
            let columns = (width + 1) / 2, rows = (height + 1) / 2
            var out = [SIMD4<Float>](repeating: .zero, count: columns * rows)
            for y in 0..<rows {
                let above = 2 * y * width, under = min(2 * y + 1, height - 1) * width
                for x in 0..<columns {
                    let left = 2 * x, right = min(2 * x + 1, width - 1)
                    let mean = (points[above + left] + points[above + right] + points[under + left] + points[under + right]) / 4
                    out[y * columns + x] = mean * (min(1, mean.w * 4) / max(mean.w, 1e-6))
                }
            }
            return Level(width: columns, height: rows, points: out)
        }

        func settled() -> Level { Level(width: width, height: height, points: points.map { $0 / max($0.w, 1e-6) }) }

        /// Its own points where it has them, else those of the next smaller one.
        func filled(from small: Level) -> Level {
            var out = self
            for y in 0..<height {
                let v = max((Float(y) - 0.5) / 2, 0), above = min(Int(v), small.height - 1), under = min(above + 1, small.height - 1), fy = v - Float(above)
                for x in 0..<width {
                    let index = y * width + x, open = 1 - points[index].w
                    guard open > 0 else { continue }
                    let u = max((Float(x) - 0.5) / 2, 0), left = min(Int(u), small.width - 1), right = min(left + 1, small.width - 1), fx = u - Float(left)
                    let top = small.points[above * small.width + left] * (1 - fx) + small.points[above * small.width + right] * fx
                    let bottom = small.points[under * small.width + left] * (1 - fx) + small.points[under * small.width + right] * fx
                    out.points[index] += (top * (1 - fy) + bottom * fy) * open
                }
            }
            return out
        }
    }
}
