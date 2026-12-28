import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistStore
import AlbumistTestSupport

/// The self-check of the app (A157) on libraries written outside the app, above all on the real photo timelines of A140: what
/// each of its passes counts there, and what it says after random decisions of the user (`SelfCheckDecisionTests`). Numbers,
/// codes and fixed words only, never a title, a place or a day.
///
/// `ALBUMIST_WORLDS_OWNER=1`: the big self-test of Fuchs' own builds (A228) as well, as the passes „owner“ and „owner after
/// decisions“. It takes far longer than the others, so only an order that asks for it has it.
///
/// `ALBUMIST_WORLDS_SELF_CHECK_EVERY=10`: the self-check on every tenth case only, by the number in its name. It takes more
/// time than everything else on a case together (28.12.2026: 1,401 instead of 640 s on the same 500 timelines); the rules
/// still look at every case.
extension WorldExportTests {
    static let owner = environment["ALBUMIST_WORLDS_OWNER"] == "1"
    static let selfCheckEvery = max(1, Int(environment["ALBUMIST_WORLDS_SELF_CHECK_EVERY"] ?? "") ?? 1)

    static func isSelfChecked(_ seed: Int, every: Int = selfCheckEvery) -> Bool { seed % every == 0 }

    struct SelfCheckReport {
        /// By pass (`SelfCheckCampaignTests.passes`), then by the code of the kind.
        var counts: [String: [String: Int]] = [:]
        var skipped: [String: [String: String]] = [:]
        /// What the big self-test says about its faults, by pass and code: numbers and fixed words (`OwnerReport.CheckResult.how`).
        var how: [String: [String: [String]]] = [:]
        /// The rules broken after decisions, like „N1 2“; the seed of the case brings them back.
        var afterDecisions: [String] = []
        /// An analysis or a pass that did not come to its end.
        var unfinished: [String] = []

        var json: [String: Any] {
            ["self_check": counts, "self_check_skipped": skipped, "self_check_how": how, "self_check_after_decisions": afterDecisions,
             "self_check_unfinished": unfinished]
        }
    }

    /// On an analysis of its own, so that its runs change nothing the rules look at.
    static func selfCheck(_ library: Library, assets: [AssetSnapshot], home: HomeSettings?, clock: Date, seed: Int,
                          owner: Bool = owner) async throws -> SelfCheckReport {
        let first = try await ownAnalysis(library, assets: assets, home: home, clock: clock)
        let (passes, unfinished) = try await SelfCheckCampaignTests.passes(on: first, night: seed)
        var report = SelfCheckReport()
        if let unfinished { report.unfinished.append(unfinished) }
        for pass in passes {
            guard let record = pass.record else { report.unfinished.append("\(pass.name): not stored"); continue }
            let entries = pass.kinds.map { ($0.rawValue, record[$0]) }
            report.counts[pass.name] = Dictionary(entries.compactMap { code, entry in
                entry.skipped == nil ? entry.count.map { (code, $0) } : nil
            }) { count, _ in count }
            report.skipped[pass.name] = Dictionary(entries.compactMap { code, entry in entry.skipped.map { (code, $0.rawValue) } }) { why, _ in why }
        }
        if owner {
            let third = try await ownAnalysis(library, assets: assets, home: home, clock: clock)
            try await noteOwnerCheck(SelfCheckUser(third, assets, albums: try albums(library)), seed: seed, in: &report)
        }
        let second = try await ownAnalysis(library, assets: assets, home: home, clock: clock)
        let user = SelfCheckUser(second, assets, albums: try albums(library))
        report.afterDecisions = try await SelfCheckDecisionTests.faults(user, seed: seed).map(\.what)
        return report
    }

    private static func noteOwnerCheck(_ start: SelfCheckUser, seed: Int, in report: inout SelfCheckReport) async throws {
        try await OwnerCheckCampaignTests.passes(start, seed: seed) { name, checks in
            guard let checks else { report.unfinished.append("\(name): did not finish"); return }
            (report.counts[name], report.skipped[name]) = OwnerCheckCampaignTests.byKind(checks)
            report.how[name] = OwnerCheckCampaignTests.faultsByCode(checks)
        }
    }

    private static func ownAnalysis(_ library: Library, assets: [AssetSnapshot], home: HomeSettings?, clock: Date) async throws
        -> LibraryPropertyTests.Analysis {
        let analysis = LibraryPropertyTests.Analysis(
            reader: InMemoryLibraryReader(assets: assets, inventory: CollectionInventory(try albums(library))), store: try AlbumistStore(url: nil),
            conditions: FakeConditions(pauseAfterChecks: nil), time: ManualTime(), clock: .init(clock), calendar: Fixture.calendar,
            geocoder: try WorldGeocoder(library))
        for override in overrides(library) { try await analysis.store.addOverride(override) }
        if let home { try await analysis.pipeline.setHomeSettings(home) }
        if let answers = answers(library, clock) { try await analysis.pipeline.setRecurringPlaceAnswers(answers) }
        return analysis
    }

    // MARK: Tests

