import Foundation
import Testing
import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistStore
import AlbumistTestSupport
import AlbumistWorldMap

/// The checks of the big self-test (A228): a sound library has no fault, a planted one is found and named by the number of its
/// suggestion, and what was not looked at says so instead of 0.
struct OwnerChecksTests {
    static let sound = Task { try await OwnerCheckWorld() }

    private static func count(_ report: OwnerReport, _ code: String) -> Int? { report.checks.first { $0.code == code }?.count }
    private static func faults(_ report: OwnerReport) -> [String] { report.checks.filter { $0.isFault && ($0.count ?? 0) > 0 }.map(\.code) }

    @Test func aSoundLibraryHasNoFault() async throws {
        let report = try await Self.sound.value.report()
        #expect(Self.faults(report).isEmpty, "\(Self.faults(report))")
        #expect(Self.count(report, OwnerChecks.detectedNow) == 0)
        // Every rule of the self-test after a run but the comparison with the run before, and every change of the night, has its line.
        let codes = report.checks.map(\.code)
        #expect(codes.count == Set(codes).count)
        #expect(Set(codes).isSuperset(of: SelfCheck.afterRun.filter { $0 != .secondRunDiffers }.map(\.rawValue)))
        #expect(Set(codes).isSuperset(of: OwnerChecks.changes.map(OwnerChecks.code(of:))) && OwnerChecks.changes.count == 15)
        #expect(report.checks.allSatisfy { ($0.count == nil) == ($0.why != nil) })
    }

    /// A trip whose suggestion lost a photo: the rule finds it and says which suggestion it is.
    @Test func aPlantedFaultIsFoundByItsNumber() async throws {
        let world = try await OwnerCheckWorld()
        var snapshot = try #require(try await world.pipeline.latestProposals())
        let index = try #require(snapshot.proposals.firstIndex { $0.kind == .trip })
        snapshot.proposals[index].assetIDs.removeFirst()
        snapshot.proposals[index].coverAssetID = snapshot.proposals[index].assetIDs.first
        try await world.store.setValue(snapshot, forKey: AnalysisPipeline.Key.proposals)
        let report = try await world.report()
        let found = try #require(report.checks.first { $0.code == SelfCheckKind.tripAlbumLacksPhotos.rawValue })
        #expect(found.count == 1 && found.isFault && Self.faults(report).contains(found.code))
        let start = try #require(snapshot.proposals[index].dateRange?.start)
        #expect(found.suggestions == report.shown.suggestions.filter { $0.kind == "trip" && $0.start == start }.map(\.number) && found.suggestions.count == 1)
    }

    /// The same, but the user chose the trip with these photos before home changed: it stays so, and that is no fault, as in
    /// the pass of the app (random library 5036: two rules spoke up after a chosen trip and a home set by hand).
    @Test func aTripKeptAsTheUserChoseItIsNoFault() async throws {
        let world = try await OwnerCheckWorld()
        var snapshot = try #require(try await world.pipeline.latestProposals())
        let index = try #require(snapshot.proposals.firstIndex { $0.kind == .trip })
        snapshot.proposals[index].assetIDs.removeFirst()
        snapshot.proposals[index].coverAssetID = snapshot.proposals[index].assetIDs.first
        try await world.store.setValue(snapshot, forKey: AnalysisPipeline.Key.proposals)
        try await world.store.setValue([snapshot.proposals[index]], forKey: AnalysisPipeline.Key.heldSuggestions)
        let report = try await world.report()
        #expect(report.checks.first { $0.code == SelfCheckKind.tripAlbumLacksPhotos.rawValue }?.count == 0)
        #expect(!Self.faults(report).contains(SelfCheckKind.tripAlbumLacksPhotos.rawValue))
    }

    /// Trips stored that a detection does not find any more.
    @Test func aTripThatIsNotFoundAgain() async throws {
        let world = try await Self.sound.value
        var calendar = Calendar.albumistDefault
        calendar.timeZone = try await world.pipeline.homeTimeZone()
        let detection = SelfCheckDetection(assets: world.assets, configuration: world.settings.trips.advanced, calendar: calendar,
                                           corrections: TripCorrections(), answers: RecurringPlaceAnswers(), home: HomeSettings())
        let trips = try detection.baseline().trips
        #expect(trips.count == 3)
        let results = OwnerChecks.detection(detection, stored: Set(trips.dropFirst()).union([["not there"]]))
        #expect(results.first?.code == OwnerChecks.detectedNow && results.first?.count == 2 && results.first?.isFault == false)
        #expect(results.dropFirst().allSatisfy { $0.count == 0 })
    }

