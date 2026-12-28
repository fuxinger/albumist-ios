import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// A148 F8 (Fable testplan B11): „Dieselbe Zahl ist in allen Ansichten gleich (Liste, Foto-Ansicht, Alben, Übersicht)“
/// (project rules, measurable limits), on random libraries through one use of them. After each step the ring's number
/// „sortiert“ is the list „Sortiert“ and the photos whose photo view says „Sortiert“; its open photos are the list „Nicht
/// sortiert“ and what the search „nicht sortiert“ finds; its ignored photos are the list „Ignoriert“; and the card's
/// ring with the groups it leaves out adds up to „Alle N Fotos analysiert“. The fixed cases are `RingAndListTests` and
/// `OverviewNumbersTests`. Nothing here says what the number must be, only that every view says the same: a wrong count
/// in every view at once (mutant M10) needs reference values of its own (B11, second part).
extension LibraryRuleTests {
    /// The day the search is asked on; „nicht sortiert“ names no day.
    static let searchDay = Fixture.date("2026-12-17")

    /// What the views say differently after `step`, or nil. The views are made as the app makes them: the overview from
    /// `AnalysisPipeline.derivedLibrary` with Albumist's albums, the lists from `LibraryBuckets.make`, the search from
    /// `LibraryStatus.searchStatuses`, the photo view from `OrganizationStatusResolver.overall`.
    static func countsAgree(_ run: LibraryPropertyTests.SequenceRun, step: String) async throws -> String? {
        let pipeline = run.analysis.pipeline, settings = LibraryPropertyTests.Analysis.settings
        let managed = try await run.analysis.store.managedAlbums()
        let derived = try await pipeline.derivedLibrary(snapshot: try await pipeline.latestProposals(), settings: settings,
                                                        managed: managed, scope: .all, ownAlbums: Set(managed.map(\.albumID)))
        let status = derived.status, ring = status.progress
        let resolver = OrganizationStatusResolver(primaryAreas: settings.primaryAreas)
        guard let lists = LibraryBuckets.make(facts: derived.facts, states: status.states, resolver: resolver, scope: .all,
                                              calendar: Fixture.calendar) else { return "\(step): the lists were not made" }
        let searched = LibraryStatus.searchStatuses(facts: derived.facts, states: status.states, resolver: resolver, scope: .all,
                                                    calendar: Fixture.calendar)
        let found = Set(SearchIndex(facts: derived.facts, inventory: derived.inventory, calendar: Fixture.calendar)
            .search("nicht sortiert", now: searchDay, statuses: searched).ids)
        let open = Set(lists[.unorganized].map(\.id))
        let photoView = status.states.values.filter { resolver.ringPart($0).isCounted && resolver.overall($0) == .fullyOrganized }
        var wrong: [String] = []
        if lists[.organized].count != ring.fully { wrong.append("Sortiert lists \(lists[.organized].count), the ring \(ring.fully)") }
        if photoView.count != ring.fully { wrong.append("the photo view says Sortiert for \(photoView.count), the ring \(ring.fully)") }
        if open.count != ring.total - ring.fully { wrong.append("Nicht sortiert lists \(open.count), the ring \(ring.total - ring.fully)") }
        if found != open { wrong.append("the search finds \(found.count), \(found.symmetricDifference(open).count) not as listed") }
        if lists[.ignored].count != ring.ignored { wrong.append("Ignoriert lists \(lists[.ignored].count), the ring \(ring.ignored)") }
        let card = SortedCountCard.make(.init(progress: ring, leftOut: status.leftOut, settings: settings, hasSuggestions: true,
                                              analysisRunning: false, analysedOnce: true))
        if case .ring(let shown) = card {
            if shown.fully != ring.fully || shown.total != ring.total { wrong.append("the card shows \(shown.fully) of \(shown.total)") }
            if shown.total + shown.notCounted.sum != status.photos {
                wrong.append("the card's \(shown.total) and \(shown.notCounted.sum) left out are not the \(status.photos) analysed")
            }
        }
        // The self-check on the iPhone (A157) sees the same, with Albumist's own albums there, undone and with photos gone.
        if let fault = try await SelfCheckProbe.faults(pipeline, settings: settings, managed: managed) { wrong.append(fault) }
        return wrong.isEmpty ? nil : "\(step): \(ring.fully) of \(ring.total) sorted; " + wrong.joined(separator: "; ")
    }

    /// F8 through one use of the library, each step ending as `SequenceRun.settle` does (the analysis done, an hour later a
    /// run more): all photos there, the safe suggestions made into albums, those albums undone, then a seventh to a third of
    /// the photos deleted (drawn by the seed).
    static func countsThroughAUse(_ library: Library, seed: Int) async throws -> String? {
        let run = try LibraryPropertyTests.SequenceRun(library, seed: seed, file: nil)
        var random = LibraryPropertyTests.random(seed, 0xA148_F008)
        let steps: [(String, LibraryPropertyTests.SequenceEvent)] = [
            ("analysed", .photosCome(1)), ("albums made", .apply), ("undone", .undo),
            ("photos deleted", .photosGo(Double.random(in: 1.0 / 7...1.0 / 3, using: &random))),
        ]
        for (number, (name, event)) in steps.enumerated() {
            do {
                try await run.perform(LibraryPropertyTests.SequenceStep(number: number, event: event), base: 0)
                _ = try await run.settle()
            } catch let failure as LibraryPropertyTests.SequenceFailure {
                return "\(name): \(failure.text)"
            }
            if let wrong = try await countsAgree(run, step: name) { return wrong }
            if let wrong = try await referenceAgrees(run, step: name) { return wrong }
        }
        return nil
    }

    @Test(arguments: LibraryPropertyTests.seeds)
    func theNumberSortedIsTheSameInEveryView(seed: Int) async throws {
        try await Self.expect(seed: seed, "The number sorted is the same in every view") { library, _ in
            try await Self.countsThroughAUse(library, seed: seed).map { Violation(rule: "F8", text: $0) }
        }
    }
}
