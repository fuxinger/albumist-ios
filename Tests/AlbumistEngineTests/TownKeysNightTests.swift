import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// What the check of 23.12.2026 found (M1, M2 at 697494c): the key a town's photos share also holds where their places are asked for
/// again at night, and after a Pause in the middle of a run.
@Suite("A town keeps its key through a night and a Pause (Z375)")
struct TownKeysNightTests {
    typealias Runs = TownKeysRunTests
    typealias Decided = TownKeysDecisionTests
    typealias Run = AlbumNameLanguageTests.Run

    static let start2026 = Fixture.date("2026-01-01")

    static func isBefore2026(_ asset: AssetSnapshot) -> Bool { (asset.creationDate ?? .distantPast) < start2026 }

    /// Two weeks in the centre in 2025, two in the west in 2026, each enough for an album.
    static func years() -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        let weeks = [("2025-03-10", "2025-03-16"), ("2025-09-10", "2025-09-16"), ("2026-02-10", "2026-02-16"), ("2026-04-10", "2026-04-16")]
        let days = [(day: "2025-06-04", place: Runs.marina), (day: "2026-05-20", place: Decided.boonLay)]
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: weeks + days.map { ($0.day, $0.day) })
        Runs.passing(days, &lib)
        for (week, place) in zip(weeks, [Runs.marina, Runs.marina, Decided.boonLay, Decided.boonLay]) {
            _ = lib.daily(from: week.0, to: week.1, at: place, perDay: 16, hour: 10)
        }
        return lib.assets
    }

    static func shown(_ run: Run) async throws -> [String] {
        try #require(try await run.pipeline.latestProposals()).proposals
            .filter { $0.kind == .placeCollection(.locality) && $0.title.hasPrefix("Singapur") }.map(\.title)
    }

    /// M1: the photos of the part the user turned down are gone; the others carry its key. At night their places are asked for again, in
    /// smaller fields.
    @Test func turnedDownThroughANight() async throws {
        let assets = Decided.years(), run = try Decided.library(assets)
        #expect(try await run.pipeline.run().isComplete)
        let central = try Decided.key(at: Runs.marina)
        try await Decided.reject(central, run)
        await run.reader.set(assets: assets.filter { !($0.location.map { GeoMath.distance($0, Runs.marina) < 3_000 } ?? false) })
        #expect(try await run.pipeline.run().isComplete)
        try await Decided.expectRejected(central, run, "SG", "Singapur", "without the centre")
        let coarse = try await run.store.places().values.compactMap(\.precisionMeters).max() ?? 0
        #expect(try await run.pipeline.run(mode: .refinement).isComplete)
        #expect(try await run.store.places().values.compactMap(\.precisionMeters).max() ?? 0 < coarse, "the night asked for smaller fields")
        try await Decided.expectRejected(central, run, "SG", "Singapur", "after the night")
        #expect(try await run.pipeline.run().isComplete)
        try await Decided.expectRejected(central, run, "SG", "Singapur", "the day after")
    }

    /// M1 near a border: by day the town was named with another region than at night.
    @Test func anotherRegionAtNight() async throws {
        let run = try Decided.library(Self.years().filter(Self.isBefore2026))
        #expect(try await run.pipeline.run().isComplete)
        try await run.store.setPlaces(try await run.store.places().filter { $0.value.components.isoCountryCode == "SG" }.mapValues { place in
            var place = place
            place.components.administrativeArea = "SG"
            place.components.administrativeAreaKey = "sg"
            return place
        })
        try await Decided.reject("sg/sg/singapur", run)
        #expect(try await run.pipeline.run().isComplete)
        try await Decided.expectRejected("sg/sg/singapur", run, "SG", "Singapur", "the day")
        #expect(try await run.pipeline.run(mode: .refinement).isComplete)
        try await Decided.expectRejected("sg/sg/singapur", run, "SG", "Singapur", "after the night")
    }

    /// M2: new photos in another part of the town, a Pause once their places are stored, then only the suggestions are made again (a
    /// change in „Dein Zuhause“): the town stands there once, and not at all when the user turned it down.
    @Test(arguments: [false, true]) func pausedThenSuggestedAgain(rejects: Bool) async throws {
        let assets = Self.years(), run = try Decided.library(assets.filter(Self.isBefore2026))
        #expect(try await run.pipeline.run().isComplete)
        let central = try Decided.key(at: Runs.marina)
        if rejects { try await Decided.reject(central, run) }
        await run.reader.set(assets: assets)
        let control = AnalysisRunControl()
        let report = try await run.pipeline.run(control: control) { if $0.stage == .places, $0.total > 0, $0.completed == $0.total { control.pause() } }
        #expect(!report.isComplete)
        _ = try await run.pipeline.resuggest(always: true)
        #expect(try await Runs.towns(run, "SG").count == 1)
        #expect(try await Self.shown(run) == (rejects ? [] : ["Singapur"]))
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Runs.towns(run, "SG").count == 1)
        #expect(try await Self.shown(run) == (rejects ? [] : ["Singapur"]))
    }
}
