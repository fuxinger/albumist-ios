import Foundation

/// The film's end in the album, picture by picture: the map of the film's last picture lies in the album as its double page, the country
/// rises once more, the album closes, and then it comes apart into the trip's photos and videos, which fly off into an evening photo of the
/// trip. Up to five of them come back over the closing titles. The times are those of the accepted draft
/// (`schluss-1-album-loest-sich-auf.mp4`), in seconds from the film's last picture.
public struct TravelBookFarewell: Sendable {
    /// Where a photo that comes back lands on the screen, in points: its middle and its size.
    public struct Landing: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            (self.x, self.y, self.width, self.height) = (x, y, width, height)
        }
    }

    /// The country as in the opening (`TravelBookCountry`), without its name.
    public var country: TravelBookCountry?
    /// How many different small photos there are (at most `kinds`), the shapes of the big ones, and that of the evening photo (nil: a
    /// painted evening sky).
    public var small: Int
    public var big: [Double]
    public var evening: Double?
    public var landings: [Landing]
    /// The screen, and where the closing titles begin on it.
    public let width: Double
    public let height: Double
    public let titlesTop: Double
    let start: TravelBookView
    private let path: TravelBookPath
    private let pieces: [Piece]
    private let heroes: [Hero]
    private let backs: [SIMD3<Double>]

    /// The film's picture gives way to the page in this time, the album closes, breaks up, and everything has landed.
    static let closes = 4.45...6.05
    static let breaks = 7.35
    static let columns = 10, rows = 14
    /// Photos in the picture of the small ones: eight by eight.
    public static let kinds = 64
    public static let mostBig = 5
    static let evenings = 8.7...11.75
    static let returns = 12.35
    /// The closing titles' lines, and the buttons, begin to show.
    public static let titles = [13.2, 13.4, 13.75]
    public static let buttons = 14.2
    /// Everything stands; the evening goes on moving a little for as long as it is looked at.
    public static let seconds = 15.1
    /// When each big photo leaves the album.
    public static let bigStarts = [7.75, 8.35, 8.95, 9.5, 10.05]
    /// So long a large one is near enough to be seen moving.
    public static let bigStay = 3.6

    /// `start`: the film's last camera over the page (`TravelBookOpening.Landing` is the same for its first).
    public init(start: TravelBookOpening.Landing, width: Double, height: Double, titlesTop: Double, small: Int, big: [Double], evening: Double?,
                landings: [Landing], seed: Int) {
        (self.width, self.height, self.titlesTop, self.small) = (width, height, titlesTop, max(min(small, Self.kinds), 1))
        (self.big, self.evening, self.landings) = (Array(big.prefix(Self.mostBig)), evening, landings)
        self.start = start.view
        typealias Key = TravelBookPath.Key
        path = TravelBookPath([
            Key(0, start.distance, start.tilt, start.turn, start.x, start.z, 0), Key(0.75, start.distance, start.tilt, start.turn, start.x, start.z, 0),
            Key(3, 2_560, 46, -8, -11, -12, 16), Key(4, 2_640, 49, -12, 4, -12, 18), Key(6, 2_560, 43, -11, 269, 3, 14), Key(7.3, 2_120, 37, -14, 316, 3, 14),
            Key(8.5, 2_240, 50, -10, 316, -17, 150), Key(9.7, 2_360, 76, -5, 294, -137, 640), Key(10.9, 2_400, 96, -1, 279, -437, 1_120),
            Key(12.4, 2_400, 101, 1, 279, -637, 1_310), Key(18.5, 2_400, 102.5, 1.5, 279, -637, 1_350), Key(30, 2_400, 102.5, 1.5, 279, -637, 1_350),
        ])
        var dice = TravelBookDice(seed)
        pieces = Self.pieces(kinds: self.small, dice: &dice)
        heroes = Self.heroes(self.big.count, dice: &dice)
        backs = landings.map { _ in SIMD3(dice.roll(), dice.roll(), dice.roll()) }
    }

    // MARK: One picture

    public func frame(at time: Double) -> TravelBookFrame {
        let shake = time > Self.closes.upperBound - 0.05 ? time - Self.closes.upperBound + 0.05 : 0
        var view = path.view(at: time)
        view.lens = TravelBook.mix(start.lens, TravelBookView.draftLens, TravelBook.smooth(0.75, 3, time))
        view.below = start.below * (1 - TravelBook.smooth(0.75, 3, time))
        view.y += exp(-shake * 7) * sin(shake * 46) * 5
        var frame = TravelBookFrame(view: view)
        let fold = Self.fold(time), eye = Eye(view, width: width, height: height)
        frame.values = values(at: time, view: view, fold: fold)
        frame.veil = veil(at: time, view: view)
        frame.showsLand = time < 6.2
        frame.showsSky = time > Self.evenings.lowerBound
        var draws: [TravelBookDraw] = []
        if time < 11.7 { draws += book(at: time, fold: fold) }
        if time < 5, let country { draws += things(country, at: time, turn: view.turn) }
        if time > Self.evenings.lowerBound { draws += sky(at: time, eye: eye) }
        if time > Self.breaks - 0.02 { draws.append(flying(at: time, eye: eye)) }
        draws += living(at: time, eye: eye) + returning(at: time, eye: eye)
        frame.draws = draws
        return frame
    }

    /// How far the left half has closed (0 ... pi): slowly first, falling, and it lands softly.
    static func fold(_ time: Double) -> Double {
        let u = min(max((time - closes.lowerBound) / (closes.upperBound - closes.lowerBound), 0), 1)
        return .pi * min(pow(u, 1.7) * (1 - u) + u * (1 - pow(1 - u, 1.5)), 1)
    }

    private func values(at time: Double, view: TravelBookView, fold: Double) -> TravelBookValues {
        var values = TravelBookValues()
        let aspect = width / height, clear = 1 - TravelBook.smooth(0.55, 1.9, time)
        values.sight = view.projection(aspect: aspect)
        values.sunlight = TravelBookSun.sight(x: TravelBook.mix(0, 316, TravelBook.smooth(4.4, 6, time)), z: 0, reach: 820)
        values.eye = view.axes.eye.four(Float(time))
        values.sun = TravelBookSun.towards.four(0.8)
        values.wind = SIMD4(Float(sin(time * 0.9) * 9 + sin(time * 2.3) * 3 + 40), Float(cos(time * 0.7) * 7), Float(clear), 0)
        values.land = SIMD4(Float(max(0, (time - 1.15) * 0.62)), Float(country == nil ? 0 : 1 - TravelBook.smooth(3.95, 4.6, time)), 1, 0)
        values.way = SIMD4(1.02, 1, 0, Float(1 - clear))
        values.place = SIMD4(0, 0, 0, 1)
        values.tear = SIMD4(Float(max(time - Self.breaks, 0)), Float(TravelBook.mix(-700, 800, TravelBook.smooth(6.15, 7.35, time))), Float(fold), 0)
        values.dust.w = Float(TravelBook.smooth(10.6, 12.2, time) * 0.42)
        values.film = start.projection(aspect: aspect)
        values.rim = SIMD4(time < 2.6 ? 1 : 0, Float(TravelBook.mix(780, -60, TravelBook.smooth(0.3, 2, time))), Float(clear), 0)
        return values
    }

    private func veil(at time: Double, view: TravelBookView) -> TravelBookVeil {
        var veil = TravelBookVeil()
        veil.clouds = SIMD4(0, 0, 0, 1)
        let edges = TravelBook.smooth(0.6, 2.2, time) * (1 - TravelBook.smooth(10.8, 12, time))
        veil.tone = SIMD4(Float(edges), 1, Float(width / height), Float(Int(time * 60) % 977))
        let lens = 0.0024 * TravelBook.smooth(3, 40, view.tilt) * TravelBook.mix(1, 0.12, TravelBook.smooth(7.6, 9, time)) * TravelBook.smooth(0.6, 2.2, time)
        veil.focus = SIMD4(Float(lens * view.distance), Float(view.reach), Float(view.reach * tan(view.lens / 2 * .pi / 180)), 0)
        veil.night = SIMD4(Float(0.74 * TravelBook.smooth(12.3, 13.6, time)), Float((titlesTop - 146) / height), Float((titlesTop + 99) / height), 0)
        return veil
    }

    // MARK: The album

    /// The left half, turned over the spine by `fold`.
    private static func folded(_ item: TravelBookItem, _ fold: Double) -> TravelBookItem {
        let c = Float(cos(fold)), s = Float(sin(fold)), spine: Float = 0.6
        func turned(_ v: SIMD4<Float>) -> SIMD4<Float> {
            let y = v.y - spine * v.w
            return SIMD4(v.x * c + y * s, spine * v.w - v.x * s + y * c, v.z, v.w)
        }
        var item = item
        item.place = TravelBookMatrix(turned(item.place.x), turned(item.place.y), turned(item.place.z), turned(item.place.w))
        return item
    }

    private func book(at time: Double, fold: Double) -> [TravelBookDraw] {
        let table = TravelBook.table, closing = fold / .pi
        var draws = [TravelBookOpening.furniture[0]]
        guard time < 9.4 else { return draws }
        let high = -1.2 - table - 8, tall = TravelBook.pageHeight + TravelBook.coverTall
        draws.append(TravelBookDraw(.shape(.box), TravelBookOpening.furniture[1].items.dropLast() + [
            // The spine stands up as the album closes.
            TravelBookOpening.box(x: 0, y: table + TravelBook.mix(5, 17, TravelBook.smooth(0.35, 1, closing)),
                                  wide: 14 * TravelBook.mix(1, 0.72, closing), high: 12 * TravelBook.mix(1, 2.75, TravelBook.smooth(0.35, 1, closing)),
                                  deep: tall, .linen, colour: TravelBookOpening.linen),
            Self.folded(TravelBookOpening.box(x: -TravelBook.pageWidth / 2, y: table + 8 + high / 2, wide: TravelBook.pageWidth, high: high,
                                              deep: TravelBook.pageHeight, .edges, colour: TravelBookOpening.edges, rough: 0.9), fold),
            Self.folded(TravelBookOpening.cover(angle: .pi, y: table + 5.1), fold),
        ], casts: time < Self.breaks))
        return draws
    }

    /// The upper face of the closed cover.
    static let top = 0.6 + (0.6 - TravelBook.table - 5.1) + TravelBook.coverThick

    private func things(_ country: TravelBookCountry, at time: Double, turn: Double) -> [TravelBookDraw] {
        let gone = 1 - TravelBook.smooth(3.75, 4.35, time), falls = 1 - TravelBook.smooth(3.95, 4.6, time)
        // The draft lets things come up faster here than in the opening; one clock for all of them does.
        let land = time < 0.95 ? 0 : 1 + (time - 1.4) * 1.45
        return country.draws(land, turn: turn, gone: gone, falls: 0) { falls * TravelBook.spring((time - 1.15) * 0.62 - abs($0) / 620 * 0.42) }
    }

    // MARK: The pieces

    struct Piece: Hashable, Sendable {
        var x: Double, z: Double, y: Double, starts: Double, layer: Int, photo: Int
        var chance: SIMD8<Double>
    }

    /// When the piece of the cover in this column and row leaves, counted from `breaks`: from the lower right to the upper left. The shader
    /// takes the same pieces out of the album (`flownAfter`).
    static func starts(_ column: Int, _ row: Int) -> Double {
        let u = (Double(column) + 0.5) / Double(columns), v = (Double(row) + 0.5) / Double(rows), spread = Double(column) * 0.618 + Double(row) * 0.382
        return 1.35 * pow(((1 - u) * 0.55 + (1 - v) * 0.75) / 1.3, 1.15) + 0.16 * (spread - spread.rounded(.down))
    }

    private static let pieceWide = 63.2, pieceTall = 66.0

    private static func pieces(kinds: Int, dice: inout TravelBookDice) -> [Piece] {
        var made: [Piece] = []
        for layer in 0..<3 {
            for row in 0..<rows {
                for column in 0..<columns {
                    let later = layer == 0 ? 0 : Double(layer) * 0.3 + 0.18 * dice.roll()
                    var chance = SIMD8<Double>()
                    for index in 0..<8 { chance[index] = index < 5 ? dice.roll() : dice.roll(-1, 1) + dice.roll(-1, 1) }
                    made.append(Piece(x: (Double(column) + 0.5) * pieceWide, z: -462 + (Double(row) + 0.5) * pieceTall,
                                      y: layer == 0 ? top - 0.5 : layer == 1 ? 6 : -6, starts: breaks + starts(column, row) + later, layer: layer,
                                      photo: min(Int(dice.roll() * Double(kinds)), kinds - 1), chance: chance))
                }
            }
        }
        return made
    }

    /// The way the swarm flies: up from the table and off into the evening.
    private static let flight: [(time: Double, at: Vector3)] = [
        (8.2, 316, 520, 0), (9.4, 399, 1_050, -377), (10.6, 59, 1_640, -1_737), (12, 619, 2_700, -4_137), (13.6, 59, 3_900, -7_037),
        (15.4, 619, 5_400, -10_437), (17.4, 219, 6_900, -14_437), (20, 699, 8_800, -19_437),
    ].map { ($0.0, Vector3(x: $0.1, y: $0.2, z: $0.3)) }

    private static func swarm(_ time: Double) -> Vector3 {
        var index = 0
        while index < flight.count - 2, time > flight[index + 1].time { index += 1 }
        let from = flight[index], to = flight[index + 1], span = to.time - from.time, u = min(max((time - from.time) / span, 0), 1.6)
        let before = flight[max(index - 1, 0)], after = flight[min(index + 2, flight.count - 1)], change = to.at - from.at
        let start = index > 0 ? (to.at - before.at) * (span / (to.time - before.time)) : change * 0.6
        let end = index + 2 < flight.count ? (after.at - from.at) * (span / (after.time - from.time)) : change
        let two = u * u, three = two * u
        return from.at * (2 * three - 3 * two + 1) + start * (three - 2 * two + u) + to.at * (3 * two - 2 * three) + end * (three - two)
    }

    private static func inSwarm(_ time: Double, starts: Double, _ chance: SIMD8<Double>) -> Vector3 {
        let own = max(8.2, time - (starts - breaks) * 0.45 - 0.7 * chance[1]), at = swarm(own), wide = 180 + 95 * pow(max(0, own - 8.2), 1.25)
        return at + Vector3(x: chance[5] * wide + sin(time * 1.7 + chance[2] * 6.3) * 26, y: chance[6] * wide * 0.55 + sin(time * 2.1 + chance[3] * 6.3) * 22,
                            z: chance[7] * wide * 1.5)
    }

    private func flying(at time: Double, eye: Eye) -> TravelBookDraw {
        let items = pieces.map { piece -> TravelBookItem in
            let age = time - piece.starts, r = piece.chance
            var place = Vector3(x: piece.x, y: piece.y, z: piece.z), turn = TravelBookTurn.none, size = 1.0, bend = 0.0, thick = 1.0
            if age > 0 {
                let aside = piece.x - 316, away = hypot(aside, piece.z), angle = atan2(piece.z, aside) + 0.62 * pow(age, 1.25) * (0.7 + 0.6 * r[2])
                let far = away * (1 + 0.12 * age) + 70 * age * r[1], joins = TravelBook.smooth(0.9, 2.7, age)
                place = Vector3(x: 316 + far * cos(angle), y: piece.y + 210 * pow(age, 1.55) * (0.75 + 0.5 * r[3]), z: far * sin(angle))
                if joins > 0 { place = place + (Self.inSwarm(time, starts: piece.starts, r) - place) * joins }
                let loose = TravelBook.smooth(0.2, 1.2, age)
                let sways = TravelBookTurn(x: sin(time * 2.3 + r[0] * 6.3) * 0.42 * loose, y: sin(time * 1.3 + r[2] * 6.3) * 0.30 * loose,
                                           z: sin(time * 1.9 + r[4] * 6.3) * 0.55 * loose)
                turn = TravelBookTurn.none.towards(eye.photoTurn(at: place) * sways, share: TravelBook.smooth(0, 0.95, age))
                size = TravelBook.mix(1, 1.45, TravelBook.smooth(0.1, 1.2, age))
                thick = TravelBook.mix(1, 64.6, TravelBook.smooth(0, 0.5, age)) * size
                bend = sin(time * (7 + 4 * r[1]) + r[3] * 6.3) * 0.30 * TravelBook.smooth(0.4, 1.6, age) * TravelBook.smooth(0, 0.5, age)
            }
            let axes = turn.axes
            return TravelBookItem(.placed(axes.0 * (Self.pieceWide * size), axes.1 * thick, axes.2 * (Self.pieceTall * size), at: place), .card,
                                  colour: TravelBookOpening.linen, rough: 0.7, first: Float(piece.layer), second: Float(bend),
                                  part: SIMD4(Float(piece.photo), Float(small), Float(piece.x - 316), Float(piece.z)))
        }
        return TravelBookDraw(.shape(.card), items, picture: .cards, casts: time < 11)
    }

    // MARK: The big photos

    private struct Hero: Hashable, Sendable {
        var starts: Double, x: Double, z: Double, chance: SIMD8<Double>
    }

    /// Where each big photo stays for a moment: across and up as a share of the screen, and how far before the eye.
    private static let stays = [(-0.10, 0.05, 760.0), (0.22, -0.30, 800), (-0.24, 0.34, 820), (0.20, 0.06, 800), (-0.20, -0.28, 860)]

    private static func heroes(_ count: Int, dice: inout TravelBookDice) -> [Hero] {
        (0..<count).map { index in
            var chance = SIMD8<Double>()
            for number in 0..<8 { chance[number] = number < 5 ? dice.roll() : dice.roll(-0.6, 0.6) }
            chance[1] = 0.2 + 0.5 * chance[1]
            return Hero(starts: bigStarts[index], x: dice.roll(39, 559), z: dice.roll(-357, 343), chance: chance)
        }
    }

    private func living(at time: Double, eye: Eye) -> [TravelBookDraw] {
        heroes.enumerated().compactMap { index, hero in
            let age = time - hero.starts, stay = Self.stays[index], r = hero.chance
            guard age > 0 else { return nil }
            let up = TravelBook.smooth(0, 1.35, age), leaves = TravelBook.smooth(2.3, 4.1, age)
            let far = TravelBook.mix(1_500, stay.2, TravelBook.smooth(0.2, 1.9, age)) + pow(max(0, age - 1.9), 2) * 260, half = far * tan(21 * .pi / 180)
            let shown = eye.at + eye.ahead * far + eye.right * ((stay.0 + sin(age * 0.9 + r[0] * 6) * 0.05) * 2 * half * width / height)
                + eye.up * ((stay.1 + 0.05 * (age - 1.5)) * half)
            var place = Vector3(x: hero.x, y: 18 + 260 * age * age, z: hero.z)
            place = place + (shown - place) * up
            place = place + (Self.inSwarm(time, starts: hero.starts, r) - place) * leaves
            let sways = TravelBookTurn(x: -0.10 + sin(time * 1.1 + r[1] * 6) * 0.12, y: sin(time * 0.9 + r[2] * 6) * 0.26,
                                       z: sin(time * 0.8 + r[3] * 6) * 0.10 + (1 - up) * 0.9)
            let axes = TravelBookTurn(x: -.pi / 2, y: 0, z: 0).towards(eye.faceTurn(at: place) * sways, share: TravelBook.smooth(0, 0.9, age)).axes
            let size = TravelBook.mix(0.3, 1, TravelBook.smooth(0, 1.1, age)), aspect = min(max(big[index], 0.6), 2.2)
            // As large as one another, whatever their shape, with a rim as wide as on the pages.
            let wide = 221 * (aspect / 1.4).squareRoot() * size, tall = wide / aspect, rim = 11 * size
            let item = TravelBookItem(.placed(axes.0 * (wide + rim), axes.1 * (tall + rim), axes.2, at: place), .big, rough: 0.6,
                                      part: SIMD4(Float(rim / 2 / (wide + rim)), Float(rim / 2 / (tall + rim)), 0, 0))
            return TravelBookDraw(.shape(.picture), [item], picture: .big(index), casts: time < 11)
        }
    }

    // MARK: The evening, and the photos that come back

    private func sky(at time: Double, eye: Eye) -> [TravelBookDraw] {
        let from = Self.evenings.lowerBound, full = Self.evenings.upperBound, age = time - from, even = TravelBook.smooth(9.9, full, time)
        let grown = FlightPace.smoothstep(even) * 0.5 + even * 0.5, aspect = min(max(evening ?? 0.75, 0.4), 3)
        let whole = max(874, 402 / aspect, 874 * width / height / aspect) * 1.085
        let tall = exp(TravelBook.mix(log(150), log(whole), grown)) * TravelBook.mix(0.16, 1, TravelBook.smooth(0, 1, age))
        let far = TravelBook.mix(9_000, 24_000, TravelBook.smooth(full + 0.05, full + 1.2, time)), point = far * tan(21 * .pi / 180) / 437
        let aside = TravelBook.mix(6, 0, grown), up = TravelBook.mix(150 - 230 * (1 - TravelBook.smooth(0, 1.25, age)), 0, grown)
        let middle = eye.at + eye.ahead * far + eye.right * (aside * point) + eye.up * (up * point)
        let axes = (eye.right, eye.up, eye.ahead * -1)
        let photo = TravelBookItem(.placed(axes.0 * (tall * aspect * point), axes.1 * (tall * point), axes.2, at: middle), .evening,
                                   first: evening == nil ? 1 : 0, second: Float(1 - TravelBook.smooth(0.7, 1, grown)),
                                   part: SIMD4(Float(0.07 * TravelBook.smooth(full - 1, 19, time)), Float(aspect), Float(TravelBook.smooth(0, 0.5, age)), 0))
        guard grown < 0.96 else { return [TravelBookDraw(.shape(.picture), [photo], picture: .evening, casts: false)] }
        let glows = max(260, tall * aspect) * point * 4
        let glow = TravelBookItem(.placed(axes.0 * glows, axes.1 * glows, axes.2, at: middle + eye.ahead * 60), .glow, colour: [0.66, 0.27, 0.20],
                                  shines: Float(1.15 * TravelBook.smooth(0.2, 1.8, age) * (1 - TravelBook.smooth(0.6, 0.95, grown))))
        return [TravelBookDraw(.shape(.picture), [glow], casts: false), TravelBookDraw(.shape(.picture), [photo], picture: .evening, casts: false)]
    }

    private func returning(at time: Double, eye: Eye) -> [TravelBookDraw] {
        landings.enumerated().compactMap { index, landing in
            let starts = Self.returns + Double(index) * 0.24, u = min(max((time - starts) / 1.75, 0), 1), r = backs[index]
            guard time > starts else { return nil }
            // Everything here is in points of the screen, from its middle.
            let point = height / 2 / tan(21 * .pi / 180), from = Self.swarm(starts - 0.4) - eye.at, deep = max(from.dot(eye.ahead), 1)
            let away = (x: from.dot(eye.right) / deep * point + r.x * 60 - 30, y: from.dot(eye.up) / deep * point + r.y * 40 - 20)
            let to = (x: landing.x - width / 2, y: height / 2 - landing.y), lands = 1 - pow(1 - u, 3.2), arc = sin(u * .pi) * (1 - u * 0.4), loose = 1 - lands
            let size = TravelBook.mix(0.09, 1, pow(lands, 1.6)) * (1 + 0.05 * sin(min(max((u - 0.62) / 0.38, 0), 1) * .pi))
            let x = TravelBook.mix(away.x, to.x, lands) + arc * (Double(index) - Double(landings.count - 1) / 2) * 16
            let y = TravelBook.mix(away.y, to.y, lands) + arc * 46
            let far = 300.0, scale = far / point, place = eye.at + eye.ahead * far + eye.right * (x * scale) + eye.up * (y * scale)
            let sways = TravelBookTurn(x: sin(time * 5 + r.z * 6) * 0.8 * loose, y: sin(time * 4 + r.x * 6) * 1.1 * loose,
                                       z: (r.y - 0.5) * 1.6 * loose + sin(u * 9) * 0.05 * loose)
            let axes = (TravelBookTurn(eye.right, eye.up, eye.ahead * -1) * sways).axes, wide = landing.width + 30, tall = landing.height + 30
            let item = TravelBookItem(.placed(axes.0 * (wide * size * scale), axes.1 * (tall * size * scale), axes.2, at: place), .back,
                                      first: Float(TravelBook.smooth(0, 0.12, u)),
                                      part: SIMD4(Float(wide), Float(tall), Float(landing.width), Float(landing.height)))
            return TravelBookDraw(.shape(.picture), [item], picture: .returned(index), casts: false)
        }
    }

    // MARK: Looking

    private struct Eye {
        let at: Vector3, right: Vector3, up: Vector3, ahead: Vector3

        init(_ view: TravelBookView, width: Double, height: Double) {
            let axes = view.axes
            (at, right, up, ahead) = (axes.eye, axes.right, axes.up, axes.back * -1)
        }

        /// A lying card whose lower side, the photo, looks at the eye.
        func photoTurn(at place: Vector3) -> TravelBookTurn {
            let to = (at - place).normalized, above = (up + to * -up.dot(to)).normalized
            return TravelBookTurn(to.cross(above), to * -1, above * -1)
        }

        /// A standing picture that looks at the eye.
        func faceTurn(at place: Vector3) -> TravelBookTurn {
            let to = (at - place).normalized, aside = up.cross(to).normalized
            return TravelBookTurn(aside, to.cross(aside), to)
        }
    }
}

