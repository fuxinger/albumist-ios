import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// E30-23 through the analysis, with albums made before it: they stay where they are and get
/// the new photos; Albumist never makes a second album of the same place next to them.
@Suite("Trips in the folder of their country, with albums from before")
struct CountryFolderPipelineTests {
    /// The photos of `munichAndRome` taken in Rome, by trip.
    static func romePhotos() -> (first: Set<AssetID>, second: Set<AssetID>) {
        var lib = LibraryBuilder()
        HomePipelineTests.munichAndRome(&lib)
        let rome = lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Fixture.Places.rome) < 10_000 } ?? false }
        let first = rome.filter { ($0.creationDate ?? .distantFuture) < Fixture.date("2026-01-01") }
        return (Set(first.map { $0.id }), Set(rome.map { $0.id }).subtracting(first.map { $0.id }))
    }

    /// The album of the Rome visits Albumist made before lies in "Reisen" itself and holds the first trip. Since E30-116 no
    /// album "Rom" is suggested beside the trips that hold all its photos (with towns on, the standard, and without them).
    /// The old album stays as it is, where it is: the trip it holds is complete in it, the other one is an album of its own
    /// in Italy's folder, nothing is added to the old one, no second "Rom" and no "Italien" is made. A second analysis says
    /// the same.
    @Test(arguments: [true, false])
    func theOldAlbumOfAPlaceStaysAsItIsBesideItsTrips(towns: Bool) async throws {
        let rome = Self.romePhotos()
        #expect(rome.first.count == 48 && rome.second.count == 30)
        let folder = CollectionSnapshot(id: "reisen", title: "Reisen", kind: .folder, childIDs: ["album-rom"])
        let album = CollectionSnapshot(id: "album-rom", title: "Rom", parentID: "reisen", assetIDs: rome.first)
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome, inventory: CollectionInventory([folder, album]))
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: "album-rom", sourceID: AlbumistID("rome-visits-before"), lastKnownTitle: "Rom",
                                                               lastKnownParentID: "reisen", lastKnownMembers: rome.first,
                                                               addedByAlbumist: rome.first, createdByAlbumist: true)])
        var settings = s.settings
        settings.places.includesCities = towns
        await s.pipeline.update(settings: settings)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let snapshot = try #require(try await s.pipeline.latestProposals())
            #expect(!snapshot.proposals.contains { ["Rom", "Italien"].contains($0.title) }, "\(snapshot.proposals.map(\.title))")
            let trips = snapshot.proposals.filter { $0.kind == .trip }.sorted { $0.title < $1.title }
            #expect(trips.map(\.title) == ["Rom, April 2026", "Rom, Mai 2025"])
            #expect(trips.map(\.assetIDs) == [rome.second, rome.first] && trips.allSatisfy { $0.folderPath == ["Reisen", "Italien"] })
            #expect(trips.map { snapshot.matches[$0.id]?.status } == [.newAlbumRequired, .alreadyComplete])
            #expect(trips.last.flatMap { snapshot.matches[$0.id]?.best?.albumID } == "album-rom")
            // Kept back, and still the old album's suggestion. So is the frequent place there, which nobody named.
            #expect(snapshot.withheld.map(\.title).sorted() == ["Häufiger Ort in Rom", "Italien", "Rom"])
            let place = try #require(snapshot.withheld.first { $0.title == "Rom" })
            #expect(place.assetIDs == rome.first.union(rome.second))
            #expect(place.madeOfTrips == !towns, "with towns the town's own album, without them the album of the visits")
            #expect(snapshot.matches[place.id]?.best?.albumID == "album-rom")
        }
    }

    /// Of the first trip the old album "Rom" holds only a part: the trip does not fill it up. It is the album of the place,
    /// which stays as it is (E30-116); the trip gets an album of its own.
    @Test func aTripIsNotAddedToTheOldAlbumOfItsPlace() async throws {
        let rome = Self.romePhotos()
        let part = Set(rome.first.sorted { $0.rawValue < $1.rawValue }.prefix(30))
        let album = CollectionSnapshot(id: "album-rom", title: "Rom", assetIDs: part)
        let before = try HomePipelineTests().setup(HomePipelineTests.munichAndRome)
        _ = try await before.pipeline.run()
        let id = try #require(try await before.pipeline.latestProposals()?.withheld.first { $0.title == "Rom" }?.id)
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome, inventory: CollectionInventory([album]))
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: "album-rom", sourceID: id, lastKnownTitle: "Rom", lastKnownParentID: nil,
                                                               lastKnownMembers: part, addedByAlbumist: part, createdByAlbumist: true)])
        _ = try await s.pipeline.run()
        let snapshot = try #require(try await s.pipeline.latestProposals())
        let place = try #require(snapshot.withheld.first { $0.title == "Rom" })
        #expect(snapshot.matches[place.id]?.best?.albumID == "album-rom")
        let trips = snapshot.proposals.filter { $0.kind == .trip }
        #expect(trips.count == 2 && trips.allSatisfy { snapshot.matches[$0.id]?.status == .newAlbumRequired },
                "\(trips.map { "\($0.title) \(String(describing: snapshot.matches[$0.id]?.status))" })")
    }

    /// "Rückgängig machen" as the app plans it (`AppModel.undo`): from the album records and from
    /// the folders the journal says Albumist made (`collectionsMadeByAlbumist`). Two changes fill
    /// "Reisen › Italien"; taken back in the order they were made, nothing is left behind.
    @Test func theAppsUndoLeavesNoEmptyFolderOfAlbumistsBehind() async throws {
        let store = try AlbumistStore(url: nil)
        let library = InMemoryPhotoLibrary(assets: Set((0..<40).map { AssetID("a-\($0)") }))
        let planner = OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
        var records: [ManagedAlbumState] = []
        func run(_ id: String, _ title: String, _ range: Range<Int>) async throws -> ChangePlan {
            let proposal = AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: ["Reisen", "Italien"],
                                         assetIDs: Set(range.map { AssetID("a-\($0)") }))
            var plan = planner.makePlan(from: [ConfirmedProposal(proposal: proposal, decision: .createNew(title: nil, folderPath: nil))],
                                        inventory: try await library.currentInventory())
            plan.confirmedAt = Date()
            plan.status = .confirmed
            let done = try await ChangeExecutor(library: library, store: store).execute(plan)
            #expect(done.status == .completed)
            records = ManagedAlbumTracker().record(done, into: records, inventory: try await library.currentInventory())
            return done
        }
        func undo(_ executed: ChangePlan) async throws {
            var plan = UndoPlanner().undoPlan(for: executed, albums: records, current: try await library.currentInventory(),
                                              foldersByAlbumist: try await store.collectionsMadeByAlbumist(), earlierUndos: [])
            plan.confirmedAt = Date()
            plan.status = .confirmed
            let done = try await ChangeExecutor(library: library, store: store).execute(plan)
            #expect(done.status == .completed)
            records = ManagedAlbumTracker().record(done, into: records, inventory: try await library.currentInventory())
        }
        let first = try await run("r1", "Rom, Mai 2024", 0..<10)
        let second = try await run("r2", "Rom, September 2025", 10..<20)
        let folders = try await library.currentInventory().folders.map(\.id)
        #expect(folders.count == 2)
        #expect(try await store.collectionsMadeByAlbumist().isSuperset(of: folders))
        try await undo(first)
        #expect(try await library.currentInventory().collections.count == 3)
        try await undo(second)
        #expect(try await library.currentInventory().collections.isEmpty)
    }
}

