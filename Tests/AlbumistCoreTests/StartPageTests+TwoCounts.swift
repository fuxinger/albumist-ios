import Foundation
import Testing
@testable import AlbumistCore

/// Fuchs' iPhone finding I-15 (2.12.2026): the start page's row of trips and the map named two
/// different numbers of trips, and both were right. The row counts the open suggestions of its
/// area, the map every trip the analysis found, made and set-aside ones too. The row shows no
/// number since ("Alle anzeigen", `StartPageSourceTests.theHeaderShowsNoNumber`); this test
/// holds each number to its own meaning, so neither drifts into the other.
extension StartPageTests {
    static let oslo = trip("Oslo, März 2020", daysAgo: 1_000)
    static let porto = trip("Porto, Mai 2019", daysAgo: 1_300)

    @Test func theRowCountsOpenTripsTheMapEveryTripFound() {
        // Six trips found: "Kyoto" is made into an album, "Lissabon" set aside, four stay open.
        let trips = [Self.kyoto, Self.split, Self.rome, Self.lisbon, Self.oslo, Self.porto]
        let page = Self.page(trips, open: [Self.split, Self.rome, Self.oslo, Self.porto])
        let row = Self.row(.trips, in: page)
        #expect(row?.openCount == 4, "the row counts the open trips, the big cards above it included")
        #expect(row?.showsAll == true)
        #expect(StartPage.openCount(proposals: trips, open: Set([Self.split, Self.rome, Self.oslo, Self.porto].map(\.id)),
                                    areas: Self.areas) == 4, "\"N Vorschläge bereit\" says the same")

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let facts = trips.flatMap { trip in
            trip.assetIDs.sorted().prefix(3).map { asset in
                AssetFacts(asset: AssetSnapshot(id: asset, creationDate: trip.dateRange?.start),
                           place: PlaceComponents(isoCountryCode: "IT", country: "Italien", locality: trip.title),
                           tripID: trip.id, contentKnown: true)
            }
        }
        #expect(TravelAtlas.compute(facts: facts, calendar: utc).tripCount == 6, "the made and the set-aside trip stay on the map")
    }
}
