import Foundation

/// The film's beginning in the album, picture by picture: everything the app draws at one moment (`TravelBookFrame`), worked out from the
/// time alone. The country comes in when it is ready (`country`), the first place's exact spot with the film.
public struct TravelBookOpening: Sendable {
    /// Where the dive ends, so that Apple's map can go on from there: the first place on the page, and Apple's camera over it in the
    /// book's points.
    public struct Landing: Hashable, Sendable {
        public var x: Double
        public var z: Double
        public var distance: Double
        public var tilt: Double
        public var turn: Double
        /// How far under the screen's middle the place lies, in points of a screen 874 tall.
        public var below: Double

        public init(x: Double, z: Double, distance: Double, tilt: Double, turn: Double, below: Double) {
            (self.x, self.z, self.distance, self.tilt, self.turn, self.below) = (x, z, distance, tilt, turn, below)
        }

        var view: TravelBookView {
            var view = TravelBookView(distance: distance, tilt: tilt, turn: turn, x: x, z: z, y: 0)
            view.lens = 30
            view.below = below
            return view
        }

        /// Over the middle of the trip's part of the page, before the film is there.
        static let middle = Landing(x: 60, z: 0, distance: 90, tilt: 12, turn: 0, below: 0)
    }

    public let score: TravelBookScore
    /// The start page's stage the album begins at (`TravelBookScore.fromStage`).
    public let stage: TravelBookCover.Stage?
    /// The trip's photo on the cover; nil: gold words alone.
    public var photo: TravelBookCover.Photo?
    public var country: TravelBookCountry?
    public var landing: Landing { didSet { path = Self.path(score, stage, landing: landing) } }
    /// Finer pictures of the first place: how wide each is on the page, from wide to narrow.
    public var sides: [Double] = []
    /// Whether there is a picture of the country; without one it keeps the colours of the paper and its heights.
    public var hasPicture = false
    /// What stands on the pages, and which of the living photos (`TravelBookPicture.living`) can be shown by now.
    public var pages: TravelBookPages?
    public var living: Set<TravelBookPicture> = []
    /// Those of them with a motion of their own (a video, a Live Photo); the others are looked at from a little nearer.
    public var moving: Set<TravelBookPicture> = []
    private var path: TravelBookPath

    /// How the country is looked at while its name is read: photos and letters are placed for it.
    static let looking = TravelBookView(distance: 1_340, tilt: 58, turn: 27, x: -11, z: -41, y: 26)

    public init(score: TravelBookScore, stage: TravelBookCover.Stage? = nil, landing: Landing? = nil) {
        (self.score, self.stage) = (score, score.fromStage ? stage : nil)
        self.landing = landing ?? .middle
        path = Self.path(score, self.stage, landing: self.landing)
    }

    private static func path(_ score: TravelBookScore, _ stage: TravelBookCover.Stage?, landing: Landing) -> TravelBookPath {
        typealias Key = TravelBookPath.Key
        let open = score.opens.lowerBound
        var keys = [Key(-0.3, 1_230, 50, -24, 281, -29, 14), Key(0, 1_230, 50, -24, 281, -29, 14), Key(open, 1_480, 46, -17, 279, -22, 10)]
        if let view = stage?.view(leaves: score.leaves) {
            // Up from the photo until the whole album is seen; it goes on into the cover's opening without a stop.
            keys = [Key(-0.3, view), Key(0, view), Key(open * 2.05 / TravelBookScore.opensAt, 1_960, 41, -14, 309, -3, 10)]
        }
        if score.version == .long {
            keys += [Key(open + 2, 2_060, 37, -6, 235, 0, 14), Key(score.turns[0], 1_960, 36, -4, 239, 0, 14)]
            for turn in score.turns.dropLast() {
                keys += [Key(turn + 1.6, 2_060, 35, 1, -241, 0, 14), Key(turn + 2.65, 1_990, 35, 2, -253, 0, 14),
                         Key(turn + 3.75, 2_030, 35, -3, 251, 0, 14), Key(turn + 5, 1_950, 35.5, -4, 259, 0, 14)]
            }
        }
        func at(_ land: Double) -> Double { score.rises + land / score.pace }
        // The dive goes to the first place, wherever on the page it lies.
        let x = landing.x, z = landing.z
        keys += [Key(at(-0.2), 2_070, 45, 3, 19, 0, 18), Key(at(1.7), 1_570, 58, 14, -6, -19, 30), Key(at(3.9), 1_340, 58, 27, -11, -41, 26),
                 Key(at(5), 1_235, 60, 31, TravelBook.mix(-11, x, 0.12), TravelBook.mix(-41, z, 0.5), 26),
                 Key(at(5.8), max(1_060, landing.distance * 1.7), 63, 28, TravelBook.mix(-11, x, 0.4), TravelBook.mix(-41, z, 0.7), 26),
                 Key(at(6.7), max(520, landing.distance * 1.45), 64, 14 + landing.turn * 0.2, TravelBook.mix(-11, x, 0.9), TravelBook.mix(-41, z, 0.95), 24),
                 Key(at(7.5), max(205, landing.distance * 1.15), 48, landing.turn * 0.7, x, z, 10),
                 Key(at(7.9), landing.distance, landing.tilt, landing.turn, x, z, 0), Key(at(9.4), landing.distance * 0.9, landing.tilt, landing.turn, x, z, 0)]
        return TravelBookPath(keys)
    }

