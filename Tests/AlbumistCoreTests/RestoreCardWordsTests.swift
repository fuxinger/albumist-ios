import Foundation
import Testing
import AlbumistTestSupport

/// The words AlbumistFlowUITests.test4_DecisionsComeBackAfterRebuild read on the screen, and where
/// the views read the model's state for them (rebuild stage S6; the App's views read with
/// `AppSource`). The state itself: AlbumistTests `AppModelRestoreCardTests`; what comes back:
/// `RebuildRestoreTests`. Breaks these catch: the card's title or sentence changed, the card not
/// shown for `restoredFromBackup`, "OK" not dismissing it, "Zuletzt gesichert" gone from the
/// history or no longer read from the copy at launch and after each write.
@Suite("The card after a restore and \"Zuletzt gesichert\": words and wiring")
struct RestoreCardWordsTests {
    static let overview = "App/Albumist/Views/OverviewView.swift"
    static let settings = "App/Albumist/Views/SettingsView.swift"
    static let model = "App/Albumist/Model/AppModel.swift"

    /// "The decisions did not come back after the database was rebuilt" (the card) and "restore
    /// names album records and history": the title and the sentence for each outcome.
    @Test func theCardSaysWhatCameBack() throws {
        let card = AppSource.code(try #require(AppSource.body(of: "struct RestoredFromBackupCard", in: try AppSource.read(Self.overview))),
                                  keepStrings: true)
        #expect(card.contains("Label(\"Entscheidungen zurückgeholt\""))
        #expect(card.contains("Albumist hat deine Entscheidungen, Einstellungen, Alben und den Verlauf aus der Sicherung vom \\(date) übernommen."))
        #expect(card.contains("Albumist hat deine Entscheidungen und Einstellungen aus der Sicherung vom \\(date) übernommen. Die Analyse"))
        #expect(card.contains("Die Alben von Albumist und der Verlauf folgen, sobald Albumist alle Fotos sehen darf."))
        #expect(card.contains("Die Alben von Albumist sind in dieser Mediathek gerade nicht zu sehen, darum beginnt der Verlauf hier neu."))
        for outcome in ["case .included:", "case .noAlbums:", "case .waiting:", "case .otherLibrary:"] {
            #expect(card.contains(outcome), "\(outcome)")
        }
    }

    /// "The restored card did not go away": "OK" (`overview.restoredFromBackup.ok`) dismisses
    /// it, and the overview shows the card exactly while `restoredFromBackup` is set.
    @Test func okDismissesTheCardAndTheOverviewShowsItForTheState() throws {
        let source = try AppSource.read(Self.overview)
        let card = AppSource.code(try #require(AppSource.body(of: "struct RestoredFromBackupCard", in: source)), keepStrings: true)
        #expect(card.contains("Button(\"OK\") { model.dismissRestoredFromBackup() }"))
        #expect(card.contains(".accessibilityIdentifier(\"overview.restoredFromBackup.ok\")"))
        let code = AppSource.code(source, keepStrings: true)
        let shown = try #require(code.range(of: "if let restore = model.restoredFromBackup {"), "the overview does not read the state")
        #expect(code[shown.upperBound...].prefix(120).contains("RestoredFromBackupCard(restore: restore)"))
    }

    /// "Zuletzt gesichert" under the history, from the copy's date: read at launch after the
    /// restore, and set after each write of the copy.
    @Test func zuletztGesichertComesFromTheCopy() throws {
        let settings = AppSource.code(try AppSource.read(Self.settings), keepStrings: true)
        let saved = try #require(settings.range(of: "if let saved = model.lastSafetyBackup {"), "the history does not read the date")
        #expect(settings[saved.upperBound...].prefix(260).contains("Zuletzt gesichert: \\(saved.formatted("))
        let model = AppSource.code(try AppSource.read(Self.model))
        let load = try #require(AppSource.body(of: "private func load()", in: model))
        let restore = try #require(load.range(of: "await restoreFromBackupIfNeeded(store)"))
        #expect(load[restore.upperBound...].contains("lastSafetyBackup = Self.safetyBackupDate()"))
        let write = try #require(AppSource.body(of: "private func writeSafetyBackup()", in: model))
        #expect(write.contains("if written { lastSafetyBackup = snapshot.backup.createdAt }"))
    }
}