    /// What is told of a trip that a change moves (1 of the 494 real timelines, 28.12.2026: „1 trip“ alone says nothing about why): numbers
    /// only, those before the change and those after it.
    @Test func aTripThatMovesIsToldInNumbers() async throws {
        let world = try await Self.sound.value
        let detection = SelfCheckDetection(assets: world.assets, configuration: world.settings.trips.advanced, calendar: Fixture.calendar,
                                           corrections: TripCorrections(), answers: RecurringPlaceAnswers(), home: HomeSettings())
        var before = try detection.baseline()
        let trip = try #require(before.trips.max { $0.count < $1.count }), first = try #require(trip.min())
        before.trips = before.trips.subtracting([trip]).union([trip.subtracting([first])])
        let found = try detection.difference(after: .hoursLater(5), from: before)
        #expect(found.count == 1)
        let story = OwnerChecks.story(of: found, in: detection, after: .hoursLater(5))
        #expect(story.count == 2 && story[0].hasPrefix("gone: \(trip.count - 1) photos on ") && story[1].hasPrefix("new: \(trip.count) photos on "))
        // The form in which the counts of the real timelines let a line through (`app.py`, FUND_ZEILE): no word with a capital letter.
        for line in story { #expect(line.wholeMatch(of: /[0-9a-z ,:;]{1,400}/) != nil, "\(line)") }
    }

    /// Stopped after some of the detections: those before have their number, the ones after say they were not looked at.
    @Test func whatWasNotLookedAtSaysSo() async throws {
        let world = try await Self.sound.value
        let done = Locked(0)
        let detection = SelfCheckDetection(assets: world.assets, configuration: world.settings.trips.advanced, calendar: Fixture.calendar,
                                           corrections: TripCorrections(), answers: RecurringPlaceAnswers(), home: HomeSettings())
        let results = OwnerChecks.detection(detection, stored: try detection.baseline().trips, stoppingWhen: { done.withLock { $0 } >= 3 },
                                            progress: { count in done.withLock { $0 = count } })
        #expect(results.prefix(3).allSatisfy { $0.count == 0 && $0.why == nil })
        #expect(results.dropFirst(3).allSatisfy { $0.count == nil && $0.why == SelfCheckKind.Skip.stopped.rawValue } && results.count == 16)
        let never = OwnerChecks.detection(detection, stored: [], stoppingWhen: { true })
        #expect(never.count == 16 && never.allSatisfy { $0.count == nil && $0.why == SelfCheckKind.Skip.stopped.rawValue })
    }

    /// The iPhone got hot: the report comes all the same, without the 16 detections and the 8 lines of the searches, and says that this was why.
    @Test func aHotIPhoneLeavesTheDetectionsOut() async throws {
        let world = try await Self.sound.value
        var work = world.work
        work.halts = { .heat }
        let report = try await work.run(world.surroundings(), made: OwnerCheckWorld.made)
        #expect(Self.count(report, SelfCheckKind.photosInTwoTrips.rawValue) == 0)
        #expect(report.checks.filter { $0.why == "stopped: the iPhone is hot" }.count == 24 && report.library.assets.count == world.assets.count)
    }

    @Test func tripsOffAreNotZero() async throws {
        var world = try await OwnerCheckWorld()
        world.settings.enabledAreas.remove(.trips)
        let report = try await world.report()
        #expect(!report.library.settings.trips)
        let detections = report.checks.filter { $0.code.hasPrefix("N") || $0.code == OwnerChecks.detectedNow }
        #expect(detections.count == 16 && detections.allSatisfy { $0.count == nil && $0.why == SelfCheckKind.Skip.tripsOff.rawValue })
        #expect(report.checks.first { $0.code == SelfCheckKind.photosInTwoTrips.rawValue }?.why == SelfCheckKind.Skip.tripsOff.rawValue)
    }

    @Test func nothingToCheckIsNoReport() async throws {
        let store = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: OwnerCheckWorld.library()), analyzer: FakeContentAnalyzer(),
                                        geocoder: FakeGeocoder(), map: try WorldMapResource.load(), conditions: FakeConditions(),
                                        settings: OrganizationSettings())
        let surroundings = OwnerCheckWork.Surroundings(app: OwnerCheckWorld.app)
        await #expect(throws: OwnerCheckWork.NothingToCheck.self, "never analysed") {
            _ = try await OwnerCheckWork(pipeline: pipeline, store: store).run(surroundings)
        }
        let empty = try await OwnerCheckWorld([])
        await #expect(throws: OwnerCheckWork.NothingToCheck.self, "an empty library") { _ = try await empty.report() }
    }

    @Test func aCancelledPassMakesNoReport() async throws {
        let world = try await Self.sound.value
        let running = Task { () -> OwnerReport in
            try await world.work.run(world.surroundings(), made: OwnerCheckWorld.made) { stage, _ in
                if stage == .detection { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { _ = try await running.value }
    }

    /// It only reads: the database file and what lies beside it are the same bytes afterwards, and the library was not asked again.
    @Test func itWritesNothing() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let world = try await OwnerCheckWorld(storeURL: folder.appendingPathComponent("albumist.sqlite"), decided: true)
        func files() throws -> [String: Data] {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasSuffix("-shm") }
            return try Dictionary(uniqueKeysWithValues: names.map { ($0, try Data(contentsOf: folder.appendingPathComponent($0))) })
        }
        let before = try files(), read = await world.reader.photosRead
        _ = try await world.report()
        #expect(try files() == before && !before.isEmpty)
        #expect(await world.reader.photosRead == read)
    }

    /// The steps come in their order, and the long one moves. Without edits and photos to read those steps are left out.
    @Test func theProgressMoves() async throws {
        let world = try await Self.sound.value
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-steps-\(UUID().uuidString)")
        var surroundings = world.surroundings()
        surroundings.edits = .init(seconds: 0, folder: folder, calendar: Fixture.calendar, now: { Fixture.date("2026-01-05 14:00") })
        surroundings.pictures = OwnerPictures(shown: [], kept: .init(build: "7"), seconds: 1, look: { _ in nil }, keep: { _ in })
        let seen = Locked<[(OwnerCheckWork.Stage, Double)]>([])
        _ = try await world.work.run(surroundings) { stage, part in seen.withLock { $0.append((stage, part)) } }
        let steps = seen.withLock { $0 }
        #expect(steps.map(\.0).reduce(into: []) { if $0.last != $1 { $0.append($1) } } == OwnerCheckWork.Stage.allCases)
        let detection = steps.filter { $0.0 == .detection }.map(\.1)
        #expect(detection == detection.sorted() && detection.last == 1 && detection.count == OwnerChecks.changes.count + 2)
    }
}
