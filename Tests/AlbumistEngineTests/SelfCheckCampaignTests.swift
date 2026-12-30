import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistTestSupport

/// A157: the self-check raises no false alarm. Random libraries and the twelve kinds of E30-101 through the use the app
/// makes of them: an analysis with the pass after it, two more that must suggest the same (S6), the night's refinement and
/// the night's pass, and one more analysis. No rule may be broken on any of them; every number would send a tester looking for a fault there is
/// not. How often the suspicious cases (V) come is printed, not judged.
///
/// One random library and four of the kinds on every push, all twelve kinds at night (the rules S1 to S5 run on each kind in
/// `LibraryRuleTests` and `LibraryKindTests` anyway); a campaign takes more: `ALBUMIST_SELFCHECK_SEEDS=5000
/// ALBUMIST_SELFCHECK_FIRST_SEED=1`, by kind `ALBUMIST_SELFCHECK_KIND_SEEDS=100`.
@Suite("Self-check campaign (A157)", .linuxOnEveryPush)
struct SelfCheckCampaignTests {
    typealias Analysis = LibraryPropertyTests.Analysis

    static let environment = ProcessInfo.processInfo.environment
    static let first = environment["ALBUMIST_SELFCHECK_FIRST_SEED"].flatMap(Int.init) ?? 1
    static let seeds = Array(first..<(first + (environment["ALBUMIST_SELFCHECK_SEEDS"].flatMap(Int.init) ?? 1)))
    /// Where home, the trips and the albums that stand for them change most: visits, a second home, a move, trips in a row.
    static let onEveryPush: [LibraryKindTests.Kind] = [.weekends, .twoHomes, .move, .backToBack]
    static let kinds: [LibraryKindTests.Case] = {
        let count = environment["ALBUMIST_SELFCHECK_KIND_SEEDS"].flatMap(Int.init), nightly = environment["ALBUMIST_STRESS_SEEDS"] != nil
        return (count != nil || nightly ? LibraryKindTests.Kind.allCases : onEveryPush).flatMap { kind in
            (first..<(first + (count ?? 1))).map { .init(kind: kind, seed: $0) }
        }
    }()

    /// One pass of the self-check: what it looked at, and which kinds it may leave out this time.
    struct Pass {
        let name: String
        let record: SelfCheckRecord?
        var kinds = SelfCheck.afterRun
        var mayBeSkipped: Set<SelfCheckKind> = []
    }

    /// The numbers above 0 of all passes on one library, each named by its pass.
    static func alarms(_ analysis: Analysis, night: Int) async throws -> (faults: [String], suspicions: [SelfCheckKind: Int]) {
        let (passes, unfinished) = try await passes(on: analysis, night: night)
        var faults: [String] = [], suspicions: [SelfCheckKind: Int] = [:]
        for pass in passes {
            guard let record = pass.record else { faults.append("\(pass.name): not stored"); continue }
            for kind in pass.kinds {
                let entry = record[kind], count = entry.count ?? 0
                if let why = entry.skipped, !pass.mayBeSkipped.contains(kind), why != .notWithThisLibrary {
                    faults.append("\(pass.name): \(kind.rawValue) not checked, \(why.rawValue)")
                }
                if kind.isSuspicion {
                    suspicions[kind] = max(suspicions[kind] ?? 0, count)
                } else if count > 0 {
                    faults.append("\(pass.name): \(kind.rawValue) \(count)")
                }
            }
        }
        return (faults + (unfinished.map { [$0] } ?? []), suspicions)
    }

    /// The app's use of the self-check on one library, pass by pass; `unfinished` names an analysis that did not come to its end.
    static func passes(on analysis: Analysis, night: Int) async throws -> (passes: [Pass], unfinished: String?) {
        var passes: [Pass] = []
        // Whether the run before left something to compare with: not when it offered trips and places before its end, as the
        // first one does. The night asks for the places the runs before had no requests left for, so the run after it may differ.
        var comparable = false
        for (name, mode) in [("run 1", AnalysisPipeline.Mode.incremental), ("run 2", .incremental), ("run 3", .incremental), ("night", .refinement),
                             ("run 4", .incremental)] {
            let state = await analysis.pipeline.selfCheckUserState()
            let report = try await analysis.pipeline.run(mode: mode)
            guard report.isComplete else { return (passes, "\(name): did not finish") }
            guard let input = try await SelfCheckProbe.input(analysis.pipeline, settings: Analysis.settings) else {
                return (passes, "\(name): no suggestions")
            }
            let record = await analysis.pipeline.selfCheck(afterRunOn: input, startedWith: input.settings, userState: state,
                                                             offeredEarly: report.earlyProposals, build: "1")
            passes.append(Pass(name: name, record: record, mayBeSkipped: comparable && mode == .incremental ? [] : [.secondRunDiffers]))
            comparable = !report.earlyProposals && report.placesPendingOnline == 0 && mode == .incremental
            if mode == .refinement {
                let record = await analysis.pipeline.selfCheck(atNight: night, build: "1", stoppingWhen: { false })
                passes.append(Pass(name: "the night's pass", record: record, kinds: SelfCheckKind.night))
            }
        }
        return (passes, nil)
    }

    static func say(_ name: String, _ found: (faults: [String], suspicions: [SelfCheckKind: Int])) {
        let suspicious = found.suspicions.filter { $0.value > 0 }.map { "\($0.key.rawValue)=\($0.value)" }.sorted().joined(separator: " ")
        // One line for each library, for the campaign's count.
        if environment["ALBUMIST_SELFCHECK_SEEDS"] != nil || environment["ALBUMIST_SELFCHECK_KIND_SEEDS"] != nil {
            print("A157 \(name) faults=\(found.faults.isEmpty ? "none" : found.faults.joined(separator: "; ")) \(suspicious)")
        }
        #expect(found.faults.isEmpty, "\(name): \(found.faults)")
    }

