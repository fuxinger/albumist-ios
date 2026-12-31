import Testing
@testable import AlbumistCore
import AlbumistTestSupport

extension PlaceResolutionTests {
    /// An answer for the smaller cell that is empty, or names nothing but the country and its region, is no reason to forget the town (Z812):
    /// it stays, counts as asked for in that cell, and a photo without a town takes what there is. Across a border the town goes.
    @Test(arguments: [PlaceComponents(), PlaceComponents(isoCountryCode: "IT", country: "Italy", administrativeArea: "Lazio")])
    func refinementWithoutATownKeepsTheTown(_ answer: PlaceComponents) async throws {
        let collector = ResultCollector()
        let town = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Latium", locality: "Rom")
        let abroad = PlaceComponents(isoCountryCode: "VA", country: "Vatikanstadt", locality: "Vatikanstadt")
        func photos(_ prefix: String, _ place: PlaceComponents?) -> [PlaceResolutionService.Request] {
            requests(Fixture.Places.romeEast, count: 5, prefix: prefix).map {
                .init(assetID: $0.assetID, coordinate: $0.coordinate, hasTown: place != nil, place: place)
            }
        }
        let outcome = try await service(level: .locality, geocoder: FakeGeocoder(answers: [(Fixture.Places.rome, answer)]))
            .resolve(photos("t", town) + photos("a", abroad) + photos("f", nil), refining: true) { await collector.add($0) }
        let places = await collector.places
        #expect(places.count == 15 && places.allSatisfy { !$0.value.needsRefinement(to: 1_000) } && outcome.pendingOnline.isEmpty)
        #expect(places.allSatisfy { $0.key.rawValue.hasPrefix("t") ? $0.value.components == town : $0.value.components.locality == nil })
        #expect(places.allSatisfy { $0.value.components.isoCountryCode == "IT" })
    }
}
