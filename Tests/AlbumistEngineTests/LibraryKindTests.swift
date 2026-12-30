import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

extension Trait where Self == ConditionTrait {
    /// Suites that analyse many whole lives: on Linux on every push, on the Mac only with `ALBUMIST_MAC_LIVES=1`. They test
    /// the app's own rules, which do not know the system, and on the Mac they would add about two minutes to the nine of the
    /// core tests, next to the tests that measure time (22.12.2026: all of them green there in 134 s, run 50982666889).
    static var linuxOnEveryPush: Self {
        #if os(Linux)
        .enabled(if: true)
        #else
        .enabled(if: ProcessInfo.processInfo.environment["ALBUMIST_MAC_LIVES"] == "1", "Runs on Linux on every push")
        #endif
    }
}

/// Twelve kinds of libraries that `RandomLibraryTests` never builds, through the rules of `LibraryRuleTests` (Fuchs
/// 21.12.2026, E30-101: „Danach prüfen neue Arten von Mediatheken und strengere Regeln auf echten Verläufen“). Over a
/// million libraries of the old kind had found nothing new since 400,000 of them; 82 of new kinds found within minutes
/// that photos of repeated weekends were in no album (BEFUNDE Z330), because every trip there stays at one point.
///
/// On each library: every planned trip is found (K1), the rules F1, F3, F4, F7 and F12 after the first analysis and again
/// after the night's refinement with every town known (F1n …), F5 for a second analysis, F2 and F13 for the trip
/// detection, and the names (`LibraryKindTests+Names`). A red library is made smaller while the same rule stays red.
///
/// Every run checks one library per kind; campaigns check more (`ALBUMIST_KINDS=route,weekends`,
/// `ALBUMIST_KINDS_FIRST_SEED=1000 ALBUMIST_KINDS_SEEDS=200`). A suite of its own on purpose: the campaigns pick
/// `RandomLibraryTests`, `LibraryPropertyTests` and `LibraryRuleTests` by name and count their cases.
@Suite("Kinds of libraries (E30-101)", .linuxOnEveryPush)
struct LibraryKindTests {
    typealias Library = RandomLibraryTests.Library
    typealias Violation = LibraryRuleTests.Violation
    typealias Result = LibraryRuleTests.Result
    typealias Analysis = LibraryPropertyTests.Analysis

    static let environment = ProcessInfo.processInfo.environment
    static let kinds: [Kind] = environment["ALBUMIST_KINDS"].map { $0.split(separator: ",").compactMap { Kind(rawValue: String($0)) } }
        ?? Kind.allCases

    /// The libraries of this run, by kind and seed: one per kind on every push, as many as asked for in a campaign.
    static let cases: [Case] = {
        let first = environment["ALBUMIST_KINDS_FIRST_SEED"].flatMap(Int.init)
        let count = environment["ALBUMIST_KINDS_SEEDS"].flatMap(Int.init) ?? 1
        return kinds.flatMap { kind in
            // The first library of eight years holds a stay in Maastricht, the open finding of the road trips (`known`).
            let start = first ?? (kind == .years ? 2 : 1)
            return (start..<(start + count)).map { Case(kind: kind, seed: $0) }
        }
    }()

    /// Rules a kind breaks on every push until the app is fixed, with their finding; a campaign reports them like any other.
    /// Once fixed, the push turns red here ("known issue was not recorded"): the fix takes the entry out.
    /// None at the moment; an entry looks like `.weekends: (rule: "F1", finding: "Z330")`, the first one, fixed 22.12.2026.
    static let known: [Kind: (rule: String, finding: String)] = [:]

    struct Case: Sendable, CustomTestStringConvertible {
        let kind: Kind
        let seed: Int
        var testDescription: String { "\(kind.rawValue) \(seed)" }
    }

    /// The moment of every analysis here, some weeks after the last photo.
    static let now = Fixture.date("2026-07-01 12:00")

    // MARK: One library

    static func analysis(_ library: Library) throws -> Analysis {
        try Analysis(reader: InMemoryLibraryReader(assets: library.assets, inventory: CollectionInventory(library.albums)),
                     store: AlbumistStore(url: nil), conditions: FakeConditions(pauseAfterChecks: nil), time: ManualTime(),
                     clock: LibraryPropertyTests.Clock(now), calendar: Fixture.calendar, geocoder: TownGeocoder())
    }

