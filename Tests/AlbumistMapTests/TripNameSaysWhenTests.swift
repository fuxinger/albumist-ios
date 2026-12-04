import Foundation
import Testing
@testable import AlbumistMap
import AlbumistCore

/// The map's trips say their time once (`TripGeometry.nameSaysWhen`, the words in `NameSaysWhenTests`): the months
/// come from the trip's own days, so a trip into the next month still finds its name's month.
@Suite("A map trip's name that says when")
struct TripNameSaysWhenTests {
    @Test func theMonthsAreTheTripsDays() {
        let april = HandBuilt.trip("Porto", "2025-04-27", "2025-05-03").geometry
        #expect(april.nameSaysWhen("Porto, April 2025"))
        #expect(april.nameSaysWhen("Porto, April–Mai 2025"))
        #expect(april.nameSaysWhen("Porto, Mai 2025"), "its last day is in May")
        #expect(!april.nameSaysWhen("Porto, März 2025"))
        #expect(!april.nameSaysWhen("Porto"))
        let newYear = HandBuilt.trip("Wien", "2024-12-30", "2025-01-02").geometry
        #expect(newYear.nameSaysWhen("Wien, Dezember 2024 – Januar 2025"))
        #expect(newYear.nameSaysWhen("Vienna, January 2025"))
        #expect(!newYear.nameSaysWhen("Wien, Dezember 2025"))
    }
}
