import Testing
import AlbumistCore
@testable import Albumist

/// Whether a trip's film begins with the whole album or the short one (`TravelBookSeen`). That "Nochmal" asks for the whole one:
/// `FilmAgainSourceTests` (Linux).
@MainActor
@Suite("Trip film: the whole album the first time and after \u{201E}Nochmal\u{201C}, the short one otherwise", .serialized)
struct TravelBookSeenTests {
    @Test("One trip's album is whole again, the other trips keep the short one")
    func forgetsOneTrip() {
        let one = AlbumistID("test-seen-one"), other = AlbumistID("test-seen-other")
        defer { [one, other].forEach(TravelBookSeen.forget) }
        #expect(!TravelBookSeen.contains(one))
        TravelBookSeen.insert(one)
        TravelBookSeen.insert(other)
        #expect(TravelBookSeen.contains(one) && TravelBookSeen.contains(other))
        TravelBookSeen.forget(one)
        #expect(!TravelBookSeen.contains(one) && TravelBookSeen.contains(other))
        // Forgotten twice, and seen once more: short again.
        TravelBookSeen.forget(one)
        TravelBookSeen.insert(one)
        #expect(TravelBookSeen.contains(one))
    }
}
