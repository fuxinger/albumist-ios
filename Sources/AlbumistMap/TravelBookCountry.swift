import Foundation

/// The same numbers for the same trip every time: houses, trees and the swarm stand where they stood the last time.
struct TravelBookDice {
    private var state: UInt64

    init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407 }

    /// 0 ... 1.
    mutating func roll() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double((state ^ (state >> 29)) >> 33 & 0xFFFFFF) / Double(0xFFFFFF)
    }

    mutating func roll(_ low: Double, _ high: Double) -> Double { low + (high - low) * roll() }
}

/// What the ground looks like on the double page, coarsely, from the picture that lies on it: trees stand only where it is green, and
/// nothing stands on water.
public struct TravelBookGround: Sendable {
    public static let columns = 124
    public static let rows = 90

    /// Row by row from the north west, 4 bytes a point (red, green, blue, unused).
    private let colours: [UInt8]

    public init?(rgba: [UInt8]) {
        guard rgba.count == Self.columns * Self.rows * 4 else { return nil }
        colours = rgba
    }

    private struct Colour {
        var red: Double, green: Double, blue: Double
    }

    private func colour(_ x: Double, _ z: Double) -> Colour {
        let column = min(max(Int((x / TravelBookSheet.width + 0.5) * Double(Self.columns)), 0), Self.columns - 1)
        let row = min(max(Int((z / TravelBookSheet.height + 0.5) * Double(Self.rows)), 0), Self.rows - 1), at = 4 * (row * Self.columns + column)
        return Colour(red: Double(colours[at]), green: Double(colours[at + 1]), blue: Double(colours[at + 2]))
    }

    func isWater(x: Double, z: Double) -> Bool {
        let at = colour(x, z)
        // A lagoon is greener than it is blue, but no wood and no meadow has so little red: palms stood in the shallow sea.
        return at.blue > at.red + 14 && (at.blue >= at.green - 4 || at.blue > at.red + 40)
    }

    func isGreen(x: Double, z: Double) -> Bool {
        let at = colour(x, z)
        return !isWater(x: x, z: z) && at.green > at.red + 2 && at.green > at.blue + 8
    }

    /// How light the picture is there: its luminance on linear light, 0 to 1.
    func luminance(x: Double, z: Double) -> Double {
        func linear(_ value: Double) -> Double { value <= 10.3 ? value / 255 / 12.92 : pow((value / 255 + 0.055) / 1.055, 2.4) }
        let at = colour(x, z)
        return 0.2126 * linear(at.red) + 0.7152 * linear(at.green) + 0.0722 * linear(at.blue)
    }
}

/// A word that stands up in the country as paper letters: its letters' widths, for a height of 1, as the app's typeface has them.
public struct TravelBookWord: Hashable, Sendable {
    public struct Letter: Hashable, Sendable {
        /// How far its left edge lies from the word's, and how wide it is, both for a height of 1.
        public var left: Double
        public var width: Double
        /// Its part of the letters' picture; that part is `wide` by `tall` for a height of 1, the letter's foot `foot` above its lower edge.
        public var part: SIMD4<Float>
        public var wide: Double
        public var tall: Double
        public var foot: Double

        public init(left: Double, width: Double, part: SIMD4<Float>, wide: Double, tall: Double, foot: Double) {
            (self.left, self.width, self.part, self.wide, self.tall, self.foot) = (left, width, part, wide, tall, foot)
        }
    }

    public var letters: [Letter]
    public var width: Double

    public init(letters: [Letter], width: Double) {
        self.letters = letters
        self.width = width
    }
}

/// The trip's country in the album: what stands on the double page once it has risen, everything where it belongs (`TravelBookSheet`).
/// Only simple shapes that are true everywhere: small houses at the trip's places, trees where the ground is green, never a sight that
/// does not stand there. The trip's own photos fold up beside their places, its name stands in front as paper letters.
public struct TravelBookCountry: Sendable {
    /// A photo that folds up: at which place, and how wide it is for its height.
    public struct Photo: Hashable, Sendable {
        public var stop: Int
        public var aspect: Double
        /// Its part of the picture of all of them (`TravelBookPicture.prints`).
        public var part: SIMD4<Float>

        public init(stop: Int, aspect: Double, part: SIMD4<Float>) {
            (self.stop, self.aspect, self.part) = (stop, aspect, part)
        }
    }

    struct House: Hashable, Sendable {
        var x: Double, z: Double, wide: Double, deep: Double, high: Double, turn: Double, delay: Double
        var wall: SIMD3<Float>, roof: SIMD3<Float>
    }

