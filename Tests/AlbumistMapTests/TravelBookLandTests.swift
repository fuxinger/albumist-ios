import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore
@testable import AlbumistMap

/// The country on the double page: where places lie, how it meets Apple's map, its heights, its houses, trees, photos and letters.
@Suite("Reisealbum: its country")
struct TravelBookLandTests {
    static let trips: [(name: String, places: [GeoCoordinate])] = [
        ("Tuscany", FilmFingerprint.tuscany.map(\.coordinate)),
        ("one place", [GeoCoordinate(latitude: 43.0925, longitude: 11.7808)]),
        ("two places in one town", [GeoCoordinate(latitude: 43.0925, longitude: 11.7808), GeoCoordinate(latitude: 43.1175, longitude: 11.7550)]),
        ("across the date line", [GeoCoordinate(latitude: -17, longitude: 178.2), GeoCoordinate(latitude: -14, longitude: -171.8)]),
        ("round the world", [GeoCoordinate(latitude: 52, longitude: 13), GeoCoordinate(latitude: 40, longitude: -74),
                             GeoCoordinate(latitude: 35, longitude: 139), GeoCoordinate(latitude: -34, longitude: 151)]),
        ("far north", [GeoCoordinate(latitude: 78.2, longitude: 15.6), GeoCoordinate(latitude: 69.6, longitude: 18.9)]),
        ("far south", [GeoCoordinate(latitude: -54.8, longitude: -68.3), GeoCoordinate(latitude: -51.7, longitude: -72.5)]),
    ]

    @Test("Every place lies on the page, clear of its edges, west to the left and north to the top, and comes back from it", arguments: trips.indices)
    func placesOnThePage(index: Int) throws {
        let trip = Self.trips[index], sheet = try #require(TravelBookSheet(places: trip.places))
        for place in trip.places {
            let point = sheet.point(place)
            #expect(abs(point.x) < TravelBookSheet.width / 2 - 40 && abs(point.z) < TravelBookSheet.height / 2 - 40, "\(trip.name): \(point)")
            let back = sheet.place(x: point.x, z: point.z)
            #expect(GeoMath.distance(back, place) < 5, "\(trip.name): \(GeoMath.distance(back, place)) m off")
        }
        let west = sheet.place(x: -100, z: 0), east = sheet.place(x: 100, z: 0), north = sheet.place(x: 0, z: -100)
        #expect(abs(GeoMath.distance(west, east) / 200 / sheet.metresPerPoint(z: 0) - 1) < 0.2 || trip.name == "round the world")
        #expect(north.latitude > east.latitude)
        let piece = sheet.piece(x: 0, z: 0, width: TravelBookSheet.width, height: TravelBookSheet.height)
        #expect(piece.y >= -1e-9 && piece.y + piece.height <= 1 + 1e-9 && piece.width <= 1 + 1e-9, "Apple's map has no such piece")
    }

