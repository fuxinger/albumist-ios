import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The album export on one small library in every test run, so a change in the app cannot break it unseen (the worlds
/// themselves live in the research repo and run only with their folder).
extension AlbumWorldExportTests {
    /// `WorldExportTests.library` (ten photos on a named trip) with the user's album "Sommer" in their folder "Reisen":
    /// four of the trip's photos and one from home.
    static func checkRow() throws -> (WorldExportTests.Library, Row) {
        var library = try WorldExportTests.library(named: true)
        let mine = Array(WorldExportTests.tripIDs.prefix(4)) + ["s-h01"]
        library.albums = [WorldExportTests.Album(id: "s-mine", owner: "user", members: mine)]
        let row = Row(case: "check", fixture: "check", fixtureSha256: String(repeating: "0", count: 64), confirmedHome: nil,
                      collections: Collections(folders: ["s-reisen": ["Reisen", nil]],
                                               albums: ["s-mine": Album(title: "Sommer", folder: "s-reisen", members: mine)]),
                      selection: Selection(target: WorldExportTests.tripIDs, kind: "extend", album: "s-mine", title: nil, folder: "s-reisen"))
        return (library, row)
    }

    @Test func addingATripToTheUsersAlbumIsTracedAndUndone() async throws {
        let (library, row) = try Self.checkRow()
        let object = try await Self.trace(library, row: row, clock: WorldExportTests.defaultClock)
        let trace = try #require(object["trace"] as? [[String: Any]])
        #expect(trace.compactMap { $0["step"] as? String } == ["before", "preview", "approved", "applied", "reanalyzed", "undone"])
        func members(_ moment: [String: Any]) -> [String]? {
            ((moment["albums"] as? [String: Any])?["s-mine"] as? [String: Any])?["members"] as? [String]
        }
        let operation = try #require(trace[1]["operation"] as? [String: Any])
        #expect(operation["kind"] as? String == "add" && operation["album"] as? String == "s-mine")
        #expect(operation["members"] as? [String] == Array(WorldExportTests.tripIDs.dropFirst(4)))
        #expect(members(trace[1]) == members(trace[0]), "the preview changes nothing")
        #expect(members(trace[3]) == (WorldExportTests.tripIDs + ["s-h01"]).sorted())
        #expect((trace[4]["repeat_operations"] as? [String])?.isEmpty == true)
        #expect(members(trace[5]) == members(trace[0]), "undo gives the user's album back as it was")
        #expect(trace.allSatisfy { $0["fixture_sha256"] as? String == row.fixtureSha256 })
    }

    @Test func aPickTheLibraryDoesNotHaveIsRefused() async throws {
        var (library, row) = try Self.checkRow()
        row.selection.album = "s-other"
        await #expect(throws: Refused.self) { try await Self.trace(library, row: row, clock: WorldExportTests.defaultClock) }
        library.albums = []
        await #expect(throws: Refused.self) { try await Self.trace(library, row: row, clock: WorldExportTests.defaultClock) }
    }
}
