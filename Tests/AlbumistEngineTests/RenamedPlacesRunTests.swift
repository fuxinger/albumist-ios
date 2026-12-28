import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Z508: the suggestions are made again with the towns while the app still shows "Hessen". What the user says of it, or takes back, in
/// that moment holds for "Fulda" (check of 24.12.2026, M1, M3 and M4).
@Suite("Z508: what the user does while a place gets its town")
struct RenamedPlacesRunTests {
    typealias Decided = DecidedPlacesRunTests
    typealias Said = DecidedPlacesRunTests.Said
    typealias Key = AnalysisPipeline.Key

    /// When the user taps: while the suggestions are worked out, while they are matched with the albums, once they are stored and not
    /// shown yet, or then while the next ones are made.
    enum Moment: CaseIterable { case whileWorkedOut, whileMatched, beforeShown, whileTheNextAreMade }

    /// "Hessen" is on screen, and the town is known.
    static func ready() async throws -> (Decided.Setup, AlbumProposal) {
        let geocoder = Decided.towns(), (s, region) = try await Decided.region(geocoder)
        geocoder.limit.withLock { $0 = nil }
        s.time.now.withLock { $0 += .seconds(60) }
        _ = try await s.pipeline.askForOpenTowns()
        return (s, region)
    }

    /// Makes the suggestions again and does `tap` in that `moment`.
    static func remake(_ s: Decided.Setup, _ moment: Moment, _ tap: @escaping @Sendable () async -> Void) async throws {
        if moment == .whileTheNextAreMade { _ = try await s.pipeline.resuggest(always: true, onlyTowns: true) }
        if moment != .beforeShown {
            // The last step beside the pipeline is the matching with the albums, after the decisions are read; the one before it
            // works out the suggestions, after the overrides are read.
            let (probe, _) = try await ready(), steps = Locked(0), count = Locked(0)
            await probe.pipeline.setOffActorProbe { steps.withLock { $0 += 1 } }
            _ = try await probe.pipeline.resuggest(always: true, onlyTowns: true)
            let step = steps.withLock { $0 } - (moment == .whileWorkedOut ? 1 : 0)
            await s.pipeline.setOffActorProbe {
                if count.withLock({ $0 += 1; return $0 }) == step { await tap() }
            }
        }
        _ = try await s.pipeline.resuggest(always: true, onlyTowns: true)
        await s.pipeline.setOffActorProbe(nil)
        if moment == .beforeShown { await tap() }
    }

    /// As the app does it: what it holds goes on when it shows the new suggestions, and is stored. Makes them again when asked to.
    static func show(_ s: Decided.Setup, holding decisions: inout [AlbumistID: ProposalDecision], _ titles: inout [AlbumistID: String]) async throws {
        let shown = try await Decided.latest(s), renamed = await s.pipeline.renamedPlaces(shownIn: shown.generatedAt)
        for set in renamed { set.goOn(decisions: &decisions, titles: &titles) }
        try await s.store.setValues([Key.decisions: decisions, Key.titles: titles])
        if try await s.pipeline.areShown(renamed) { _ = try await s.pipeline.resuggest(always: true, onlyTowns: true) }
    }

    static func town(_ s: Decided.Setup, like region: AlbumProposal) async throws -> (AlbumProposal, isOpen: Bool) {
        let now = try await Decided.latest(s)
        let town = try #require((now.proposals + now.dismissed).first { $0.title == "Fulda" && $0.kind != .trip })
        #expect(town.assetIDs == region.assetIDs)
        return (town, now.proposals.contains { $0.id == town.id })
    }

