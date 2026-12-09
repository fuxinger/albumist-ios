import Foundation
import Testing
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

extension AlbumistStore {
    /// The stored bytes of a value, as they are.
    func rawPayload(forKey key: String) throws -> Data? {
        try db.query("SELECT payload FROM settings WHERE key = ?", [.text(key)]).first?["payload"]?.data
    }

    /// Stores `bytes` as they are, as a damaged value or one of another version would be stored.
    func setRawPayload(_ bytes: Data, forKey key: String) throws {
        try db.execute("INSERT OR REPLACE INTO settings (key, payload) VALUES (?, ?)", [.text(key), .blob(bytes)])
    }
}

/// A value of the user's that this build cannot read is set aside unchanged under a key of its own,
/// and what can be read stays (audit 9.12.2026, N-03, BX149). Before, an unreadable decisions value
/// ended every start, and "Neu aufbauen" brought the same bytes back from the copy. Which values a
/// start checks, and how: `StartValuesTests` in the engine.
@Suite("Values this build cannot read are set aside unchanged")
struct UnreadableValuesTests {
    /// What a newer build might store: one case more than this build knows.
    enum NewerDecision: Codable, Equatable {
        case reject
        case keepForLater
    }

    static let now = Date(timeIntervalSince1970: 1_790_000_000)

    /// One decision of a later version: the whole value is kept aside as it was, the decisions this
    /// build reads stay, and the copy carries both.
    @Test func aDecisionOfALaterVersionIsSetAsideAndTheOthersStay() async throws {
        let s = try AlbumistStore(url: nil)
        try await s.setValue([AlbumistID("a"): NewerDecision.reject, AlbumistID("b"): .keepForLater], forKey: "user.decisions")
        let before = try #require(try await s.rawPayload(forKey: "user.decisions"))
        await #expect(throws: DecodingError.self) { _ = try await s.value([AlbumistID: ProposalDecision].self, forKey: "user.decisions") }

        #expect(try await s.setAsideIfUnreadable(entriesOf: [AlbumistID: ProposalDecision].self, forKey: "user.decisions", now: Self.now))
        let keys = try await s.setAsideValueKeys()
        #expect(keys.count == 1)
        let aside = try #require(keys.first)
        #expect(aside.hasPrefix("unreadable.user.decisions."))
        #expect(try await s.rawPayload(forKey: aside) == before)
        #expect(try await s.value([AlbumistID: ProposalDecision].self, forKey: "user.decisions") == [AlbumistID("a"): .reject])
        // Read once more: nothing left to set aside.
        #expect(try await !s.setAsideIfUnreadable(entriesOf: [AlbumistID: ProposalDecision].self, forKey: "user.decisions", now: Self.now))
        let copy = try await s.safetyBackup()
        #expect(copy.values.contains { $0.key == aside && $0.payload == before })
        #expect(copy.hasDecisions)
    }

    /// A list (the identities of the trips, read by every run): the elements this build reads stay,
    /// in their order, and the whole value is kept aside as it was; a value with nothing readable
    /// goes (second review of the audit fixes, M1: one of a later version ended every run).
    @Test func aListKeepsTheElementsThisBuildReads() async throws {
        let s = try AlbumistStore(url: nil)
        let one = TripIdentity(id: AlbumistID("trip-a"), members: [AssetID("a")])
        let two = TripIdentity(id: AlbumistID("trip-b"), members: [AssetID("b")])
        try await s.setValue([one, two], forKey: "user.tripIdentities")
        let readable = try #require(try await s.rawPayload(forKey: "user.tripIdentities"))
        var list = try #require(try JSONSerialization.jsonObject(with: readable) as? [Any])
        list.insert(["id": 5], at: 1)
        let bytes = try JSONSerialization.data(withJSONObject: list)
        try await s.setRawPayload(bytes, forKey: "user.tripIdentities")

        #expect(try await s.setAsideIfUnreadable(elementsOf: [TripIdentity].self, forKey: "user.tripIdentities", now: Self.now))
        #expect(try await s.value([TripIdentity].self, forKey: "user.tripIdentities") == [one, two])
        let aside = try #require(try await s.setAsideValueKeys().first)
        #expect(try await s.rawPayload(forKey: aside) == bytes)
        #expect(try await !s.setAsideIfUnreadable(elementsOf: [TripIdentity].self, forKey: "user.tripIdentities", now: Self.now))

        try await s.setRawPayload(Data(#"{"trip":"id"}"#.utf8), forKey: "user.tripIdentities")
        #expect(try await s.setAsideIfUnreadable(elementsOf: [TripIdentity].self, forKey: "user.tripIdentities",
                                                 now: Self.now.addingTimeInterval(1)))
        #expect(try await s.rawPayload(forKey: "user.tripIdentities") == nil)
        #expect(try await s.setAsideValueKeys().count == 2)
    }