    // MARK: One picture

    /// `drift`: the clouds' own time (`TravelBookClock`). `aspect`: the screen's width for its height.
    public func frame(at time: Double, clock: TravelBookClock, aspect: Double) -> TravelBookFrame {
        let land = score.land(time)
        var view = path.view(at: time)
        view.lens = TravelBook.mix(TravelBookView.draftLens, 30, TravelBook.smooth(6, 7.8, land))
        view.below = landing.below * TravelBook.smooth(7, 7.8, land)
        var frame = TravelBookFrame(view: view)
        frame.leaves = leaves(at: time)
        frame.values = values(at: time, land: land, drift: clock.drift, view: view, aspect: aspect)
        frame.veil = veil(at: time, land: land, clock: clock, view: view, aspect: aspect)
        frame.showsLand = true
        let page = land < -0.28
        frame.draws = Self.furniture + book(at: time) + (page ? sheets + lively(at: time) : []) + (page ? [] : things(land, turn: view.turn))
        return frame
    }

    private func leaves(at time: Double) -> [[TravelBookCorner]] {
        (0..<score.leaves).map { index in
            let rest = TravelBook.rest(index, of: score.leaves)
            return TravelBookMesh.leaf(TravelBook.Leaf(turned: score.turned(index, at: time), right: rest.right, left: rest.left))
        }
    }

    private var sheets: [TravelBookDraw] {
        let last = score.leaves - 1
        return (0..<score.leaves).flatMap { index in
            [TravelBookDraw(.leaf(index, back: false), [TravelBookItem(.identity, .page)], picture: .front(index)),
             TravelBookDraw(.leaf(index, back: true), [TravelBookItem(.identity, .page, first: 1, second: index == last ? 1 : 0)],
                            picture: index == last ? nil : .back(index))]
        }
    }

    /// While a photo on a page lives, by the album's time.
    public func life(leaf: Int, back: Bool, print: Int) -> ClosedRange<Double> {
        let shown = back ? score.leftPage(leaf) : score.rightPage(leaf), from = shown.lowerBound + (back ? 0.3 * Double(print) : 0)
        return from...max(from, shown.upperBound)
    }

    /// The photos on the open pages that live just now: they come up a little, move, and lie still again before the page turns.
    private func lively(at time: Double) -> [TravelBookDraw] {
        guard let pages else { return [] }
        func made(_ page: TravelBookPage, _ leaf: Int, back: Bool) -> [TravelBookDraw] {
            page.prints.enumerated().compactMap { number, print in
                let picture = TravelBookPicture.living(leaf: leaf, back: back, print: number), life = life(leaf: leaf, back: back, print: number)
                let (from, to) = (life.lowerBound, life.upperBound)
                let up = TravelBook.smooth(from, from + 0.9, time) * (1 - TravelBook.smooth(to - 0.35, to, time))
                guard print.lives, up > 0.002, living.contains(picture) else { return nil }
                let wide = TravelBookPage.width, tall = TravelBookPage.height
                let part = SIMD4(Float(print.x / wide), Float(print.y / tall), Float(print.width / wide), Float(print.height / tall))
                // Nearer and a little aside, slowly, for as long as it is looked at; a photo that moves by itself is shown as it is.
                let share = moving.contains(picture) ? 0 : (time - from) / max(to - from, 1)
                let near: SIMD3<Float> = [Float(0.014 * sin(share * .pi / 2)), Float(-0.008 * share), Float(1 + 0.07 * share)]
                let item = TravelBookItem(.identity, .living, colour: near, rough: Float(print.turn), first: back ? 1 : 0, second: Float(up), part: part)
                return TravelBookDraw(.leaf(leaf, back: back), [item], picture: picture, casts: false)
            }
        }
        return pages.right.indices.flatMap { made(pages.right[$0], $0, back: false) } + pages.left.indices.flatMap { made(pages.left[$0], $0, back: true) }
    }

