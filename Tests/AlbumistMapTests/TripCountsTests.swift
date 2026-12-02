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

    /// The trips row of `page`, whose "Alle N" says its `openCount`.
    static func tripsRow(_ page: StartPage) -> StartPage.Row? {
        for case .row(let row) in page.sections where row.area == .trips { return row }
        return nil
    }

    /// Second check, 2.12.2026 (M2): the number beside "Reisen" is the trips row's (`StartPage.Row.openCount`, shown by
    /// `StartSections` as "Alle N"), so the test reads it from the page as made, not from `StartPage.openCount`.
    @Test("\"Reisen – Alle N\" counts the open trip suggestions, the map all trips found")
    func eachCountKeepsItsDefinition() throws {
        let ids = [World.iceland, World.portugal, World.passauTrip, World.straubingTrip]
        let proposals = ids.map { AlbumProposal(id: $0, kind: .trip, title: "Reise \($0.rawValue)", assetIDs: [AssetID("\($0.rawValue).0")]) }
        // Iceland open, Portugal set aside ("Nicht jetzt"), Passau an album already, Straubing picked for "Anlegen".
        let decisions: [AlbumistID: ProposalDecision] = [World.portugal: .reject, World.straubingTrip: .createNew(title: nil, folderPath: nil)]
        let open = Set(proposals.filter { StartPage.isOpen(decision: decisions[$0.id], complete: $0.id == World.passauTrip) }.map(\.id))
        #expect(open == [World.iceland, World.straubingTrip])
        // A page after the first analysis whose big part is empty (the last album was made after these trips): every
        // open trip is a card of the row.
        var input = StartPage.Input(proposals: proposals, open: open, areas: [.trips], analysedOnce: true, nothingMadeYet: false,
                                    visit: StartVisit(lastMade: Date()))
        let row = try #require(Self.tripsRow(StartPage.make(input)))
        #expect(row.openCount == 2 && row.showsAll, "Reisen – Alle \(row.openCount)")
        #expect(StartPage.openCount(proposals: proposals, open: open, areas: [.trips]) == row.openCount)
        // A trip made into an album on this page leaves the row's count at once, though it stays open until its run is
        // done.
        input.visit.created = [World.straubingTrip]
        input.visit.awaitingDone = [World.straubingTrip]
        #expect(Self.tripsRow(StartPage.make(input))?.openCount == 1)

        let titles = MapInput.tripTitles(shown: proposals.filter { $0.id != World.portugal },
                                         dismissed: proposals.filter { $0.id == World.portugal })
        let summary = MapSummary.build(MapSummaryTests.world.input(titles: titles))
        #expect(summary.trips.map(\.id) == ids, "every trip found is on the map, set aside or an album already")
        #expect(summary.trips.map(\.title) == ids.map { "Reise \($0.rawValue)" })
    }
}