    /// Every pass and every kind reach the file, as a number or with the reason it was not looked at, and a small library breaks none.
    @Test func theSelfCheckReachesTheFile() async throws {
        let library = try Self.library(named: true)
        let observed = try await Self.observe(library, home: nil, night: true, rules: true)
        let row = Row(case: "c", fixture: "f", fixtureSha256: String(repeating: "b", count: 64), confirmedHome: nil)
        let object = try JSONSerialization.jsonObject(with: try observed.json(row: row, commit: String(repeating: "a", count: 40)))
        let rules = try #require((object as? [String: Any])?["rules"] as? [String: Any])
        let counts = try #require(rules["self_check"] as? [String: [String: Int]])
        let skipped = try #require(rules["self_check_skipped"] as? [String: [String: String]])
        #expect(Set(counts.keys) == ["run 1", "run 2", "run 3", "night", "the night's pass", "run 4"] && Set(skipped.keys) == Set(counts.keys))
        for (pass, found) in counts {
            let kinds = pass == "the night's pass" ? SelfCheckKind.night : SelfCheck.afterRun
            #expect(Set(found.keys).union(skipped[pass]?.keys ?? [:].keys) == Set(kinds.map(\.rawValue)), "\(pass)")
            #expect(found.filter { $0.key.hasPrefix("S") || $0.key.hasPrefix("N") }.allSatisfy { $0.value == 0 }, "\(pass): \(found)")
        }
        #expect(counts["run 3"]?["S6"] == 0 && counts["the night's pass"]?["N1"] == 0)
        #expect((rules["self_check_after_decisions"] as? [String])?.isEmpty == true && (rules["self_check_unfinished"] as? [String])?.isEmpty == true)
    }

    /// An order may ask for the self-check on every tenth case only; without a word it is on every one.
    @Test func theSelfCheckMayLookAtEveryTenthCase() async throws {
        #expect((1...30).filter { Self.isSelfChecked($0, every: 10) } == [10, 20, 30])
        #expect((1...30).allSatisfy { Self.isSelfChecked($0, every: 1) })
        let observed = try await Self.observe(try Self.library(named: true), home: nil, night: true, rules: true, selfChecked: false)
        let report = try #require(observed.rules)
        #expect(report.selfCheck.counts.isEmpty && report.checked.contains("F1n") && report.checked.contains("A157n"))
    }

    /// The big self-test reaches the file only where the order asks for it, by kind, and a small library breaks none of it.
    @Test func theBigSelfTestReachesTheFile() async throws {
        let library = try Self.library(named: true), assets = try Self.assets(library)
        let without = try await Self.selfCheck(library, assets: assets, home: nil, clock: Self.defaultClock, seed: 1, owner: false)
        #expect(!without.counts.keys.contains { $0.hasPrefix("owner") })
        let report = try await Self.selfCheck(library, assets: assets, home: nil, clock: Self.defaultClock, seed: 1, owner: true)
        for pass in ["owner", "owner after decisions"] {
            let counts = try #require(report.counts[pass]), skipped = try #require(report.skipped[pass])
            let kinds = ["S1a", "D1", "N1", "N2a", "E1", "E5", "L1", "L2h", "L3h", "Q1", "Q1h", "T1"]
            #expect(Set(counts.keys).union(skipped.keys).isSuperset(of: kinds), "\(pass): \(counts) \(skipped)")
            #expect(counts.filter { !$0.key.hasPrefix("V") && !$0.key.hasSuffix("h") }.allSatisfy { $0.value == 0 }, "\(pass): \(counts)")
        }
        #expect(report.counts["owner"]?["N1"] == 0 && report.unfinished.isEmpty)
        #expect(report.how == ["owner": [:], "owner after decisions": [:]], "\(report.how)")
    }

    /// A fault reaches the file with its whole code and what the test says about it; a hint and a sound check do not.
    @Test func aFaultOfTheBigSelfTestSaysWhatItIs() {
        func result(_ code: String, isFault: Bool = true, _ count: Int?, how: [String]? = nil) -> OwnerReport.CheckResult {
            .init(code: code, isFault: isFault, count: count, why: count == nil ? "stopped" : nil, suggestions: [], seconds: nil, how: how, tried: "3 trips")
        }
        let checks = [result("T1 the photos of a trip, map", 2, how: ["3: 2 back, 0 missing", "4: 1 back, 0 missing"]), result("N1 5 h later", 1),
                      result("Q2 the search for a town finds others", isFault: false, 4, how: ["4 too many, of 9"]), result("E1 taken out stays out", 0),
                      result("N2 mirrored", nil)]
        #expect(OwnerCheckCampaignTests.faultsByCode(checks) == [
            "T1 the photos of a trip, map": ["2, 3 trips", "3: 2 back, 0 missing", "4: 1 back, 0 missing"], "N1 5 h later": ["1, 3 trips"]
        ])
    }

    /// Whatever breaks after decisions reaches the file as its code and number, without the decisions, which name titles.
    @Test func aFaultAfterDecisionsKeepsItsTitlesToItself() {
        let fault = SelfCheckDecisionTests.Fault(what: "N1 2", when: "at night after [\"reject trip Lisboa\"]")
        var report = SelfCheckReport()
        report.afterDecisions = [fault.what]
        #expect(report.json["self_check_after_decisions"] as? [String] == ["N1 2"])
        #expect(fault.description == "N1 2, at night after [\"reject trip Lisboa\"]")
    }
}