    struct Tree: Hashable, Sendable {
        var x: Double, z: Double, high: Double, wide: Double, delay: Double
        var colour: SIMD3<Float>
    }

    struct Print: Hashable, Sendable {
        var x: Double, z: Double, wide: Double, high: Double, delay: Double, part: SIMD4<Float>
    }

    struct Letter: Hashable, Sendable {
        var letter: TravelBookWord.Letter
        /// How high the paper under it stands once it has risen.
        var x: Double, z: Double, foot: Double, size: Double, delay: Double, layers: Int
    }

    struct Cloud: Hashable, Sendable {
        var x: Double, y: Double, z: Double, delay: Double, puffs: [SIMD4<Double>]
    }

    public let relief: TravelBookRelief
    let latitude: Double
    let houses: [House]
    let trees: [Tree]
    let prints: [Print]
    let letters: [Letter]
    /// The letters are cut from dark paper (`isLight(under:ground:)`).
    let lettersAreDark: Bool
    let clouds: [Cloud]

    /// How many things stand in it (the Mac proof's notes).
    public var count: Int { houses.count + trees.count + prints.count + letters.count + clouds.count }

    static let mostTowns = 8
    static let mostTrees = 170
    static let mostPrints = 5
    static let printWidth = 96.0
    static let printRim = 8.0
    /// The letters stand turned as the camera is while they are read.
    static let wordTurn = 0.5
    /// How far from straight above the camera looks when the words stand (`TravelBookOpening`: 58 degrees).
    static let wordTilt = 58 * Double.pi / 180
    /// The name's height, and the room for it across; a long name takes two lines before it gets smaller than this.
    static let nameHeight = 76.0
    static let nameRoom = 290.0
    static let smallestLine = 44.0

    /// `stops`: the trip's places on the page, in order. `way`: the line between them. `latitude`: of the page's middle.
    public init(stops: [(x: Double, z: Double)], way: [SIMD2<Double>], relief: TravelBookRelief, ground: TravelBookGround?, latitude: Double,
                photos: [Photo], name: [TravelBookWord], date: TravelBookWord?, seed: Int) {
        self.relief = relief
        self.latitude = latitude
        var dice = TravelBookDice(seed)
        let towns = Self.towns(stops)
        houses = Self.houses(at: towns.prefix(Self.mostTowns).filter { ground?.isWater(x: $0.x, z: $0.z) != true }, latitude: latitude, dice: &dice)
        trees = ground.map { Self.trees(along: way, towns: stops, ground: $0, latitude: latitude, dice: &dice) } ?? []
        prints = Self.prints(photos, towns: towns)
        letters = Self.words(name: name, date: date, relief: relief)
        lettersAreDark = Self.isLight(under: letters, ground: ground)
        clouds = Self.clouds(dice: &dice)
    }

    /// A point of the page with houses: one of the trip's places, or the middle of several that lie too near one another to be told apart.
    struct Town: Hashable, Sendable {
        var x: Double, z: Double
        /// Its places, as they stand in `stops`; a place the trip comes back to several times.
        var stops: [Int]
    }

    /// How wide and how tall a town's houses are on the screen while the country is looked at: nearer than this two of them are one heap.
    static let townWidth = 42.0, townHeight = 26.0

    /// The trip's places in their order, those that would stand in one another's houses as one (Fuchs 24.12.2026: „Kurze Reisen sehen auf
    /// der Übersicht am Anfang komisch aus weil die Punkte fest aufeinander liegen“).
    static func towns(_ stops: [(x: Double, z: Double)]) -> [Town] {
        func town(_ indices: [Int]) -> Town {
            var places: [(x: Double, z: Double)] = []
            for stop in indices.map({ stops[$0] }) where !places.contains(where: { hypot($0.x - stop.x, $0.z - stop.z) < 1 }) { places.append(stop) }
            let count = Double(max(places.count, 1))
            return Town(x: places.map(\.x).reduce(0, +) / count, z: places.map(\.z).reduce(0, +) / count, stops: indices)
        }
        func seen(_ town: Town) -> SIMD2<Double> {
            let at = TravelBookOpening.looking.shown(Vector3(x: town.x, y: 0, z: town.z), width: screen.width, height: screen.height)
            return SIMD2(at?.x ?? .infinity, at?.y ?? .infinity)
        }
        var towns = stops.indices.map { town([$0]) }, points = towns.map(seen)
        // Always the nearest two first; the middle of two can come near a third.
        while true {
            var next: (a: Int, b: Int)?, nearest = Double.infinity
            for a in points.indices {
                for b in points.indices where b > a && abs(points[a].x - points[b].x) < townWidth && abs(points[a].y - points[b].y) < townHeight {
                    let away = hypot(points[a].x - points[b].x, points[a].y - points[b].y)
                    if away < nearest { (next, nearest) = ((a, b), away) }
                }
            }
            guard let next else { return towns }
            towns[next.a] = town((towns[next.a].stops + towns[next.b].stops).sorted())
            points[next.a] = seen(towns[next.a])
            towns.remove(at: next.b)
            points.remove(at: next.b)
        }
    }

