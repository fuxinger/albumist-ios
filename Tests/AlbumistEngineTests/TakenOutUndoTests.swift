import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine

/// "Rückgängig" after "Aus Vorschlag entfernen" (A159 point 7, Fuchs 17.12.2026, E30-90: „Entfernen aus einem Vorschlag
/// nicht rot, mit Widerrufen“): exactly the photos of that one removal come back into that one suggestion. Photos taken
/// out of it before, the same photos in other suggestions and every other choice stay (`DerivedLibrary.takenOut`).
@Suite("Taken out of a suggestion, put back")
struct TakenOutUndoTests {
    @Test func onlyThePhotosOfThisRemovalComeBack() {
        let rome = AlbumistID("trip-rome"), lisbon = AlbumistID("trip-lisbon")
        let before = UserOverride(scope: .assetInSource("r1", rome), decision: .neverAdd)      // an earlier removal
        let now = [UserOverride(scope: .assetInSource("r2", rome), decision: .neverAdd),
                   UserOverride(scope: .assetInSource("r3", rome), decision: .neverAdd)]
        let elsewhere = UserOverride(scope: .assetInSource("r2", lisbon), decision: .neverAdd)  // same photo, other suggestion
        let ignored = UserOverride(scope: .asset("r2"), decision: .ignoreAsset)
        let rejected = UserOverride(scope: .source(rome), decision: .rejectProposal)
        let all = [before] + now + [elsewhere, ignored, rejected]

        let back = DerivedLibrary.takenOut(["r2", "r3"], of: rome, in: all)
        #expect(Set(back) == Set(now.map(\.id)))

        let left = all.filter { !back.contains($0.id) }
        #expect(DerivedLibrary.removedFromProposals(left) == [rome: ["r1"], lisbon: ["r2"]])
        #expect(left.contains(ignored) && left.contains(rejected))
    }

    @Test func nothingComesBackThatWasNotTakenOut() {
        let rome = AlbumistID("trip-rome")
        let all = [UserOverride(scope: .assetInSource("r1", rome), decision: .neverAdd)]
        #expect(DerivedLibrary.takenOut(["r9"], of: rome, in: all).isEmpty)
        #expect(DerivedLibrary.takenOut(["r1"], of: AlbumistID("trip-other"), in: all).isEmpty)
        #expect(DerivedLibrary.takenOut([], of: rome, in: all).isEmpty)
    }
}
