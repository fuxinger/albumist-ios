import CoreLocation
import XCTest
import AlbumistCore
import AlbumistWorldMap
@testable import Albumist

/// Z375, Mac proof only: which region, district and town Apple names in several parts of one big town. Not for main.
/// Public squares and landmarks only.
final class TownPartsProof: XCTestCase {
    private static let towns: [(String, [(Double, Double)])] = [
        ("London", [(51.5074, -0.1278), (51.5055, -0.0754), (51.4934, 0.0098), (51.5560, -0.2795), (51.4700, -0.4543), (51.5390, -0.1426), (51.4613, -0.1156)]),
        ("New York", [(40.7580, -73.9855), (40.6892, -74.0445), (40.6782, -73.9442), (40.7282, -73.7949), (40.8448, -73.8648), (40.5795, -74.1502)]),
        ("Houston", [(29.7604, -95.3698), (29.9902, -95.3368), (29.5593, -95.0900), (29.6197, -95.6349), (29.7355, -95.6300)]),
        ("Dallas", [(32.7767, -96.7970), (32.9900, -96.7500), (32.9980, -96.8300), (32.7500, -96.9000)]),
        ("Atlanta", [(33.7490, -84.3880), (33.7560, -84.3200), (33.6407, -84.4277)]),
        ("Chicago", [(41.8781, -87.6298), (41.9742, -87.9073), (41.7000, -87.6200)]),
        ("Los Angeles", [(34.0522, -118.2437), (34.1016, -118.3267), (33.9850, -118.4695), (33.7400, -118.2900)]),
        ("Kansas City", [(39.0997, -94.5786), (39.1141, -94.6275), (39.2976, -94.7139)]),
        ("Paris", [(48.8566, 2.3522), (48.8867, 2.3431), (48.8584, 2.2945), (48.8331, 2.4350), (48.8924, 2.2360)]),
        ("Rom", [(41.8902, 12.4922), (41.9029, 12.4534), (41.7325, 12.2766), (41.8003, 12.2389), (42.0200, 12.4000)]),
        ("Madrid", [(40.4168, -3.7038), (40.4722, -3.5608), (40.5000, -3.7100)]),
        ("Barcelona", [(41.3851, 2.1734), (41.4145, 2.1527), (41.2974, 2.0833)]),
        ("Berlin", [(52.5200, 13.4050), (52.4300, 13.1900), (52.4470, 13.5700), (52.3667, 13.5033)]),
        ("München", [(48.1374, 11.5755), (48.1500, 11.4600), (48.3537, 11.7750)]),
        ("Hamburg", [(53.5511, 9.9937), (53.4600, 9.9800), (53.5600, 9.8000)]),
        ("Köln", [(50.9413, 6.9583), (50.8659, 7.1427), (51.0300, 6.9700)]),
        ("Wien", [(48.2082, 16.3738), (48.1845, 16.3122), (48.1103, 16.5697), (48.2700, 16.4100)]),
        ("Zürich", [(47.3769, 8.5417), (47.4582, 8.5555)]),
        ("Basel", [(47.5596, 7.5886), (47.5700, 7.6050), (47.5400, 7.6200), (47.5450, 7.5700)]),
        ("Istanbul", [(41.0082, 28.9784), (40.9900, 29.0270), (41.0430, 29.0070), (41.2600, 28.7400), (40.8986, 29.3092)]),
        ("Tokio", [(35.6812, 139.7671), (35.6595, 139.7005), (35.7148, 139.7967), (35.5494, 139.7798), (35.6329, 139.8804)]),
        ("Osaka", [(34.6937, 135.5023), (34.6654, 135.4323), (34.6873, 135.5259), (34.4342, 135.2440)]),
        ("Kyoto", [(35.0116, 135.7681), (34.9671, 135.7727), (35.0094, 135.6668)]),
        ("Seoul", [(37.5665, 126.9780), (37.5126, 127.1026), (37.5512, 126.9882)]),
        ("Peking", [(39.9042, 116.4074), (39.9999, 116.2755), (40.0799, 116.6031)]),
        ("Hongkong", [(22.2793, 114.1628), (22.2988, 114.1722), (22.3080, 113.9185)]),
        ("Bangkok", [(13.7563, 100.5018), (13.7200, 100.5300), (13.6900, 100.7501)]),
        ("Singapur", [(1.2839, 103.8515), (1.2494, 103.8303), (1.3048, 103.8318), (1.4043, 103.7930), (1.3644, 103.9915), (1.3200, 103.7000)]),
        ("Kuala Lumpur", [(3.1390, 101.6869), (3.2379, 101.6840), (3.1579, 101.7116)]),
        ("Sydney", [(-33.8568, 151.2153), (-33.8915, 151.2767), (-33.7969, 151.2840), (-33.9399, 151.1753)]),
        ("Melbourne", [(-37.8136, 144.9631), (-37.8679, 144.9740), (-37.6690, 144.8410)]),
        ("Dubai", [(25.2048, 55.2708), (25.0805, 55.1403), (25.2532, 55.3657)]),
        ("Kairo", [(30.0444, 31.2357), (29.9792, 31.1342), (30.1219, 31.4056)]),
        ("Kapstadt", [(-33.9249, 18.4241), (-34.1970, 18.4500), (-33.9715, 18.6021)]),
        ("Rio de Janeiro", [(-22.9519, -43.2105), (-22.9711, -43.1822), (-22.8099, -43.2506)]),
        ("Buenos Aires", [(-34.6037, -58.3816), (-34.6345, -58.3631), (-34.8222, -58.5358)]),
        ("Mexiko-Stadt", [(19.4326, -99.1332), (19.3550, -99.1620), (19.4361, -99.0719)]),
        ("Lissabon", [(38.7223, -9.1393), (38.6916, -9.2160), (38.7756, -9.1354)]),
        ("Prag", [(50.0755, 14.4378), (50.1008, 14.2600), (50.0903, 14.4000)]),
        ("Mailand", [(45.4642, 9.1900), (45.4781, 9.1240), (45.4500, 9.2780)]),
        ("Marrakesch", [(31.6295, -7.9811), (31.6417, -8.0030)]),
        ("Kopenhagen", [(55.6761, 12.5683), (55.6929, 12.5992), (55.6180, 12.6508)]),
        ("Monaco", [(43.7384, 7.4246)]), ("Vatikan", [(41.9022, 12.4539)]), ("Luxemburg", [(49.6116, 6.1319)]),
    ]

