import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// A157: the self-check raises no false alarm whatever the user decided between two analyses. `SelfCheckCampaignTests` runs a
/// library as it is; here the user ignores photos, turns suggestions down, creates and renames albums, says where home is,
/// joins and parts trips, deletes photos and changes the settings, one to three of them at random before each of three
/// analyses. An analysis with nothing changed follows each (S6), and the night's pass at the end.
///
/// The second check of 22.12.2026 found two false alarms this way, which no library without decisions can show: an ignored
/// photo of a weekend that a town's album stands for (S1c), and a suggestion chosen before home changed (S3b).
///
/// The seeds are those of `SelfCheckCampaignTests`.
@Suite("Self-check after decisions (A157)", .linuxOnEveryPush)
struct SelfCheckDecisionTests {
    typealias Analysis = LibraryPropertyTests.Analysis
    typealias Seeded = RandomLibraryTests.Seeded

    @Test(arguments: SelfCheckCampaignTests.seeds)
    func noFalseAlarmAfterDecisionsOnARandomLibrary(seed: Int) async throws {
        let library = RandomLibraryTests.library(seed: seed)
        let user = SelfCheckUser(try Analysis(library.assets, albums: library.albums), library.assets, albums: library.albums)
        Self.say("decisions random \(seed)", try await Self.faults(user, seed: seed))
    }

    @Test(arguments: SelfCheckCampaignTests.kinds)
    func noFalseAlarmAfterDecisionsOnAnyKindOfLibrary(_ test: LibraryKindTests.Case) async throws {
        let scene = LibraryKindTests.scene(test.kind, seed: test.seed)
        let analysis = try LibraryKindTests.analysis(scene.library)
        if let home = LibraryKindTests.answer(scene.library, in: scene) { try await analysis.pipeline.setHomeSettings(home) }
        let user = SelfCheckUser(analysis, scene.library.assets, albums: scene.library.albums)
        Self.say("decisions \(test.testDescription)", try await Self.faults(user, seed: test.seed))
    }

    /// What was broken, in codes and fixed words only, and when; `when` names the decisions and may hold a title.
    struct Fault: CustomStringConvertible {
        let what: String
        var when = ""
        var description: String { when.isEmpty ? what : "\(what), \(when)" }
    }

    static func say(_ name: String, _ faults: [Fault]) {
        let environment = SelfCheckCampaignTests.environment
        // One line for each library, for the campaign's count.
        if environment["ALBUMIST_SELFCHECK_SEEDS"] != nil || environment["ALBUMIST_SELFCHECK_KIND_SEEDS"] != nil {
            print("A157 \(name) faults=\(faults.isEmpty ? "none" : faults.map(\.description).joined(separator: "; "))")
        }
        #expect(faults.isEmpty, "\(name): \(faults)")
    }

    /// `ALBUMIST_SELFCHECK_ACTS=ignoreOne,home`: only these decisions, to find the one that matters.
    static let acts = SelfCheckCampaignTests.environment["ALBUMIST_SELFCHECK_ACTS"].map { only in
        only.split(separator: ",").compactMap { SelfCheckUser.Act(rawValue: String($0)) }
    } ?? SelfCheckUser.Act.allCases

    static func faults(_ start: SelfCheckUser, seed: Int) async throws -> [Fault] {
        var user = start, chance = Seeded(state: UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 ^ 0xA157), done: [String] = []
        var faults = try await Self.faults(user).map { Fault(what: $0, when: "at the start") }
        for _ in 1...3 {
            for _ in 0..<Int.random(in: 1...3, using: &chance) {
                guard let act = Seeded.one(of: acts, &chance), let did = try await user.decide(act, &chance) else { continue }
                done.append(did)
            }
            // Twice: the second time nothing has changed.
            for pass in ["analysed", "again"] {
                faults += try await Self.faults(user).map { Fault(what: $0, when: "\(pass) after \(done)") }
                done.append(pass)
            }
        }
        guard try await user.analysis.pipeline.run(mode: .refinement).isComplete,
              let night = await user.analysis.pipeline.selfCheck(atNight: seed, build: "1", stoppingWhen: { false }) else {
            return faults + [Fault(what: "the night did not finish", when: "after \(done)")]
        }
        return faults + broken(night, SelfCheckKind.night).map { Fault(what: $0, when: "at night after \(done)") }
    }

    /// An analysis and the pass after it, as the app makes them: what is broken.
    static func faults(_ user: SelfCheckUser) async throws -> [String] {
        let pipeline = user.analysis.pipeline, state = await pipeline.selfCheckUserState(), report = try await pipeline.run()
        guard report.isComplete else { return ["the analysis did not finish"] }
        guard let input = try await SelfCheckProbe.input(pipeline, settings: user.settings, managed: try await user.analysis.store.managedAlbums(),
                                                         scope: user.scope) else { return ["the self-check has no input"] }
        // What the user chose may hold no photo: then the pass has nothing to look at and leaves no record.
        if input.facts.isEmpty { return [] }
        guard let record = await pipeline.selfCheck(afterRunOn: input, startedWith: input.settings, userState: state,
                                                    offeredEarly: report.earlyProposals, build: "1") else {
            return ["the self-check did not finish"]
        }
        return broken(record, SelfCheck.afterRun)
    }

    private static func broken(_ record: SelfCheckRecord, _ kinds: [SelfCheckKind]) -> [String] {
        kinds.filter { !$0.isSuspicion }.compactMap { kind in
            guard record[kind].skipped == nil, let count = record[kind].count, count > 0 else { return nil }
            return "\(kind.rawValue) \(count)"
        }
    }
}
