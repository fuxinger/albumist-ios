import Foundation
import Testing
@testable import AlbumistCore
import AlbumistWorldMap
@testable import AlbumistMap

/// The passport's own world map and the outlines of its countries (E30-109).
@Suite("The passport's map")
struct PassportMapTests {
    // swiftlint:disable:next force_try
    static let map: OfflineWorldMap = try! WorldMapResource.load()
    static let shapes = AtlasShapes.make(from: map, minimumStepDegrees: 0.12)
    static let projection = NaturalEarthProjection(width: 305, height: 168)

    /// A place, onto the page and back: a tap finds the country under the finger.
    @Test func aPointOnThePageIsThePlaceItShows() throws {
        for (latitude, longitude) in [(0.0, 10.0), (48.1, 11.6), (64.1, -21.9), (-33.9, 151.2), (40.7, -74), (-54.8, -68.3), (35.7, 139.7), (83, -35)] {
            let place = GeoCoordinate(latitude: latitude, longitude: longitude)
            let point = Self.projection.point(place)
            #expect((0...305).contains(point.x) && (0...168).contains(point.y), "\(place) at \(point)")
            let back = try #require(Self.projection.place(at: point))
            #expect(abs(back.latitude - latitude) < 0.001 && abs(back.longitude - longitude) < 0.001, "\(place) came back as \(back)")
        }
        #expect(Self.projection.place(at: .init(x: 1, y: 40)) == nil, "beside the world there is nothing")
    }

    /// All land lies in the box, and no coast runs across the map: the ring's points follow each other closely, the Bering Strait
    /// included.
    @Test func everyCountryLiesOnThePageInOnePiece() {
        for shape in Self.shapes {
            for ring in Self.projection.rings(shape.rings) {
                #expect(ring.allSatisfy { (-1...306).contains($0.x) && (0...168).contains($0.y) }, "\(shape.code)")
                let longest = zip(ring, ring.dropFirst()).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
                #expect(longest < 40, "\(shape.code): a line of \(longest) points")
            }
        }
    }

    /// A trip to Paris fills France, not French Guiana; Alaska and Hawaii belong to the United States on the map.
    @Test func aVisitFillsTheCountryNotItsFarLands() throws {
        func filled(_ code: String) throws -> [[GeoCoordinate]] {
            CountryOutline.filled(Self.shapes.filter { $0.code == code }.flatMap(\.rings))
        }
        #expect(try filled("FR").allSatisfy { ring in ring.allSatisfy { $0.latitude > 35 && $0.longitude > -15 } })
        let states = try filled("US").joined()
        #expect(states.contains { $0.latitude > 60 } && states.contains { $0.latitude < 23 && $0.longitude < -150 })
        let russia = try filled("RU").joined()
        #expect(russia.contains { $0.longitude < -170 }, "both sides of the date line")
    }

