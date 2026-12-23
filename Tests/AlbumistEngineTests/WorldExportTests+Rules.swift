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

    /// The rules looked at, what broke the red ones, and those that say nothing because the home moved.
    struct RuleReport {
        var checked: [String] = []
        var broken: [String: String] = [:]
        var homeMoved: [String] = []
        var selfCheck = SelfCheckReport()

        /// Where the variant of a rule moved the home, the rule was not looked at (`LibraryRuleTests.homeMoved`): the harness
        /// counts it as not measured, and `home_moved` says why.
        mutating func note(_ rule: String, _ text: String?) {
            guard text != LibraryRuleTests.homeMoved else { return homeMoved.append(rule) }
            checked.append(rule)
            broken[rule] = text
        }

        var json: [String: Any] {
            ["checked": checked, "broken": broken, "home_moved": homeMoved].merging(selfCheck.json) { rule, _ in rule }
        }
    }

    /// The library as the rules read it. Every photo may be on a trip: F2 lets a pair at the limit of Fuchs' day count pass.
    /// `world`: its places name their countries; one without a name is in none, as for the geocoder (`WorldGeocoder`).
    static func ruleLibrary(_ assets: [AssetSnapshot], in world: Library? = nil) -> LibraryRuleTests.Library {
        let dates = assets.compactMap(\.creationDate), place = assets.lazy.compactMap(\.usableLocation).first
        let all = place.map { place in
            RandomLibraryTests.PlannedTrip(start: dates.min() ?? .distantPast, days: 1, destination: place, photos: assets.map(\.id))
        }
        let withoutCountry = world?.assets.filter { $0.location != nil && $0.location?.country == nil }.map { AssetID($0.id) } ?? []
        return .init(assets: assets, trips: all.map { [$0] } ?? [], albums: [], description: "\(assets.count) photos",
                     withoutCountry: Set(withoutCountry))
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
        report.note("F2", try LibraryRuleTests.hoursLater(library, seed: seed, real: true))
        report.note("F13a", try LibraryRuleTests.turnedWorld(library, seed: seed))
        report.note("F13c", try LibraryRuleTests.anyOrder(library, seed: seed))
        report.note("F13d", try LibraryRuleTests.everyPhotoTwice(library, real: true))
    }

    // MARK: Tests

    /// Two photo days in a town, three weeks apart, a weekend 26 km east of it, and six weeks after the first photo a day
    /// 600 km away that ends in the town at half past eleven at night. That day belongs to the place far away, and two days
    /// make no home; an hour later the late photo has a day of its own, the third in the town: it is home, and the weekend
    /// next to it is no trip any more.
    static func homeOnTheEdge() -> [AssetSnapshot] {
        let start = Fixture.calendar.date(from: DateComponents(year: 2025, month: 3, day: 3))!
        let town = GeoCoordinate(latitude: 48.0, longitude: 11.0), near = GeoCoordinate(latitude: 48.0, longitude: 11.35)
        let away = GeoCoordinate(latitude: 51.0, longitude: 4.0)
        func photos(_ count: Int = 1, day: Int, from hour: Double, at place: GeoCoordinate) -> [(time: Double, place: GeoCoordinate)] {
            (0..<count).map { (Double(day) * 86_400 + (hour + Double($0)) * 3_600, place) }
        }
        let rows = photos(day: 0, from: 9, at: town) + photos(day: 20, from: 9, at: town) + photos(8, day: 30, from: 9, at: near)
            + photos(8, day: 31, from: 9, at: near) + photos(3, day: 40, from: 9, at: away) + photos(day: 40, from: 23.5, at: town)
        return rows.enumerated().map { index, row in
            AssetSnapshot(id: AssetID("edge-\(index)"), kind: .image, subtypes: [],
                          creationDate: start.addingTimeInterval(row.time), location: row.place,
                          pixelWidth: 4_032, pixelHeight: 3_024, originalFilename: nil)
        }.sorted { $0.creationDate! < $1.creationDate! }
    }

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

    /// Two days at sea, 200 km from any coast, have no country, before the night and after it: the trip is in „Reisen“ itself
    /// and breaks no rule (first run of the rules on real timelines, app-5a, 22.12.2026).
    @Test func aTripAtSeaHasNoCountryToBeIn() async throws {
        var library = try Self.library()
        for index in library.assets.indices where library.assets[index].location?.lat == 41 {
            library.assets[index].location?.lat = 34.5
            library.assets[index].location?.lon = 18
        }
        let observed = try await Self.observe(library, home: nil, night: true, rules: true)
        #expect(observed.proposals.filter { $0.kind == .trip }.map(\.folderPath) == [["Reisen"]])
        let report = try #require(observed.rules)
        #expect(report.checked.contains("F12") && report.broken.isEmpty, "\(report.broken)")

        // Only because the world itself has no country there: the same trip where it names one is in the wrong folder (M5 of
        // the second check of package 4: the rule asked the analysis, so a country the app lost was none to miss).
        let assets = try Self.assets(library), trip = try #require(observed.proposals.first { $0.kind == .trip })
        let atSea = Self.ruleLibrary(assets, in: library).withoutCountry
        #expect(trip.assetIDs.isSubset(of: atSea))
        #expect(Self.ruleLibrary(assets, in: try Self.library(named: true)).withoutCountry.isEmpty)
        let dates = Dictionary(assets.compactMap { asset in asset.creationDate.map { (asset.id, $0) } }) { first, _ in first }
        #expect(LibraryRuleTests.tripFits(trip, dates: dates, inACountry: Set(assets.map(\.id)).subtracting(atSea)) == nil)
        #expect(LibraryRuleTests.tripFits(trip, dates: dates, inACountry: trip.assetIDs) == "in the folder [\"Reisen\"], not „Reisen › country“")
    }

    /// A broken rule reaches the report by its name, a kept one only as looked at.
    @Test func aBrokenRuleIsNamed() {
        var report = RuleReport()
        report.note("F1", "the shortTrip from 2024-06-04 with 10 photos has no album; 0 of them are in an album that stands for it")
        report.note("F7", nil)
        #expect(report.checked == ["F1", "F7"] && Array(report.broken.keys) == ["F1"])
        report.note("F2", LibraryRuleTests.homeMoved)
        #expect(report.checked == ["F1", "F7"] && Array(report.broken.keys) == ["F1"] && report.homeMoved == ["F2"])
        #expect(report.json["home_moved"] as? [String] == ["F2"])
    }

    /// Where an hour more gives the library a home it did not have, the trips differ and F2 says nothing about them
    /// (`homeOnTheEdge`); the made-up libraries know no such word.
    @Test func aHomeThatMovesWithMidnightIsNoWordAboutTheTrips() throws {
        let library = Self.ruleLibrary(Self.homeOnTheEdge())
        #expect(try LibraryRuleTests.hoursLater(library, seed: 1, real: true) == LibraryRuleTests.homeMoved)
        #expect(try LibraryRuleTests.hoursLater(library, seed: 1)?.hasPrefix("1 hours later: ") == true)
    }
}
