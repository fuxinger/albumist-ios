import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistWorldMap

/// The line, the dots and the names of a trip's picture (A68): every leg once, the ends always named, nothing over anything else.
struct TripPictureRouteTests {
    typealias Point = TripPictureDrawing.Point

    static let alone = TripPictureBox.alone(title: 48 * 1.06)

    /// About the width of the system font's letters, as in the draft.
    static func width(_ text: String, _ size: Double) -> Double { Double(text.count) * size * 0.545 }

    static func stop(_ town: String?, _ latitude: Double, _ longitude: Double) -> TripPicture.Stop {
        TripPicture.Stop(town: town, coordinate: GeoCoordinate(latitude: latitude, longitude: longitude))
    }

    static let tuscany = [stop("Florenz", 43.77, 11.26), stop("San Gimignano", 43.467, 11.043), stop("Siena", 43.318, 11.331),
                          stop("Montalcino", 43.058, 11.489),
                          stop("Pienza", 43.077, 11.679), stop("Montepulciano", 43.093, 11.781)]
    static let europe = [stop("Kopenhagen", 55.68, 12.57), stop("Hamburg", 53.55, 9.99), stop("Amsterdam", 52.37, 4.90), stop("Brüssel", 50.85, 4.35),
                         stop("Paris", 48.86, 2.35), stop("Lyon", 45.76, 4.84), stop("Barcelona", 41.39, 2.17), stop("Madrid", 40.42, -3.70),
                         stop("Lissabon", 38.72, -9.14)]
    static let lisbon = [stop("Lissabon", 38.72, -9.14), stop("Sintra", 38.80, -9.38), stop("Óbidos", 39.36, -9.16), stop("Évora", 38.57, -7.91),
                         stop("Setúbal", 38.52, -8.89)]

    static func drawing(_ stops: [TripPicture.Stop], _ order: [Int]? = nil, _ box: TripPictureBox = .underPhoto) -> TripPictureDrawing {
        TripPictureRoute.drawing(stops: stops, order: order ?? Array(stops.indices), in: box, width: width)
    }

    static func texts(_ drawing: TripPictureDrawing) -> Set<String> { Set(drawing.names.map(\.text)) }

    /// Nothing leaves the box, no name lies over another one or over a dot.
    static func expectTidy(_ drawing: TripPictureDrawing, _ box: TripPictureBox, sourceLocation: SourceLocation = #_sourceLocation) {
        let frames = drawing.names.map {
            TripPictureFrame(left: $0.start.x, top: $0.start.y - $0.size * 0.78, right: $0.start.x + $0.width, bottom: $0.start.y + $0.size * 0.2)
        }
        for (index, frame) in frames.enumerated() {
            #expect(box.contains(frame), "\(drawing.names[index].text)", sourceLocation: sourceLocation)
            for other in frames.dropFirst(index + 1) { #expect(!frame.meets(other), "\(drawing.names[index].text)", sourceLocation: sourceLocation) }
        }
        for dot in drawing.dots {
            #expect(dot.middle.x >= box.x && dot.middle.x <= box.x + box.width && dot.middle.y >= box.y && dot.middle.y <= box.y + box.height,
                    sourceLocation: sourceLocation)
        }
    }

    /// The names the drawn line runs through: walked along it in small steps, as wide as it is drawn.
    static func crossed(_ drawing: TripPictureDrawing) -> [String] {
        var here = Point(x: 0, y: 0), line: [Point] = []
        for step in drawing.line {
            let from = here
            switch step {
            case .move(let to): here = to
            case .line(let to):
                line += (0...80).map { Point(x: from.x + (to.x - from.x) * Double($0) / 80, y: from.y + (to.y - from.y) * Double($0) / 80) }
                here = to
            case .curve(let to, let one, let two):
                line += (0...80).map {
                    let t = Double($0) / 80, u = 1 - t
                    return Point(x: u * u * u * from.x + 3 * u * u * t * one.x + 3 * u * t * t * two.x + t * t * t * to.x,
                                 y: u * u * u * from.y + 3 * u * u * t * one.y + 3 * u * t * t * two.y + t * t * t * to.y)
                }
                here = to
            }
        }
        return drawing.names.filter { name in
            let frame = TripPictureFrame(left: name.start.x, top: name.start.y - name.size * 0.78, right: name.start.x + name.width,
                                         bottom: name.start.y + name.size * 0.2)
            return line.contains { frame.meets(TripPictureFrame(round: $0, drawing.lineWidth / 2)) }
        }.map(\.text)
    }