    @Test(arguments: seeds)
    func noFalseAlarmOnARandomLibrary(seed: Int) async throws {
        let library = RandomLibraryTests.library(seed: seed)
        Self.say("random \(seed)", try await Self.alarms(Analysis(library.assets, albums: library.albums), night: seed))
    }

    @Test(arguments: kinds)
    func noFalseAlarmOnAnyKindOfLibrary(_ test: LibraryKindTests.Case) async throws {
        let scene = LibraryKindTests.scene(test.kind, seed: test.seed)
        let analysis = try LibraryKindTests.analysis(scene.library)
        if let home = LibraryKindTests.answer(scene.library, in: scene) { try await analysis.pipeline.setHomeSettings(home) }
        Self.say(test.testDescription, try await Self.alarms(analysis, night: test.seed))
    }

    /// Found by the campaign (22.12.2026): with midnight elsewhere the weekend in the second home is a trip and no longer
    /// home, or the other way round, but for the photo of its last morning, which was neither; in 102577 one with every photo
    /// twice. That is no fault either. In 102539, where nobody goes to and fro every week (`HomeRule`), midnight moves no home
    /// any more (A249).
    @Test(arguments: [102_505, 102_523, 102_539, 102_577])
    func aSecondHomeThatMovesIsNoFault(seed: Int) throws {
        let scene = LibraryKindTests.scene(.twoHomes, seed: seed)
        let detection = SelfCheckDetection(assets: scene.library.assets, calendar: Fixture.calendar,
                                           home: LibraryKindTests.answer(scene.library, in: scene) ?? .init())
        let baseline = try detection.baseline()
        var byHome = 0
        for change in SelfCheckDetection.changes(ofNight: seed) {
            let difference = try detection.difference(after: change, from: baseline, homeMayChange: true)
            #expect(difference.isEmpty, "\(change): \(difference)")
            byHome += difference.byHome
        }
        #expect((byHome > 0) == (seed != 102_539))
    }

    /// Found by the campaign as well, on the clock of the library's home as in the app. Home in the middle of Salzburg, 3 km from
    /// its airport: without the photos there Singapore was home (304009); since Z327 a place only visited is none. With every
    /// photo twice Auckland, home by its many photos a day, no longer was, and ten photos there joined the trip before (404004).
    @Test(arguments: [LibraryKindTests.Case(kind: .backToBack, seed: 304_009), .init(kind: .sparse, seed: 404_004)])
    func aHomeThatIsLostIsNoFault(_ test: LibraryKindTests.Case) throws {
        let scene = LibraryKindTests.scene(test.kind, seed: test.seed)
        var calendar = Calendar.albumistDefault
        calendar.timeZone = try #require(TimeZone(identifier: scene.home.zone))
        let detection = SelfCheckDetection(assets: scene.library.assets, calendar: calendar,
                                           home: LibraryKindTests.answer(scene.library, in: scene) ?? .init())
        let found = AnalysisPipeline.findings(of: detection, stored: try detection.baseline().trips, night: test.seed) { false }
        #expect(found.counts.filter { !$0.key.isSuspicion && $0.value > 0 }.isEmpty, "\(found)")
        #expect(found.skipped.isEmpty, "\(found)")
    }

    /// Found by the campaign of 22.12.2026: a photo at the airport of home, taken changing planes between two far places, hid the
    /// pair on the limit of days (`SelfCheckDetection.dayLimit`): Istanbul, Santiago's airport, Lima; Singapore, Nairobi's, Maastricht.
    @Test(arguments: [608_510, 606_506])
    func planesChangedAtHomeAreNoFault(_ seed: Int) throws {
        let scene = LibraryKindTests.scene(.backToBack, seed: seed)
        let detection = SelfCheckDetection(assets: scene.library.assets, calendar: Fixture.calendar,
                                           home: LibraryKindTests.answer(scene.library, in: scene) ?? .init())
        let found = AnalysisPipeline.findings(of: detection, stored: try detection.baseline().trips, night: seed) { false }
        #expect(found.counts.filter { !$0.key.isSuspicion && $0.value > 0 }.isEmpty && found.skipped.isEmpty, "\(found)")
    }

    /// The same campaign, after „Kein Zuhause“ in a library with two homes: at eleven hours later another of the two was the place
    /// lived at, and 36 trips were others. All of them are told by that since 23.12.2026 (`photosWithAnotherHome`).
    @Test(arguments: [608_013, 506_018])
    func someoneWithoutAHomeIsNoFault(_ seed: Int) throws {
        var home = HomeSettings()
        home.mode = .none
        let detection = SelfCheckDetection(assets: LibraryKindTests.scene(.twoHomes, seed: seed).library.assets, calendar: Fixture.calendar, home: home)
        let before = try detection.baseline(), hours = SelfCheckDetection.changes(ofNight: seed)[1]
        let told = try detection.difference(after: hours, from: before, homeMayChange: true)
        #expect(told.isEmpty && told.byHome > 0, "\(told.count) trips are others, \(told.byHome) by the home")
        #expect(try !detection.difference(after: hours, from: before).isEmpty, "the library no longer shows it")
        let found = AnalysisPipeline.findings(of: detection, stored: before.trips, night: seed) { false }
        #expect(found.counts.filter { !$0.key.isSuspicion && $0.value > 0 }.isEmpty, "\(found)")
        #expect(found.counts[.tripsChangeWithTheOrder] == 0 && found.skipped.values.allSatisfy { $0 == .notWithThisLibrary }, "\(found)")
        #expect(found.skipped[.tripsChangeWithMidnight] == nil, "\(found)")
    }
}