// MARK: Second check of A102

extension CountryFolderPipelineTests {
    /// What `AppModel.refreshDerived` counts for `ids`: their states for "Länder und Orte" and overall.
    static func counted(_ s: HomePipelineTests.Setup, _ ids: Set<AssetID>, settings: OrganizationSettings) async throws
        -> (places: Set<AreaStatus>, overall: Set<String>) {
        let snapshot = try await s.pipeline.latestProposals()
        let contents = try await s.store.results(ContentAnalysis.self, kind: "content")
        let byAlbumist = LibraryStatus.organizedByAlbumist(try await s.store.managedAlbums(), inventory: try await s.store.loadInventory(),
                                                         snapshot: snapshot)
        let computed = LibraryStatus.computeWithReasons(
            facts: try await s.pipeline.currentFacts(), snapshot: snapshot, settings: settings,
            overrides: OverrideSet(try await s.store.overrides()), contentAnalyzed: Set(contents.filter { $0.value.failedAttempts == nil }.keys),
            organizedByAlbumist: byAlbumist, calendar: Fixture.calendar)
        let resolver = OrganizationStatusResolver(primaryAreas: settings.primaryAreas)
        let states = ids.compactMap { computed.states[$0] }
        return (Set(states.compactMap { $0.areas[.places] }),
                Set(states.map { resolver.isOutsideMainAreas($0) ? "outside" : "\(resolver.overall($0))" }))
    }