    /// „Dein Zuhause“ as the user confirms it when the app takes a holiday place for home: with few photos at home it does
    /// until the question after the first analysis is answered (E30-91, R10). Nil when the app finds home on its own.
    static func answer(_ library: Library, in scene: Scene) -> HomeSettings? {
        let home = scene.moved?.home ?? scene.home
        let detected = TripDetector(calendar: Fixture.calendar).detectedHome(in: library.assets)?.center
        if let detected, GeoMath.distance(detected, home.place) < 20_000 { return nil }
        let since = scene.moved?.day ?? library.assets.compactMap(\.creationDate).min().map { Fixture.calendar.startOfDay(for: $0) }
        let place = HomePlace(id: AlbumistID("kinds-home"), center: home.place, components: home.components)
        return HomeSettings(mode: .confirmed, confirmed: place, confirmedFrom: since)
    }

    /// The first rule the library breaks, or nil; `only`: just this rule (a library made smaller must break the same one).
    static func broken(_ library: Library, in scene: Scene, only rule: String? = nil) async throws -> Violation? {
        if rule == nil || ["F2", "F13a", "F13b", "F13c"].contains(rule) {
            if let found = try brokenByTheDetection(library, in: scene, only: rule) { return found }
            if rule != nil { return nil }
        }
        let analysis = try analysis(library)
        if let home = answer(library, in: scene) { try await analysis.pipeline.setHomeSettings(home) }
        guard try await analysis.pipeline.run().isComplete,
              let first = try await Result.left(by: analysis, in: library, unsettled: scene.unsettled) else {
            return Violation(rule: "F0", text: "the analysis did not finish")
        }
        if let found = brokenRules(first, count: try await visited(analysis), in: scene, night: false, only: rule) { return found }
        if let alarm = try await selfCheck(analysis, as: "A157", only: rule) { return alarm }
        if rule == nil || rule == "F5", let text = try await LibraryRuleTests.secondRunInFull(first) {
            return Violation(rule: "F5", text: text)
        }
        guard rule == nil || rule?.hasSuffix("n") == true else { return nil }
        // The night looks up what the first analysis had no requests left for (40 a minute), so every town is known.
        guard try await analysis.pipeline.run(mode: .refinement).isComplete,
              let refined = try await Result.left(by: analysis, in: library, unsettled: scene.unsettled) else {
            return Violation(rule: "F0n", text: "the night's refinement did not finish")
        }
        let count = try await visited(analysis), alarm = try await selfCheck(analysis, as: "A157n", only: rule)
        return alarm ?? brokenRules(refined, count: count, in: scene, night: true, only: rule)
    }

    /// A false alarm of the self-check (A157) on a library that breaks no other rule.
    static func selfCheck(_ analysis: Analysis, as name: String, only rule: String?) async throws -> Violation? {
        guard rule == nil || rule == name else { return nil }
        return try await SelfCheckProbe.faults(analysis.pipeline, settings: Analysis.settings).map { Violation(rule: name, text: $0) }
    }

    /// The trips and countries visited, as the overview, the atlas and the passport show them.
    static func visited(_ analysis: Analysis) async throws -> TravelCount {
        try await analysis.pipeline.derivedLibrary(snapshot: analysis.pipeline.latestProposals(), settings: Analysis.settings, managed: [],
                                                   scope: .all, ownAlbums: []).travelCount
    }

    static func brokenByTheDetection(_ library: Library, in scene: Scene, only rule: String?) throws -> Violation? {
        let seed = scene.seed
        // The airports do not turn with the world.
        var away = library
        let fixed = scene.airportDays.reduce(into: Set(scene.atTheAirport.map(\.id))) { $0.formUnion($1.there.union($1.way)) }
        away.assets.removeAll { fixed.contains($0.id) }
        let checks: [(String, () throws -> String?)] = [
            ("F2", { try LibraryRuleTests.hoursLater(library, seed: seed, unsettled: scene.unsettled) }),
            ("F13a", { try LibraryRuleTests.turnedWorld(away, seed: seed, unsettled: scene.unsettled) }),
            ("F13b", { try LibraryRuleTests.otherLibrary(library, seed: seed, unsettled: scene.unsettled, home: scene.homePlace) }),
            ("F13c", { try LibraryRuleTests.anyOrder(library, seed: seed) }),
        ]
        for (name, check) in checks where rule == nil || rule == name {
            if let text = try check() { return Violation(rule: name, text: text) }
        }
        return nil
    }

