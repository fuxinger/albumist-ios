import Testing
@testable import AlbumistCore

/// Exactly nine of ten photos in common: the limit no test looked at (Research PR 251, 31.12.2026).
@Suite("Gaps at the limit of a place (part 30)")
struct PlaceAndTripGapTests {
    @Test func exactlyNineOfTenPhotosCarryThePlaceDecisionOn() {
        let old = DecidedPlacesTests.place("Hessen", DecidedPlacesTests.photos(0..<10))
        let nine = DecidedPlacesTests.place("Fulda", DecidedPlacesTests.photos(0..<9))
        let eight = DecidedPlacesTests.place("Fulda", DecidedPlacesTests.photos(0..<8))

        #expect(DecidedPlacesTests.next(of: "Hessen", [[old], [nine]]) == ["Hessen": "Fulda"])
        #expect(DecidedPlacesTests.next(of: "Hessen", [[old], [eight]]).isEmpty)
    }
}