    /// The outline on stamps and pages: the land people know, in a square, for every country of the map.
    @Test func everyCountryHasItsOutline() throws {
        var missing: [String] = []
        for country in Self.map.regions where country.level == .country && country.isoCode.count == 2 && country.isoCode != "AQ" {
            guard let rings = CountryOutline.silhouette(of: country.isoCode, in: Self.map) else {
                missing.append(country.isoCode)
                continue
            }
            let points = rings.joined()
            let across = (points.map(\.x).max() ?? 0) - (points.map(\.x).min() ?? 0), down = (points.map(\.y).max() ?? 0) - (points.map(\.y).min() ?? 0)
            #expect(points.allSatisfy { (-0.001...1.001).contains($0.x) && (-0.001...1.001).contains($0.y) }, "\(country.isoCode)")
            #expect(max(across, down) > (country.isoCode == "FM" ? 0.8 : 0.98), "\(country.isoCode) fills its square")
            #expect(points.count < 3_000, "\(country.isoCode): \(points.count) points for a stamp")
        }
        // Only the disputed areas the map draws as countries of their own have none: they are nobody's country (Fuchs 18.11.2026).
        #expect(Set(missing) == Set(Self.map.regions.filter { $0.level == .country && $0.isoCode.count == 2 }.map(\.isoCode))
            .subtracting(Self.shapes.map(\.code)).subtracting(["AQ"]), "\(missing)")
        #expect(CountryOutline.silhouette(of: "XX", in: Self.map) == nil)
        // The United States without Alaska are wider than high, Portugal without the Azores higher than wide.
        func shape(_ code: String) throws -> Double {
            let points = try #require(CountryOutline.silhouette(of: code, in: Self.map)).joined()
            return ((points.map(\.x).max() ?? 0) - (points.map(\.x).min() ?? 0)) / ((points.map(\.y).max() ?? 0) - (points.map(\.y).min() ?? 0))
        }
        #expect(try shape("US") > 1.4 && shape("PT") < 0.7 && shape("IT") < 1.1 && (0.8...1.3).contains(shape("FR")))
    }

    /// A photo can be from a land the offline map has under another country (Réunion, Martinique, Svalbard) or not at all: it had no
    /// outline and no mark (Z392 K4). Now only Tokelau has none, for it stands a dot in a ring (`PassportGeography.tinyIsland`), and
    /// the disputed areas, which are nobody's country.
    @Test func landsUnderAnotherCountryHaveTheirOwnOutline() throws {
        let without = CountryTimeZones.table.keys.filter { CountryOutline.silhouette(of: $0, in: Self.map) == nil }.sorted()
        #expect(without == ["EH", "TK", "TW", "XK"], "\(without)")
        #expect(Self.map.country(code: "TK") == nil && ["EH", "TW", "XK"].allSatisfy { Self.map.country(code: $0) != nil })

        let territories = CountryOutline.territories(in: Self.map)
        #expect(territories.keys.sorted() == ["BQ", "CC", "CX", "GF", "GP", "MQ", "RE", "SJ", "YT"])
        // Each lies where it is, and nothing of the same name elsewhere came along.
        for (code, latitude, longitude, reach) in [("RE", -21.1, 55.5, 1.0), ("GF", 4.0, -53.0, 4), ("GP", 16.2, -61.6, 1), ("MQ", 14.65, -61.0, 1),
                                                   ("YT", -12.8, 45.15, 1), ("SJ", 78.5, 18.0, 18), ("BQ", 14.9, -65.6, 4), ("CX", -10.45, 105.6, 1),
                                                   ("CC", -12.17, 96.83, 1)] {
            let points = try #require(territories[code]).joined()
            #expect(!points.isEmpty && points.allSatisfy { abs($0.latitude - latitude) < reach && abs($0.longitude - longitude) < reach }, "\(code)")
        }

        // On the world map a visit marks Réunion, not France, and France stays as it is.
        let drawn = PassportMap(shapes: Self.shapes, territories: territories, width: 700, height: 364)
        let before = PassportMap(shapes: Self.shapes, width: 700, height: 364)
        #expect(drawn.lands["FR"] == before.lands["FR"] && drawn.lands.count == before.lands.count + territories.count)
        let island = try #require(drawn.lands["RE"]), place = drawn.projection.point(GeoCoordinate(latitude: -21.1, longitude: 55.5))
        #expect(island.isSmall() && hypot(island.middle.x - place.x, island.middle.y - place.y) < 2)
    }

    /// A disputed area is nobody's country (Fuchs 18.11.2026), on a stamp neither: the areas the app cuts out of an outline
    /// (`PassportGeography`) are there for the countries whose main land holds one, in the outline's own coordinates.
    @Test func disputedAreasCanBeCutOutOfAnOutline() throws {
        func holds(_ rings: [[NaturalEarthProjection.Point]], _ latitude: Double, _ longitude: Double) -> Bool {
            let y = -log(tan(.pi / 4 + latitude * .pi / 360)), x = longitude * .pi / 180
            return rings.contains { ring in
                var inside = false, last = ring[ring.count - 1]
                for point in ring {
                    if (point.y > y) != (last.y > y), x < (last.x - point.x) * (y - point.y) / (last.y - point.y) + point.x { inside.toggle() }
                    last = point
                }
                return inside
            }
        }
        for (code, latitude, longitude) in [("MA", 24.5, -13.5), ("IN", 34.1, 74.8), ("IL", 33.0, 35.8), ("GE", 43.0, 41.0)] {
            let land = CountryOutline.flat(of: code, in: Self.map), areas = CountryOutline.disputed(over: code, in: Self.shapes)
            #expect(holds(land, latitude, longitude) && areas.contains { holds($0, latitude, longitude) }, "\(code)")
        }
        // The Crimea is too small to be on Russia's stamp, and most countries have nothing to cut out.
        #expect(!holds(CountryOutline.flat(of: "RU", in: Self.map), 44.95, 34.1))
        #expect(CountryOutline.disputed(over: "IT", in: Self.shapes).isEmpty)
    }

    /// The numbers and rings on the map: on the country, for a small one beside it.
    @Test func everyCountryHasItsPlaceOnTheMap() throws {
        let map = PassportMap(shapes: Self.shapes, width: 305, height: 168)
        for (code, longitude, latitude) in [("FR", 2.0, 47.0), ("US", -100, 40), ("DE", 10, 51), ("AU", 134, -25), ("QA", 51.2, 25.3), ("FJ", 178, -17.8)] {
            let land = try #require(map.lands[code], "\(code)")
            let place = map.projection.point(GeoCoordinate(latitude: latitude, longitude: longitude))
            #expect(hypot(land.middle.x - place.x, land.middle.y - place.y) < 6, "\(code) at \(land.middle), not at \(place)")
        }
        #expect(map.lands["QA"]?.isSmall() == true && map.lands["MT"]?.isSmall() == true && map.lands["FR"]?.isSmall() == false)
        #expect(map.lands["DK"]?.isSmall() == true && map.lands["DK"]?.isSmall(zoom: 3) == false, "seen in the Europe view")
        #expect(map.lands["FR"]?.farRings.isEmpty == false && map.lands["US"]?.rings.count ?? 0 > 10)
        // Every country a trip can be in stands on the map, the smallest too: at the old atlas's step as well.
        let coarse = PassportMap(shapes: AtlasShapes.make(from: Self.map, minimumStepDegrees: 0.3), width: 305, height: 168)
        for code in ["MT", "SG", "VA", "MC", "LI", "SM", "AD", "MV", "FM", "TV", "NR"] {
            #expect(map.lands[code] != nil && coarse.lands[code]?.isSmall() == true, "\(code)")
        }
        #expect(map.lands[""] == nil, "a disputed area is nobody's country (Fuchs 18.11.2026)")
    }

    /// The Europe view holds every visited country of Europe and home, in the proportions of the page.
    @Test func theEuropeViewHoldsEveryCountryThere() throws {
        let map = PassportMap(shapes: Self.shapes, width: 305, height: 168)
        for visited in [["AT"], ["PT", "AT", "US"], ["IS", "GR", "JP"], ["PT", "FI", "GR", "NO"], ["IS", "PT", "AT", "DK", "IT", "FR"], ["MT"]] {
            let frame = try #require(map.europe(visited: visited, home: "DE"), "\(visited)")
            #expect(abs(frame.width / frame.height - 305.0 / 168) < 0.001)
            for code in visited + ["DE"] where Continent.forCountryCode(code) == .europe {
                let land = try #require(map.lands[code])
                #expect(land.left >= frame.x && land.right <= frame.x + frame.width, "\(code) in \(visited)")
                #expect(land.top >= frame.y && land.bottom <= frame.y + frame.height, "\(code) in \(visited)")
            }
        }
        #expect(map.europe(visited: ["US", "JP"], home: "DE") == nil, "nothing to look at closer")
        #expect(map.europe(visited: ["RU"], home: "DE") == nil, "Russia fills the map already")
        #expect(map.europe(visited: ["AT"], home: "US") != nil)
    }

    /// Every ring and number has its place, none over another, also with thirty countries.
    @Test func numbersNeverCoverEachOther() throws {
        let map = PassportMap(shapes: Self.shapes, width: 305, height: 168)
        let few = ["FR", "AT", "PT", "US", "DK", "JP", "IT", "IS"]
        let many = few + ["QA", "AE", "GB", "ES", "NO", "MY", "NZ", "MT", "CF", "RU", "ID", "GR", "BA", "CH", "HR", "CL", "SG", "TH", "VN", "KH", "MA", "EG"]
        for codes in [few, many] {
            let numbers = codes.enumerated().map { (code: $1, number: $0 + 1) }
            for frame in [map.world, try #require(map.europe(visited: ["FR", "AT", "PT", "DK", "IT", "IS"], home: "DE"))] {
                let marks = map.marks(numbers, in: frame, size: 11.5)
                let placed = marks.compactMap { mark in mark.number.map { (mark.code, $0) } }
                for (index, one) in placed.enumerated() {
                    for other in placed[(index + 1)...] {
                        #expect(abs(one.1.x - other.1.x) > 7 || abs(one.1.y - other.1.y) > 9, "\(one) and \(other)")
                    }
                }
                if codes.count == few.count, frame != map.world { #expect(placed.count == marks.count, "\(marks)") }
                if frame == map.world { #expect(marks.count == codes.count && Double(placed.count) > Double(codes.count) * 0.6, "\(placed.count)") }
            }
        }
        let small = map.marks([(code: "QA", number: 9)], in: map.world, size: 11.5)
        #expect(small.first?.ring != nil && small.first?.number != nil)
        #expect(map.marks([(code: "XX", number: 1)], in: map.world, size: 11.5).isEmpty)
    }

    /// A name too long for a stamp has its usual short form, in both languages; a short one keeps its own.
    @Test func longNamesHaveAShortForm() {
        for (code, name) in CountryCode.shortNames {
            #expect(name.german.count <= 15 && name.english.count <= 15, "\(code)")
            #expect(CountryCode.alpha3(code).count == 3, "\(code) is a country")
        }
        #expect(CountryCode.shortName("ae", .german) == "Emirate" && CountryCode.shortName("US", .english) == "USA")
        #expect(CountryCode.shortName("FR", .german) == nil)
    }

    /// The globe of the overview shows the half with the visited countries; what lies behind stays at its edge.
    @Test func theGlobeTurnsToTheVisitedLands() throws {
        let lands = [GeoCoordinate(latitude: 47, longitude: 2), GeoCoordinate(latitude: 47, longitude: 14), GeoCoordinate(latitude: 65, longitude: -18)]
        let europe = PassportGlobe(over: lands, radius: 50)
        #expect((-15...15).contains(europe.middle.longitude) && (30...38).contains(europe.middle.latitude))
        let paris = europe.point(.init(latitude: 48.9, longitude: 2.4)), sydney = europe.point(.init(latitude: -33.9, longitude: 151.2))
        #expect(paris.isInFront && hypot(paris.point.x, paris.point.y) < 25)
        #expect(!sydney.isInFront && abs(hypot(sydney.point.x, sydney.point.y) - 50) < 0.001)
        for shape in Self.shapes {
            #expect(europe.rings(shape.rings).joined().allSatisfy { hypot($0.x, $0.y) < 50.001 }, "\(shape.code)")
        }
        #expect(europe.rings(Self.shapes.filter { $0.code == "NZ" }.flatMap(\.rings)).isEmpty && !europe.graticule.isEmpty)
        let everywhere = PassportGlobe(over: [.init(latitude: 0, longitude: 0), .init(latitude: 0, longitude: 180)], radius: 50)
        #expect(everywhere.middle.longitude == 12 && PassportGlobe(over: [], radius: 50).middle.latitude == 25)
    }

    /// The start page's tile: the ways from home bend over the earth and end at its edge, and the small photos stand clear of each other.
    @Test func waysAndPhotosOnTheGlobe() {
        let munich = GeoCoordinate(latitude: 48.1, longitude: 11.6), tokyo = GeoCoordinate(latitude: 35.7, longitude: 139.7)
        let globe = PassportGlobe(middle: .init(latitude: 0, longitude: -30), radius: 79)
        let ny = GeoCoordinate(latitude: 40.7, longitude: -74), way = globe.arc(from: munich, to: ny)
        let start = globe.point(munich).point, end = globe.point(ny).point
        #expect(hypot(way[0].x - start.x, way[0].y - start.y) < 0.001 && hypot(way[way.count - 1].x - end.x, way[way.count - 1].y - end.y) < 0.001)
        // Over the North Atlantic, not along the parallel.
        #expect(way.map(\.y).min()! < min(start.y, end.y) - 3)
        let toJapan = globe.arc(from: munich, to: tokyo)
        #expect(!toJapan.isEmpty && toJapan.allSatisfy { hypot($0.x, $0.y) <= 79.001 } && toJapan.count < 30)
        #expect(globe.arc(from: munich, to: munich).isEmpty)
        #expect(globe.arc(from: .init(latitude: 10, longitude: 0), to: .init(latitude: -10, longitude: 180)).isEmpty)

        let places = [("IS", 0.0, -40.0), ("PT", 5, -20), ("GR", 40, 0), ("US", -60, 0), ("CN", 90, 0), ("KE", 40, 50)]
        let points = places.map { (id: $0.0, point: NaturalEarthProjection.Point(x: $0.1, y: $0.2)) }
        let inside: (NaturalEarthProjection.Point) -> Bool = { $0.x < 80 }
        #expect(PassportGlobe.apart(points, from: nil, by: 30, atMost: 3, where: inside) == ["IS", "GR", "US"])
        #expect(PassportGlobe.apart(points, from: .init(x: 40, y: 10), by: 30, atMost: 3, where: inside) == ["IS", "US", "KE"])
        #expect(PassportGlobe.apart([], from: nil, by: 30, atMost: 3, where: inside).isEmpty)
    }
}
