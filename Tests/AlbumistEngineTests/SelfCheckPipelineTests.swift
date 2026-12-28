import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// A157: the passes of the self-check on the pipeline: after a run with what it compares with the run before (S6), and at
/// night (N1, N2); what they store, and when they say „not checked“ instead of a number.
struct SelfCheckPipelineTests {
    typealias Analysis = LibraryPropertyTests.Analysis

    static let build = "1.0 (7)"

    /// Runs the analysis and the pass after it, as the app does. `during`: what the user does while it runs.
    @discardableResult
    static func run(_ analysis: Analysis, build: String = build, offeredEarly: Bool = false, during: () async throws -> Void = {},
                    change: (inout SelfCheckInput) -> Void = { _ in }) async throws -> SelfCheckRecord {
        let state = await analysis.pipeline.selfCheckUserState()
        #expect(state != nil)
        try #require(try await analysis.pipeline.run().isComplete)
        try await during()
        var input = try #require(try await SelfCheckProbe.input(analysis.pipeline, settings: Analysis.settings))
        change(&input)
        return try #require(await analysis.pipeline.selfCheck(afterRunOn: input, startedWith: input.settings, userState: state,
                                                                  offeredEarly: offeredEarly, build: build))
    }

    static func analysis() throws -> Analysis { try Analysis(SelfCheckTests.library(), albums: []) }

    /// The first run has nothing to compare with, the second suggests the same, also after a start of the app: the digests
    /// are the same in every launch.
    @Test func aSecondRunSuggestsTheSame() async throws {
        let analysis = try Self.analysis()
        let first = try await Self.run(analysis)
        #expect(first[.secondRunDiffers].count == nil && first[.secondRunDiffers].skipped == .nothingToCompare)
        let second = try await Self.run(analysis)
        #expect(second[.secondRunDiffers].count == 0 && second[.secondRunDiffers].skipped == nil)
        #expect(SelfCheckKind.allCases.filter { !$0.isAtNight }.allSatisfy { second[$0].count == 0 })
        #expect(second.afterRun?.photos == SelfCheckTests.library().count && second.afterRun?.build == Self.build)
        #expect(await analysis.pipeline.selfCheckRecord() == second)
    }

    /// A trip of ten photos has nine after a second analysis: one suggestion differs, and the next equal run says so no more,
    /// while the report still knows it.
    @Test func aSecondRunThatDiffersIsFound() async throws {
        let analysis = try Self.analysis()
        try await Self.run(analysis)
        var changed: AlbumistID?
        let second = try await Self.run(analysis, change: { input in
            guard let index = input.snapshot.proposals.firstIndex(where: { $0.kind == .trip }) else { return }
            changed = input.snapshot.proposals[index].id
            input.snapshot.proposals[index].assetIDs.removeFirst()
        })
        let trip = try #require(changed)
        #expect(second[.secondRunDiffers].count == 1 && second[.secondRunDiffers].subjects == [trip])
        let third = try await Self.run(analysis)
        #expect(third[.secondRunDiffers].count == 1)
        let fourth = try await Self.run(analysis)
        #expect(fourth[.secondRunDiffers].count == 0 && fourth[.secondRunDiffers].most == 1)
        #expect(fourth.reportLines.contains { $0.hasPrefix("self-check S6 FAULT: 0 ") })
    }

    /// Anything else that changed makes the runs incomparable: photos, a decision, settings, the build, a choice made while
    /// the run went on (its suggestions may be made without it) and an early set of suggestions.
    @Test func whatChangedMakesRunsIncomparable() async throws {
        let analysis = try Self.analysis()
        try await Self.run(analysis)
        func expectSkipped(_ record: SelfCheckRecord, _ comment: Comment) { #expect(record[.secondRunDiffers].skipped == .nothingToCompare, comment) }
        var photos = SelfCheckTests.library()
        photos.append(AssetSnapshot(id: AssetID("new"), kind: .image, creationDate: Fixture.date("2025-09-01"), location: Fixture.Places.munichHome,
                                    pixelWidth: 4_000, pixelHeight: 3_000))
        await analysis.reader.set(assets: photos)
        expectSkipped(try await Self.run(analysis), "a new photo")
        #expect(try await Self.run(analysis)[.secondRunDiffers].count == 0)
        let trip = try #require(try await analysis.pipeline.latestProposals()?.proposals.first { $0.kind == .trip })
        try await analysis.store.setValue([trip.id: ProposalDecision.createNew(title: nil, folderPath: nil)], forKey: AnalysisPipeline.Key.decisions)
        expectSkipped(try await Self.run(analysis), "a decision")
        #expect(try await Self.run(analysis)[.secondRunDiffers].count == 0)
        expectSkipped(try await Self.run(analysis, build: "1.0 (8)"), "another build")
        expectSkipped(try await Self.run(analysis, build: "1.0 (8)", during: {
            try await analysis.store.setValue([trip.id: "Dolce Vita"], forKey: AnalysisPipeline.Key.titles)
        }), "named during the run")
        expectSkipped(try await Self.run(analysis, build: "1.0 (8)"), "after a run that could not be kept")
        #expect(try await Self.run(analysis, build: "1.0 (8)")[.secondRunDiffers].count == 0)
        expectSkipped(try await Self.run(analysis, build: "1.0 (8)", offeredEarly: true), "suggestions before the end")
        expectSkipped(try await Self.run(analysis, build: "1.0 (8)"), "after suggestions before the end")
    }

    /// Z522: without a photo there is nothing to check, after a run and at night: „Noch nicht geprüft“, not five ticks. What was
    /// checked before stays with its date (every photo unshared meanwhile, or none could be read).
    @Test func withoutAPhotoNothingIsChecked() async throws {
        let empty = try Analysis([], albums: [])
        try #require(try await empty.pipeline.run().isComplete)
        let input = SelfCheckInput(DerivedLibrary(), snapshot: ProposalSnapshot(generatedAt: Date(), scope: .all, proposals: [], matches: [:]),
                                   settings: Analysis.settings)
        func check(_ analysis: Analysis) async -> SelfCheckRecord? {
            await analysis.pipeline.selfCheck(afterRunOn: input, startedWith: input.settings, userState: nil, offeredEarly: false, build: "2")
        }
        #expect(await check(empty) == nil)
        #expect(await empty.pipeline.selfCheck(atNight: 1, build: "2", stoppingWhen: { false }) == nil)
        #expect(SelfCheckSummary(await empty.pipeline.selfCheckRecord()).state == .notChecked)
        let analysis = try Self.analysis()
        let first = try await Self.run(analysis)
        #expect(await check(analysis) == nil)
        #expect(await analysis.pipeline.selfCheckRecord() == first)
    }

    /// A pass that is cancelled (a new run begins) stores nothing; the numbers before stay.
    @Test func aCancelledPassStoresNothing() async throws {
        let analysis = try Self.analysis()
        let first = try await Self.run(analysis)
        let input = try #require(try await SelfCheckProbe.input(analysis.pipeline, settings: Analysis.settings))
        let pass = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await analysis.pipeline.selfCheck(afterRunOn: input, startedWith: input.settings, userState: nil, offeredEarly: false, build: "2")
        }
        #expect(await pass.value == nil)
        #expect(await analysis.pipeline.selfCheckRecord() == first)
    }

    /// Trips switched on after the run made its suggestions: the trips of today have none yet, and that is no fault. Nothing
    /// is compared or stored (second check of 22.12.2026: „3 trips without a suggestion“).
    @Test func settingsChangedDuringTheRunAreNotCompared() async throws {
        let analysis = try Self.analysis()
        let first = try await Self.run(analysis)
        let input = try #require(try await SelfCheckProbe.input(analysis.pipeline, settings: Analysis.settings))
        var before = Analysis.settings
        before.enabledAreas.remove(.trips)
        let state = await analysis.pipeline.selfCheckUserState()
        #expect(await analysis.pipeline.selfCheck(afterRunOn: input, startedWith: before, userState: state, offeredEarly: false, build: "2") == nil)
        #expect(await analysis.pipeline.selfCheckRecord() == first)
    }

    /// The passes change nothing the analysis or the user stored.
    @Test func thePassesOnlyWriteTheirOwnValues() async throws {
        let analysis = try Self.analysis()
        try #require(try await analysis.pipeline.run().isComplete)
        let before = try await Self.stored(analysis)
        let input = try #require(try await SelfCheckProbe.input(analysis.pipeline, settings: Analysis.settings))
        _ = await analysis.pipeline.selfCheck(afterRunOn: input, startedWith: input.settings, userState: await analysis.pipeline.selfCheckUserState(),
                                              offeredEarly: false, build: "1")
        _ = await analysis.pipeline.selfCheck(atNight: 1, build: "1", stoppingWhen: { false })
        #expect(try await Self.stored(analysis) == before)
    }

    /// The safety copy leaves the self-check out, and a new database that holds nothing else still takes the user's decisions
    /// back from the copy.
    @Test func theSafetyCopyKnowsNothingOfIt() async throws {
        let analysis = try Self.analysis()
        try await Self.run(analysis)
        try await Self.run(analysis)
        #expect(try await analysis.store.value(SelfCheckRun.self, forKey: AnalysisPipeline.SelfCheckKey.lastRun) != nil)
        for key in [AnalysisPipeline.SelfCheckKey.record, AnalysisPipeline.SelfCheckKey.lastRun] { #expect(!AlbumistStore.isDecisionValue(key)) }
        #expect(try await analysis.store.safetyBackup().values.allSatisfy { !$0.key.lowercased().contains("selfcheck") })
        #expect(try await !analysis.store.hasSafetyData())
        try await analysis.pipeline.resetAnalysis()
        #expect(await analysis.pipeline.selfCheckRecord() == SelfCheckRecord())
    }

    /// Everything the run left, as one digest.
    /// „Stimmt“ is a decision of the user: it survives „Analyse neu aufbauen“ and is in the safety copy, and the next check
    /// still counts the case for the report.
    @Test func whatTheUserConfirmedStays() async throws {
        let analysis = try Self.analysis()
        try await Self.run(analysis)
        #expect(try await analysis.pipeline.selfCheckConfirmed() == .init())
        let before = try await Self.stored(analysis), record = await analysis.pipeline.selfCheckRecord()
        var confirmed = SelfCheckSummary.Confirmed()
        confirmed.trips = [AlbumistID("a trip")]
        confirmed.photos = ["a photo"]
        try await analysis.pipeline.setSelfCheckConfirmed(confirmed)
        #expect(try await Self.stored(analysis) == before)
        #expect(await analysis.pipeline.selfCheckRecord() == record)

        let restored = try AlbumistStore(url: nil)
        #expect(try await restored.restore(try await analysis.store.safetyBackup(), includingLibraryState: false))
        #expect(try await restored.value(SelfCheckSummary.Confirmed.self, forKey: "user.selfCheckConfirmed") == confirmed)
        try await analysis.store.resetAnalysis()
        #expect(try await analysis.pipeline.selfCheckConfirmed() == confirmed)
        #expect(await analysis.pipeline.selfCheckRecord().afterRun == nil)
    }

    static func stored(_ analysis: Analysis) async throws -> UInt64 {
        SelfCheckDigest.of([
            try await analysis.pipeline.latestProposals() as Any, try await analysis.store.value([Trip].self, forKey: AnalysisPipeline.Key.trips) as Any,
            try await analysis.store.overrides(), try await analysis.store.managedAlbums(), await analysis.pipeline.selfCheckUserState() as Any,
            await analysis.reader.assets.map(\.id),
        ])
    }

    // MARK: At night

    @Test func theNightFindsNothingInASoundLibrary() async throws {
        let analysis = try Self.analysis()
        try await Self.run(analysis)
        let record = try #require(await analysis.pipeline.selfCheck(atNight: 3, build: Self.build, stoppingWhen: { false }))
        #expect(SelfCheckKind.night.allSatisfy { record[$0].count == 0 && record[$0].skipped == nil })
        #expect(record.atNight?.photos == SelfCheckTests.library().count && record[.tripWithoutAlbum].count == 0)
        #expect(record.reportLines.count == 3, "\(record.reportLines)")
    }

    /// Stopped (no power, the end of the night's time), trips off, or a library that changed since its analysis: not checked,
    /// never 0.
    @Test func aNightThatCouldNotCheckSaysSo() async throws {
        let analysis = try Self.analysis()
        try await Self.run(analysis)
        let stopped = try #require(await analysis.pipeline.selfCheck(atNight: 3, build: Self.build, stoppingWhen: { true }))
        #expect(SelfCheckKind.night.allSatisfy { stopped[$0].count == nil && stopped[$0].skipped == .stopped })
        try await analysis.store.setValue([Trip](), forKey: AnalysisPipeline.Key.trips)
        let changed = try #require(await analysis.pipeline.selfCheck(atNight: 3, build: Self.build, stoppingWhen: { false }))
        #expect(SelfCheckKind.night.allSatisfy { changed[$0].count == nil && changed[$0].skipped == .changedMeanwhile })
        var off = Analysis.settings
        off.enabledAreas.remove(.trips)
        _ = await analysis.pipeline.update(settings: off)
        let without = try #require(await analysis.pipeline.selfCheck(atNight: 3, build: Self.build, stoppingWhen: { false }))
        #expect(SelfCheckKind.night.allSatisfy { without[$0].count == nil && without[$0].skipped == .tripsOff })
    }

    /// Stopped half way: what was checked until then counts, also when it found something; the rest was not checked.
    @Test func aNightStoppedHalfWayKeepsWhatItChecked() throws {
        let detection = SelfCheckDetection(assets: SelfCheckTests.library(), calendar: Fixture.calendar)
        let trips = try detection.baseline().trips
        let changes = SelfCheckDetection.changes(ofNight: 3).count
        var asked = 0
        _ = AnalysisPipeline.findings(of: detection, stored: trips, night: 3) { asked += 1; return false }
        // Asked evenly over the detections of the baseline and each change: after three of them both hours are checked.
        let limit = asked * 7 / (2 * (changes + 1))
        var left = limit
        let found = AnalysisPipeline.findings(of: detection, stored: trips, night: 3) { left -= 1; return left < 0 }
        #expect(found.counts == [.tripsChangeWithMidnight: 0], "\(found)")
        #expect(Set(found.skipped.keys) == [.tripsChangeInAnotherWorld, .tripsChangeWithTheOrder, .tripsChangeWithEveryPhotoTwice, .tripsDependOnTheHome])
        #expect(found.skipped.values.allSatisfy { $0 == .stopped })
    }

    /// Weekends in a second home are a hint and no fault at night: every other weekend from Saturday evening on is no trip as
    /// two days each and one as one day (`SelfCheckDetectionTests.aSecondHomeIsNoFault`).
    @Test func aSecondHomeIsOnlyAHint() throws {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-02", to: "2025-12-30", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 3)
        for weekend in 0..<26 {
            let saturday = Fixture.date("2025-01-04 19:00").addingTimeInterval(Double(weekend) * 14 * 86_400)
            for hour in [0.0, 1, 2, 11, 12] { _ = builder.photo(at: saturday.addingTimeInterval(hour * 3_600), Fixture.Places.gardaLake) }
        }
        let detection = SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar)
        let night = try #require((0..<12).first { SelfCheckDetection.changes(ofNight: $0).contains(.hoursLater(7)) })
        let found = AnalysisPipeline.findings(of: detection, stored: try detection.baseline().trips, night: night) { false }
        #expect(found.counts[.tripsChangeWithMidnight] == 0 && found.counts[.tripsDependOnTheHome] == 26, "\(found)")
    }

    // MARK: The digest of a library

    /// The digest of the photos adds every field of them by hand (`SelfCheckRun`): a new field fails here until it is added
    /// there or named here as something the analysis makes itself.
    @Test func theDigestKnowsEveryFieldOfAPhoto() {
        let photo = AssetFacts(asset: SelfCheckTests.library()[0], place: PlaceComponents())
        let fields = { (value: Any) in Mirror(reflecting: value).children.compactMap(\.label).sorted() }
        #expect(fields(photo) == ["aestheticsScore", "albumIDs", "asset", "atHome", "categories", "contentKnown", "countryOutOfReach", "document",
                                  "frequentPlaceID", "groupIDs", "isForwarded", "isPersonalTicket", "keywords", "looksLikeDocument", "messenger",
                                  "nothingToRead", "place", "placeSource", "recognizedText", "textCategories", "textLooksSensitive", "timeZone", "tripID"])
        #expect(fields(photo.asset) == ["burstIdentifier", "creationDate", "duration", "id", "isFavorite", "kind", "location", "locationAccuracy",
                                        "modificationDate", "originalFilename", "pixelHeight", "pixelWidth", "subtypes", "uniformTypeIdentifier"])
        #expect(fields(PlaceComponents()) == ["administrativeArea", "administrativeAreaKey", "areaOfInterest", "country", "disputedArea",
                                              "inlandWater", "isoCountryCode", "locality", "localityKey", "ocean", "subAdministrativeArea",
                                              "subLocality", "thoroughfare", "timeZoneIdentifier"])
    }

    /// Each field of a photo changes the digest, the order of the photos does not, nor what the analysis made of them.
    @Test func everyFieldOfAPhotoChangesTheDigest() async throws {
        let input = try await SelfCheckTests.input()
        func library(_ change: (inout AssetFacts) -> Void) -> UInt64 {
            var input = input
            change(&input.facts[0])
            return SelfCheckRun(input, user: 0, build: "1").library
        }
        let base = library { _ in }
        let changes: [(String, (inout AssetFacts) -> Void)] = [
            ("id", { $0.asset.id = AssetID("x") }), ("kind", { $0.asset.kind = .video }), ("subtypes", { $0.asset.subtypes = .panorama }),
            ("date", { $0.asset.creationDate? += 1 }), ("changed", { $0.asset.modificationDate = Date() }), ("place", { $0.asset.location = nil }),
            ("accuracy", { $0.asset.locationAccuracy = 5 }), ("width", { $0.asset.pixelWidth += 1 }), ("height", { $0.asset.pixelHeight += 1 }),
            ("duration", { $0.asset.duration += 1 }), ("burst", { $0.asset.burstIdentifier = "b" }), ("favourite", { $0.asset.isFavorite.toggle() }),
            ("name", { $0.asset.originalFilename = "a.jpg" }), ("type", { $0.asset.uniformTypeIdentifier = "public.heic" }),
            ("country", { $0.place?.country = "x" }), ("no place", { $0.place = nil }), ("source", { $0.placeSource = nil }),
            ("reach", { $0.countryOutOfReach.toggle() }), ("category", { $0.categories["food"] = .likely }), ("text category", { $0.textCategories = ["x"] }),
            ("group", { $0.groupIDs = [AlbumistID("g")] }), ("album", { $0.albumIDs = [CollectionID("a")] }), ("text", { $0.recognizedText = "x" }),
            ("keyword", { $0.keywords = ["x"] }), ("document", { $0.looksLikeDocument.toggle() }), ("looked at", { $0.contentKnown.toggle() }),
            ("nothing on it", { $0.nothingToRead.toggle() }),
            ("score", { $0.aestheticsScore = 0.5 }), ("forwarded", { $0.isForwarded = true }),
        ]
        let digests = changes.map { library($0.1) }
        for (change, digest) in zip(changes, digests) { #expect(digest != base, "\(change.0)") }
        #expect(Set(digests).count == digests.count)
        #expect(library { $0.tripID = AlbumistID("t"); $0.atHome.toggle(); $0.frequentPlaceID = AlbumistID("f") } == base)
        // The key of its town is worked out anew in every run (`TownKeys`): another one on the same photos and decisions is what
        // this check must find, not a reason to compare nothing.
        #expect(library { $0.place?.localityKey = "DE|x|y" } == base)
        var turned = input
        turned.facts.reverse()
        #expect(SelfCheckRun(turned, user: 0, build: "1").library == base)
    }
}
