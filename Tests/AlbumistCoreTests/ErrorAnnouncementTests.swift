import Testing
@testable import AlbumistCore

/// An error is said once for each time it happened, on a screen that shows it (senior review 4,
/// V-04; Fable round 1, M2). The App wires it in `ErrorNote` and `ErrorAnnouncer`
/// (`VoiceOverEscapeAndAnnouncementSourceTests`).
@Suite("Error announcement")
struct ErrorAnnouncementTests {
    @Test func aNewErrorOnScreenIsSaid() {
        #expect(ErrorAnnouncement.says(event: 1, lastSaid: nil, onScreen: true))
        #expect(ErrorAnnouncement.says(event: 3, lastSaid: 2, onScreen: true))
    }

    @Test func anOldErrorIsNotSaidAgainWhenItsScreenOpens() {
        // The purchase sheet opened again, Settings, the start page's card: the same event.
        #expect(!ErrorAnnouncement.says(event: 2, lastSaid: 2, onScreen: true))
        // Nothing happened since launch.
        #expect(!ErrorAnnouncement.says(event: 0, lastSaid: nil, onScreen: true))
    }

    @Test func aCoveredScreenSaysNothing() {
        #expect(!ErrorAnnouncement.says(event: 1, lastSaid: nil, onScreen: false))
    }

    /// "Kauf wiederherstellen" twice with no purchase: the same words, a new event.
    @Test func eachErrorSetCountsTheSameWordsToo() {
        var count = 0
        count = ErrorAnnouncement.afterSet(count, new: "Kein Kauf gefunden.")
        #expect(count == 1)
        count = ErrorAnnouncement.afterSet(count, new: "Kein Kauf gefunden.")
        #expect(count == 2)
        count = ErrorAnnouncement.afterSet(count, new: nil)
        #expect(count == 2)
        #expect(ErrorAnnouncement.says(event: count, lastSaid: 1, onScreen: true))
    }

    /// The run's state changes around its failure (running, finished): only another failure counts.
    @Test func aRunsFailureCountsWhenItComes() {
        #expect(ErrorAnnouncement.afterChange(4, old: nil, new: "Fotos hat nicht geantwortet.") == 5)
        #expect(ErrorAnnouncement.afterChange(5, old: "Fotos hat nicht geantwortet.", new: "Fotos hat nicht geantwortet.") == 5)
        #expect(ErrorAnnouncement.afterChange(5, old: "Fotos hat nicht geantwortet.", new: "Kein Zugriff.") == 6)
        #expect(ErrorAnnouncement.afterChange(6, old: "Kein Zugriff.", new: nil) == 6)
        #expect(ErrorAnnouncement.afterChange(6, old: nil, new: nil) == 6)
    }
}