    static func moves(_ drawing: TripPictureDrawing) -> Int {
        drawing.line.count { if case .move = $0 { true } else { false } }
    }

    static func curves(_ drawing: TripPictureDrawing) -> Int {
        drawing.line.count { if case .curve = $0 { true } else { false } }
    }

    // MARK: Shapes

    @Test func aChainIsOneSoftLine() {
        for box in [TripPictureBox.underPhoto, Self.alone] {
            for stops in [Self.tuscany, Self.europe] {
                let drawing = Self.drawing(stops, nil, box)
                Self.expectTidy(drawing, box)
                #expect(drawing.dots.count == stops.count)
                #expect(Self.moves(drawing) == 1)
                #expect(Self.curves(drawing) == stops.count - 1)
                #expect(Self.texts(drawing).isSuperset(of: [stops[0].town, stops[stops.count - 1].town].compactMap { $0 }))
            }
        }
        // The draft's two examples name nearly all of them.
        #expect(Self.drawing(Self.tuscany).names.count >= 5)
        #expect(Self.drawing(Self.europe, nil, Self.alone).names.count == 9)
    }

    /// Four trips out of Lisbon and back: four straight lines, each once.
    @Test func tripsOutOfOnePlaceAreAStar() {
        let drawing = Self.drawing(Self.lisbon, [0, 1, 0, 2, 0, 3, 0, 4, 0])
        Self.expectTidy(drawing, .underPhoto)
        #expect(Self.moves(drawing) == 4)
        #expect(drawing.line.count == 8)
        #expect(Self.curves(drawing) == 0)
        #expect(Self.texts(drawing).contains("Lissabon"))
        // The one place it starts and ends at has the largest dot.
        #expect(drawing.dots[0].radius > drawing.dots[1].radius)
    }

    /// Back to where it began: a closed ring, no leg drawn twice.
    @Test func aRoundTripIsARing() {
        let ring = [Self.stop("A", 43, 11), Self.stop("B", 44, 12), Self.stop("C", 43, 13), Self.stop("D", 42, 12)]
        let drawing = Self.drawing(ring, [0, 1, 2, 3, 0])
        #expect(Self.moves(drawing) == 1)
        #expect(Self.curves(drawing) == 4)
        guard case .move(let start)? = drawing.line.first, case .curve(let end, _, _)? = drawing.line.last else {
            Issue.record("no line")
            return
        }
        #expect(start == end)
    }

    /// Out and back the same way, begun in the middle: each leg once, from one end to the other.
    @Test func outAndBackIsDrawnOnce() {
        let row = [Self.stop("Mitte", 43, 11), Self.stop("Nord", 44, 11), Self.stop("Süd", 42, 11)]
        let drawing = Self.drawing(row, [0, 1, 0, 2, 0])
        #expect(Self.moves(drawing) == 1)
        #expect(Self.curves(drawing) == 2)
        #expect(Self.drawing(Array(row.prefix(2)), [0, 1, 0, 1, 0]).line.count == 2)
    }

    // MARK: The Earth is round

    /// Fiji lies on the date line: the line runs on from 178 to 181 degrees, not back round the world.
    @Test func overTheDateLineItRunsOn() {
        let stops = [Self.stop("Auckland", -36.85, 174.76), Self.stop("Suva", -18.14, 178.44), Self.stop("Apia", -13.83, -171.76)]
        let drawing = Self.drawing(stops)
        Self.expectTidy(drawing, .underPhoto)
        let across = drawing.dots.map(\.middle.x)
        #expect(across[0] < across[1] && across[1] < across[2])
        // True to the angles: Suva lies nearer to Auckland than to Apia sideways.
        #expect(across[1] - across[0] < across[2] - across[1])
    }

    /// Round the world: the last leg back to the start would cross the whole picture.
    @Test func roundTheWorldLeavesTheWayBackOut() {
        let world = [Self.stop("Rom", 41.9, 12.5), Self.stop("Delhi", 28.6, 77.2), Self.stop("Tokio", 35.7, 139.7), Self.stop("Honolulu", 21.3, -157.9),
                     Self.stop("New York", 40.7, -74)]
        let drawing = Self.drawing(world, [0, 1, 2, 3, 4, 0], Self.alone)
        Self.expectTidy(drawing, Self.alone)
        #expect(Self.curves(drawing) == 4)
        #expect(drawing.dots.map(\.middle.x) == drawing.dots.map(\.middle.x).sorted())
        #expect(Self.texts(drawing).contains("Rom"))
    }

    // MARK: Many, few, close and long