    static func brokenRules(_ result: Result, count: TravelCount, in scene: Scene, night: Bool, only rule: String?) -> Violation? {
        let checks: [(String, (Result) -> String?)] = [
            ("F1", LibraryRuleTests.everyTripHasAnAlbum), ("K1", { everyPlannedTripIsFound($0, in: scene) }),
            ("K2", { sentPhotosStaySuggested($0, in: scene) }), ("R4", { airportPhotosAreInTheTrip($0, in: scene) }),
            ("F3", LibraryRuleTests.homeIsHome), ("F4", LibraryRuleTests.oneTripWhole), ("F7", LibraryRuleTests.standInsHoldTheirPhotos),
            ("F12", LibraryRuleTests.namesAndDatesFit), ("C", { countriesFit(count, $0, in: scene, night: night) }),
            ("A", { airportDaysAreJudged(count, $0, in: scene) }), ("N", { namesFit($0, night: night) }),
        ]
        for (name, check) in checks {
            let name = night ? name + "n" : name
            if rule == nil || rule == name, let text = check(result) { return Violation(rule: name, text: text) }
        }
        return nil
    }

    // MARK: K1 every planned trip is found

    /// Every planned trip of five shots or more with a place (E30-58, R2) is a trip suggestion with at least 80 % of these
    /// photos, or, as the third or later stay of up to three days at one place within a year (E30-50), in the albums of the
    /// places that stand for them (Segovia and the village next to it, Z330). A trip of fewer shots is no trip suggestion.
    /// As rule 3 of `RandomLibraryTests`.
    static func everyPlannedTripIsFound(_ result: Result, in scene: Scene) -> String? {
        let albums = inAlbumsOfPlacesOftenVisited(result)
        for trip in result.library.trips {
            let photos = Set(trip.photos).intersection(result.located)
            let shots = result.shots(in: photos)
            let text = "the trip from \(RandomLibraryTests.iso(trip.start)) (\(trip.days) days, \(photos.count) photos with a place, "
                + "\(shots) shots)"
            guard shots >= OrganizationSettings().trips.minShots else {
                let alone = result.tripSuggestions.first { !$0.assetIDs.isDisjoint(with: photos) && $0.assetIDs.isSubset(of: trip.photos) }
                if let alone { return text + " is too small for „\(alone.title)“" }
                continue
            }
            let holders = result.tripSuggestions.map(\.assetIDs) + (isRoutineVisit(trip, result, in: scene) ? [albums] : [])
            let best = holders.map { $0.intersection(photos).count }.max() ?? 0
            if best * 5 < photos.count * 4 { return text + " is found with only \(best) of them" }
        }
        return nil
    }

    /// The photos of the routine visits, in the albums of their places that are suggested.
    private static func inAlbumsOfPlacesOftenVisited(_ result: Result) -> Set<AssetID> {
        let open = Set(result.snapshot.proposals.map(\.id))
        return result.snapshot.standIns.filter { $0.reason == .routineVisit && open.contains($0.suggestion) }
            .reduce(into: []) { $0.formUnion($1.assetIDs) }
    }

