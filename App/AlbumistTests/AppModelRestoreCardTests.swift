import Foundation
import Testing
import AlbumistStore
import AlbumistEngine
@testable import Albumist

/// What AlbumistFlowUITests.test4_DecisionsComeBackAfterRebuild saw on the screen besides the
/// decisions themselves (those: Linux `RebuildRestoreTests`), as model state since rebuild stage
/// S6: the card "Entscheidungen zurückgeholt" after a restore, what it says about album records
/// and history, that "OK" takes it away, and the date behind "Zuletzt gesichert" under the
/// history. The card's and the footer's words and where the views read this state: Linux
/// `RestoreCardWordsTests`. Breaks they catch: `BackupRestore.after` showing no card after a
/// restore (or one without one), "OK" leaving the card, the backup date not read from the copy.
@Suite("AppModel: the card after a restore and the date of the copy")
@MainActor
struct AppModelRestoreCardTests {
    typealias Restore = AppModel.BackupRestore
    static let date = Date(timeIntervalSince1970: 1_790_000_000)

    @Test func aRestoreShowsTheCardWithWhatCameBack() {
        let with = Restore.after(SafetyBackupRestore(restored: true, albums: .included), date: Self.date, previous: nil)
        #expect(with == Restore(date: Self.date, albums: .included))
        let only = Restore.after(SafetyBackupRestore(restored: true, albums: nil), date: Self.date, previous: nil)
        #expect(only == Restore(date: Self.date, albums: .noAlbums))
        let other = Restore.after(SafetyBackupRestore(restored: true, albums: .otherLibrary), date: Self.date, previous: nil)
        #expect(other == Restore(date: Self.date, albums: .otherLibrary))
        let waiting = Restore.after(SafetyBackupRestore(restored: true, albums: .waiting), date: Self.date, previous: nil)
        #expect(waiting == Restore(date: Self.date, albums: .waiting))
    }

    /// Nothing came back (a database with its own decisions, a second start): no card.
    @Test func nothingRestoredShowsNoCard() {
        #expect(Restore.after(SafetyBackupRestore(), date: Self.date, previous: nil) == nil)
        #expect(Restore.after(SafetyBackupRestore(restored: false, albums: .otherLibrary), date: Self.date, previous: nil) == nil)
    }

    /// Album records that waited for photo access and followed: the card stays and says so.
    @Test func albumRecordsThatFollowLaterChangeTheCard() {
        let before = Restore(date: Self.date, albums: .waiting)
        let later = Restore.after(SafetyBackupRestore(restored: true, albums: .included), date: Self.date, previous: before)
        #expect(later == Restore(date: Self.date, albums: .included))
        // Still waiting, nothing new: the card stays as it was.
        #expect(Restore.after(SafetyBackupRestore(restored: false, albums: .waiting), date: Self.date, previous: before) == before)
    }

    /// What did not come back yet: the card says so (with "Erneut versuchen"); a try that fails again
    /// keeps it, one that brings everything turns it into "zurückgeholt" (audit 9.12.2026, PRIV-14).
    @Test func aRestoreThatDidNotGetThroughShowsTheCardUntilItDoes() {
        let notYet = Restore.after(SafetyBackupRestore(failed: .decisions), date: Self.date, previous: nil)
        #expect(notYet == Restore(date: Self.date, albums: .noAlbums, restored: false, notYet: .decisions))
        #expect(Restore.after(SafetyBackupRestore(failed: .decisions), date: Self.date, previous: notYet) == notYet)
        let back = Restore.after(SafetyBackupRestore(restored: true, albums: .included), date: Self.date, previous: notYet)
        #expect(back == Restore(date: Self.date, albums: .included))

        let albumsMissing = Restore.after(SafetyBackupRestore(restored: true, failed: .albums), date: Self.date, previous: nil)
        #expect(albumsMissing == Restore(date: Self.date, albums: .noAlbums, notYet: .albums))
        let later = Restore.after(SafetyBackupRestore(restored: true, albums: .included), date: Self.date, previous: albumsMissing)
        #expect(later == Restore(date: Self.date, albums: .included))
    }

    /// A copy this version could not read was set aside: a card of its own, with "OK".
    @Test func aCopySetAsideShowsItsOwnCard() {
        let url = URL(fileURLWithPath: "/tmp/decisions-unreadable.json")
        let aside = Restore.after(SafetyBackupRestore(setAside: url), date: Self.date, previous: nil)
        #expect(aside == Restore(date: Self.date, albums: .noAlbums, restored: false, setAside: true))
    }

    /// Values set aside at a start: the message names each one in the run's language.
    @Test func theMessageNamesTheValuesSetAside() {
        let message = AppModel.setAsideMessage([.decisions, .titles])
        #expect(message.title == String(localized: "Nicht alles lesbar"))
        #expect(message.text.contains(String(localized: "deine Entscheidungen zu Vorschlägen")))
        #expect(message.text.contains(String(localized: "deine eigenen Namen für Vorschläge")))
    }

    /// The settings could not be read and nobody can say any more whether the places were on (second review of 22.12.2026, M5):
    /// they are off, and the message says so and where to turn them on. With them on it says nothing more.
    @Test func theMessageSaysWhenThePlacesAreOff() {
        let off = AppModel.setAsideMessage([.settings], placesOff: true).text
        let on = AppModel.setAsideMessage([.settings]).text
        #expect(off.hasPrefix(on) && off.count > on.count + 20)
    }

    /// "OK" on the card: it goes.
    @Test func okTakesTheCardAway() {
        let model = AppModel()
        model.restoredFromBackup = Restore.after(SafetyBackupRestore(restored: true, albums: .included), date: Self.date, previous: nil)
        #expect(model.restoredFromBackup != nil)
        model.dismissRestoredFromBackup()
        #expect(model.restoredFromBackup == nil)
    }

    /// "Zuletzt gesichert": the date the copy was last written; none without a copy.
    @Test func theBackupDateIsTheCopysOwn() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-backupdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("decisions.json")
        #expect(AppModel.safetyBackupDate(at: url) == nil)
        try Data("{}".utf8).write(to: url)
        let written = Date(timeIntervalSince1970: 1_790_000_000)
        try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: url.path)
        #expect(AppModel.safetyBackupDate(at: url) == written)
    }
}