/// How a thing in the air is turned (a unit quaternion).
struct TravelBookTurn: Hashable, Sendable {
    var x: Double, y: Double, z: Double, w: Double

    static let none = TravelBookTurn(0, 0, 0, 1)

    private init(_ x: Double, _ y: Double, _ z: Double, _ w: Double) { (self.x, self.y, self.z, self.w) = (x, y, z, w) }

    /// Turned about its own x, then its y, then its z axis.
    init(x: Double, y: Double, z: Double) {
        let c = (cos(x / 2), cos(y / 2), cos(z / 2)), s = (sin(x / 2), sin(y / 2), sin(z / 2))
        self.init(s.0 * c.1 * c.2 + c.0 * s.1 * s.2, c.0 * s.1 * c.2 - s.0 * c.1 * s.2, c.0 * c.1 * s.2 + s.0 * s.1 * c.2, c.0 * c.1 * c.2 - s.0 * s.1 * s.2)
    }

    /// The turn that puts a thing's axes along these three.
    init(_ a: Vector3, _ b: Vector3, _ c: Vector3) {
        let trace = a.x + b.y + c.z
        if trace > 0 {
            let s = 0.5 / (trace + 1).squareRoot()
            self.init((b.z - c.y) * s, (c.x - a.z) * s, (a.y - b.x) * s, 0.25 / s)
        } else if a.x > b.y, a.x > c.z {
            let s = 2 * (1 + a.x - b.y - c.z).squareRoot()
            self.init(0.25 * s, (b.x + a.y) / s, (c.x + a.z) / s, (b.z - c.y) / s)
        } else if b.y > c.z {
            let s = 2 * (1 + b.y - a.x - c.z).squareRoot()
            self.init((b.x + a.y) / s, 0.25 * s, (c.y + b.z) / s, (c.x - a.z) / s)
        } else {
            let s = 2 * (1 + c.z - a.x - b.y).squareRoot()
            self.init((c.x + a.z) / s, (c.y + b.z) / s, 0.25 * s, (a.y - b.x) / s)
        }
    }

