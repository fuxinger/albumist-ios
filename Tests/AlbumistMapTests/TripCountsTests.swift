import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fuchs' iPhone (2.12.2026, I-15): the start page said "Reisen – Alle 41", the map "77 Reisen". Both numbers are
/// right, each by its own definition, and this test keeps them so: the start page counts the trip suggestions still
/// open (`StartPage.openCount`: no album yet, not set aside), the map every trip the analysis found, those that are
/// albums already or were set aside included (`MapSummary.trips`; "a dismissed trip is still on the map"). What was
/// wrong are the words: "Alle 41" beside "Reisen" reads as all trips (the start page's wording, A95 with Design).
@Suite("Trip counts on the start page and the map")
struct TripCountsTests {
    typealias World = MapSummaryTests.World

    @Test("The start page counts the open trip suggestions, the map all trips found")
    func eachCountKeepsItsDefinition() {
        let ids = [World.iceland, World.portugal, World.passauTrip, World.straubingTrip]
        let proposals = ids.map { AlbumProposal(id: $0, kind: .trip, title: "Reise \($0.rawValue)", assetIDs: [AssetID("\($0.rawValue).0")]) }
        // Iceland open, Portugal set aside ("Nicht jetzt"), Passau an album already, Straubing picked for "Anlegen".
        let decisions: [AlbumistID: ProposalDecision] = [World.portugal: .reject, World.straubingTrip: .createNew(title: nil, folderPath: nil)]
        let open = Set(proposals.filter { StartPage.isOpen(decision: decisions[$0.id], complete: $0.id == World.passauTrip) }.map(\.id))
        #expect(open == [World.iceland, World.straubingTrip])
        #expect(StartPage.openCount(proposals: proposals, open: open, areas: [.trips]) == 2)

        let titles = MapInput.tripTitles(shown: proposals.filter { $0.id != World.portugal },
                                         dismissed: proposals.filter { $0.id == World.portugal })
        let summary = MapSummary.build(MapSummaryTests.world.input(titles: titles))
        #expect(summary.trips.map(\.id) == ids, "every trip found is on the map, set aside or an album already")
        #expect(summary.trips.map(\.title) == ids.map { "Reise \($0.rawValue)" })
    }
}
