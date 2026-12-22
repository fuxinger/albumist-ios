import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

private extension AlbumistStore {
    /// Bytes as another version, or damage, left them.
    func storeRaw(_ bytes: Data, forKey key: String) throws {
        try db.execute("INSERT OR REPLACE INTO settings (key, payload) VALUES (?, ?)", [.text(key), .blob(bytes)])
    }
}

/// The values of the user's a start reads (`StartValues`): each one this build cannot read is set
/// aside unchanged before anything reads it, and every reader then goes on (audit 9.12.2026, N-03,
/// BX149). Before, an unreadable decisions value or trial year ended every start or every run, and
/// "Neu aufbauen" brought the same bytes back from the copy.
@Suite("Values a start reads: set aside when this build cannot read them")
struct StartValuesTests {
    /// What a newer build might store: one case more than this build knows.
    enum NewerDecision: Codable, Equatable {
        case reject
        case keepForLater
    }

    static func pipeline(_ store: AlbumistStore) -> AnalysisPipeline {
        AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: []), analyzer: FakeContentAnalyzer(), geocoder: nil,
                         map: nil, conditions: FakeConditions(), settings: OrganizationSettings())
    }

    /// Each value in a shape this build cannot read (a later version's, or damage).
    static func storeUnreadableValues(in store: AlbumistStore) async throws {
        try await store.setValue(["titleLanguage": 42], forKey: StartValues.key(.settings))
        try await store.setValue([AlbumistID("a"): NewerDecision.reject, AlbumistID("b"): .keepForLater], forKey: StartValues.key(.decisions))
        try await store.setValue([AlbumistID("a"): 7], forKey: StartValues.key(.titles))
        try await store.setValue(["forcedBreaks": "not a list"], forKey: StartValues.key(.tripCorrections))
        try await store.setValue([1, 2], forKey: StartValues.key(.recurringPlaces))
        try await store.setValue([1, 2], forKey: StartValues.key(.home))
        try await store.setValue(["later": [String: String]()], forKey: StartValues.key(.scope))
        try await store.setValue(["trip": "id"], forKey: StartValues.key(.tripIdentities))
    }

    @Test func everyValueThisBuildCannotReadIsSetAsideAndEveryReaderGoesOn() async throws {
        let store = try AlbumistStore(url: nil)
        try await Self.storeUnreadableValues(in: store)
        let pipeline = Self.pipeline(store)
        // Before: the readers of a start and of every run throw.
        await #expect(throws: DecodingError.self) { _ = try await store.value([AlbumistID: ProposalDecision].self, forKey: "user.decisions") }
        await #expect(throws: DecodingError.self) { _ = try await pipeline.storedScope() }
        await #expect(throws: DecodingError.self) { _ = try await pipeline.tripCorrections() }
        await #expect(throws: DecodingError.self) { _ = try await store.value([TripIdentity].self, forKey: AnalysisPipeline.Key.tripIdentities) }
        let before = try await store.safetyBackup().values

        #expect(try await StartValues.setAsideUnreadable(in: store) == StartValues.Value.allCases)
        // The standard settings; of the choices on privacy nothing could be read, so the most private ones.
        #expect(try await store.value(OrganizationSettings.self, forKey: "user.settings", defaults: OrganizationSettings()) == .afterUnreadable(nil))
        #expect(try await store.value([AlbumistID: ProposalDecision].self, forKey: "user.decisions") == [AlbumistID("a"): .reject])
        #expect(try await store.value([AlbumistID: String].self, forKey: "user.titles") == nil)
        #expect(try await pipeline.tripCorrections() == TripCorrections())
        #expect(try await pipeline.recurringPlaceAnswers() == RecurringPlaceAnswers())
        #expect(try await pipeline.homeSettings() == HomeSettings())
        #expect(try await pipeline.storedScope() == .all)
        #expect(try await store.value([TripIdentity].self, forKey: AnalysisPipeline.Key.tripIdentities) == nil)
        // Each one kept aside as it was.
        let aside = try await store.safetyBackup().values.filter { $0.key.hasPrefix(AlbumistStore.setAsidePrefix) }
        #expect(aside.count == StartValues.Value.allCases.count)
        for value in StartValues.Value.allCases {
            let key = StartValues.key(value)
            let original = try #require(before.first { $0.key == key }?.payload)
            #expect(aside.contains { $0.key.hasPrefix("unreadable.\(key).") && $0.payload == original }, "\(key)")
        }
        // A second start finds nothing more.
        #expect(try await StartValues.setAsideUnreadable(in: store).isEmpty)
    }

    /// The switch was off, then a later version stored something this build does not know, and the user went back: the start
    /// used to put the whole value aside, place names were on again, and the run after it asked Apple (second review of
    /// 22.12.2026, M5). What can still be read of the choices stays, and the first run asks for nothing.
    @Test(arguments: [true, false])
    func aSwitchTurnedOffStaysOffWhenTheRestCannotBeRead(online: Bool) async throws {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2026-01-01", to: "2026-03-31", at: Fixture.Places.munichHome, perDay: 1)
        _ = lib.daily(from: "2026-05-10", to: "2026-05-14", at: Fixture.Places.rome, perDay: 4)
        let geocoder = FakeGeocoder()
        let w = try NeverDoneTests.world(lib.assets, geocoder: geocoder, configure: { $0.privacy.allowOnlineGeocoding = online })
        let stored = try #require(String(data: try JSONEncoder().encode(w.settings), encoding: .utf8))
        let language = "\"titleLanguage\":\"\(w.settings.titleLanguage.rawValue)\""
        try #require(stored.contains(language))
        let later = stored.replacingOccurrences(of: language, with: "\"titleLanguage\":{\"later\":1}")
        try await w.store.storeRaw(Data(later.utf8), forKey: StartValues.key(.settings))

        #expect(try await StartValues.setAsideUnreadable(in: w.store) == [.settings])
        let settings = try #require(try await w.store.value(OrganizationSettings.self, forKey: StartValues.key(.settings),
                                                            defaults: OrganizationSettings()))
        #expect(settings.privacy == w.settings.privacy)
        await w.pipeline.update(settings: settings)
        _ = try await w.pipeline.run()
        #expect(geocoder.calls.isEmpty == !online, "asked \(geocoder.calls.count) times")
    }

    /// The switch turned off in an earlier version, whose settings lack the fields added since: an update keeps it off.
    @Test func anUpdateKeepsTheSwitchOff() async throws {
        let store = try AlbumistStore(url: nil)
        try await store.storeRaw(Data(#"{"privacy":{"allowOnlineGeocoding":false}}"#.utf8), forKey: StartValues.key(.settings))
        #expect(try await StartValues.setAsideUnreadable(in: store).isEmpty)
        let settings = try await store.value(OrganizationSettings.self, forKey: StartValues.key(.settings), defaults: OrganizationSettings())
        #expect(settings?.privacy.allowOnlineGeocoding == false && settings?.privacy.useAppleMaps == true)
    }

    /// Values this build wrote, and values of an earlier version without the fields added since:
    /// nothing is set aside, not a byte changes.
    @Test func readableValuesStayAsTheyAre() async throws {
        let store = try AlbumistStore(url: nil)
        try await store.setValue(OrganizationSettings(), forKey: "user.settings")
        try await store.setValue([AlbumistID("a"): ProposalDecision.reject], forKey: "user.decisions")
        try await store.setValue([AlbumistID("a"): "Sommer"], forKey: "user.titles")
        try await store.setValue(["forcedBreaks": [Double]()], forKey: "user.tripCorrections")
        try await store.setValue(RecurringPlaceAnswers(), forKey: "user.recurringPlaces")
        try await store.setValue(HomeSettings(), forKey: "user.home")
        try await store.setValue(OrganizationScope.year(2025), forKey: "user.analysisScope")
        try await store.setValue([TripIdentity(id: AlbumistID("trip-a"), members: [AssetID("a")])], forKey: "user.tripIdentities")
        let before = try await store.safetyBackup().values
        #expect(try await StartValues.setAsideUnreadable(in: store).isEmpty)
        #expect(try await store.safetyBackup().values == before)
    }

    /// The keys are the ones the readers use (the app takes its keys from here as well).
    @Test func theKeysAreTheReadersKeys() {
        #expect(StartValues.key(.settings) == "user.settings")
        #expect(StartValues.key(.decisions) == AnalysisPipeline.Key.decisions)
        #expect(StartValues.key(.titles) == AnalysisPipeline.Key.titles)
        #expect(StartValues.key(.tripCorrections) == AnalysisPipeline.Key.tripCorrections)
        #expect(StartValues.key(.recurringPlaces) == AnalysisPipeline.Key.recurringPlaces)
        #expect(StartValues.key(.home) == AnalysisPipeline.Key.homeSettings)
        #expect(StartValues.key(.scope) == AnalysisPipeline.Key.scope)
        #expect(StartValues.key(.tripIdentities) == AnalysisPipeline.Key.tripIdentities)
        #expect(Set(StartValues.Value.allCases.map(StartValues.key)).count == StartValues.Value.allCases.count)
    }

    /// N-03: a decision of a later version came into the copy. "Neu aufbauen" brings it back, the
    /// start sets it aside and goes on with the decisions it reads; the next copy carries both, and
    /// a second "Neu aufbauen" finds nothing unreadable any more.
    @Test func anUnreadableDecisionNoLongerComesBackWithEveryRebuild() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-startvalues-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let database = dir.appendingPathComponent("albumist.sqlite")
        let copy = dir.appendingPathComponent("Albumist Backup/decisions.json")
        do {
            let original = try AlbumistStore(url: database)
            try await original.setValue([AlbumistID("trip-a"): NewerDecision.keepForLater, AlbumistID("trip-b"): .reject], forKey: "user.decisions")
            try await original.addOverride(UserOverride(scope: .asset("a"), decision: .ignoreAsset))
            let snapshot = try await original.safetyBackupSnapshot()
            #expect(try await SafetyBackupWriter(url: copy).write(snapshot.backup, sequence: snapshot.sequence))
        }
        #expect(AlbumistStore.quarantineDatabase(at: database) != nil)
        let rebuilt = try AlbumistStore(url: database)
        #expect(await SafetyBackup.restoreAtLaunch(from: copy, into: rebuilt) { _ in true }.restored)
        #expect(try await StartValues.setAsideUnreadable(in: rebuilt) == [.decisions])
        #expect(try await rebuilt.value([AlbumistID: ProposalDecision].self, forKey: "user.decisions") == [AlbumistID("trip-b"): .reject])
        let next = try await rebuilt.safetyBackupSnapshot()
        #expect(try await SafetyBackupWriter(url: copy).write(next.backup, sequence: next.sequence))

        #expect(AlbumistStore.quarantineDatabase(at: database) != nil)
        let again = try AlbumistStore(url: database)
        #expect(await SafetyBackup.restoreAtLaunch(from: copy, into: again) { _ in true }.restored)
        #expect(try await StartValues.setAsideUnreadable(in: again).isEmpty)
        #expect(try await again.value([AlbumistID: ProposalDecision].self, forKey: "user.decisions") == [AlbumistID("trip-b"): .reject])
        #expect(try await again.setAsideValueKeys().count == 1)
    }
}

