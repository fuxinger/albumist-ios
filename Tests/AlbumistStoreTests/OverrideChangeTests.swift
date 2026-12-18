import Foundation
import Testing
@testable import AlbumistStore
import AlbumistCore

/// Taking photos out of a suggestion and putting them back are one write each (`AlbumistStore.changeOverrides`; A159
/// point 7, second review of A159 D1, M3), also for a very large suggestion (the check list's huge library): every rule
/// of the write is stored, or none, and the rules it does not name stay.
@Suite("Store: rules changed in one write")
struct OverrideChangeTests {
    /// 10,000 photos out of one suggestion in one write, then back in one write; the user's "Nicht jetzt" stays.
    @Test func tenThousandPhotosGoOutAndBackInOneWriteEach() async throws {
        let store = try AlbumistStore(url: nil)
        let kept = UserOverride(scope: .source(AlbumistID("rom")), decision: .rejectProposal)
        try await store.addOverride(kept)
        let out = (0..<10_000).map { UserOverride(scope: .assetInSource(AssetID("p\($0)"), AlbumistID("kyoto")), decision: .neverAdd) }
        try await store.changeOverrides(adding: out)
        let stored = try await store.overrides()
        #expect(stored.count == 10_001)
        #expect(Set(stored.map(\.id)) == Set(out.map(\.id) + [kept.id]))
        try await store.changeOverrides(removing: out.map(\.id))
        #expect(try await store.overrides().map(\.id) == [kept.id])
    }

    /// A write that names nothing changes nothing.
    @Test func anEmptyWriteChangesNothing() async throws {
        let store = try AlbumistStore(url: nil)
        let kept = UserOverride(scope: .source(AlbumistID("rom")), decision: .rejectProposal)
        try await store.addOverride(kept)
        try await store.changeOverrides()
        #expect(try await store.overrides().map(\.id) == [kept.id])
    }
}
