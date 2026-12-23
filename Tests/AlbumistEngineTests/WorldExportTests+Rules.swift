import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The sharp rules of `LibraryRuleTests` on libraries written outside the app (`ALBUMIST_WORLDS_RULES=1`), first of all on
/// the real photo timelines of A140 (Fuchs 21.12.2026, E30-101: „strengere Regeln auf echten Verläufen“). Only the rules
/// that need no truth: F1, F7 and F12 on the suggestions, again after the night's refinement (F1n …); F2 and F13 for the
/// trip detection; F5 a second analysis at the end. F12 leaves out the visits of a town, which nobody planned here, and F13 b
/// everything that needs to know when the user was at home. The texts may name places: like the rest of the file they stay
/// with the harness, which passes on counts only.
extension WorldExportTests {
    static let rules = environment["ALBUMIST_WORLDS_RULES"] == "1"

    /// The rules looked at and what broke the red ones.
    struct RuleReport {
        var checked: [String] = []
        var broken: [String: String] = [:]
        var selfCheck = SelfCheckReport()

        mutating func note(_ rule: String, _ text: String?) {
            checked.append(rule)
            broken[rule] = text
        }

        var json: [String: Any] { ["checked": checked, "broken": broken].merging(selfCheck.json) { rule, _ in rule } }
    }

    /// The library as the rules read it. Every photo may be on a trip: F2 lets a pair at the limit of Fuchs' day count pass.
    static func ruleLibrary(_ assets: [AssetSnapshot]) -> LibraryRuleTests.Library {
        let dates = assets.compactMap(\.creationDate), place = assets.lazy.compactMap(\.usableLocation).first
        let all = place.map { place in
            RandomLibraryTests.PlannedTrip(start: dates.min() ?? .distantPast, days: 1, destination: place, photos: assets.map(\.id))
        }
        return .init(assets: assets, trips: all.map { [$0] } ?? [], albums: [], description: "\(assets.count) photos")
    }

    /// The rules on what the last run left.
    static func noteSuggestions(_ analysis: LibraryRuleTests.Analysis, _ library: LibraryRuleTests.Library, night: Bool,
                                in report: inout RuleReport) async throws {
        var plain = library
        plain.trips = []
        guard let result = try await LibraryRuleTests.Result.left(by: analysis, in: plain) else {
            return report.note(night ? "F0n" : "F0", "no suggestions")
        }
        let checks: [(String, (LibraryRuleTests.Result) -> String?)] = [
            ("F1", LibraryRuleTests.everyTripHasAnAlbum), ("F7", LibraryRuleTests.standInsHoldTheirPhotos),
            ("F12", LibraryRuleTests.namesAndDatesFit),
        ]
        for (name, check) in checks { report.note(night ? name + "n" : name, check(result)) }
        report.note(night ? "A157n" : "A157", try await SelfCheckProbe.faults(analysis.pipeline, settings: LibraryRuleTests.Analysis.settings))
    }

    /// F5 comes last, so that its second analysis changes nothing the others look at, and only once every place is known:
    /// with places open the second analysis asks for more and may well name a trip better.
    static func noteSecondRun(_ analysis: LibraryRuleTests.Analysis, _ library: LibraryRuleTests.Library, pending: Int,
                              in report: inout RuleReport) async throws {
        guard pending == 0, let result = try await LibraryRuleTests.Result.left(by: analysis, in: library) else { return }
        report.note("F5", try await LibraryRuleTests.secondRunInFull(result))
    }

    static func noteDetection(_ library: LibraryRuleTests.Library, seed: Int, in report: inout RuleReport) throws {
        report.note("F2", try LibraryRuleTests.hoursLater(library, seed: seed))
        report.note("F13a", try LibraryRuleTests.turnedWorld(library, seed: seed))
        report.note("F13c", try LibraryRuleTests.anyOrder(library, seed: seed))
        report.note("F13d", try LibraryRuleTests.everyPhotoTwice(library))
    }

    // MARK: Tests

    /// The rules in the file: all of them looked at, before and after the night, and none broken by a small library.
    @Test func theRulesReachTheFile() async throws {
        let library = try Self.library(named: true)
        let observed = try await Self.observe(library, home: nil, night: true, rules: true)
        let report = try #require(observed.rules)
        #expect(report.checked == ["F1", "F7", "F12", "A157", "F2", "F13a", "F13c", "F13d", "F1n", "F7n", "F12n", "A157n", "F5"])
        #expect(report.broken.isEmpty, "\(report.broken)")
        let row = Row(case: "c", fixture: "f", fixtureSha256: String(repeating: "b", count: 64), confirmedHome: nil)
        let object = try JSONSerialization.jsonObject(with: try observed.json(row: row, commit: String(repeating: "a", count: 40)))
        let written = try #require((object as? [String: Any])?["rules"] as? [String: Any])
        #expect(written["checked"] as? [String] == report.checked && (written["broken"] as? [String: String])?.isEmpty == true)
    }

    /// A broken rule reaches the report by its name, a kept one only as looked at.
    @Test func aBrokenRuleIsNamed() {
        var report = RuleReport()
        report.note("F1", "the shortTrip from 2024-06-04 with 10 photos has no album; 0 of them are in an album that stands for it")
        report.note("F7", nil)
        #expect(report.checked == ["F1", "F7"] && Array(report.broken.keys) == ["F1"])
    }
}
