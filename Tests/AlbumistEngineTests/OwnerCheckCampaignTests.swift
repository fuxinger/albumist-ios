import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistStore
import AlbumistTestSupport

/// A228: the big self-test of Fuchs' own builds raises no false alarm. It looks at the trips on all 15 changed copies at once, where
/// the night's pass of A157 takes three of them. The libraries are those of `SelfCheckCampaignTests`, once as they are and once after
/// random decisions of the user; the same environment takes more of them. `WorldExportTests+SelfCheck` does it on real timelines.
///
/// Each pass tries edits on a copy as well (`OwnerEdits`): one sequence of them, or as many as `ALBUMIST_OWNEREDITS_SEQUENCES` says.
@Suite("Big self-test campaign (A228)", .linuxOnEveryPush)
struct OwnerCheckCampaignTests {
    typealias Analysis = LibraryPropertyTests.Analysis

    /// The kinds on every push: where the home and the trips that hang on it change most.
    static let kinds = SelfCheckCampaignTests.kinds.filter { SelfCheckCampaignTests.kinds.count > 4 || $0.kind == .twoHomes }

    @Test(arguments: SelfCheckCampaignTests.seeds)
    func theBigTestIsQuietOnARandomLibrary(seed: Int) async throws {
        let library = RandomLibraryTests.library(seed: seed)
        let analysis = try Analysis(library.assets, albums: library.albums)
        Self.say("random \(seed)", try await Self.faults(SelfCheckUser(analysis, library.assets, albums: library.albums), seed: seed))
    }

    @Test(arguments: kinds)
    func theBigTestIsQuietOnAnyKindOfLibrary(_ test: LibraryKindTests.Case) async throws {
        let scene = LibraryKindTests.scene(test.kind, seed: test.seed)
        let analysis = try LibraryKindTests.analysis(scene.library)
        if let home = LibraryKindTests.answer(scene.library, in: scene) { try await analysis.pipeline.setHomeSettings(home) }
        Self.say(test.testDescription, try await Self.faults(SelfCheckUser(analysis, scene.library.assets, albums: scene.library.albums), seed: test.seed))
    }

    static let sequences = SelfCheckCampaignTests.environment["ALBUMIST_OWNEREDITS_SEQUENCES"].flatMap(Int.init) ?? 1

    static func say(_ name: String, _ faults: [String]) {
        if SelfCheckCampaignTests.environment["ALBUMIST_SELFCHECK_SEEDS"] != nil || SelfCheckCampaignTests.environment["ALBUMIST_SELFCHECK_KIND_SEEDS"] != nil {
            print("A228 \(name) faults=\(faults.isEmpty ? "none" : faults.joined(separator: "; "))")
        }
        #expect(faults.isEmpty, "\(name): \(faults)")
    }

    /// What the test says about a library as it is, and after the user's decisions and the analysis that follows them.
    static func faults(_ start: SelfCheckUser, seed: Int) async throws -> [String] {
        var faults: [String] = []
        try await passes(start, seed: seed) { name, checks in
            faults += (checks.map(alarms) ?? ["the analysis did not finish"]).map { "\(name): \($0)" }
        }
        return faults
    }

    /// The two passes on one library, each with its name; without checks when the analysis before it did not finish.
    static func passes(_ start: SelfCheckUser, seed: Int, each: (String, [OwnerReport.CheckResult]?) -> Void) async throws {
        var user = start, chance = RandomLibraryTests.Seeded(state: UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 ^ 0xA228)
        for name in ["owner", "owner after decisions"] {
            if name != "owner" {
                var done: [String] = []
                for _ in 0..<4 {
                    guard let act = RandomLibraryTests.Seeded.one(of: SelfCheckDecisionTests.acts, &chance) else { continue }
                    if let did = try await user.decide(act, &chance) { done.append(did) }
                }
                // Names titles: only for made-up libraries, never on real timelines (`WorldExportTests`).
                if SelfCheckCampaignTests.environment["ALBUMIST_SELFCHECK_SEEDS"] != nil { print("A228 decisions \(seed): \(done)") }
            }
            let finished = try await user.analysis.pipeline.run().isComplete
            let checks = finished ? try await pass(on: user, seed: seed) : nil
            // Only a user who has chosen a year or an album hears that a check does not fit a part of the library.
            let onlyAPart = checks?.contains { $0.why == SelfCheckKind.Skip.partOfTheLibrary.rawValue } ?? false
            #expect(user.scope != .all || !onlyAPart, "\(name), seed \(seed): the whole library is analysed")
            each(name, checks)
            if sequences > 1, let edits = checks?.first(where: { $0.code.hasPrefix("E1") }) {
                print("A228 edits, \(name) \(seed): \(edits.tried ?? edits.why ?? "none")")
            }
        }
    }