    private static func houses(at towns: [Town], latitude: Double, dice: inout TravelBookDice) -> [House] {
        let walls: [SIMD3<Float>] = [[0.87, 0.76, 0.60], [0.77, 0.54, 0.32], [0.84, 0.80, 0.70]]
        // Tiles in the south, slate in the north and the far south; paper either way, no town's own colours.
        let warm = abs(latitude) < 52, roofs: [SIMD3<Float>] = warm ? [[0.46, 0.10, 0.035], [0.40, 0.12, 0.05]] : [[0.10, 0.11, 0.13], [0.30, 0.08, 0.045]]
        var made: [House] = []
        for (index, town) in towns.enumerated() {
            for number in 0..<5 {
                let angle = Double(number) * 1.257 + dice.roll(-0.3, 0.3), away = number == 0 ? 0 : dice.roll(9, 14)
                made.append(House(x: town.x + cos(angle) * away, z: town.z + sin(angle) * away * 0.8, wide: dice.roll(8, 12.5), deep: dice.roll(7.5, 10),
                                  high: number == 0 ? 15 : dice.roll(7.5, 13), turn: dice.roll(-0.35, 0.35),
                                  delay: 1.2 + min(Double(index) * 0.11, 0.6) + Double(number) * 0.03,
                                  wall: walls[number % walls.count], roof: roofs[(index + number) % roofs.count]))
            }
        }
        return made
    }

    private static func trees(along way: [SIMD2<Double>], towns: [(x: Double, z: Double)], ground: TravelBookGround, latitude: Double,
                              dice: inout TravelBookDice) -> [Tree] {
        guard !way.isEmpty else { return [] }
        var made: [Tree] = []
        for _ in 0..<2_400 where made.count < mostTrees {
            let at = way[min(Int(dice.roll() * Double(way.count)), way.count - 1)]
            let x = at.x + dice.roll(-60, 60), z = at.y + dice.roll(-60, 60), group = 1 + Int(dice.roll() * 3.99), slim = dice.roll()
            guard ground.isGreen(x: x, z: z), towns.allSatisfy({ hypot($0.x - x, $0.z - z) > 24 }) else { continue }
            for number in 0..<group where made.count < mostTrees {
                let shade = Float(dice.roll(0.8, 1.25)), high = dice.roll(6.5, 12)
                made.append(Tree(x: x + Double(number) * 5.2, z: z + dice.roll(-1, 2) * Double(number), high: isSlim(latitude, slim) ? high : high * 0.65,
                                 wide: Self.width(latitude, high: high, slim: slim),
                                 delay: 1 + dice.roll(0, 1.4), colour: SIMD3(0.026, 0.070, 0.016) * shade))
            }
        }
        return made
    }

    /// A tree's half width for its height: slim round the Mediterranean and in the like of it, a cone in the north (`isNorth`), else round.
    private static func width(_ latitude: Double, high: Double, slim: Double) -> Double {
        if isNorth(latitude) { return high * 0.34 }
        return isSlim(latitude, slim) ? 1.9 : high * 0.36
    }

    private static func isSlim(_ latitude: Double, _ slim: Double) -> Bool { (33...45).contains(abs(latitude)) && slim < 0.8 }

    static func isNorth(_ latitude: Double) -> Bool { abs(latitude) > 57 }

    /// The screen the photos and the towns are placed for: the iPhone 18 Pro's.
    private static let screen = (width: 402.0, height: 874.0)

    /// The room something takes on the screen.
    private struct Box {
        var left: Double, right: Double, top: Double, bottom: Double

        func isClear(of other: Box, by room: Double) -> Bool {
            right < other.left + room || left > other.right - room || bottom < other.top + room || top > other.bottom - room
        }
    }

    /// Where a photo may stand, and what it covers of the screen there.
    private struct Spot {
        var x: Double
        var z: Double
        var box: Box
    }

