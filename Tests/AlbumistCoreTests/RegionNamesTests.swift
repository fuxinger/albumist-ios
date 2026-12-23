import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Z375: Apple's place search names a region otherwise than the map ("TX", "BS", "Osaka"), measured on the Mac on 23.12.2026 for
/// 165 towns (run 51272869021).
@Suite("Regions by the names of the place search (Z375)")
struct RegionNamesTests {
    static let map: OfflineWorldMap = OfflineWorldMapTests.map

    static func german(_ name: String, _ code: String) -> String? {
        map.country(code: code).flatMap { map.region(named: name, in: $0) }?.nameDE
    }

    @Test(arguments: [
        ("US", "TX", "Texas"), ("US", "CA", "Kalifornien"), ("US", "WA", "Washington"), ("AU", "NSW", "New South Wales"),
        ("AU", "WA", "Western Australia"),
        ("CA", "ON", "Ontario"), ("CA", "BC", "British Columbia"), ("AU", "TAS", "Tasmanien"), ("AU", "Lord-Howe-Insel", "Lord-Howe-Insel"),
        ("BR", "RJ", "Rio de Janeiro"), ("CH", "BS", "Kanton Basel-Stadt"),
        ("CH", "SG", "Kanton St. Gallen"), ("CH", "TI", "Kanton Tessin"), ("BE", "Provinz Limburg", "Limburg"), ("BE", "Provinz Lüttich", "Lüttich"),
        ("JP", "Osaka", "Präfektur Osaka"), ("JP", "Kyōto", "Präfektur Kyōto"), ("CL", "Région Metropolitana de Santiago", "Metropolregion Santiago"),
        ("DE", "Bayern", "Bayern"), ("DE", "Bavaria", "Bayern"), ("DE", "BY", "Bayern"), ("FR", "Ile-de-France", "Île-de-France"), ("GB", "England", "England"),
    ])
    func aNameOfThePlaceSearchMeansTheMapsRegion(code: String, name: String, german: String) {
        #expect(Self.german(name, code) == german)
    }

    /// Apple cuts these regions otherwise than the map, or calls them by a name the map does not have: no guess.
    @Test(arguments: [("EG", "Kairo"), ("ES", "Granada"), ("AR", "CABA"), ("DO", "Región Cibao Norte"), ("SG", "SG"), ("CH", ""),
                      ("US", "State"), ("US", "Region")])
    func aNameTheMapDoesNotHaveMeansNone(code: String, name: String) {
        #expect(Self.german(name, code) == nil)
    }

    /// The map's own names go before codes and shortened names: every region is still found by both its names, as before.
    @Test func everyRegionKeepsItsOwnNames() {
        let regions = Self.map.regions.filter { $0.level == .region && $0.parent != nil }
        #expect(regions.count > 4_000)
        var missed: [String] = []
        for region in regions {
            for name in [region.nameDE, region.nameEN] where !name.isEmpty {
                let found = Self.map.region(named: name, in: Self.map.regions[region.parent!])
                // Two regions of one name in a country (Peru's Lima): the first of them, as before.
                if found.map({ [$0.nameDE, $0.nameEN].map(PlaceKey.normalize) })?.contains(PlaceKey.normalize(name)) != true { missed.append(name) }
            }
        }
        #expect(missed.isEmpty, "\(missed.prefix(5))")
    }

    /// Half of the measured towns: where the map is sure of the region its name stands, elsewhere Apple's was left as it came.
    @Test func theAnswerAtABorderGetsTheMapsName() async throws {
        let basel = GeoCoordinate(latitude: 47.5474, longitude: 7.5896)
        let match = Self.map.lookup(basel)
        try #require(match.countryIsCertain && !match.regionIsCertain)
        let answer = PlaceComponents(isoCountryCode: "CH", country: "Schweiz", administrativeArea: "BS", locality: "Basel")
        for (language, name) in [(TitleLanguage.german, "Kanton Basel-Stadt"), (.english, "Basel-Stadt")] {
            let service = PlaceResolutionService(map: Self.map, geocoder: nil, cache: MemoryPlaceCache(),
                                                 policy: PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: language))
            #expect(await service.merge(online: answer, offline: match, at: basel)?.components.administrativeArea == name)
            // The country is not sure either (Konstanz): Apple's country, Apple's region, the map's name for it.
            let unsure = await service.merge(online: PlaceComponents(isoCountryCode: "CH", country: "Schweiz", administrativeArea: "BS", locality: "Basel"),
                                             offline: nil, at: basel)
            #expect(unsure?.components.administrativeArea == name)
        }
    }

    /// Stored places are named once more by the names understood now; the key stays.
    @Test func aStoredRegionGetsTheMapsName() {
        let stored = PlaceComponents(isoCountryCode: "US", country: "USA", administrativeArea: "TX", locality: "Paris", administrativeAreaKey: "tx")
        let renamed = Self.map.renamed(stored, to: .german)
        #expect(renamed.administrativeArea == "Texas" && renamed.administrativeAreaKey == "tx")
        #expect(Self.map.renamed(PlaceComponents(isoCountryCode: "ES", administrativeArea: "Granada"), to: .german).administrativeArea == "Granada")
    }
}