    /// Three afternoons in Hamburg, 4 photos each: a town album when 10 photos were enough, and too few for a trip's
    /// album of its own (from five shots, E30-58; two afternoons of six were two trip albums since).
    static func shortVisits(_ lib: inout LibraryBuilder) {
        lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, hour: 19,
                  skipping: [("2025-05-11", "2025-05-13"), ("2025-10-07", "2025-10-09"), ("2026-04-01", "2026-04-03")])
        for day in ["2025-05-12", "2025-10-08", "2026-04-02"] {
            lib.daily(from: day, to: day, at: HomePipelineTests.hamburg, perDay: 4, hour: 10)
        }
    }

    /// Albumist made "Hamburg" for the town before E30-23, when 10 photos were enough; a town
    /// needs 20 now. Its photos stay sorted, also in the home country, where no country is kept
    /// back that could count them (second check of A102, B2: they had left the ring), and
    /// Albumist suggests nothing new for them.
    @Test func anOldTownAlbumWithFewerPhotosThanATownNeedsNowKeepsCounting() async throws {
        var lib = LibraryBuilder()
        Self.shortVisits(&lib)
        let hamburg = Set(lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, HomePipelineTests.hamburg) < 10_000 } ?? false }.map(\.id))
        #expect(hamburg.count == 12)
        let first = try HomePipelineTests().setup(Self.shortVisits)
        var before = first.settings
        before.places.cityMinPhotos = 10
        await first.pipeline.update(settings: before)
        _ = try await first.pipeline.run()
        let town = try #require(try await first.pipeline.latestProposals()?.proposals.first { $0.kind == .placeCollection(.locality) })

        let folder = CollectionSnapshot(id: "orte", title: "Orte", kind: .folder, childIDs: ["album-hh"])
        let album = CollectionSnapshot(id: "album-hh", title: town.title, parentID: "orte", assetIDs: hamburg)
        let s = try HomePipelineTests().setup(Self.shortVisits, inventory: CollectionInventory([folder, album]))
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: "album-hh", sourceID: town.id, lastKnownTitle: town.title,
                                                               lastKnownParentID: "orte", lastKnownMembers: hamburg,
                                                               addedByAlbumist: hamburg, createdByAlbumist: true)])
        _ = try await s.pipeline.run()
        let snapshot = try #require(try await s.pipeline.latestProposals())
        #expect(snapshot.withheld.map(\.id).contains(town.id))
        #expect(!snapshot.proposals.contains { [.places, .trips].contains($0.kind.area) && !$0.assetIDs.isDisjoint(with: hamburg) },
                "\(snapshot.proposals.map(\.title))")
        let counted = try await Self.counted(s, hamburg, settings: s.settings)
        #expect(counted.places == [.organized] && counted.overall == ["fullyOrganized"], "\(counted)")
    }

    /// A hut in the mountains of South Tyrol: no town, and a region with a name of two parts,
    /// which names no trip abroad (`ProposalEngine.primaryPlaceName`), so its country names it.
    static let hut = GeoCoordinate(latitude: 46.5400, longitude: 11.6200)
    /// A second hut, 60 km away, also in Trentino-Südtirol: online too only "Italien" names it.
    static let secondHut = GeoCoordinate(latitude: 46.1000, longitude: 11.1000)

    /// Everyday life in Munich and Sunday outings to the hut, 12 photos each.
    static func outings(_ days: [String]) -> (inout LibraryBuilder) -> Void {
        { lib in
            lib.daily(from: "2025-01-01", to: "2026-10-31", at: Fixture.Places.munichHome, perDay: 2, hour: 18)
            for day in days { lib.daily(from: day, to: day, at: Self.hut, perDay: 12, hour: 10) }
        }
    }

    static func setup(_ build: (inout LibraryBuilder) -> Void, inventory: CollectionInventory = CollectionInventory()) throws
        -> HomePipelineTests.Setup {
        var lib = LibraryBuilder()
        build(&lib)
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.privacy.allowOnlineGeocoding = true
        let store = try AlbumistStore(url: nil)
        let reader = InMemoryLibraryReader(assets: lib.assets, inventory: inventory)
        let geocoder = FakeGeocoder(answers: HomePipelineTests.answers + [(hut, PlaceComponents(isoCountryCode: "IT", country: "Italien")),
                                                                          (secondHut, PlaceComponents(isoCountryCode: "IT", country: "Italien"))])
        let pipeline = AnalysisPipeline(store: store, reader: reader, analyzer: FakeContentAnalyzer(), geocoder: geocoder, map: PipelineTests.map,
                                        conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar,
                                        time: ManualTime().source, now: { Fixture.date("2026-11-16") })
        return HomePipelineTests.Setup(pipeline: pipeline, store: store, reader: reader, analyzer: FakeContentAnalyzer(), geocoder: geocoder,
                                       settings: settings, lib: lib)
    }

    /// Albumist made "Italien" for the country before E30-23; it holds four outings to the hut.
    /// A fifth comes. With countries kept back now, the album of the outings ("Italien", second
    /// check of A102, B1) fills the old album with the new outing: never a second "Italien", and
    /// the outings in it stay sorted.
    @Test func theOutingsToAPlaceOnlyItsCountryNamesFillTheOldCountryAlbum() async throws {
        let days = ["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17", "2026-06-14"]
        var lib = LibraryBuilder()
        Self.outings(days)(&lib)
        let atHut = lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Self.hut) < 5_000 } ?? false }
        let old = Set(atHut.filter { ($0.creationDate ?? .distantFuture) < Fixture.date("2026-01-01") }.map(\.id))
        let new = Set(atHut.map(\.id)).subtracting(old)
        #expect(old.count == 48 && new.count == 12)
        // The suggestion the album was made for: the country, shown before E30-23.
        let first = try Self.setup(Self.outings(days))
        _ = try await first.pipeline.run()
        let country = try #require(try await first.pipeline.latestProposals()?.withheld.first { $0.title == "Italien" })

        let folder = CollectionSnapshot(id: "laender", title: "Länder", kind: .folder, childIDs: ["album-it"])
        let album = CollectionSnapshot(id: "album-it", title: "Italien", parentID: "laender", assetIDs: old)
        let s = try Self.setup(Self.outings(days), inventory: CollectionInventory([folder, album]))
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: "album-it", sourceID: country.id, lastKnownTitle: "Italien",
                                                               lastKnownParentID: "laender", lastKnownMembers: old,
                                                               addedByAlbumist: old, createdByAlbumist: true)])
        _ = try await s.pipeline.run()
        let snapshot = try #require(try await s.pipeline.latestProposals())
        let holding = snapshot.proposals.filter { [.places, .trips].contains($0.kind.area) && !$0.assetIDs.isDisjoint(with: old.union(new)) }
        #expect(holding.count == 1, "\(holding.map { "\($0.title) \($0.kind)" })")
        let visits = try #require(holding.first)
        #expect(visits.title == "Italien" && visits.madeOfTrips == true && visits.assetIDs == old.union(new))
        let match = try #require(snapshot.matches[visits.id])
        #expect(match.status == .extendable && match.best?.albumID == "album-it", "\(match.status)")
        #expect(snapshot.withheld.contains { $0.id == country.id })
        let counted = try await Self.counted(s, old, settings: s.settings)
        #expect(counted.places == [.organized], "\(counted)")
    }

    /// "Italien" was chosen before "Dein Zuhause" changed, so it is held as chosen
    /// (`HeldSuggestions`). Countries kept back since E30-23, it is shown as chosen and not kept
    /// back as well: one suggestion, one match (second check of A102).
    @Test func aHeldCountryIsShownAndNotKeptBackAsWell() async throws {
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome)
        var before = s.settings
        before.places.includesCountries = true
        before.places.includesCities = false
        await s.pipeline.update(settings: before)
        _ = try await s.pipeline.run()
        let italy = try #require(try await s.pipeline.latestProposals()?.proposals.first { $0.title == "Italien" })
        try await s.store.setValue([italy.id: ProposalDecision.createNew(title: nil, folderPath: nil)], forKey: "user.decisions")
        try await s.store.setValue([italy], forKey: "user.heldSuggestions")
        await s.pipeline.update(settings: s.settings)
        _ = try await s.pipeline.run()
        let snapshot = try #require(try await s.pipeline.latestProposals())
        #expect(snapshot.proposals.contains { $0.id == italy.id })
        #expect(!snapshot.withheld.contains { $0.id == italy.id })
    }

    /// Sunday outings to two huts only their country names, through the whole analysis with the
    /// standard settings: one album "Italien" holds both, and every photo there counts as
    /// suggested. Before, the second hut's 48 photos had no suggestion and fell out of the count
    /// (second check of A102, R2-1).
    @Test func outingsToTwoPlacesOnlyTheirCountryNamesShareOneAlbum() async throws {
        let s = try Self.setup { lib in
            Self.outings(["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17"])(&lib)
            for day in ["2025-05-11", "2025-06-15", "2025-07-20", "2025-08-24"] { lib.daily(from: day, to: day, at: Self.secondHut, perDay: 12, hour: 10) }
        }
        let huts = Set(s.lib.assets.filter { asset in
            asset.usableLocation.map { GeoMath.distance($0, Self.hut) < 5_000 || GeoMath.distance($0, Self.secondHut) < 5_000 } ?? false
        }.map(\.id))
        #expect(huts.count == 96)
        _ = try await s.pipeline.run()
        let snapshot = try #require(try await s.pipeline.latestProposals())
        let holding = snapshot.proposals.filter { !$0.assetIDs.isDisjoint(with: huts) }
        #expect(holding.count == 1, "\(holding.map { "\($0.title) \($0.kind) \($0.assetIDs.count)" })")
        let album = try #require(holding.first)
        #expect(album.title == "Italien" && album.madeOfTrips == true && huts.isSubset(of: album.assetIDs) && album.folderPath == ["Reisen", "Italien"])
        let counted = try await Self.counted(s, huts, settings: s.settings)
        #expect(counted.places == [.proposed] && !counted.overall.contains("outside"), "\(counted)")
    }
}