    /// Each photo beside its place, where it covers no other and stands well inside the screen while the country is looked at; of such
    /// spots the first that hides the fewest houses.
    private static func prints(_ photos: [Photo], towns: [Town]) -> [Print] {
        let looked = TravelBookOpening.looking
        let beside: [(Double, Double)] = [
            (42, -34), (58, -18), (-30, 58), (74, -4), (-70, -24), (4, -62), (-66, 34), (56, 48), (-100, 6), (104, 30), (0, 84), (120, -50),
            (-120, -50), (30, -110), (-40, -110), (-130, 44), (134, 66), (-160, -20), (164, -10), (-60, 104), (70, 110),
        ]
        let houses = towns.prefix(mostTowns).compactMap { town in
            looked.shown(Vector3(x: town.x, y: 0, z: town.z), width: screen.width, height: screen.height).map {
                Box(left: $0.x - townWidth / 2, right: $0.x + townWidth / 2, top: $0.y - townHeight * 0.7, bottom: $0.y + townHeight * 0.3)
            }
        }
        var made: [Print] = [], taken: [Box] = []
        for photo in photos where made.count < mostPrints {
            guard let town = towns.first(where: { $0.stops.contains(photo.stop) }) else { continue }
            let aspect = min(max(photo.aspect, 0.66), 1.7), wide = aspect >= 1 ? printWidth : printWidth * 0.8 * max(aspect, 0.72), high = wide / aspect
            let spots = beside.compactMap { (x, z) -> Spot? in
                let at = (x: town.x + x, z: town.z + z), top = 20 + high + printRim
                guard let foot = looked.shown(Vector3(x: at.x, y: 20, z: at.z), width: screen.width, height: screen.height),
                      let head = looked.shown(Vector3(x: at.x, y: top, z: at.z), width: screen.width, height: screen.height) else { return nil }
                let half = (foot.y - head.y) / (high + printRim) * (wide + printRim) / 2
                let box = Box(left: foot.x - half, right: foot.x + half, top: head.y, bottom: foot.y)
                guard taken.allSatisfy({ box.isClear(of: $0, by: 5) }), box.left > 6, box.right < screen.width - 6, box.top > 118,
                      box.bottom < 520 else { return nil }
                return Spot(x: at.x, z: at.z, box: box)
            }
            let hidden = spots.map { spot in houses.count { !spot.box.isClear(of: $0, by: 6) } }
            guard let least = hidden.min(), let spot = zip(spots, hidden).first(where: { $1 == least })?.0 else { continue }
            taken.append(spot.box)
            made.append(Print(x: spot.x, z: spot.z, wide: wide, high: high, delay: 1.5 + Double(made.count) * 0.36, part: photo.part))
        }
        return made
    }

    /// The name in one line or two (the app gives it both ways, `name` in one word per line), and the time under it.
    private static func words(name: [TravelBookWord], date: TravelBookWord?, relief: TravelBookRelief) -> [Letter] {
        var made: [Letter] = [], number = 0
        let widest = max(name.map(\.width).max() ?? 1, 0.01), size = min(nameHeight * (name.count > 1 ? 0.72 : 1), nameRoom / widest)
        for (index, word) in name.enumerated() {
            let each = min(0.085, 0.7 / max(Double(word.letters.count), 1)), down = Double(index - (name.count - 1)) * size * 0.95
            let line = line(word, size: size, down: down, relief: relief)
            made += zip(word.letters, line.feet).enumerated().map { number, item in
                let (letter, at) = item
                // A large letter stands on the highest ground round its foot, small ones all on one line over it.
                let own = [(0.0, 0.0), (-14, 7), (14, -7), (0, 16)].map { relief.height(x: at.x + $0.0, z: at.z + $0.1) }.max() ?? 0
                return Letter(letter: letter, x: at.x, z: at.z, foot: size > 30 ? own : at.y, size: size,
                              delay: 3.15 + Double(index) * 0.2 + Double(number) * each, layers: 6)
            }
            number = word.letters.count
        }
        guard let date, number > 0 else { return made }
        // Where the ground rises towards the reader the time would stand before the name's feet, or high over the ground: then farther down.
        let small = min(17, nameRoom / max(date.width, 0.01)), above = made.suffix(number)
        let rows = stride(from: dateDown, through: dateLowest, by: 4).map { down -> (letters: [Letter], amiss: Double) in
            let line = line(date, size: small, down: down, relief: relief)
            let letters = zip(date.letters, line.feet).enumerated().map { index, item in
                Letter(letter: item.0, x: item.1.x, z: item.1.z, foot: item.1.y, size: small, delay: 3.95 + Double(index) * 0.022, layers: 3)
            }
            let clear = letters.map { Self.clearance(of: $0, under: above) }.min() ?? 0
            return (letters, 2 * max(dateClear - clear, 0) + max(line.lifted - 4, 0))
        }
        return made + (rows.min { $0.amiss < $1.amiss }?.letters ?? [])
    }

