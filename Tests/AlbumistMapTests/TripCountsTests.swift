import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fuchs' iPhone (2.12.2026, I-15): the start page said "Reisen – Alle 41", the map "77 Reisen". Both numbers were
/// right, each by its own definition, and this test keeps them so: the start page shows no number of trips (A159, point 1);
/// its big trip and the shelf "Deine Reisen" together hold the trips still open or with their album, the big one only once
/// (Entwurf A, E30-100). The map counts every trip the analysis found, those that are albums
/// already or were set aside included (`MapSummary.trips`; "a dismissed trip is still on the map").
@Suite("Trip counts on the start page and the map")
struct TripCountsTests {
    typealias World = MapSummaryTests.World

    @Test("The big trip and the shelf hold the open trips and those with an album, the map all trips found")
    func eachCountKeepsItsDefinition() throws {
        let ids = [World.iceland, World.portugal, World.passauTrip, World.straubingTrip]
        let proposals = ids.map { AlbumProposal(id: $0, kind: .trip, title: "Reise \($0.rawValue)", assetIDs: [AssetID("\($0.rawValue).0")]) }
        // Iceland open, Portugal set aside ("Nicht jetzt"), Passau an album already, Straubing picked for "Anlegen".
        let decisions: [AlbumistID: ProposalDecision] = [World.portugal: .reject, World.straubingTrip: .createNew(title: nil, folderPath: nil)]
        let open = Set(proposals.filter { StartPage.isOpen(decision: decisions[$0.id], complete: $0.id == World.passauTrip) }.map(\.id))
        #expect(open == [World.iceland, World.straubingTrip])
        var input = StartPage.Input(proposals: proposals, open: open, complete: [World.passauTrip], areas: [.trips], analysedOnce: true,
                                    nothingMadeYet: false)
        let page = StartPage.make(input)
        let shelf = try #require(page.shelf), hero = try #require(page.hero).trip
        #expect(Set(shelf.trips + [hero]) == [World.iceland, World.passauTrip, World.straubingTrip])
        #expect(!shelf.trips.contains(hero), "the big trip stands on the shelf once more")
        #expect(shelf.done == [World.passauTrip])
        #expect(StartPage.openCount(proposals: proposals, open: open, areas: [.trips]) == 2)
        // A trip made into an album on this page keeps its place on the shelf, as made.
        input.visit.created = [World.straubingTrip]
        input.visit.awaitingDone = [World.straubingTrip]
        let made = StartPage.make(input)
        #expect(made.shelf?.trips == shelf.trips)
        #expect(made.made == [World.straubingTrip])

        let titles = MapInput.tripTitles(shown: proposals.filter { $0.id != World.portugal },
                                         dismissed: proposals.filter { $0.id == World.portugal })
        let summary = MapSummary.build(MapSummaryTests.world.input(titles: titles))
        #expect(summary.trips.map(\.id) == ids, "every trip found is on the map, set aside or an album already")
        #expect(summary.trips.map(\.title) == ids.map { "Reise \($0.rawValue)" })
    }
}