    /// One pass as the app makes it.
    static func pass(on user: SelfCheckUser, seed: Int) async throws -> [OwnerReport.CheckResult] {
        let app = OwnerReport.App(version: "1", commit: "", device: "", system: "", language: "")
        var surroundings = OwnerCheckWork.Surroundings(app: app, settings: user.settings, managed: try await user.analysis.store.managedAlbums(),
                                                       scope: user.scope, map: NeverDoneTests.map)
        let clock = user.analysis.clock
        surroundings.edits = .init(firstSeed: seed &* 1_000, seconds: .infinity, most: sequences,
                                   folder: FileManager.default.temporaryDirectory.appendingPathComponent("owner-campaign-\(UUID().uuidString)"),
                                   calendar: Fixture.calendar, now: { clock.now.withLock { $0 } })
        do {
            return try await OwnerCheckWork(pipeline: user.analysis.pipeline, store: user.analysis.store).run(surroundings).checks
        } catch is OwnerCheckWork.NothingToCheck {
            return []
        }
    }

    /// The checks by the first word of their code, „N1“ for every change of the hours: the faults and hints together, and why one was
    /// not looked at. A hint of the test's own has an „h“ behind it, „Q1h“, and so has a missing country whose reason is known.
    static func byKind(_ checks: [OwnerReport.CheckResult]) -> (counts: [String: Int], skipped: [String: String]) {
        var counts: [String: Int] = [:], skipped: [String: String] = [:]
        for check in checks {
            var kind = String(check.code.prefix { $0 != " " })
            if check.code == OwnerCountries.missing, let all = check.count {
                let odd = unexplained(check).count
                counts["\(kind)h", default: 0] += all - odd
                counts[kind, default: 0] += odd
                continue
            }
            if !check.isFault, kind.hasPrefix("L") || kind.hasPrefix("Q") { kind += "h" }
            if let count = check.count { counts[kind, default: 0] += count }
            // A reason that is none of the library's goes first.
            if let why = check.why, skipped[kind].map({ $0 == SelfCheckKind.Skip.notWithThisLibrary.rawValue }) ?? true { skipped[kind] = why }
        }
        return (counts, skipped)
    }

    /// The faults by their whole code: how many, what was tried, and the lines the report has about them. Numbers and fixed words only.
    static func faultsByCode(_ checks: [OwnerReport.CheckResult]) -> [String: [String]] {
        let faults = checks.filter { $0.isFault && $0.count ?? 0 > 0 && ($0.code != OwnerCountries.missing || !unexplained($0).isEmpty) }
        return Dictionary(faults.map { check in
            (check.code, [[check.count.map(String.init), check.tried].compactMap { $0 }.joined(separator: ", ")] + (check.how ?? []))
        }) { $0 + $1 }
    }

    private static func unexplained(_ missing: OwnerReport.CheckResult) -> [String] {
        missing.how?.filter { $0.contains(": \(OwnerCountries.Why.unexplained.rawValue),") } ?? []
    }

    /// The faults, and the first line (`detectedNow`) with them: right after an analysis both find the same trips.
    static func alarms(_ checks: [OwnerReport.CheckResult]) -> [String] {
        checks.compactMap { check in
            guard check.isFault || check.code == OwnerChecks.detectedNow else { return nil }
            // Countries with too few photos for a trip are not asked about yet (Z629, E30-173): of a missing country only one that nobody
            // can explain is an alarm.
            if check.code == OwnerCountries.missing {
                let odd = unexplained(check)
                return odd.isEmpty ? nil : "\(check.code): \(odd)"
            }
            if let count = check.count { return count > 0 ? ["\(check.code): \(count)", check.how?.first].compactMap { $0 }.joined(separator: " ") : nil }
            let allowed = [SelfCheckKind.Skip.notWithThisLibrary, .tripsOff, .partOfTheLibrary].map(\.rawValue)
            return check.why.map(allowed.contains) == true ? nil : "\(check.code): not checked, \(check.why ?? "no reason")"
        }
    }
}
