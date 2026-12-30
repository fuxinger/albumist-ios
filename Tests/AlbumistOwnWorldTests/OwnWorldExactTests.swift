import Foundation
import Testing
import AlbumistCore
import AlbumistMap
@testable import AlbumistOwnWorld

/// Which photos of a trip the film ends in exactly (A272), what the page is told of them, and what it says.
struct OwnWorldExactTests {
    private static func photo(_ file: String, _ stop: Int) -> OwnWorldPhoto { OwnWorldPhoto(file: file, stop: stop, by: "", licence: "CC0", from: "") }

    private static func said(_ width: Int = 1_200, _ height: Int = 1_600, latitude: Double = 46.02) -> LandingPhoto {
        LandingPhoto(properties: ["{GPS}": ["Latitude": latitude, "LatitudeRef": "N", "Longitude": 7.75, "LongitudeRef": "E"]], width: width, height: height)
    }

    private static func entry(_ ending: LandingVerdict.Ending, above: Double? = 1.7, focal: Double = 0.85) -> LandingResults.Entry {
        let camera = LandingCamera(pitch: -12, roll: 2, focal: focal)
        let verdict = LandingVerdict(ending: ending, reason: .mountains, direction: 227, camera: camera, eye: 2_501.7, above: above, value: 3)
        return .init(verdict, of: said(), network: 90, all: 400)
    }

    private static func landings(_ entries: [String: LandingResults.Entry]) -> LandingResults {
        var results = LandingResults()
        results.photos = entries
        return results
    }

    private static var landing: OwnWorldExactLanding {
        get throws {
            let photo = try #require(OwnWorldExactPhoto.all(landings(["a.jpg": entry(.exact)]), photos: [photo("a.jpg", 1)], stops: [1]).first)
            let flight = OwnWorldTrackTests.flight(), times = try #require(OwnWorldApproach.Times(flight, stop: 1))
            return OwnWorldExactLanding(photo: photo, pose: photo.pose(on: 2_500), times: times)
        }
    }

    @Test func onlyAStopsOneSurePhotoEndsExactly() {
        let landings = Self.landings(["a.jpg": Self.entry(.exact), "b.jpg": Self.entry(.partly), "c.jpg": Self.entry(.exact), "d.jpg": Self.entry(.soft),
                                      "e.jpg": Self.entry(.exact, above: nil), "f.jpg": Self.entry(.exact)])
        let photos = [Self.photo("a.jpg", 0), Self.photo("b.jpg", 1), Self.photo("c.jpg", 2), Self.photo("d.jpg", 2),
                      Self.photo("e.jpg", 3), Self.photo("f.jpg", 4)]
        let found = OwnWorldExactPhoto.all(landings, photos: photos, stops: [0, 1, 2, 3, 5])
        #expect(found.map(\.file) == ["a.jpg"] && found.first?.shape == 0.75 && found.first?.above == 1.7)
        #expect(OwnWorldExactPhoto.all(nil, photos: photos, stops: [0]).isEmpty)
        #expect(OwnWorldExactPhoto.all(LandingResults(problem: .noNetwork), photos: photos, stops: [0]).isEmpty)
        // What another ending found out keeps no place.
        #expect(Self.entry(.partly).spot == nil && Self.entry(.exact).spot != nil)
    }

    @Test func theEyeStandsOnTheGroundThatIsDrawn() throws {
        let photo = try Self.landing.photo
        #expect(photo.pose(on: 2_498).eye == 2_499.7)
        var low = photo
        low.above = -3
        #expect(low.pose(on: 2_498).eye == 2_499.4)
    }

    @Test func thePageIsToldTheCamera() throws {
        let landing = try Self.landing
        let text = try #require(OwnWorldExactLanding.json([landing.word()]))
        let words = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        let word = try #require(words.first), numbers = word.compactMapValues { ($0 as? NSNumber)?.doubleValue }
        #expect(word["datei"] as? String == "a.jpg" && word["genau"] == nil && numbers["halt"] == 1)
        #expect(numbers["t"] == landing.times.stands && numbers["geht"] == landing.times.goes && (word["ort"] as? [Double]) == [46.02, 7.75, 2_501.7])
        // The long side is the height here: 850 thousandths of it from the lens.
        #expect(numbers["w"] == 750 && numbers["h"] == 1_000 && numbers["f"] == 850)
        #expect(numbers["richtung"] == 227 && numbers["neigung"] == -12 && numbers["rolle"] == 2)
        #expect(abs(landing.pose.halfWidth - 750 / 2 / 850) < 1e-12)
    }