    static func * (a: TravelBookTurn, b: TravelBookTurn) -> TravelBookTurn {
        TravelBookTurn(a.x * b.w + a.w * b.x + a.y * b.z - a.z * b.y, a.y * b.w + a.w * b.y + a.z * b.x - a.x * b.z,
                       a.z * b.w + a.w * b.z + a.x * b.y - a.y * b.x, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
    }

    /// Part of the way to `other`, the short way round.
    func towards(_ other: TravelBookTurn, share: Double) -> TravelBookTurn {
        guard share < 1 else { return other }
        var same = x * other.x + y * other.y + z * other.z + w * other.w
        let sign: Double = same < 0 ? -1 : 1
        same = min(abs(same), 1)
        let angle = acos(same), wide = sin(angle)
        let a = wide < 0.001 ? 1 - share : sin((1 - share) * angle) / wide, b = (wide < 0.001 ? share : sin(share * angle) / wide) * sign
        let made = TravelBookTurn(x * a + other.x * b, y * a + other.y * b, z * a + other.z * b, w * a + other.w * b)
        let length = max((made.x * made.x + made.y * made.y + made.z * made.z + made.w * made.w).squareRoot(), 0.000_001)
        return TravelBookTurn(made.x / length, made.y / length, made.z / length, made.w / length)
    }

    var axes: (Vector3, Vector3, Vector3) {
        (Vector3(x: 1 - 2 * (y * y + z * z), y: 2 * (x * y + z * w), z: 2 * (x * z - y * w)),
         Vector3(x: 2 * (x * y - z * w), y: 1 - 2 * (x * x + z * z), z: 2 * (y * z + x * w)),
         Vector3(x: 2 * (x * z + y * w), y: 2 * (y * z - x * w), z: 1 - 2 * (x * x + y * y)))
    }
}
