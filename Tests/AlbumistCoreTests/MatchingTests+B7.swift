import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A148 B7 (mutation probe, run 50039018103): faults in matching that all Linux tests let through.
extension MatchingTests {
    /// B7-27: an album holding 19 of a trip's 20 photos is not complete yet (complete only from 98 %): the missing
    /// photo can still go in. The album has another name: an album named like the suggestion is its album by
    /// "Gleicher Name gewinnt", which never asks how much of it the album holds.
    @Test func anAlbumMissingOneOfTwentyPhotosIsExtendable() throws {
        let rom = ids("rom", 0..<20)
        let album = CollectionSnapshot(id: "urlaub", title: "Urlaub", assetIDs: ids("rom", 0..<19))
        let proposal = tripProposal("p-rom", rom, title: "Rom · Mai 2024")
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .extendable)
        #expect(result.reasons.contains(.missingItems(count: 1)))
    }

    /// B7-29: a smart album of Photos holding the whole trip never pushes aside the user's own album holding part of
    /// it: the trip goes into the album Albumist can fill, not "Nicht bearbeitbar".
    @Test func aSmartAlbumNeverPushesAsideTheUsersAlbum() throws {
        let rom = ids("rom", 0..<20)
        let smart = CollectionSnapshot(id: "smart", title: "Rom", kind: .smartAlbum, assetIDs: rom)
        let mine = CollectionSnapshot(id: "mine", title: "Rom 2024", assetIDs: ids("rom", 0..<15))
        let proposal = tripProposal("p-rom", rom, title: "Rom")
        let result = try #require(matcher.match([proposal], against: CollectionInventory([smart, mine]))[proposal.id])
        #expect(result.best?.albumID == "mine")
        #expect(result.status != .notEditable)
    }

    /// B7-30: the album this suggestion was applied to stays its album, unless the user said it does not fit
    /// ("Passt nicht"): then it is never its album again, not even first in line.
    @Test func anAssignedAlbumTheUserRejectedIsNotTheSuggestionsAlbum() throws {
        let garda = ids("garda", 0..<100)
        let wrong = CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ids("garda", 0..<90))
        let other = CollectionSnapshot(id: "see", title: "Gardasee", assetIDs: ids("garda", 0..<60))
        let proposal = tripProposal("p-garda", garda, title: "Gardasee 2026")
        let inventory = CollectionInventory([wrong, other])
        let applied = try #require(matcher.match([proposal], against: inventory, assignments: [proposal.id: "sommer"])[proposal.id])
        #expect(applied.best?.albumID == "sommer")
        let overrides = OverrideSet([UserOverride(scope: .albumForSource("sommer", proposal.id), decision: .notMatchingAlbum)])
        let rejected = try #require(matcher.match([proposal], against: inventory, overrides: overrides,
                                                  assignments: [proposal.id: "sommer"])[proposal.id])
        #expect(rejected.best?.albumID == "see")
        #expect(!rejected.alternatives.contains { $0.albumID == "sommer" })
    }
}