    @Test func whatWasReckonedHoldsForTheSameSpotAlone() throws {
        let landing = try Self.landing, again = try Self.landing
        var other = landing
        other.pose.eye += 0.1
        #expect(landing.key != other.key && landing.key == again.key)
        other = landing
        other.times.stands += 0.5
        #expect(landing.key != other.key)
    }

    @Test func thePagesAnswersAreRead() throws {
        let colours = Data([255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255]), metres: [Float] = [600_000, 9_000, 12.5, 0]
        let far = metres.withUnsafeBytes { Data($0) }
        let good: [String: Any] = ["b": 2, "h": 2, "farben": colours.base64EncodedString(), "weit": far.base64EncodedString()]
        let sights = OwnWorldExactLanding.sights([good, NSNull(), ["b": 2, "h": 3, "farben": colours.base64EncodedString(), "weit": ""]] as [Any], count: 3)
        let sight = try #require(sights[0])
        #expect(sights[1] == nil && sights[2] == nil && sight.metres == [600_000, 9_000, 12.5, 1] && sight.isSky(0) && !sight.isSky(1))
        #expect(sight.colours[1, 0] == SIMD4(0, 1, 0, 0) && sight.colours[0, 1] == SIMD4(0, 0, 1, 0))
        #expect(OwnWorldExactLanding.sights(nil, count: 2) == [nil, nil] && OwnWorldExactLanding.sights([good], count: 2) == [nil, nil])
        #expect(OwnWorldExactLanding.stops([0, 2, 7] as [Any], of: [0, 1, 2]) == [0, 2] && OwnWorldExactLanding.stops(nil, of: [1]).isEmpty)
    }

    @Test func itIsKeptBesideTheLandscapeAndGoesWithIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("genau-\(UUID().uuidString)"), shelf = OwnWorldShelf(folder: folder)
        defer { shelf.remove() }
        let field = OwnWorldField(width: 256, height: 8) { column, row in SIMD4(Float(column) / 255, Float(row) / 255, 0, 0) }
        let photo = OwnWorldRevealPhoto(colours: field, kinds: field, near: Array(repeating: true, count: 2_048)), map = OwnWorldReveal.Map(field)
        shelf.reveals.keep(photo, of: "fotos/halt0-1.jpg")
        #expect(shelf.reveals.photo(of: "fotos/halt0-1.jpg") == photo && shelf.reveals.photo(of: "fotos/halt1-1.jpg") == nil)
        let made = try JSONDecoder().decode(OwnWorldReveal.self, from: JSONSerialization.data(withJSONObject: [
            "welle": ["b": 256, "h": 8, "d": map.d.base64EncodedString()], "rand": ["b": 256, "h": 8, "d": map.d.base64EncodedString()], "hoch": 1, "weiss": 0,
            "ma": [1, 1, 1], "mb": [0, 0, 0], "na": [1, 1, 1], "nb": [0, 0, 0]
        ] as [String: Any]))
        shelf.reveals.keep(made, of: "fotos/halt0-1.jpg", key: "one")
        #expect(shelf.reveals.reveal(of: "fotos/halt0-1.jpg", key: "one") == made && shelf.reveals.reveal(of: "fotos/halt0-1.jpg", key: "two") == nil)
        shelf.forgetLandings()
        #expect(shelf.reveals.photo(of: "fotos/halt0-1.jpg") == nil && shelf.reveals.reveal(of: "fotos/halt0-1.jpg", key: "one") == nil)
    }

    @Test func theReportCountsThem() {
        var measured = OwnWorldMeasurement(look: .own)
        #expect(!measured.lines.contains { $0.contains("exactly found") })
        measured.exact = OwnWorldExactMeasurement(asked: 3, flown: 2, arisen: 1, refused: ["too fast": 1], known: 1, sight: 2_400, reckoned: 310)
        #expect(measured.lines.contains("own world: 3 stops with an exactly found photo, 2 flown into, 1 arise in the landscape, 1 not: too fast; "
                                        + "1 known before, the page looked 2400 ms, reckoned in 310 ms"))
    }

    @Test func heightsAreMetresAboveTheSeaBothWays() {
        // A landscape in the mountains counts from higher up (`ort.h`): what it says gets that on top, what it is told loses it.
        #expect(OwnWorldWord.heights.contains("p[2] + grund") && OwnWorldWord.photos.contains("foto.ort[2] - grund"))
        #expect(OwnWorldWord.arises.contains("welt.sicht") && OwnWorldWord.arises.contains("welt.genau"))
    }
}
