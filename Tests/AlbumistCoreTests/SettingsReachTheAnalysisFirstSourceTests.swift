import Foundation
import Testing
import AlbumistTestSupport

/// When the analysis learns a changed setting (second review of the audit of 9.12.2026, PRIV-11,
/// finding Z134): `AppModel.saveSettings` hands the settings to the analysis before it writes
/// them to the store. The other way round, "Orte online genauer bestimmen" or the iCloud download
/// switched off reached the analysis only once a busy store had written them, and a lookup could
/// still go out meanwhile. The analysis reads its copy right before every lookup and download
/// (`PlaceConsentTests`, `NetworkConsentAtTheReadTests`). Breaks this catches: the store written
/// first again, or the analysis no longer told.
@Suite("A changed setting reaches the analysis before the store: where the app does it")
struct SettingsReachTheAnalysisFirstSourceTests {
    static let file = "App/Albumist/Model/AppModel.swift"

    @Test func saveSettingsTellsTheAnalysisBeforeItWritesTheStore() throws {
        let source = AppSource.code(try AppSource.read(Self.file))
        let save = try #require(AppSource.body(of: "func saveSettings()", in: source), "no saveSettings")
        let told = try #require(save.range(of: "await pipeline?.update(settings: settings)"), "saveSettings no longer tells the analysis")
        let stored = try #require(save.range(of: "await store?.setValue(settings, forKey: Key.settings)"), "saveSettings no longer stores")
        #expect(told.lowerBound < stored.lowerBound, "the settings reach the analysis only after the store")
        // The run a change needs still starts after the store has the settings.
        let run = try #require(save.range(of: "runAfterSettingsChange(from: previous, to: settings)"), "no run after a change")
        #expect(stored.lowerBound < run.lowerBound, "a run starts before the store has the settings")
    }
}