    private func values(at time: Double, land: Double, drift: Double, view: TravelBookView, aspect: Double) -> TravelBookValues {
        var values = TravelBookValues()
        values.sight = view.projection(aspect: aspect)
        let middle = view.x, reach = TravelBook.mix(820, 620, TravelBook.smooth(-0.3, 0.7, land))
        values.sunlight = TravelBookSun.sight(x: middle, z: 0, reach: reach)
        values.eye = view.axes.eye.four(Float(time))
        values.sun = TravelBookSun.towards.four(0.8)
        let clear = TravelBook.smooth(7.45, 7.85, land)
        values.wind = SIMD4(Float(sin(drift * 0.9) * 9 + sin(drift * 2.3) * 3 + 40), Float(cos(drift * 0.7) * 7), Float(clear), 0)
        let shrink = TravelBook.mix(1, country?.relief.trueShare ?? 1, TravelBook.smooth(6.1, 7.7, land))
        values.land = SIMD4(Float(max(0, (land - 0.05) * 0.6)), Float(country == nil ? 0 : shrink), Float(TravelBook.smooth(0, 2.8, land)),
                            Float(TravelBook.smooth(5.9, 7.8, land) * (Double(max(sides.count, 1)) * 0.42 + 0.3)))
        let turned = (score.turns.last ?? 0) + TravelBookScore.turnSeconds
        // No line without a country: with nothing to say where it runs, the whole open page glowed (Z823).
        values.way = SIMD4(Float(country == nil ? 0 : TravelBook.smooth(1.7, 5.2, land) * 1.02), Float(1 - TravelBook.smooth(6.6, 7.4, land)),
                           time < turned ? 1 : 0,
                           Float(1 - clear))
        values.place = SIMD4(Float(landing.x), Float(landing.z), Float(sides.count), hasPicture ? 1 : 0)
        for (index, side) in sides.prefix(8).enumerated() { values.sides[index] = Float(side) }
        let way = stage == nil ? nil : score.way(time)
        values.cover = TravelBookCover.look(photo, way: way)
        if let way { values.tear.y = Float(TravelBook.mix(-500, 800, TravelBook.smooth(0.35, 1.75, way))) }
        return values
    }

    private func veil(at time: Double, land: Double, clock: TravelBookClock, view: TravelBookView, aspect: Double) -> TravelBookVeil {
        var veil = TravelBookVeil()
        let since = clock.drift - max(score.cut - 1.5, 0)
        // Slowly at first, then faster into the clouds, and evenly on while the album waits in them.
        let depth = since < 0 ? 0.62 * since : since < 1.5 ? 0.62 * since + 0.24 * since * since : 0.62 * 1.5 + 0.54 + (since - 1.5) * 1.34
        veil.clouds = SIMD4(Float(clock.cloud), Float(depth + 40), Float(clock.clearing), time > score.cut ? 0 : 1)
        // From the stage the first picture is the photo as it is: neither dark at first nor darker at its edges.
        let way = stage == nil ? nil : score.way(time), edges = way.map { TravelBook.smooth(0.15, 1.5, $0) } ?? 1
        veil.tone = SIMD4(Float(edges * (1 - TravelBook.smooth(7, 7.85, land))), Float(way == nil ? TravelBook.smooth(-0.1, 0.8, time) : 1), Float(aspect),
                          Float(Int(clock.drift * 60) % 977))
        let lens = 0.0046 * TravelBook.smooth(3, 40, view.tilt) * (1 - TravelBook.smooth(7, 7.8, land))
        veil.focus = SIMD4(Float(lens * view.distance), Float(view.reach), Float(view.reach * tan(view.lens / 2 * .pi / 180)), 0)
        return veil
    }

    // MARK: The table and the book

    static let linen = SIMD3<Float>(0.006, 0.044, 0.054)
    static let edges = SIMD3<Float>(0.83, 0.77, 0.66)

    static func box(x: Double, y: Double, size: Vector3, _ material: TravelBookItem.Material, colour: SIMD3<Float>, rough: Float = 0.85) -> TravelBookItem {
        TravelBookItem(.thing(at: Vector3(x: x, y: y, z: 0), scale: size), material, colour: colour, rough: rough)
    }

