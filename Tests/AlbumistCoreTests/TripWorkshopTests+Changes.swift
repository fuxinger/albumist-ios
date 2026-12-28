import Foundation
import Testing
@testable import AlbumistCore

extension TripWorkshopTests {
    /// Z642: which trips a change concerns, so no album is made of them as they were before.
    @Test func whichTripsAChangeConcerns() {
        func trip(_ from: Double, _ to: Double, kind: ProposalKind = .trip) -> AlbumProposal {
            var trip = AlbumProposal(id: AlbumistID("\(from)"), kind: kind, title: "Reise", folderPath: [], assetIDs: ["a"])
            trip.dateRange = DateInterval(start: day(from), end: day(to))
            return trip
        }
        func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n * 86_400) }
        let none = TripCorrections(), split = none.splitting(at: day(105)), merged = none.merging(DateInterval(start: day(100), end: day(120)))
        let cut = trip(100, 110), far = trip(200, 210), second = trip(115, 120)
        #expect(cut.isChanged(from: none, to: split) && cut.isChanged(from: split, to: none))
        #expect(!far.isChanged(from: none, to: split) && !far.isChanged(from: none, to: merged))
        #expect(cut.isChanged(from: none, to: merged) && second.isChanged(from: none, to: merged))
        #expect(cut.isChanged(from: split, to: split.withoutSplitsAndMerges()))
        #expect(!cut.isChanged(from: split, to: split))
        // An album of a place holds the photos whatever trip they are in.
        #expect(!trip(100, 110, kind: .frequentPlace).isChanged(from: none, to: split))
    }
}
