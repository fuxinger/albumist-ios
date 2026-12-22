import Foundation
import Testing
import AlbumistCore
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
}
