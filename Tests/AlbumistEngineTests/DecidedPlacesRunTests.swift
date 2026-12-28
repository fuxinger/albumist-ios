import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Z508: the towns come while the user goes through the first suggestions. What the user decided about "Hessen" is still decided
/// when the same photos are called by their town (check of 23.12.2026, S1).
@Suite("Z508: what the user decided stays when the towns come")
struct DecidedPlacesRunTests {
    typealias Sooner = TownsSoonerTests

    struct Setup {
        var store: AlbumistStore
        var pipeline: AnalysisPipeline
        var time: ManualTime
    }

    /// Answers with the nearest town, as many as `limit` says; offline after that.
    final class NearestTown: ReverseGeocoding, @unchecked Sendable {
        let towns: [(GeoCoordinate, PlaceComponents)]
        let limit = Locked<Int?>(0)
        let calls = Locked(0)
        init(_ towns: [(GeoCoordinate, PlaceComponents)]) { self.towns = towns }

        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            if let limit = limit.withLock({ $0 }), calls.withLock({ $0 }) >= limit { throw GeocodingError.offline }
            calls.withLock { $0 += 1 }
            return towns.min { GeoMath.distance(coordinate, $0.0) < GeoMath.distance(coordinate, $1.0) }?.1
        }
    }

    static func setup(_ assets: [AssetSnapshot], _ geocoder: NearestTown, reader: InMemoryLibraryReader? = nil,
                      now: @escaping @Sendable () -> Date = { Date() }) throws -> Setup {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let store = try AlbumistStore(url: nil), reader = reader ?? InMemoryLibraryReader(assets: assets), time = ManualTime()
        let pipeline = AnalysisPipeline(store: store, reader: reader, analyzer: FakeContentAnalyzer(), geocoder: geocoder, map: AnalysisReliabilityTests.map,
                                        conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar, time: time.source, batchSize: 500,
                                        now: now)
        return Setup(store: store, pipeline: pipeline, time: time)
    }

    static func catchUp(_ s: Setup) async {
        let pipeline = s.pipeline
        s.time.now.withLock { $0 += .seconds(60) }
        _ = await TownCatchUp(pipeline).run(control: AnalysisRunControl(), untold: true) {
            (try? await pipeline.resuggest(always: true, onlyTowns: true)) != nil || true
        }
    }

    static func latest(_ s: Setup) async throws -> ProposalSnapshot { try #require(try await s.pipeline.latestProposals()) }

    static func decisions(_ s: Setup) async throws -> [AlbumistID: ProposalDecision] {
        try await s.store.value([AlbumistID: ProposalDecision].self, forKey: AnalysisPipeline.Key.decisions) ?? [:]
    }

    static func almostSame(_ a: AlbumProposal, _ b: AlbumProposal) -> Bool {
        a.assetIDs.intersection(b.assetIDs).count * 10 >= max(a.assetIDs.count, b.assetIDs.count) * 9
    }

    // MARK: One place

    /// Three fields of one town, 6 km apart: three lookups.
    static let family = (0..<3).map { GeoCoordinate(latitude: 50.35 + Double($0) * 0.055, longitude: 9.35) }

    /// At home in Rome, three days of every month at the family's in Hessen: the visits are one suggestion.
    static func visits() -> [AssetSnapshot] {
        var library = LibraryBuilder()
        let start = Fixture.date("2024-01-01 12:00")
        for month in 0..<14 {
            let day = { (n: Int) in start.addingTimeInterval(Double(month * 30 + n) * 86_400) }
            for d in stride(from: 0, to: 24, by: 2) { _ = library.photo(at: day(d), Sooner.home) }
            for d in 25..<28 { for (n, spot) in family.enumerated() { _ = library.photo(at: day(d).addingTimeInterval(Double(n) * 3_600), spot) } }
        }
        return library.assets
    }

    static func towns(_ name: String = "Fulda") -> NearestTown {
        NearestTown([(Sooner.home, PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Latium", locality: "Rom"))]
            + family.map { ($0, PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Hessen", locality: name)) })
    }

    /// After a first run without a town: the visits are "Hessen".
    static func region(_ geocoder: NearestTown = towns()) async throws -> (Setup, AlbumProposal) {
        let s = try setup(visits(), geocoder)
        _ = try await s.pipeline.run()
        let visits = try #require(try await latest(s).proposals.first { $0.kind != .trip && $0.assetIDs.count == 126 })
        #expect(visits.title == "Hessen")
        return (s, visits)
    }

    static let made = ProposalDecision.createNew(title: nil, folderPath: nil)

    /// All at once, or one field after the other with the suggestions made again after each.
    @Test(arguments: Said.allCases, [false, true]) func goesOnUnderTheNameOfTheTown(_ said: Said, stepByStep: Bool) async throws {
        let geocoder = Self.towns(), (s, region) = try await Self.region(geocoder)
        try await said.say(of: region, in: s.store)
        if stepByStep {
            for lookups in 1...4 {
                geocoder.limit.withLock { $0 = lookups }
                s.time.now.withLock { $0 += .seconds(60) }
                _ = try await s.pipeline.askForOpenTowns()
                _ = try await s.pipeline.resuggest(always: true, onlyTowns: true)
                guard said == .chosen else { continue }
                let chosen = try await Self.decisions(s), shown = try await Self.latest(s).proposals.filter { chosen[$0.id] == Self.made }
                #expect(shown.map(\.assetIDs) == [region.assetIDs], "chosen all along, with its photos: \(shown.map(\.title))")
            }
        } else {
            geocoder.limit.withLock { $0 = nil }
            await Self.catchUp(s)
        }
        let now = try await Self.latest(s)
        let town = try #require((now.proposals + now.dismissed).first { $0.title == "Fulda" && $0.kind != .trip })
        #expect(town.assetIDs == region.assetIDs && town.id != region.id)
        #expect((now.proposals + now.dismissed).filter { $0.assetIDs == region.assetIDs }.count == 1, "once")
        #expect(now.dismissed.contains { $0.id == town.id } == said.isDismissed)
        #expect(try await said.isSaid(of: town, in: s.store))
        // The app is told until it shows them.
        let told = await s.pipeline.renamedPlaces(shownIn: now.generatedAt)
        #expect(told.flatMap(\.places).filter { $0.before == region.id } == [RenamedPlace(before: region.id, now: town.id)])
        #expect(try await !s.pipeline.areShown(told), "made with all of it")
        #expect(await s.pipeline.renamedPlaces(shownIn: now.generatedAt).isEmpty)
        // A run later it is the same.
        _ = try await s.pipeline.run()
        let later = try await Self.latest(s)
        #expect(Set(later.proposals.map(\.id)) == Set(now.proposals.map(\.id)) && Set(later.dismissed.map(\.id)) == Set(now.dismissed.map(\.id)))
        #expect(await s.pipeline.renamedPlaces(shownIn: later.generatedAt).isEmpty)
    }

    /// Taken back by the user, it is open and stays so; a rebuilt analysis still knows what was said of "Hessen".
    @Test func whatTheUserTakesBackStaysOpen() async throws {
        let geocoder = Self.towns(), (s, region) = try await Self.region(geocoder)
        try await s.store.addOverride(UserOverride(scope: .source(region.id), decision: .rejectProposal))
        _ = try await s.pipeline.resuggest(always: true)
        try await s.pipeline.resetAnalysis()
        geocoder.limit.withLock { $0 = nil }
        _ = try await s.pipeline.run()
        let town = try #require(try await Self.latest(s).dismissed.first { $0.title == "Fulda" })
        #expect(town.assetIDs == region.assetIDs)
        #expect(try await !s.pipeline.areShown(await s.pipeline.renamedPlaces(shownIn: try await Self.latest(s).generatedAt)))
        let lifted = try await s.store.overrides().filter { $0.scope == .source(town.id) }.map(\.id)
        #expect(lifted.count == 1)
        try await s.store.changeOverrides(removing: lifted)
        for _ in 0..<2 {
            _ = try await s.pipeline.resuggest(always: true, onlyTowns: true)
            #expect(try await Self.latest(s).proposals.contains { $0.id == town.id })
        }
    }

    /// The user goes on deciding while the suggestions are made: neither overwrites the other.
    @Test func aTapInTheSameMomentIsKept() async throws {
        let geocoder = Self.towns(), (s, region) = try await Self.region(geocoder)
        let made = Self.made, store = s.store
        try await store.setValue([region.id: made], forKey: AnalysisPipeline.Key.decisions)
        geocoder.limit.withLock { $0 = nil }
        s.time.now.withLock { $0 += .seconds(60) }
        _ = try await s.pipeline.askForOpenTowns()
        await s.pipeline.setOffActorProbe {
            try? await store.setValue([region.id: made, AlbumistID("other"): .reject], forKey: AnalysisPipeline.Key.decisions)
        }
        _ = try await s.pipeline.resuggest(always: true, onlyTowns: true)
        let town = try #require(try await Self.latest(s).proposals.first { $0.title == "Fulda" && $0.kind != .trip })
        #expect(try await Self.decisions(s) == [AlbumistID("other"): .reject, town.id: made])
    }

    /// Paused by the user opening a suggestion: nothing is stored, and the next time it is made whole.
    @Test func givenUpItChangesNothing() async throws {
        let geocoder = Self.towns(), (s, region) = try await Self.region(geocoder)
        try await s.store.addOverride(UserOverride(scope: .source(region.id), decision: .rejectProposal))
        geocoder.limit.withLock { $0 = nil }
        s.time.now.withLock { $0 += .seconds(60) }
        _ = try await s.pipeline.askForOpenTowns()
        let before = try await Self.latest(s).generatedAt, control = AnalysisRunControl()
        await s.pipeline.setOffActorProbe { control.pause() }
        await #expect(throws: CancellationError.self) { try await s.pipeline.resuggest(always: true, onlyTowns: true, control: control) }
        await s.pipeline.setOffActorProbe(nil)
        #expect(try await Self.latest(s).generatedAt == before)
        #expect(try await s.store.overrides().count == 1)
        #expect(await s.pipeline.renamedPlaces(shownIn: before).isEmpty)
        _ = try await s.pipeline.resuggest(always: true, onlyTowns: true)
        #expect(try await Self.latest(s).dismissed.contains { $0.title == "Fulda" && $0.assetIDs == region.assetIDs })
    }

    // MARK: Random libraries

    static func spot(_ row: Int, _ column: Int) -> GeoCoordinate { GeoCoordinate(latitude: 49.9 + Double(row) * 0.06, longitude: 8.7 + Double(column) * 0.09) }

    /// A field of towns; some names twice, some towns over several raster cells.
    static func manyTowns(_ random: inout RandomLibraryTests.Seeded) -> NearestTown {
        var result: [(GeoCoordinate, PlaceComponents)] = []
        for row in 0..<18 {
            for column in 0..<22 {
                let large = (row / 2 + column / 3) % 3 == 0, twin = Int.random(in: 0..<9, using: &random) == 0
                let name = large ? "Stadt \(row / 2)-\(column / 3)" : twin ? "Neustadt" : "Ort \(row)-\(column)"
                result.append((spot(row, column), PlaceComponents(isoCountryCode: "DE", country: "Deutschland",
                                                                 subAdministrativeArea: "Kreis \(row / 3)-\(column / 4)", locality: name)))
            }
        }
        return NearestTown(result)
    }

    /// Two years: a home (some move), days around it, a family visited every month, and trips.
    static func library(_ random: inout RandomLibraryTests.Seeded, moves: Bool) -> [AssetSnapshot] {
        var library = LibraryBuilder()
        let start = Fixture.date("2023-01-02 12:00")
        let homes = [(Int.random(in: 2..<8, using: &random), Int.random(in: 2..<10, using: &random)),
                     (Int.random(in: 10..<16, using: &random), Int.random(in: 12..<20, using: &random))]
        let family = (Int.random(in: 0..<18, using: &random), Int.random(in: 0..<21, using: &random))
        for month in 0..<26 {
            let first = start.addingTimeInterval(Double(month * 28) * 86_400), home = moves && month >= 13 ? homes[1] : homes[0]
            func photos(_ count: Int, on day: Int, at place: (Int, Int)) {
                for n in 0..<count {
                    _ = library.photo(at: first.addingTimeInterval(Double(day) * 86_400 + Double(n) * 1_800), spot(place.0, place.1), jitterMeters: 900)
                }
            }
            for day in stride(from: 0, to: 20, by: 2) { photos(2, on: day, at: home) }
            for day in [3, 9] where Bool.random(using: &random) {
                photos(3, on: day, at: (home.0 + Int.random(in: -1...1, using: &random), home.1 + Int.random(in: -1...1, using: &random)))
            }
            for day in 20..<22 { photos(4, on: day, at: (family.0, family.1 + day % 2)) }
            if Int.random(in: 0..<3, using: &random) > 0 {
                let there = (Int.random(in: 0..<17, using: &random), Int.random(in: 0..<21, using: &random))
                for day in 0..<Int.random(in: 2...4, using: &random) {
                    photos(Int.random(in: 4...8, using: &random), on: 23 + day, at: (there.0 + (day > 1 ? 1 : 0), there.1 + day % 2))
                }
            }
        }
        return library.assets
    }

    /// A third of the suggestions dismissed, a third chosen, with none, a few or many towns known. When all have come, in one go or
    /// with looks in between: nothing dismissed is open, and everything chosen is chosen, with its photos.
    @Test(arguments: 1...16) func inRandomLibraries(_ seed: Int) async throws {
        var random = RandomLibraryTests.Seeded(state: UInt64(seed))
        let geocoder = Self.manyTowns(&random), s = try Self.setup(Self.library(&random, moves: seed % 2 == 0), geocoder)
        geocoder.limit.withLock { $0 = [0, 3, 20][seed % 3] }
        _ = try await s.pipeline.run()
        var chosen: [AlbumistID: ProposalDecision] = [:], dismissed: Set<AlbumistID> = []
        for p in try await Self.latest(s).proposals {
            switch Int.random(in: 0..<3, using: &random) {
            case 0:
                dismissed.insert(p.id)
                try await s.store.addOverride(UserOverride(scope: .source(p.id), decision: .rejectProposal))
            case 1: chosen[p.id] = .createNew(title: nil, folderPath: nil)
            default: break
            }
        }
        try await s.store.setValue(chosen, forKey: AnalysisPipeline.Key.decisions)
        // As they are once the user has decided: a place takes the photos of trips that were dismissed.
        _ = try await s.pipeline.resuggest(always: true)
        let before = try await Self.latest(s)
        let saidNo = before.dismissed.filter { dismissed.contains($0.id) }, saidYes = before.proposals.filter { chosen[$0.id] != nil }
        #expect(!saidNo.isEmpty && !saidYes.isEmpty)
        if seed % 4 < 2 {
            for _ in 0..<3 {
                geocoder.limit.withLock { $0 = ($0 ?? 0) + Int.random(in: 1...12, using: &random) }
                s.time.now.withLock { $0 += .seconds(60) }
                _ = try await s.pipeline.askForOpenTowns()
                _ = try await s.pipeline.resuggest(always: true, onlyTowns: true)
            }
        }
        geocoder.limit.withLock { $0 = nil }
        await Self.catchUp(s)
        let after = try await Self.latest(s), decisions = try await Self.decisions(s)
        #expect(try await s.pipeline.townLookups().noneOpenSince != nil)
        for no in saidNo {
            let open = after.proposals.filter { Self.almostSame($0, no) && !before.proposals.map(\.id).contains($0.id) }
            #expect(open.isEmpty, "\(no.title), \(no.assetIDs.count) photos, dismissed: open as \(open.map { "\($0.title) \($0.assetIDs.count)" })")
        }
        for yes in saidYes {
            let same = after.proposals.filter { decisions[$0.id]?.isAccepted == true }
                .filter { $0.id == yes.id ? $0.assetIDs.isSuperset(of: yes.assetIDs) : Self.almostSame($0, yes) }
            // A town and its region, both chosen, can end with the same photos once all towns are known (10): each stays as chosen.
            let own = same.filter { s in !saidYes.contains { $0.id == s.id && $0.id != yes.id } }
            #expect(!same.isEmpty && own.count <= 1,
                    "\(yes.title), \(yes.assetIDs.count) photos, chosen: now \(same.map { "\($0.title) \($0.assetIDs.count)" })")
        }
    }
}

extension DecidedPlacesRunTests {
    /// What a user can say about a suggestion.
    enum Said: String, CaseIterable {
        case notNow, deletedInPhotos, chosen, named, photoTakenOut, albumDoesNotFit

        var isDismissed: Bool { [.notNow, .deletedInPhotos].contains(self) }
        private static let album = CollectionID("album")

        /// Says it of `place`, as the app stores it.
        func say(of place: AlbumProposal, in store: AlbumistStore) async throws {
            let photo = try #require(place.assetIDs.min())
            func add(_ scope: UserOverride.Scope, _ decision: UserOverride.Decision) async throws {
                try await store.addOverride(UserOverride(scope: scope, decision: decision))
            }
            switch self {
            case .notNow: try await add(.source(place.id), .rejectProposal)
            case .deletedInPhotos: try await add(.source(place.id), .doNotRecreateAlbum)
            case .photoTakenOut: try await add(.assetInSource(photo, place.id), .neverAdd)
            case .albumDoesNotFit: try await add(.albumForSource(Self.album, place.id), .notMatchingAlbum)
            case .chosen: try await store.setValue([place.id: made], forKey: AnalysisPipeline.Key.decisions)
            case .named: try await store.setValue([place.id: "Familie"], forKey: AnalysisPipeline.Key.titles)
            }
        }

        func isSaid(of place: AlbumProposal, in store: AlbumistStore) async throws -> Bool {
            let photo = try #require(place.assetIDs.min()), overrides = OverrideSet(try await store.overrides())
            return switch self {
            case .notNow: overrides.isRejected(place.id)
            case .deletedInPhotos: overrides.mustNotRecreate(place.id)
            case .photoTakenOut: !overrides.mayAdd(photo, toSource: place.id)
            case .albumDoesNotFit: overrides.isRejectedMatch(Self.album, for: place.id)
            case .chosen: try await store.value([AlbumistID: ProposalDecision].self, forKey: AnalysisPipeline.Key.decisions)?[place.id] == made
            case .named: try await store.value([AlbumistID: String].self, forKey: AnalysisPipeline.Key.titles)?[place.id] == "Familie"
            }
        }
    }
}

extension DecidedPlacesRunTests {
    /// The country has the same photos and is kept back: what was said goes to the town the user sees, whichever of the two comes first
    /// in the order of the IDs, and to nothing else.
    @Test(arguments: ["Fulda", "Elternort", "Kassel", "Marburg", "Gießen", "Hanau"], [Said.notNow, .chosen, .named])
    func neverGoesToTheCountryKeptBack(_ name: String, _ said: Said) async throws {
        let geocoder = Self.towns(name), (s, region) = try await Self.region(geocoder)
        try await said.say(of: region, in: s.store)
        _ = try await s.pipeline.resuggest(always: true)
        geocoder.limit.withLock { $0 = nil }
        await Self.catchUp(s)
        let now = try await Self.latest(s), town = try #require((now.proposals + now.dismissed).first { $0.title == name && $0.kind != .trip })
        #expect(now.withheld.contains { $0.assetIDs == town.assetIDs }, "the country is kept back")
        #expect(now.dismissed.contains { $0.id == town.id } == said.isDismissed)
        #expect(try await said.isSaid(of: town, in: s.store))
        #expect(try await s.pipeline.suggestionsWithADecision() == (said == .notNow ? [region.id, town.id] : [town.id]))
    }

    /// Rebuilt while no town answers: the choice goes back to the region with the photos, and to the town again.
    @Test func aRebuiltAnalysisKeepsTheChoice() async throws {
        let geocoder = Self.towns(), (s, region) = try await Self.region(geocoder)
        try await Said.chosen.say(of: region, in: s.store)
        geocoder.limit.withLock { $0 = nil }
        await Self.catchUp(s)
        let moved = try await Self.decisions(s)
        #expect(moved.count == 1 && moved[region.id] == nil)
        geocoder.limit.withLock { $0 = 0 }
        try await s.pipeline.resetAnalysis()
        for limit in [0, nil] {
            geocoder.limit.withLock { $0 = limit }
            _ = try await s.pipeline.run()
            if limit == nil { await Self.catchUp(s) }
            let decisions = try await Self.decisions(s), chosen = try await Self.latest(s).proposals.filter { decisions[$0.id] == Self.made }
            #expect(chosen.map(\.assetIDs) == [region.assetIDs] && decisions.count == 1, "\(chosen.map(\.title))")
        }
    }
}
