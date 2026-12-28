import Foundation
import Testing
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

/// A choice the user made while the restore of the copy was open (second review of PRIV-14, S4): the
/// copy's settings come back, but a more private choice made meanwhile stays, and settings that
/// cannot be read never replace readable ones. The rule for each choice:
/// `PrivacySettings.keepingStricterChoices` (`PrivacyChoicesTests` in the core).
@Suite("The copy and a choice made while it was not in")
struct SafetyBackupPrivacyChoiceTests {
    let base = SafetyBackupRestoreFailureTests()

    /// S4: a more private choice the user made while the restore was open stays. The copy had place
    /// names online, Apple's map off, photos from iCloud allowed, an album left out and cities as
    /// albums off; meanwhile the user turned place names off and left another album out (the app held
    /// the standard settings then). After the restore place names stay off, both albums stay left
    /// out, and everything else is as the copy had it: a standard value stored meanwhile is no choice
    /// and changes nothing. Before, the copy turned place names on again without a word.
    @Test func aMorePrivateChoiceMadeMeanwhileStays() async throws {
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        var chosen = OrganizationSettings()
        chosen.privacy.useAppleMaps = false
        chosen.privacy.allowNetworkForAnalysis = true
        chosen.privacy.excludedAlbumIDs = ["album-x"]
        chosen.places.includesCities = false
        do {
            let original = try AlbumistStore(url: f.database)
            try await base.decide(in: original, overrides: 2_000, photos: 10)
            try await original.setValue(chosen, forKey: "user.settings")
            let snapshot = try await original.safetyBackupSnapshot()
            #expect(try await SafetyBackupWriter(url: f.copy).write(snapshot.backup, sequence: snapshot.sequence))
        }
        #expect(AlbumistStore.quarantineDatabase(at: f.database) != nil)
        let rebuilt = try AlbumistStore(url: f.database)
        try await rebuilt.limitFileGrowth()
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }.failed == .decisions)
        try await rebuilt.liftFileGrowthLimit()
        var meanwhile = OrganizationSettings()
        meanwhile.privacy.allowOnlineGeocoding = false
        meanwhile.privacy.excludedAlbumIDs = ["album-y"]
        try await rebuilt.setValue(meanwhile, forKey: "user.settings")

        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }.restored)
        var expected = chosen
        expected.privacy.allowOnlineGeocoding = false
        expected.privacy.excludedAlbumIDs = ["album-x", "album-y"]
        #expect(try await rebuilt.value(OrganizationSettings.self, forKey: "user.settings", defaults: OrganizationSettings()) == expected)
        #expect(try await rebuilt.openRestore().isNone)
    }

    /// S4, settings that cannot be read: the copy's never replace readable ones of the database (they
    /// are kept aside unchanged), and
    /// readable ones of the copy come back over unreadable ones of the database (a start sets those
    /// aside, `StartValues`). Without settings in the database the copy's come back unchanged.
    @Test func unreadableSettingsNeverReplaceReadableOnes() async throws {
        let source = try AlbumistStore(url: nil)
        var mine = OrganizationSettings()
        mine.places.includesCities = false
        try await source.setValue(mine, forKey: "user.settings")
        try await source.setValue([AlbumistID("trip-a"): "Sommer am See"], forKey: "user.titles")
        let copy = try await source.safetyBackup()
        let index = try #require(copy.values.firstIndex { $0.key == "user.settings" })
        let unreadable = Data(#"{"privacy":5}"#.utf8)

        let readable = try AlbumistStore(url: nil)
        try await readable.setValue(OrganizationSettings(), forKey: "user.settings")
        var damaged = copy
        damaged.values[index].payload = unreadable
        let kept = try await readable.keepingStricterPrivacy(damaged)
        #expect(!kept.values.contains { $0.key == "user.settings" })
        // Kept aside unchanged, as a start keeps a value it cannot read (round 2, N6).
        #expect(kept.values.contains { $0.key.hasPrefix("unreadable.user.settings.") && $0.payload == unreadable })
        #expect(kept.values.contains { $0.key == "user.titles" })

        // A choice on privacy the copy still shows comes in, on top of the database's own settings (22.12.2026, M5).
        let off = Data(#"{"titleLanguage":42,"privacy":{"allowOnlineGeocoding":false}}"#.utf8)
        damaged.values[index].payload = off
        let merged = try await readable.keepingStricterPrivacy(damaged)
        #expect(merged.values.contains { $0.key.hasPrefix("unreadable.user.settings.") && $0.payload == off })
        let row = try #require(merged.values.first { $0.key == "user.settings" })
        var expected = OrganizationSettings()
        expected.privacy.allowOnlineGeocoding = false
        #expect(try JSONDecoder().decode(OrganizationSettings.self, from: row.payload) == expected)

        let damagedInTheDatabase = try AlbumistStore(url: nil)
        try await damagedInTheDatabase.setRawPayload(unreadable, forKey: "user.settings")
        #expect(try await damagedInTheDatabase.keepingStricterPrivacy(copy) == copy)
        #expect(try await AlbumistStore(url: nil).keepingStricterPrivacy(copy) == copy)
        #expect(try await readable.keepingStricterPrivacy(copy) == copy, "the standard settings are no choice")
    }

    /// The reminders of trips (A158, E30-126): a "no" and a trip left out, chosen before the copy came in, hold; where nobody chose anything
    /// meanwhile, the copy's choices come back.
    @Test func aReminderSaidNoToMeanwhileStaysAway() async throws {
        let source = try AlbumistStore(url: nil)
        var mine = OrganizationSettings()
        mine.reminders.isOn = true
        mine.reminders.mute(AlbumistID("trip-a"), days: 100...104)
        try await source.setValue(mine, forKey: "user.settings")
        let copy = try await source.safetyBackup()

        func restored(over meanwhile: OrganizationSettings) async throws -> ReminderSettings {
            let store = try AlbumistStore(url: nil)
            try await store.setValue(meanwhile, forKey: "user.settings")
            let row = try #require(try await store.keepingStricterPrivacy(copy).values.first { $0.key == "user.settings" })
            return try JSONDecoder().decode(OrganizationSettings.self, from: row.payload).reminders
        }
        #expect(try await restored(over: OrganizationSettings()) == mine.reminders)
        var no = OrganizationSettings()
        no.reminders.isOn = false
        no.reminders.mute(AlbumistID("trip-b"), days: 300...309)
        let kept = try await restored(over: no)
        #expect(kept.isOn == false)
        #expect(kept.isMuted(AlbumistID("trip-a"), days: 100...104) && kept.isMuted(AlbumistID("trip-b"), days: 300...309))
    }
}