    @Test("No place, no page")
    func noPlace() { #expect(TravelBookSheet(places: []) == nil) }

    /// The heart of the transition: under the clouds the album's land and Apple's map show the same place at the same point of the screen.
    @Test("At the cut the ground lies where the film's camera sees it, within two points", arguments: [AppleMap.pro, FilmGroundPicturesTests.small])
    func meetsAppleMap(lens: FilmLens) throws {
        let short = [(0.0, 0.0), (0.03, 0.02), (0.01, -0.04)].map { TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.1 + $0.0, longitude: 11.78 + $0.1)) }
        for stops in [FilmFingerprint.tuscany, Array(FilmFingerprint.tuscany.prefix(1)), short, FilmFingerprint.stops(400, count: 5)] {
            let flight = FilmAlbumTests.film(.album, .album, stops: stops, lens: lens), camera = flight.albumCamera
            let sheet = try #require(TravelBookSheet(places: stops.map(\.coordinate)))
            let score = TravelBookScore(version: .long, leaves: 3)
            let opening = TravelBookOpening(score: score, landing: sheet.landing(camera, below: lens.below, height: lens.height))
            var clock = TravelBookClock(score: score)
            for step in 0..<1_600 { clock.advance(to: Double(step) / 60, ready: false) }
            #expect(clock.isAtCut)
            let view = opening.frame(at: clock.time, clock: clock, aspect: lens.width / lens.height).view
            for (east, north) in [(0.0, 0.0), (400, 0), (-400, 0), (0, 600), (0, -500), (300, 400)] {
                let place = AzimuthalEquidistantProjection(center: camera.center).unproject(x: east, y: north), at = sheet.point(place)
                let mine = try #require(view.shown(Vector3(x: at.x, y: 0, z: at.z), width: lens.width, height: lens.height))
                let apples = try #require(lens.apple.project(place, height: camera.aim, camera: camera))
                #expect(hypot(mine.x - apples.x, mine.y - apples.y) < 2, "\(east), \(north) m: \(mine) and \(apples)")
            }
        }
    }

    @Test("The finer pictures go from the page down to what the film's first camera sees, each about half as wide; none where the page is enough")
    func finerPictures() {
        func landing(_ distance: Double) -> TravelBookOpening.Landing { .init(x: 0, z: 0, distance: distance, tilt: 30, turn: 0, below: 0) }
        for distance in [0.01, 1, 6, 40, 200] {
            let sides = TravelBookSheet.sides(for: landing(distance))
            #expect(sides.count >= 2 && sides.count <= 7 && zip(sides, sides.dropFirst()).allSatisfy { $0 > $1 }, "\(sides)")
        }
        #expect(TravelBookSheet.sides(for: landing(2_000)).isEmpty)
    }

    /// `docs/PRIVACY.md` said „bis zu drei“ where the album asks Apple for up to seven (Z515).
    @Test("The privacy text names as many finer pictures as the album asks for at most")
    func privacyNamesThem() throws {
        let most = (0...400).map { step in
            TravelBookSheet.sides(for: .init(x: 0, z: 0, distance: 0.01 * pow(1.05, Double(step)), tilt: 30, turn: 0, below: 0)).count
        }.max()
        #expect(most == 7)
        let text = try AppSource.read("docs/PRIVACY.md").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(text.contains("Apples Satellitenbild der Gegend der Reise und bis zu sieben nähere um den Punkt, an dem der Film beginnt"))
    }

    // MARK: Heights

    static let world: TravelBookHeights? = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/Albumist/Map/Resources/TravelBookHeights.bin")
        return (try? Data(contentsOf: file)).flatMap { TravelBookHeights($0) }
    }()

    /// A slope from the west to the east in every piece of the map instead of the pictures in it, which only Apple's code unpacks.
    static func slope(_ data: Data) -> [UInt8]? { (0..<256 * 256).map { UInt8($0 % 256) } }

    @Test("The app's own map of the world has heights for every place of the test trips", arguments: trips.indices)
    func heightsEverywhere(index: Int) throws {
        let world = try #require(Self.world), sheet = try #require(TravelBookSheet(places: Self.trips[index].places))
        #expect(world.level(for: sheet) != nil)
        let relief = TravelBookRelief(sheet, from: world, decode: Self.slope)
        #expect(relief.heights.count == TravelBookRelief.columns * TravelBookRelief.rows && relief.heights.allSatisfy { $0.isFinite && $0 >= 0 })
        let highest = relief.heights.max() ?? 0
        #expect(highest > 5 && Double(highest) <= TravelBookRelief.most, "\(highest)")
        #expect(relief.trueShare > 0 && relief.trueShare <= 1 && relief.numbers.count == relief.heights.count)
    }

    @Test("Where nothing can be read, or all is sea, the paper stays flat")
    func flat() throws {
        let world = try #require(Self.world), sheet = try #require(TravelBookSheet(places: Self.trips[0].places))
        for relief in [TravelBookRelief(sheet, from: world) { _ in nil }, TravelBookRelief(sheet, from: world) { _ in Array(repeating: 0, count: 65_536) }] {
            #expect(relief.heights.allSatisfy { $0 == 0 } && relief.height(x: 10, z: 20) == 0)
        }
        #expect(TravelBookHeights(Data()) == nil && TravelBookHeights(Data("TBH1".utf8)) == nil && TravelBookHeights(Data(repeating: 9, count: 400)) == nil)
        let cut = try Data(contentsOf: URL(fileURLWithPath: #filePath)).prefix(200)
        #expect(TravelBookHeights(cut) == nil)
    }

    @Test("Heights and line go to the graphics chip as whole numbers and come back as good as they were")
    func numbers() {
        let relief = TravelBookRelief(heights: [0, 28.25, 56, 128, 500, -3], trueShare: 0.2)
        let back = relief.numbers.map { Double($0) / 65_535 * TravelBookRelief.most }
        #expect(zip(back, [0, 28.25, 56, 128, 128, 0]).allSatisfy { abs($0 - $1) < 0.003 })
    }

    @Test("A lake lies flat in the hills, down to its shore; hills, a single blue point and the sea stay as they are")
    func lakes() throws {
        let columns = TravelBookRelief.columns, rows = TravelBookRelief.rows, wide = TravelBookGround.columns
        // Hills everywhere but in the south, where the sea is.
        let hills = TravelBookRelief(heights: (0..<columns * rows).map { cell in
            cell / columns > 400 ? 0 : 20 + 9 * Float(sin(Double(cell % columns) / 6) * cos(Double(cell / columns) / 7))
        }, trueShare: 0.1)
        let blue: [UInt8] = [20, 50, 80, 255], green: [UInt8] = [62, 92, 44, 255]
        func isBlue(_ column: Int, _ row: Int) -> Bool {
            (40..<56).contains(column) && (30..<42).contains(row) || (column, row) == (90, 20) || row > 82
        }
        let ground = try #require(TravelBookGround(rgba: (0..<wide * TravelBookGround.rows).flatMap { isBlue($0 % wide, $0 / wide) ? blue : green }))
        let made = hills.withLakes(ground)
        func inside(_ from: TravelBookRelief) -> [Double] {
            stride(from: 42, to: 54, by: 1).flatMap { column in (32..<40).map { row in from.height(x: Double(column) * 10 - 615, z: Double(row) * 10 - 445) } }
        }
        let lake = inside(made), before = inside(hills)
        #expect((lake.max() ?? 0) - (lake.min() ?? 0) < 0.01 && lake[0] < before.reduce(0, +) / Double(before.count), "\(lake[0])")
        #expect(made.height(x: 285, z: -245) == hills.height(x: 285, z: -245), "one blue point is no lake")
        let far = (0..<columns * rows).filter { $0 % columns > 300 || $0 / columns < 130 || $0 / columns > 225 }
        #expect(far.allSatisfy { made.heights[$0] == hills.heights[$0] } && made.trueShare == hills.trueShare)
        #expect(hills.withLakes(nil).heights == hills.heights)
    }

    @Test("The line's picture says how far each point lies from the line and how far along it", arguments: [0, 1, 2, 40])
    func way(count: Int) {
        let way = TravelBookWay((0..<count).map { (x: -200 + Double($0) * 10, z: 0) })
        #expect(way.field.count == TravelBookWay.columns * TravelBookWay.rows)
        #expect(way.field.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.y >= 0 && $0.y <= 1 })
        #expect(way.field.contains { $0.x < 0.05 } == (count >= 2))
    }

    // MARK: What stands in it

    static func word(_ letters: Int, wide: Double = 0.6) -> TravelBookWord {
        TravelBookWord(letters: (0..<letters).map { .init(left: Double($0) * wide, width: wide, part: [0, 0, 1, 1], wide: wide * 1.2, tall: 1.4, foot: 0.3) },
                       width: Double(letters) * wide)
    }

    static func country(_ stops: [(x: Double, z: Double)], ground: TravelBookGround? = nil, photos: Int = 5, name: [TravelBookWord] = [word(7)],
                        latitude: Double = 43) -> TravelBookCountry {
        TravelBookCountry(stops: stops, way: TravelBookWay(stops).points, relief: .flat, ground: ground, latitude: latitude,
                          photos: (0..<photos).map { .init(stop: $0 % max(stops.count, 1), aspect: 1.5, part: [0, 0, 1, 1]) }, name: name,
                          date: name.isEmpty ? nil : word(18), seed: 11)
    }

    static func ground(_ colour: [UInt8]) -> TravelBookGround? {
        TravelBookGround(rgba: (0..<TravelBookGround.columns * TravelBookGround.rows).flatMap { _ in colour })
    }

    static let six: [(x: Double, z: Double)] = [(140, 70), (60, 90), (0, 80), (-60, -20), (-150, -90), (-60, -200)]

    @Test("Never a tree or a house in the water, few trees without green, and the same trip always looks the same")
    func onLand() throws {
        let sea = Self.country(Self.six, ground: try #require(Self.ground([12, 40, 78, 255])))
        #expect(sea.trees.isEmpty && sea.houses.isEmpty && !sea.letters.isEmpty)
        let green = Self.country(Self.six, ground: try #require(Self.ground([62, 92, 44, 255])))
        #expect(!green.houses.isEmpty && green.trees.count > 40 && green.trees.count <= TravelBookCountry.mostTrees)
        #expect(green.trees == Self.country(Self.six, ground: Self.ground([62, 92, 44, 255])).trees)
        #expect(TravelBookGround(rgba: [1, 2, 3]) == nil)
    }

    /// The colours of the lagoon of Bora Bora from above, and of woods there and in haze (A244): palms stood in the shallow sea.
    @Test("A lagoon is water, though it is greener than blue; a wood in haze stays a wood")
    func lagoon() throws {
        for colour in [[63, 193, 179, 255], [43, 155, 143, 255], [85, 160, 146, 255], [20, 90, 85, 255]] as [[UInt8]] {
            let ground = try #require(Self.ground(colour)), country = Self.country(Self.six, ground: ground)
            #expect(ground.isWater(x: 0, z: 0) && !ground.isGreen(x: 0, z: 0) && country.trees.isEmpty && country.houses.isEmpty, "\(colour)")
        }
        for colour in [[39, 54, 45, 255], [59, 96, 70, 255], [62, 92, 44, 255], [78, 107, 88, 255]] as [[UInt8]] {
            let ground = try #require(Self.ground(colour))
            #expect(ground.isGreen(x: 0, z: 0) && !ground.isWater(x: 0, z: 0), "\(colour)")
        }
    }

    /// The trip's name stood white on the paper country (1.5 to 2.4 : 1, the big review, A229): the letters are dark there, and over snow and
    /// sand. Large words need 3 : 1 on every ground.
    @Test("The trip's name stands out on every ground, light or dark")
    func lettersStandOut() throws {
        #expect(Self.country(Self.six).lettersAreDark, "the country without a picture is light paper")
        func front(_ country: TravelBookCountry) throws -> SIMD4<Float> {
            let drawn = country.draws(5, turn: 0, gone: 1, falls: 0) { _ in 1 }.first { $0.picture == .letters }
            return try #require(drawn?.items.last).colour // the last letter's front layer
        }
        func luminance(_ colour: SIMD4<Float>) -> Double { 0.2126 * Double(colour.x) + 0.7152 * Double(colour.y) + 0.0722 * Double(colour.z) }
        let light: [String: [UInt8]] = ["snow": [235, 238, 242, 255], "sand": [205, 178, 138, 255]]
        let dark: [String: [UInt8]] = ["forest": [62, 92, 44, 255], "sea": [12, 40, 78, 255], "rock": [120, 112, 100, 255]]
        for (name, colour) in light.merging(dark, uniquingKeysWith: { first, _ in first }) {
            let ground = try #require(Self.ground(colour)), country = Self.country(Self.six, ground: ground), paper = try front(country)
            #expect(country.lettersAreDark == (light[name] != nil), "\(name)")
            let under = TravelBookCountry.seen(ground.luminance(x: 0, z: 0), lit: TravelBookCountry.groundLit)
            let letter = TravelBookCountry.seen(luminance(paper), lit: TravelBookCountry.frontLit + Double(paper.w))
            let contrast = (max(under, letter) + 0.05) / (min(under, letter) + 0.05)
            #expect(contrast >= 3, "\(name): \(contrast)")
        }
        // Every grey between black and white, so also where white turns into dark.
        for grey in stride(from: 0, through: 255, by: 5) {
            let ground = try #require(Self.ground([UInt8(grey), UInt8(grey), UInt8(grey), 255])), paper = try front(Self.country(Self.six, ground: ground))
            let under = TravelBookCountry.seen(ground.luminance(x: 0, z: 0), lit: TravelBookCountry.groundLit)
            let letter = TravelBookCountry.seen(luminance(paper), lit: TravelBookCountry.frontLit + Double(paper.w))
            #expect((max(under, letter) + 0.05) / (min(under, letter) + 0.05) >= 3, "grey \(grey)")
        }
    }

    @Test("Any number of places and photos: at most five photos, none over another, all within the screen", arguments: [0, 1, 2, 6, 30])
    func anyCount(count: Int) {
        let stops = (0..<count).map { index in (x: -150 + Double(index * 67 % 300), z: -200 + Double(index * 41 % 300)) }
        let country = Self.country(stops, photos: count * 2)
        #expect(country.prints.count <= TravelBookCountry.mostPrints && (count == 0) == country.prints.isEmpty && country.count > 0)
        #expect(country.houses.allSatisfy { $0.x.isFinite && $0.high > 0 })
    }

    @Test("A long name is no wider than the page's right half allows; without a name nothing stands there")
    func names() {
        for letters in [[2], [7], [11], [9, 12], [26]] {
            let country = Self.country(Self.six, name: letters.map { Self.word($0) })
            let widest = zip(country.letters, country.letters.dropFirst()).map { hypot($0.x - $1.x, $0.z - $1.z) }.max() ?? 0
            #expect(country.letters.count == letters.reduce(18, +) && widest < 420)
            let first = country.letters.prefix(letters[0]), wide = Double(letters[0]) * 0.6 * (first.first?.size ?? 0)
            #expect(wide <= TravelBookCountry.nameRoom + 0.01 && (first.first?.size ?? 0) <= TravelBookCountry.nameHeight)
        }
        #expect(Self.country(Self.six, name: []).letters.isEmpty)
    }

    /// Ground under the words, by how far to the right and how far down the page from the middle of their line a point lies.
    static let grounds: [(name: String, height: @Sendable (Double, Double) -> Double)] = [
        ("flat", { _, _ in 0 }), ("rising to the reader", { _, down in min(max((down + 60) * 0.25, 0), 50) }),
        ("a ridge under the time", { _, down in 30 * exp(-pow((down - 46) / 9, 2)) }), ("hills", { along, down in 24 + 22 * sin(along / 13) * cos(down / 10) }),
        ("a mountain behind", { along, down in 60 * exp(-(pow(along - 40, 2) + pow(down + 60, 2)) / 1_800) }),
        ("a slope at the end of the line", { along, _ in 45 / (1 + exp((70 - along) / 14)) }),
    ]

    /// Recording 51295351566: over Tuscany's hills the date stood before the feet of the letters above it.
    @Test("The time stands clear under the name's feet as the camera sees them, whatever the ground", arguments: grounds.indices)
    func timeUnderTheName(index: Int) throws {
        let ground = Self.grounds[index], columns = TravelBookRelief.columns, turn = TravelBookCountry.wordTurn
        let relief = TravelBookRelief(heights: (0..<columns * TravelBookRelief.rows).map { cell in
            let x = Double(cell % columns) * 2 - 620 - 137, z = Double(cell / columns) * 2 - 450 - 215
            return Float(ground.height(x * cos(turn) - z * sin(turn), x * sin(turn) + z * cos(turn)))
        }, trueShare: 0.1)
        let score = TravelBookScore(version: .long, leaves: 3)
        let view = TravelBookOpening(score: score).frame(at: score.rises + 4.7 / score.pace, clock: TravelBookClock(score: score), aspect: 402.0 / 874).view
        for count in [3, 7, 12] {
            let country = TravelBookCountry(stops: [], way: [], relief: relief, ground: nil, latitude: 43, photos: [], name: [Self.word(count)],
                                            date: Self.word(23), seed: 1)
            let name = country.letters.prefix(count), date = country.letters.dropFirst(count)
            #expect(date.count == 23 && date.allSatisfy { abs($0.z) < TravelBookSheet.height / 2 - 40 && abs($0.x) < TravelBookSheet.width / 2 - 40 })
            func seen(_ letter: TravelBookCountry.Letter, high: Double) throws -> (x: Double, y: Double) {
                try #require(view.shown(Vector3(x: letter.x, y: letter.foot + high, z: letter.z), width: 402, height: 874))
            }
            for small in date {
                // Recording 51585861495: the end of a short trip's time had sunk into a slope. Ground before a letter hides its foot from the reader.
                let hidden = stride(from: 0.0, through: 40, by: 2).map { near in
                    relief.height(x: small.x + near * sin(turn), z: small.z + near * cos(turn)) - near / tan(TravelBookCountry.wordTilt)
                }.max() ?? 0
                #expect(hidden <= small.foot + 2, "\(ground.name), \(count) letters: a letter of the date has sunk by \(hidden - small.foot)")
                let top = try seen(small, high: small.size * 0.72)
                for large in name {
                    let foot = try seen(large, high: 0)
                    guard abs(foot.x - top.x) < 14 else { continue }
                    #expect(top.y > foot.y, "\(ground.name), \(count) letters: the date reaches \(foot.y - top.y) points into the name")
                }
            }
        }
    }

    @Test("Names in one line or two, letters cut apart only where a script allows it")
    func lines() {
        func width(_ text: String) -> Double { Double(text.count) * 0.6 }
        #expect(TravelBookName.lines("Toskana", width: width) == ["Toskana"])
        #expect(TravelBookName.lines("  Bali \n", width: width) == ["Bali"] && TravelBookName.lines("  ", width: width).isEmpty)
        #expect(TravelBookName.lines("Apulien und Kampanien", width: width) == ["Apulien und", "Kampanien"])
        #expect(TravelBookName.lines("Vereinigtes Königreich", width: width).count == 2)
        #expect(TravelBookName.pieces("Île-de-") == ["Î", "l", "e", "-", "d", "e", "-"] && TravelBookName.pieces("東京") == ["東", "京"])
        #expect(TravelBookName.pieces("مصر") == ["مصر"] && TravelBookName.pieces("भारत") == ["भारत"])
    }
}
