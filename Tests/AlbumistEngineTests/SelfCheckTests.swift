import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistMap
import AlbumistTestSupport

/// A157, S1 to S5 and V1 to V4: a real analysis breaks no rule, and one fault planted into its result is found as its kind
/// and as no other. Each fault is the made-up example of its kind (`SelfCheckKind.example`), so a report leads back to it.
struct SelfCheckTests {
    typealias Analysis = LibraryPropertyTests.Analysis

    /// A year in Munich with ten photos of two days in Rome and in Sydney, a day in Florence, a screenshot.
    static func library() -> [AssetSnapshot] {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-01", to: "2025-12-30", at: Fixture.Places.munichHome, everyNthDay: 2,
                      skipping: [("2025-04-30", "2025-05-08"), ("2025-06-10", "2025-06-12"), ("2025-08-01", "2025-08-12")])
        builder.daily(from: "2025-05-03", to: "2025-05-04", at: Fixture.Places.rome, perDay: 5)
        builder.daily(from: "2025-08-05", to: "2025-08-06", at: Fixture.Places.sydney, perDay: 5)
        for minute in 0..<6 { _ = builder.photo(at: Fixture.date("2025-06-11 12:00") + Double(minute) * 600, Fixture.Places.florence) }
        _ = builder.photo(at: Fixture.date("2025-07-01 12:00"), nil, subtypes: .screenshot)
        return builder.assets
    }

    /// One analysis for all plants: the input is a value, each test changes its own.
    static let analysed = Task { () -> SelfCheckInput? in
        let analysis = try Analysis(library(), albums: [])
        guard try await analysis.pipeline.run().isComplete else { return nil }
        return try await SelfCheckProbe.input(analysis.pipeline, settings: Analysis.settings)
    }

    static func input() async throws -> SelfCheckInput { try #require(try await analysed.value) }

    /// The numbers above 0.
    static func found(_ input: SelfCheckInput) throws -> [SelfCheckKind: Int] {
        try #require(SelfCheck.findings(in: input)).counts.filter { $0.value > 0 }
    }

    @Test func aRealAnalysisBreaksNoRule() async throws {
        let input = try await Self.input()
        #expect(input.trips.count == 3 && input.snapshot.proposals.filter { $0.kind == .trip }.count == 3)
        let findings = try #require(SelfCheck.findings(in: input))
        #expect(findings.counts.filter { $0.value > 0 }.isEmpty && findings.skipped.isEmpty)
        #expect(Set(findings.counts.keys) == Set(SelfCheck.afterRun).subtracting([.secondRunDiffers]))
    }

    /// A fault, planted into the result of a sound analysis.
    struct Plant: CustomTestStringConvertible, Sendable {
        let kind: SelfCheckKind
        var count = 1
        let plant: @Sendable (inout SelfCheckInput) throws -> Void
        var testDescription: String { "\(kind.rawValue) \(kind)" }
    }

    @Test(arguments: plants)
    func aPlantedFaultIsFoundAsItsKind(_ test: Plant) async throws {
        var input = try await Self.input()
        try test.plant(&input)
        #expect(try Self.found(input) == [test.kind: test.count])
    }

    /// Every kind of the pass after a run has a planted fault, but S6 (`SelfCheckPipelineTests`) and S5c, whose two views are
    /// made from the same values here (`theViewsAreCompared`).
    @Test func everyKindHasAPlant() {
        #expect(Set(Self.plants.map(\.kind)) == Set(SelfCheck.afterRun).subtracting([.secondRunDiffers, .searchDiffers]))
    }

    @Test func theViewsAreCompared() async throws {
        let input = try await Self.input()
        let resolver = OrganizationStatusResolver(primaryAreas: input.settings.primaryAreas)
        var views = SelfCheckViews.make(facts: input.facts, states: input.states, resolver: resolver, scope: .all, calendar: input.calendar)
        #expect(views.unsorted > 0 && views.searchedOtherwise == 0)
        views.searchedOtherwise = 1
        var found = SelfCheckFindings()
        SelfCheck.compare(views, with: input, &found)
        #expect(found.counts.filter { $0.value > 0 } == [.searchDiffers: 1])
    }

    // MARK: What was not looked at

    @Test func tripsOffAreNotZero() async throws {
        var input = try await Self.input()
        input.settings.enabledAreas.remove(.trips)
        let found = try #require(SelfCheck.findings(in: input))
        let off = Set(found.skipped.filter { $0.value == .tripsOff }.keys)
        #expect(off == [.tripWithoutAlbum, .tripWithoutPlaceName, .tripAlbumLacksPhotos, .photosInTwoTrips, .datesDoNotFit, .coverIsNoneOfItsPhotos,
                        .numbersDoNotFit, .folderDoesNotFit, .jumpOnOneDay, .farDayTripBetweenPhotosAtHome, .photosAtHomeDuringTrip])
        #expect(off.allSatisfy { found.counts[$0] == nil })
        // On the page none of the three lines about trips has a tick.
        var record = SelfCheckRecord()
        record.add(found, pass: .init(build: "1", photos: input.facts.count, seconds: 1, date: Fixture.date("2026-01-01 12:00")))
        let marks = SelfCheckSummary(record).marks
        #expect([.noTripIsLost, .noPhotoInTwoTrips, .detailsFit].allSatisfy { marks[$0] == .doesNotApply(.tripsOff) }, "\(marks)")
        #expect(marks[.sameNumberEverywhere] == .fine)
    }

    @Test func aYearIsNotTheLibrary() async throws {
        var input = try await Self.input()
        input.snapshot.scope = .year(2025)
        input.snapshot.proposals.removeAll { $0.kind == .trip }
        let found = try #require(SelfCheck.findings(in: input))
        #expect(found.skipped == [.tripWithoutAlbum: .partOfTheLibrary, .tripWithoutPlaceName: .partOfTheLibrary, .tripAlbumLacksPhotos: .partOfTheLibrary])
    }

    /// Only a year analysed and two photos ignored, one of another year: „Ignoriert“ holds both, the ring says one. That is the
    /// rule (`OrganizationStatusResolver.ringPart`) and no fault (found by `SelfCheckDecisionTests` on 22.12.2026).
    @Test func anIgnoredPhotoOfAnotherYearIsNoFault() async throws {
        var assets = Self.library()
        assets.append(AssetSnapshot(id: "earlier", creationDate: Fixture.date("2024-06-01 12:00"), location: Fixture.Places.munichHome))
        let analysis = try Analysis(assets, albums: [])
        _ = try await analysis.store.ignoreAssets(["earlier", assets[0].id])
        try await analysis.pipeline.setScope(.year(2025))
        try #require(try await analysis.pipeline.run().isComplete)
        let input = try #require(try await SelfCheckProbe.input(analysis.pipeline, settings: Analysis.settings, scope: .year(2025)))
        #expect(input.progress.ignored == 1 && input.facts.count == assets.count)
        #expect(try Self.found(input).isEmpty)
    }

    @Test func anEmptyLibraryBreaksNoRule() throws {
        let input = SelfCheckInput(DerivedLibrary(), snapshot: ProposalSnapshot(generatedAt: Date(), scope: .all, proposals: [], matches: [:]),
                                   settings: Analysis.settings)
        #expect(try Self.found(input).isEmpty)
    }

    @Test func aStopEndsThePassAtOnce() async throws {
        let input = try await Self.input()
        #expect(SelfCheck.findings(in: input, stoppingWhen: { true }) == nil)
    }

    /// Kept as the user chose it (`HeldSuggestions`): a suggestion that differs from today's trips on purpose is no fault.
    @Test func whatTheUserKeptIsNoFault() async throws {
        var input = try await Self.input()
        try Self.shareAPhoto(&input)
        #expect(try Self.found(input) == [.photosInTwoTrips: 2])
        input.kept = [try Self.trip(input, 1).id]
        #expect(try Self.found(input).isEmpty)
    }

    /// Photos the user ignored or excluded do not count for the size of a trip.
    @Test func ignoredPhotosMakeNoTrip() async throws {
        var input = try await Self.input()
        try Self.dropTrip(&input)
        #expect(try Self.found(input) == [.tripWithoutAlbum: 1])
        let trip = try #require(input.trips.first { $0.albumAssetIDs.count == 10 })
        for (n, id) in trip.geotaggedAssetIDs.prefix(6).enumerated() {
            input.overrides.insert(UserOverride(id: AlbumistID("o\(n)"), scope: .asset(id), decision: .ignoreAsset, createdAt: Date()))
        }
        #expect(try Self.found(input).isEmpty)
    }
}