/// `AlbumistStore.automaticValues`, proven: a real run on a database without a single decision of
/// the user's stores only values of that list (audit 9.12.2026, PRIV-14). Such a database still
/// counts as holding no decisions, so a copy with decisions comes back into it, and its snapshot
/// never replaces such a copy.
@Suite("Values a run stores by itself are no decisions")
struct AutomaticValuesTests {
    @Test func aRunWithoutDecisionsStoresOnlyAutomaticValues() async throws {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-12-01", to: "2026-03-31", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-01-27", "2026-02-03")])
        for day in ["2026-01-28", "2026-01-29", "2026-01-30", "2026-01-31", "2026-02-01", "2026-02-02"] {
            for time in ["10:00", "15:00", "20:00"] {
                _ = lib.photo(at: LocalTimePipelineTests.local("\(day) \(time)", "America/New_York"), LocalTimePipelineTests.newYork, jitterMeters: 30)
            }
        }
        let store = try AlbumistStore(url: nil)
        let reader = InMemoryLibraryReader(assets: lib.assets)
        for run in 1...2 {
            let pipeline = LocalTimePipelineTests.pipeline(store: store, reader: reader, geocoder: FakeGeocoder(), deviceZone: "Europe/Berlin")
            #expect(try await pipeline.run().isComplete)
            let kept = Set(try await store.safetyBackup().values.map(\.key))
            print("AUTOMATIC_VALUES run \(run): \(kept.sorted())")
            #expect(kept.isSubset(of: AlbumistStore.automaticValues), "run \(run) stored \(kept.subtracting(AlbumistStore.automaticValues).sorted())")
            #expect(try await !store.hasSafetyData())
            #expect(try await store.safetyBackupSnapshot().backup.isEmpty)
        }
        // The runs found the trip and kept its time zone and identities: the list is checked on a
        // run that stores something, not on one that stores nothing.
        let kept = Set(try await store.safetyBackup().values.map(\.key))
        #expect(kept.contains("user.homeTimeZone") && kept.contains("user.tripIdentities"))
    }
}
