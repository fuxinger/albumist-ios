import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's rule for two photos at a stop (idea 5, Nr. 42): only at main stops („viele Fotos, langer Aufenthalt“, at most
/// five), only a second photo „wirklich anders“ than the first („mindestens 10 Minuten Abstand, andere Bildart“), never
/// more than two.
@Suite("Two photos at a stop: the rule")
struct PhotoPairRuleTests {
    static let noon = Date(timeIntervalSince1970: 1_757_678_400)

    static func look(_ minutes: Double, _ keywords: Set<String>, aspect: Double = 1.5) -> PhotoPair.Look {
        PhotoPair.Look(taken: noon.addingTimeInterval(minutes * 60), keywords: keywords, aspect: aspect)
    }

    static let landscape: Set<String> = ["outdoor", "land", "grass", "hill", "tree", "field"]
    static let people: Set<String> = ["people", "adult", "child", "smile", "outdoor"]
    static let food: Set<String> = ["food", "pasta", "dish", "table", "restaurant"]

    @Test("Really different: at least 10 minutes apart and at most a third of their keywords shared; what is not known is not")
    func reallyDifferent() {
        #expect(PhotoPair.differs(Self.look(0, Self.landscape), Self.look(10, Self.people)))
        #expect(PhotoPair.differs(Self.look(0, Self.food), Self.look(-90, Self.landscape)))
        #expect(!PhotoPair.differs(Self.look(0, Self.landscape), Self.look(9.9, Self.people)), "less than 10 minutes apart")
        // Two views of the same hills: most keywords shared.
        #expect(!PhotoPair.differs(Self.look(0, Self.landscape), Self.look(40, ["outdoor", "land", "grass", "hill", "tree", "road"])))
        // A third shared is still different, a little more is not.
        #expect(PhotoPair.differs(Self.look(0, ["a", "b", "c", "d"]), Self.look(30, ["a", "b", "e", "f"])))
        #expect(!PhotoPair.differs(Self.look(0, ["a", "b", "c"]), Self.look(30, ["a", "b", "d"])))
        var unknown = Self.look(30, Self.people)
        unknown.taken = nil
        #expect(!PhotoPair.differs(Self.look(0, Self.landscape), unknown), "no time")
        #expect(!PhotoPair.differs(Self.look(0, Self.landscape), Self.look(30, [])), "nothing seen yet")
    }

    @Test("Main stops: the half with the most photos, the longer stay first among equals, at most five")
    func mainStops() {
        func stations(_ counts: [Int], stays: [Double]? = nil) -> [PhotoPair.Station] {
            counts.enumerated().map { PhotoPair.Station(photos: $1, stay: stays?[$0] ?? 3600, looks: []) }
        }
        #expect(PhotoPair.mainStops(stations([38, 61, 44, 83, 22, 64])) == [1, 3, 5])
        #expect(PhotoPair.mainStops(stations([10, 10, 10, 10], stays: [600, 7200, 3600, 60])) == [1, 2])
        #expect(PhotoPair.mainStops(stations([5])) == [0])
        #expect(PhotoPair.mainStops(stations([5, 9, 7])) == [1, 2])
        #expect(PhotoPair.mainStops(stations(Array(1...14))).count == 5)
        #expect(PhotoPair.mainStops(stations(Array(1...14))) == [9, 10, 11, 12, 13])
        #expect(PhotoPair.mainStops([]).isEmpty)
    }

    @Test("The second is the best photo really different from the first; none at other stops, none with one photo")
    func choosesTheSecond() {
        let first = Self.look(0, Self.landscape)
        let similar = Self.look(25, ["outdoor", "land", "grass", "hill", "tree", "sky"])
        let soon = Self.look(5, Self.people)
        let different = Self.look(80, Self.food, aspect: 0.75)
        let stations = [
            // A main stop: its second best is too like the first, its third is the one.
            PhotoPair.Station(photos: 90, stay: 7200, looks: [first, similar, different]),
            // A main stop: the people were taken five minutes later only.
            PhotoPair.Station(photos: 80, stay: 7200, looks: [first, soon]),
            // A main stop with one photo.
            PhotoPair.Station(photos: 70, stay: 7200, looks: [first]),
            // Not a main stop, though its second would do.
            PhotoPair.Station(photos: 3, stay: 600, looks: [first, different]),
            // Nothing known of its first photo.
            PhotoPair.Station(photos: 60, stay: 7200, looks: [nil, different]),
            PhotoPair.Station(photos: 2, stay: 60, looks: []),
        ]
        #expect(PhotoPair.choose(stations) == [2, nil, nil, nil, nil, nil])
        #expect(PhotoPair.choose([]).isEmpty)
    }

    @Test("The trip's photos carry what the rule needs; a station's count and stay come from all its photos")
    func tripPhotosCarryLooks() throws {
        let a = PlaybackFixture.at(43.06, 11.61), b = PlaybackFixture.at(43.32, 11.33)
        let geometry = PlaybackFixture.geometry([(a, 0), (b, 1)])
        func fact(_ id: String, _ minutes: Double, _ place: GeoCoordinate, width: Int = 4032, height: Int = 3024,
                  keywords: Set<String>) -> AssetFacts {
            AssetFacts(asset: AssetSnapshot(id: AssetID(id), kind: .image, creationDate: Self.noon.addingTimeInterval(minutes * 60),
                                            location: place, pixelWidth: width, pixelHeight: height),
                       tripID: geometry.id, keywords: keywords, contentKnown: true)
        }
        let facts = [
            fact("1", 0, a, keywords: ["outdoor", "hill"]),
            fact("2", 95, a, width: 3024, height: 4032, keywords: ["food"]),
            fact("3", 300, b, keywords: ["building"]),
        ]
        // Today's film needs no looks: none are worked out (E30-42).
        #expect(TripPhotos.collect(geometry: geometry, facts: facts).looks.isEmpty)
        let photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true)
        let look = try #require(photos.looks[AssetID("2")])
        #expect(look.keywords == ["food"] && abs(look.aspect - 0.75) < 1e-9 && look.taken == Self.noon.addingTimeInterval(95 * 60))
        #expect(!look.favorite && look.beauty == nil)
        let stations = photos.pairStations(places: [[0], [1]], best: [[AssetID("1"), AssetID("2")], [AssetID("3")]])
        #expect(stations.map(\.photos) == [2, 1])
        #expect(stations[0].stay == 95 * 60 && stations[1].stay == 0)
        #expect(stations[0].looks.count == 2 && stations[0].looks[1] == look)
    }
}