    static let furniture: [TravelBookDraw] = {
        let wide = TravelBook.pageWidth, tall = TravelBook.pageHeight + TravelBook.coverTall, table = TravelBook.table
        return [
            TravelBookDraw(.shape(.ground), [TravelBookItem(.thing(at: Vector3(x: 0, y: table - 0.5, z: 0), scale: Vector3(x: 16_000, y: 1, z: 16_000)),
                                                            .table, rough: 0.72)], casts: false),
            TravelBookDraw(.shape(.box), [
                box(x: wide / 2, y: (table + 5 - 1.5) / 2, size: Vector3(x: wide, y: -table - 6.5, z: TravelBook.pageHeight), .edges, colour: edges,
                    rough: 0.9),
                box(x: wide / 2 + 6, y: table + 2.5, size: Vector3(x: wide + TravelBook.coverOver, y: 5, z: tall), .linen, colour: linen),
                box(x: 0, y: table + 5, size: Vector3(x: 14, y: 12, z: tall), .linen, colour: linen),
            ]),
        ]
    }()

    /// The cover on its way over, and the pages that lie on the left by now.
    private func book(at time: Double) -> [TravelBookDraw] {
        let table = TravelBook.table, even = TravelBook.smooth(score.opens.lowerBound, score.opens.upperBound, time)
        let open = FlightPace.smoothstep(even) * 0.4 + even * 0.6, angle = open * .pi
        let lies = TravelBook.mix(TravelBook.closed(score.leaves), table + 5.1, open)
        var things = [Self.cover(angle: angle, y: lies)]
        let turned = (0..<score.leaves).map { min(max((score.turned($0, at: time) - 0.98) / 0.02, 0), 1) }.reduce(0, +) / Double(score.leaves)
        if turned > 0.01 {
            let high = (-1.2 - table - 8) * turned
            things.append(Self.box(x: -TravelBook.pageWidth / 2, y: table + 8 + high / 2,
                                   size: Vector3(x: TravelBook.pageWidth, y: high, z: TravelBook.pageHeight), .edges, colour: Self.edges, rough: 0.9))
        }
        return [TravelBookDraw(.shape(.box), things)]
    }

    /// The cover turned by `angle` around the spine, 0 closed.
    static func cover(angle: Double, y: Double) -> TravelBookItem {
        let wide = TravelBook.pageWidth + TravelBook.coverOver, thick = TravelBook.coverThick
        let along = Vector3(x: cos(angle), y: sin(angle), z: 0), up = Vector3(x: -sin(angle), y: cos(angle), z: 0)
        let middle = Vector3(x: 0, y: y, z: 0) + along * (wide / 2) + up * (thick / 2)
        return TravelBookItem(.placed(along * wide, up * thick, Vector3(x: 0, y: 0, z: TravelBook.pageHeight + TravelBook.coverTall), at: middle), .cover,
                              colour: linen)
    }

    // MARK: The country

    /// What stands in the country at `land` seconds after it began to rise.
    private func things(_ land: Double, turn: Double) -> [TravelBookDraw] {
        guard let country else { return [] }
        let gone = 1 - TravelBook.smooth(7.1, 7.75, land)
        let shrink = TravelBook.mix(1, country.relief.trueShare, TravelBook.smooth(6.1, 7.7, land))
        return country.draws(land, turn: turn, gone: gone, falls: 1) { shrink * TravelBook.spring((land - 0.05) * 0.6 - abs($0) / 620 * 0.42) }
    }
}

/// The evening sun over the table, always from the same side.
enum TravelBookSun {
    static let towards = Vector3(x: -1, y: 0.8, z: -0.62).normalized

    /// The sun's own picture of the album around (x, z), `reach` points to each side.
    static func sight(x: Double, z: Double, reach: Double) -> TravelBookMatrix {
        let back = towards, right = Vector3(x: 0, y: 1, z: 0).cross(back).normalized, up = back.cross(right), eye = Vector3(x: x, y: 0, z: z) + back * 2_200
        let near = 500.0, far = 4_200.0, depth = 1 / (near - far), wide = 1 / reach
        return TravelBookMatrix(
            SIMD4(Float(right.x * wide), Float(up.x * wide), Float(back.x * depth), 0),
            SIMD4(Float(right.y * wide), Float(up.y * wide), Float(back.y * depth), 0),
            SIMD4(Float(right.z * wide), Float(up.z * wide), Float(back.z * depth), 0),
            SIMD4(Float(-right.dot(eye) * wide), Float(-up.dot(eye) * wide), Float(-back.dot(eye) * depth + near * depth), 1))
    }
}
