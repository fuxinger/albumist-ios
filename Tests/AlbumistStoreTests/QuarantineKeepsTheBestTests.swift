import Foundation
import Testing
import AlbumistCore
@testable import AlbumistStore

/// What is kept of the databases set aside („Neu aufbauen“ after a start error).
@Suite("The good database set aside stays")
struct QuarantineKeepsTheBestTests {
    /// The start fails again and again (a full iPhone) and the user taps each time: the empty files of the later tries pushed out the only
    /// database with anything in it (BEFUNDE Z792).
    @Test func rebuildTappedAgainAndAgain() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("best-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent(DatabaseFile.name), begin = Date(timeIntervalSince1970: 1_798_000_000)
        do {
            let good = try AlbumistStore(url: url)
            try await good.setValue(["hours": 5], forKey: "review")
        }
        let first = try #require(AlbumistStore.quarantineDatabase(at: url, now: begin))
        func kept() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: first.deletingLastPathComponent().path)) ?? []).sorted()
        }
        for tap in 1...4 {
            // What a start leaves that could not write its first page.
            #expect(FileManager.default.createFile(atPath: url.path, contents: Data()))
            let latest = try #require(AlbumistStore.quarantineDatabase(at: url, now: begin.addingTimeInterval(Double(tap))))
            #expect(kept().contains(first.lastPathComponent) && kept().contains(latest.lastPathComponent) && kept().count <= 3)
        }
        #expect(FileManager.default.fileExists(atPath: first.appendingPathComponent(DatabaseFile.name).path))
    }
}