    /// One of three stays of up to three days at one place that begin within a year (a day more, the app counts the days on
    /// the photos' clocks). A day with a flight there and back is one, and so are photos somebody sent from there, whose trip
    /// they were only the user knows, and an hour there on a trip to the next town (first campaign on 10,080 libraries,
    /// 23.12.2026: bursts 4835, foreign 4620, weekends 5183). „There“ is within five kilometres of the town or of a photo this trip
    /// took there, as the app joins the days of the visits (`ProposalEngine.destinationRadius`): evenings at the airport of San José in
    /// California, 5.6 km from its middle, were the other visits of two libraries (bursts 7602, Z587; backToBack 9426, Z593).
    static func isRoutineVisit(_ trip: RandomLibraryTests.PlannedTrip, _ result: Result, in scene: Scene) -> Bool {
        guard trip.days <= 3 else { return false }
        let year: TimeInterval = 366 * 86_400
        let spots = [trip.destination] + trip.photos.compactMap { result.places[$0] }.filter { GeoMath.distance($0, trip.destination) <= 5_000 }
        func isNear(_ place: GeoCoordinate) -> Bool { spots.contains { GeoMath.distance($0, place) <= 5_000 } }
        func isThere(_ id: AssetID) -> Bool { result.places[id].map(isNear) ?? false }
        let planned = result.library.trips.filter { other in
            other.days <= 3 && (isNear(other.destination) || other.photos.contains(where: isThere))
        }.map(\.start)
        // Somebody else's five days there are several visits to the app: photos from home lie between them (foreign 10399, Z742).
        let foreign = scene.foreign.flatMap { photos in result.trips.map { photos.intersection($0.geotaggedAssetIDs) }.filter { !$0.isEmpty } }
        let others = (scene.airportDays.filter(\.inTown).map(\.there) + foreign).compactMap { photos -> Date? in
            let dates = photos.compactMap { result.dates[$0] }
            guard photos.contains(where: isThere), let first = dates.min(), let last = dates.max() else { return nil }
            return last.timeIntervalSince(first) <= 3 * 86_400 ? first : nil
        }
        let starts = planned + others
        return starts.contains { first in
            first <= trip.start && trip.start.timeIntervalSince(first) <= year
                && starts.filter { $0 >= first && $0.timeIntervalSince(first) <= year }.count >= 3
        }
    }

    // MARK: K2 photos of somebody else

    /// Photos taken far away while the user takes photos at home stay suggested as trips until the user says otherwise
    /// (E30-76), or in the album of a place the user was at twice for a few days (E30-50, foreign 4620). A day of photos from
    /// home between them may split them (E30-91, R6), so all the trips together count, and what it splits off with fewer than
    /// five shots is no trip (E30-58, R2; foreign 5176).
    static func sentPhotosStaySuggested(_ result: Result, in scene: Scene) -> String? {
        for visit in scene.foreign {
            let photos = visit.intersection(result.located)
            guard photos.count >= OrganizationSettings().trips.minShots else { continue }
            let held = result.tripSuggestions.reduce(into: inAlbumsOfPlacesOftenVisited(result)) { $0.formUnion($1.assetIDs) }.intersection(photos)
            if held.count * 5 < photos.count * 4, result.shots(in: photos.subtracting(held)) >= OrganizationSettings().trips.minShots {
                return "of \(photos.count) photos somebody sent from far away only \(held.count) are in a suggestion"
            }
        }
        return nil
    }

    // MARK: Tests

    @Test(arguments: cases)
    func everyKindOfLibraryKeepsTheRules(_ one: Case) async throws {
        let kind = one.kind, seed = one.seed
        let scene = Self.scene(kind, seed: seed), start = ContinuousClock.now
        let found = try await Self.broken(scene.library, in: scene)
        if Self.environment["ALBUMIST_KINDS_LOG"] == "1" {
            let seconds = (ContinuousClock.now - start).components.seconds
            let asked = Self.answer(scene.library, in: scene) == nil ? "home found" : "home asked"
            print("KIND|\(kind)|\(seed)|\(found?.rule ?? "ok")|\(seconds) s|\(asked)|\(scene.library.description)|\(found?.text ?? "")")
        }
        if Self.environment["ALBUMIST_KINDS_FIRST_SEED"] == nil, let known = Self.known[kind] {
            withKnownIssue("\(known.finding), open") {
                if let found, found.rule == known.rule { Issue.record(Comment(rawValue: found.line)) }
            }
            if found?.rule == known.rule { return }
        }
        guard let found else { return }
        let again = "ALBUMIST_KINDS=\(kind) ALBUMIST_KINDS_FIRST_SEED=\(seed) ALBUMIST_KINDS_SEEDS=1 swift test --filter LibraryKindTests"
        try await LibraryPropertyTests.expect(seed: seed, "\(kind) keeps rule \(found.rule)", library: scene.library, again: again) { smaller in
            try await Self.broken(smaller, in: scene, only: found.rule)?.line
        }
    }

    @Test func thePlacesAreThere() {
        #expect(Self.destinations.count == 40 && Self.destinations.allSatisfy { $0.neighbors.count == 3 })
        #expect(Set(Self.towns.map(\.id)).count == Self.towns.count && Self.towns.allSatisfy { TimeZone(identifier: $0.zone) != nil })
    }
}