    func testEveryPartOfABigTown() async throws {
        try FilmProofGate.require()
        let map = try WorldMapResource.load(), german = map.renamer(to: .german)
        let geocoder = SystemGeocoder(locale: Locale(identifier: "de_DE"))
        let start = Date()
        var asked = 0, named = 0
        for (town, points) in Self.towns {
            for (latitude, longitude) in points where Date().timeIntervalSince(start) < 480 {
                let place = GeoCoordinate(latitude: latitude, longitude: longitude)
                var answer: PlaceComponents?
                for attempt in 0..<3 {
                    do { answer = try await geocoder.reverseGeocode(place); break } catch {
                        print("GEO_TOWN_WAIT \(town) \(attempt) \(error)")
                        try await Task.sleep(for: .seconds(20))
                    }
                }
                asked += 1
                let match = map.lookup(place)
                guard let answer else { print("GEO_TOWN \(town)|\(latitude),\(longitude)|no answer"); continue }
                named += 1
                print("GEO_TOWN \(town)|\(latitude),\(longitude)|\(answer.isoCountryCode ?? "-")|\(answer.administrativeArea ?? "-")"
                      + "|\(answer.subAdministrativeArea ?? "-")|\(answer.locality ?? "-")|\(answer.subLocality ?? "-")"
                      + "|\(match.region?.nameDE ?? "-")|\(match.regionIsCertain)|\(german.regionIdentity(of: answer) ?? "-")")
                try await Task.sleep(for: .milliseconds(1_100))
            }
        }
        print("GEO_TOWN_SUM asked \(asked), named \(named), \(Int(Date().timeIntervalSince(start))) s")
        XCTAssertGreaterThan(named, 20)
    }
}
