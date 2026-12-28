import Foundation
import Testing
@testable import AlbumistCore

/// Fuchs' iPhone finding I-15 (2.12.2026): the start page's row of trips and the map named two
/// different numbers of trips, and both were right. The start page shows no number of trips since (the shelf "Deine
/// Reisen" with "Alle anzeigen", A95), and "Weitere Alben" counts no trip (E30-92, P1-R2); the map counts every trip
/// the analysis found, made and set-aside ones too (`TravelCountTests.aTripSetAsideStillCounts`). This test holds the shelf
/// to its own meaning.
extension StartPageTests {
    static let oslo = trip("Oslo, März 2020", daysAgo: 1_000)
    static let porto = trip("Porto, Mai 2019", daysAgo: 1_300)

    @Test func theShelfShowsTheOpenTripsAndThoseWithAnAlbum() {
        // Six trips found: "Kyoto" is made into an album, "Lissabon" set aside, four stay open.
        let trips = [Self.kyoto, Self.split, Self.rome, Self.lisbon, Self.oslo, Self.porto]
        let open = [Self.split, Self.rome, Self.oslo, Self.porto]
        let page = Self.page(trips, open: open, complete: [Self.kyoto])
        #expect(page.hero?.trip == Self.kyoto.id, "the newest one, with its album")
        #expect(page.shelf?.trips == [Self.split.id, Self.rome.id, Self.oslo.id, Self.porto.id], "the set-aside trip is not on the shelf")
        #expect(page.shelf?.showsAll == true)
        #expect(StartPage.openCount(proposals: trips, open: Set(open.map(\.id)), areas: Self.areas) == 4,
                "open trips count as open: no ring at \"0 %\" while they wait")
        #expect(page.moreAlbums == nil, "no number of trips under \"Alben in Fotos\"")
    }
}