    /// Without a photo the route ends over the small line, also over a name on two lines.
    @Test func withoutAPhotoTheRouteEndsOverTheWords() {
        let titles: [Double] = [50.88, 42.4, 72.08, 59.36]
        for title in titles {
            let box = TripPictureBox.alone(title: title), words = TripPictureLayout.height - TripPictureLayout.rowTop - title - TripPictureLayout.kicker
            let drawing = Self.drawing(Self.europe, nil, box)
            Self.expectTidy(drawing, box)
            for name in drawing.names { #expect(name.start.y + name.size * 0.2 < words - 4, "\(name.text), \(title)") }
        }
    }

    /// Sixty places: every one a dot, the ends named, nothing over anything, done in a moment.
    @Test func manyPlacesStayReadable() {
        var random = MapRandom(seed: 68)
        let stops = (0..<60).map { Self.stop("Ort Nummer \($0)", 36 + 12 * random.unit(), -8 + 25 * random.unit()) }
        let clock = ContinuousClock(), start = clock.now
        let drawing = Self.drawing(stops)
        #expect(clock.now - start < .seconds(2))
        #expect(drawing.dots.count == 60)
        #expect(Self.texts(drawing).isSuperset(of: ["Ort Nummer 0", "Ort Nummer 59"]))
        #expect(drawing.names.count < 30)
        Self.expectTidy(drawing, .underPhoto)
    }

    /// Whatever the route, the first and the last place have their name, inside the box and not over each other.
    @Test func theEndsAreAlwaysNamed() {
        var random = MapRandom(seed: 6_800)
        for round in 0..<200 {
            let count = 2 + random.int(0..<14), wide = [0.2, 2, 30, 170][random.int(0..<4)]
            let stops = (0..<count).map { index in
                Self.stop(String(repeating: "Ab", count: 1 + random.int(0..<14)) + "\(index)", -60 + 100 * random.unit(), -170 + wide * random.unit())
            }
            let order = Array(stops.indices) + (0..<random.int(0..<4)).map { _ in random.int(0..<count) }
            let clean = order.reduce(into: [Int]()) { if $0.last != $1 { $0.append($1) } }
            for box in [TripPictureBox.underPhoto, Self.alone] {
                let drawing = Self.drawing(stops, clean, box)
                Self.expectTidy(drawing, box)
                #expect(drawing.names.contains { $0.text.hasPrefix("Ab") && drawing.dots.count == count }, "\(round)")
                for end in Set([clean[0], clean[clean.count - 1]]) {
                    let own = TripPictureWords.shortened(stops[end].town ?? "", to: box.width * 0.46) { Self.width($0, box.nameSize) }
                    #expect(drawing.names.contains { $0.text == own }, "\(round): \(own)")
                }
            }
        }
    }

    /// Seen on the first picture from the Mac (30.12.2026): the soft line swings out over a long leg and ran through „San Gimignano“.
    @Test func theLineRunsThroughNoName() {
        let arezzo = [Self.stop("Arezzo", 43.463, 11.880)] + Self.tuscany.dropFirst()
        for stops in [arezzo, Self.tuscany, Self.europe] {
            for box in [TripPictureBox.underPhoto, Self.alone] {
                let drawing = Self.drawing(stops, nil, box)
                #expect(Self.crossed(drawing).isEmpty, "\(Self.crossed(drawing))")
                Self.expectTidy(drawing, box)
            }
        }
        for box in [TripPictureBox.underPhoto, Self.alone] { #expect(Self.texts(Self.drawing(arezzo, nil, box)).count == 6) }
        // Any journey: only the first and the last place may lie on the line, where nothing round them is free.
        var random = SplitMix64(seed: 3_012)
        for round in 0..<100 {
            let count = 3 + Int(random.next() % 8)
            let stops = (0..<count).map { index in
                Self.stop(String("Ort \(index) abcdefgh".prefix(6 + Int(random.next() % 9))), 40 + Double(random.next() % 1_000) / 200,
                          5 + Double(random.next() % 1_000) / 150)
            }
            var order = Array(0..<count)
            if round % 3 == 0 { order.append(0) }
            for box in [TripPictureBox.underPhoto, Self.alone] {
                let names = Self.crossed(Self.drawing(stops, order, box)).filter { !$0.hasPrefix("Ort 0") && !$0.hasPrefix("Ort \(order.last ?? 0)") }
                #expect(names.isEmpty, "round \(round): \(names)")
            }
        }
    }

    @Test func aPlaceWithoutATownIsASmallDot() {
        let drawing = Self.drawing([Self.stop("Florenz", 43.77, 11.26), Self.stop(nil, 43.4, 11.6), Self.stop("Siena", 43.318, 11.331)])
        #expect(Self.texts(drawing) == ["Florenz", "Siena"])
        #expect(drawing.dots[1].radius < drawing.dots[0].radius)
    }

    /// Nobody measures in the picture where in a town the photos were taken: whole points.
    @Test func dotsLieOnWholePoints() {
        for dot in Self.drawing(Self.tuscany).dots { #expect(dot.middle.x == dot.middle.x.rounded() && dot.middle.y == dot.middle.y.rounded()) }
    }

    @Test func nothingToDrawIsNoDrawing() {
        #expect(Self.drawing([Self.stop("Siena", 43.3, 11.3)]) == TripPictureDrawing())
        #expect(Self.drawing([]) == TripPictureDrawing())
        #expect(Self.drawing(Self.tuscany, [0, 9]) == TripPictureDrawing())
    }

    // MARK: One town

    static let map = try? WorldMapResource.load()

    static func town(_ name: String, _ latitude: Double, _ longitude: Double, _ country: String,
                     _ box: TripPictureBox = .underPhoto) throws -> TripPictureDrawing {
        let map = try #require(map), stop = stop(name, latitude, longitude)
        return TripPictureOutline.drawing(land: CountryOutline.flat(of: country, around: stop.coordinate, in: map), town: stop, in: box, width: width)
    }

    /// Whether the dot lies in the outline or right at it.
    static func isOnLand(_ drawing: TripPictureDrawing) -> Bool {
        guard let dot = drawing.dots.first?.middle else { return false }
        return drawing.outline.contains { ring in
            var inside = false
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > dot.y) != (b.y > dot.y) {
                if dot.x < (b.x - a.x) * (dot.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            }
            return inside || ring.contains { hypot($0.x - dot.x, $0.y - dot.y) < 6 }
        }
    }

    @Test(arguments: [("Lissabon", 38.72, -9.14, "PT"), ("Paris", 48.86, 2.35, "FR"), ("Tokio", 35.68, 139.69, "JP"), ("Funchal", 32.65, -16.91, "PT"),
                      ("Ponta Delgada", 37.74, -25.67, "PT"), ("Las Palmas", 28.12, -15.43, "ES"), ("Honolulu", 21.31, -157.86, "US"),
                      ("Anchorage", 61.22, -149.9, "US"), ("Suva", -18.14, 178.44, "FJ"), ("Singapur", 1.29, 103.85, "SG"), ("Valletta", 35.9, 14.51, "MT"),
                      ("Wladiwostok", 43.12, 131.89, "RU")])
    func oneTownLiesInItsCountry(_ name: String, _ latitude: Double, _ longitude: Double, _ country: String) throws {
        for box in [TripPictureBox.underPhoto, Self.alone] {
            let drawing = try Self.town(name, latitude, longitude, country, box)
            #expect(Self.isOnLand(drawing), "\(name)")
            Self.expectTidy(drawing, box)
            #expect(drawing.names.map(\.text) == [name])
            #expect(drawing.line.isEmpty)
            let wide = box.x...box.x + box.width, high = box.y...box.y + box.height
            for point in drawing.outline.joined() { #expect(wide.contains(point.x) && high.contains(point.y)) }
        }
    }

    /// The whole country, not only its largest part: Portugal without the Azores for Lisbon, the Azores alone for Ponta Delgada.
    @Test func islandsFarAwayStandForThemselves() throws {
        let map = try #require(Self.map)
        func west(_ latitude: Double, _ longitude: Double, _ code: String) -> Double {
            (CountryOutline.flat(of: code, around: GeoCoordinate(latitude: latitude, longitude: longitude), in: map).joined().map(\.x).min() ?? 0) * 180 / .pi
        }
        #expect(west(38.72, -9.14, "PT") > -10)
        #expect(west(37.74, -25.67, "PT") < -30)
        // The Canary Islands with Spain beside them.
        let canaries = CountryOutline.flat(of: "ES", around: GeoCoordinate(latitude: 28.12, longitude: -15.43), in: map).joined().map(\.x)
        #expect((canaries.max() ?? 0) * 180 / .pi > 2)
        #expect((canaries.min() ?? 0) * 180 / .pi < -17)
    }

    @Test func aCountryTheMapDoesNotKnowHasNoOutline() throws {
        #expect(try Self.town("Irgendwo", 10, 10, "XX") == TripPictureDrawing())
    }
}