    /// Bytes that are not even JSON: nothing of them can be read, so the key goes and the bytes are
    /// kept aside.
    @Test func bytesThatAreNotJSONAreSetAsideWhole() async throws {
        let s = try AlbumistStore(url: nil)
        let bytes = Data(#"{"a": "Som"#.utf8)
        try await s.setRawPayload(bytes, forKey: "user.titles")
        #expect(try await s.setAsideIfUnreadable(entriesOf: [AlbumistID: String].self, forKey: "user.titles", now: Self.now))
        #expect(try await s.rawPayload(forKey: "user.titles") == nil)
        let aside = try #require(try await s.setAsideValueKeys().first)
        #expect(try await s.rawPayload(forKey: aside) == bytes)
        #expect(try await s.value([AlbumistID: String].self, forKey: "user.titles") == nil)
    }

    /// A value read with defaults is checked the same way: one of an earlier version without the
    /// fields added since reads (and stays as it is), one with a field this build cannot read goes.
    @Test func valuesWithDefaultsAreCheckedAsTheAppReadsThem() async throws {
        let s = try AlbumistStore(url: nil)
        let older = Data("{}".utf8)
        try await s.setRawPayload(older, forKey: "user.tripCorrections")
        #expect(try await !s.setAsideIfUnreadable(TripCorrections.self, forKey: "user.tripCorrections", defaults: TripCorrections(), now: Self.now))
        #expect(try await s.rawPayload(forKey: "user.tripCorrections") == older)

        let wrong = Data(#"{"forcedBreaks": "not a list"}"#.utf8)
        try await s.setRawPayload(wrong, forKey: "user.tripCorrections")
        #expect(try await s.setAsideIfUnreadable(TripCorrections.self, forKey: "user.tripCorrections", defaults: TripCorrections(), now: Self.now))
        #expect(try await s.value(TripCorrections.self, forKey: "user.tripCorrections", defaults: TripCorrections()) == nil)

        // "Dein Zuhause" reads a mode of a later version as automatic, as its reader does: it stays.
        let laterMode = Data(#"{"mode": "later"}"#.utf8)
        try await s.setRawPayload(laterMode, forKey: "user.home")
        #expect(try await !s.setAsideIfUnreadable(HomeSettings.self, forKey: "user.home", defaults: HomeSettings(), now: Self.now))
        #expect(try await s.rawPayload(forKey: "user.home") == laterMode)
        // A list where the settings belong cannot be read in any way: it goes.
        try await s.setRawPayload(Data("[1, 2]".utf8), forKey: "user.home")
        #expect(try await s.setAsideIfUnreadable(HomeSettings.self, forKey: "user.home", defaults: HomeSettings(), now: Self.now.addingTimeInterval(1)))
        #expect(try await s.setAsideValueKeys().count == 2)
    }

    /// A value this build reads, and a value that is not there: nothing happens.
    @Test func readableValuesStayAsTheyAre() async throws {
        let s = try AlbumistStore(url: nil)
        try await s.setValue([AlbumistID("a"): ProposalDecision.reject], forKey: "user.decisions")
        let before = try await s.rawPayload(forKey: "user.decisions")
        #expect(try await !s.setAsideIfUnreadable(entriesOf: [AlbumistID: ProposalDecision].self, forKey: "user.decisions", now: Self.now))
        #expect(try await !s.setAsideIfUnreadable(entriesOf: [AlbumistID: String].self, forKey: "user.titles", now: Self.now))
        #expect(try await s.rawPayload(forKey: "user.decisions") == before)
        #expect(try await s.setAsideValueKeys().isEmpty)
    }

    /// Setting aside cannot be written: the error is thrown (the start fails as before, on its
    /// error screen), and the value stays under its key unchanged; nothing is half moved.
    @Test func aFailedMoveLeavesTheValueWhereItWas() async throws {
        let s = try AlbumistStore(url: nil)
        let bytes = Data(#"{"a": "Som"#.utf8)
        try await s.setRawPayload(bytes, forKey: "user.titles")
        try await s.refuseWrites(true)
        await #expect(throws: (any Error).self) {
            _ = try await s.setAsideIfUnreadable(entriesOf: [AlbumistID: String].self, forKey: "user.titles", now: Self.now)
        }
        try await s.refuseWrites(false)
        #expect(try await s.rawPayload(forKey: "user.titles") == bytes)
        #expect(try await s.setAsideValueKeys().isEmpty)
    }
}
