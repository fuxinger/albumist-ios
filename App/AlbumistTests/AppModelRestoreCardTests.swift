import Foundation
import Testing
import AlbumistStore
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