    /// Where the feet of a word's small letters stand, `down` the page from the name's line: on one straight line over the ground, which leans
    /// with it a little. `lifted`: how much higher than usual it had to go so that no slope hides a letter.
    private static func line(_ word: TravelBookWord, size: Double, down: Double, relief: TravelBookRelief) -> (feet: [Vector3], lifted: Double) {
        let alongs = word.letters.map { ($0.left + $0.width / 2 - word.width / 2) * size }, spots = alongs.map { place(along: $0, down: down) }
        let grounds = spots.map { cover(of: relief, before: $0) }, count = Double(max(spots.count, 1)), middle = alongs.reduce(0, +) / count
        let spread = alongs.reduce(0) { $0 + ($1 - middle) * ($1 - middle) }
        let slope = zip(alongs, grounds).reduce(0) { $0 + ($1.0 - middle) * $1.1 } / max(spread, 1), lean = min(max(slope, -mostLean), mostLean)
        let rest = zip(alongs, grounds).map { $1 - lean * $0 }, usual = rest.reduce(0, +) / count + 11, height = max(usual, rest.max() ?? 0)
        return (zip(alongs, spots).map { Vector3(x: $1.x, y: height + lean * $0, z: $1.z) }, height - usual)
    }

    /// How much such a line rises or falls for its length at most: seven degrees.
    static let mostLean = 0.12

    /// How high a small letter there must stand so that no ground before it hides its foot from the reader, who looks at it `wordTilt` from
    /// straight above (recording 51585861495: the end of a short trip's time had sunk into a slope).
    static func cover(of relief: TravelBookRelief, before spot: (x: Double, z: Double)) -> Double {
        stride(from: 0.0, through: 40, by: 4).map { near in
            relief.height(x: spot.x + near * sin(wordTurn), z: spot.z + near * cos(wordTurn)) - near / tan(wordTilt)
        }.max() ?? 0
    }

    /// How far down the page from the name's line the time stands, at least and at most, and how far under the name's feet it shows.
    static let dateDown = 42.0, dateLowest = 82.0, dateClear = 7.0

    /// Down the page is towards the reader, who looks along `wordTurn`.
    private static func place(along: Double, down: Double) -> (x: Double, z: Double) {
        (137 + along * cos(wordTurn) + down * sin(wordTurn), 215 - along * sin(wordTurn) + down * cos(wordTurn))
    }

    /// How far below the feet of the large letters over it the small letter's upper edge shows to the reader, who looks at them
    /// `wordTilt` from straight above.
    static func clearance(of small: Letter, under name: ArraySlice<Letter>) -> Double {
        func seen(_ letter: Letter, high: Double) -> (across: Double, down: Double) {
            let x = letter.x - 137, z = letter.z - 215
            return (x * cos(wordTurn) - z * sin(wordTurn), (x * sin(wordTurn) + z * cos(wordTurn)) * cos(wordTilt) - (letter.foot + high) * sin(wordTilt))
        }
        // A capital is about seven tenths as high as its line.
        let top = seen(small, high: small.size * 0.72)
        let over = name.filter { abs(seen($0, high: 0).across - top.across) <= ($0.letter.width * $0.size + small.letter.width * small.size) / 2 }
        return over.map { top.down - seen($0, high: 0).down }.min() ?? .infinity
    }

    private static func clouds(dice: inout TravelBookDice) -> [Cloud] {
        [(-351.0, 43.0, 130.0), (129, -202, 150), (-271, -137, 135), (339, 18, 140), (359, 203, 125), (-431, 163, 140)].enumerated().map { index, at in
            let puffs = (0..<17).map { number -> SIMD4<Double> in
                let along = (Double(number) / 16 - 0.5) * 2, size = dice.roll(7, 14) * (1.25 - 0.75 * along * along)
                return SIMD4(along * 38 + dice.roll(-4, 4), size * 0.62 + dice.roll(-1.5, 1.5), dice.roll(-10, 10) * (1 - 0.6 * along * along), size)
            }
            return Cloud(x: at.0, y: at.2, z: at.1, delay: 1.9 + Double(index) * 0.18, puffs: puffs)
        }
    }
}