    @Test(arguments: Said.allCases, Moment.allCases) func whatIsSaidInThatMomentIsKept(_ said: Said, _ moment: Moment) async throws {
        let (s, region) = try await Self.ready(), store = s.store
        try await Self.remake(s, moment) { try? await said.say(of: region, in: store) }
        var decisions: [AlbumistID: ProposalDecision] = said == .chosen ? [region.id: Decided.made] : [:]
        var titles: [AlbumistID: String] = said == .named ? [region.id: "Familie"] : [:]
        let made = try await Decided.latest(s).generatedAt
        try await Self.show(s, holding: &decisions, &titles)
        // Made without knowing it: once more.
        if [.photoTakenOut, .albumDoesNotFit].contains(said) { #expect(try await Decided.latest(s).generatedAt > made) }
        for _ in 0..<2 {
            let (town, isOpen) = try await Self.town(s, like: region)
            #expect(try await said.isSaid(of: town, in: s.store))
            #expect(isOpen != said.isDismissed || said == .notNow, "hidden by the decision until the next set")
            #expect(try await store.value([AlbumistID: ProposalDecision].self, forKey: Key.decisions)?[region.id] == nil)
            _ = try await s.pipeline.run()
        }
        #expect(try await Self.town(s, like: region).isOpen != said.isDismissed)
    }

    /// The same without the app between: a run begins before it shows them.
    @Test(arguments: Said.allCases, Moment.allCases) func andWhenTheNextSetComesFirst(_ said: Said, _ moment: Moment) async throws {
        let (s, region) = try await Self.ready(), store = s.store
        try await Self.remake(s, moment) { try? await said.say(of: region, in: store) }
        _ = try await s.pipeline.run()
        let (town, isOpen) = try await Self.town(s, like: region)
        #expect(try await said.isSaid(of: town, in: s.store) && isOpen != said.isDismissed)
        // The app shows this set, never the one before: both names are followed, and nothing is to be made again.
        let renamed = await s.pipeline.renamedPlaces(shownIn: try await Decided.latest(s).generatedAt)
        #expect(renamed.flatMap(\.places).contains(RenamedPlace(before: region.id, now: town.id)))
        #expect(try await !s.pipeline.areShown(renamed))
        #expect(await s.pipeline.renamedPlaces.isEmpty)
    }

    @Test(arguments: [Said.notNow, .deletedInPhotos, .photoTakenOut, .chosen, .named], Moment.allCases)
    func whatIsTakenBackInThatMomentIsTakenBack(_ said: Said, _ moment: Moment) async throws {
        let (s, region) = try await Self.ready(), store = s.store
        try await said.say(of: region, in: store)
        try await Self.remake(s, moment) {
            // The app knows only "Hessen" yet.
            let mine = (try? await store.overrides().filter { "\($0.scope)".contains(region.id.rawValue) }.map(\.id)) ?? []
            #expect(mine.count == ([Said.chosen, .named].contains(said) ? 0 : 1))
            try? await store.changeOverrides(removing: mine)
            try? await store.setValues([Key.decisions: [AlbumistID: ProposalDecision](), Key.titles: [AlbumistID: String]()])
        }
        var decisions: [AlbumistID: ProposalDecision] = [:], titles: [AlbumistID: String] = [:]
        try await Self.show(s, holding: &decisions, &titles)
        for _ in 0..<2 {
            let (town, isOpen) = try await Self.town(s, like: region)
            #expect(isOpen)
            #expect(try await !said.isSaid(of: town, in: s.store))
            #expect(try await s.store.overrides().isEmpty)
            _ = try await s.pipeline.run()
        }
    }

    /// The app is ended at any value of the write: all of it is stored, or nothing.
    @Test func storedInOneStep() async throws {
        struct Ended: Error {}
        let store = try AlbumistStore(url: nil), rejection = UserOverride(scope: .source(AlbumistID("Hessen")), decision: .rejectProposal)
        try await store.addOverride(rejection)
        let copy = UserOverride(scope: .source(AlbumistID("Fulda")), decision: .rejectProposal)
        for last in ["a", "b"] {
            await #expect(throws: Ended.self) {
                try await store.setValues(["a": 1, "b": 2], adding: [copy], lifting: [rejection.id]) { if $0 == last { throw Ended() } }
            }
            #expect(try await store.value(Int.self, forKey: "a") == nil)
            #expect(try await store.overrides() == [rejection])
        }
        try await store.setValues(["a": 1, "b": 2], adding: [copy], lifting: [rejection.id])
        #expect(try await store.overrides() == [copy])
        #expect(try await store.value(Int.self, forKey: "b") == 2)
    }

    /// The towns come with runs, not beside the app, and some regions fall apart: what was chosen is there with its photos, if not
    /// under the same name.
    @Test(arguments: Array(1...12)) func runsHoldWhatWasChosen(_ seed: Int) async throws {
        var random = RandomLibraryTests.Seeded(state: UInt64(seed))
        let clock = Locked(Date(timeIntervalSince1970: 1_790_000_000))
        let geocoder = Decided.manyTowns(&random)
        let s = try Decided.setup(Decided.library(&random, moves: seed % 2 == 0), geocoder, now: { clock.withLock { $0 } })
        geocoder.limit.withLock { $0 = [0, 3, 20][seed % 3] }
        _ = try await s.pipeline.run()
        let first = try await Decided.latest(s).proposals.filter(DecidedPlaces.isOfAPlace)
        try await s.store.setValue(Dictionary(uniqueKeysWithValues: first.map { ($0.id, Decided.made) }), forKey: Key.decisions)
        var held = 0
        for limit in [40, nil, nil] {
            geocoder.limit.withLock { $0 = limit }
            clock.withLock { $0 += 7_200 }
            s.time.now.withLock { $0 += .seconds(7_200) }
            _ = try await s.pipeline.run()
            held += try await s.pipeline.heldSuggestions().count
        }
        let now = try await Decided.latest(s), decisions = try await Decided.decisions(s)
        let chosen = now.proposals.filter { decisions[$0.id] == Decided.made }
        // Not 12: they moved near that town (`NewHome`, Z731), its album is the visits before, the same photos as the region chosen.
        if [3, 4, 7, 9, 10].contains(seed) { #expect(held > 0, "a region fell apart or was kept back") }
        for p in first {
            #expect(chosen.contains { $0.id == p.id || Decided.almostSame($0, p) }, "\(p.title), \(p.assetIDs.count) photos")
        }
    }
}
