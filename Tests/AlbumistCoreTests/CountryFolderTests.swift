import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// E30-23 (Fuchs 2.12.2026): every trip is an album in the folder of its country under "Reisen"
/// ("Reisen › Italien › Rom, Mai 2024"), towns of several visits get albums of their own there,
/// a country's album only comes with its switch. What the folders do in a change and in its
/// undo, what they cost, and what settings stored before bring along.
@Suite("Trips in the folder of their country")
struct CountryFolderTests {
    /// No folder above the albums, as the app has it (`OrganizationSettings.rootFolderTitle`).
    let planner = OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
    let photos = ids("a", 0..<100)

    func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var p = plan
        p.confirmedAt = Date()
        p.status = .confirmed
        return p
    }

    func trip(_ id: String, _ title: String, in country: String?, _ assets: Set<AssetID>) -> ConfirmedProposal {
        let path = ["Reisen"] + (country.map { [$0] } ?? [])
        return ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: path, assetIDs: assets),
                                 decision: .createNew(title: nil, folderPath: nil))
    }

    func run(_ items: [ConfirmedProposal], in library: InMemoryPhotoLibrary) async throws -> ChangePlan {
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(done.status == .completed)
        return done
    }

    func undo(_ executed: ChangePlan, folders: Set<CollectionID>, in library: InMemoryPhotoLibrary) async throws -> ChangePlan {
        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory(), foldersByAlbumist: folders))
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        #expect(done.status == .completed)
        return done
    }

    func titles(_ library: InMemoryPhotoLibrary) async throws -> [String] {
        try await library.currentInventory().collections.values.map(\.title).sorted()
    }

    static func deleted(_ plan: ChangePlan) -> [String] {
        plan.steps.compactMap { if case .deleteCollection(_, let title) = $0.operation { title } else { nil } }
    }

    // MARK: A change and its undo

    /// Two changes fill "Reisen › Italien". Taken back in the order they were made, the second
    /// undo empties the folders the first change made: they go with it, deepest first, instead
    /// of staying behind empty (critique of the draft, 2.12.2026, finding 5). Before, an undo
    /// took only the folders of its own change.
    @Test func theLastUndoTakesTheFoldersAlongWhicheverChangeMadeThem() async throws {
        let library = InMemoryPhotoLibrary(assets: photos)
        let first = try await run([trip("r1", "Rom, Mai 2024", in: "Italien", ids("a", 0..<10))], in: library)
        let second = try await run([trip("r2", "Rom, September 2025", in: "Italien", ids("a", 10..<20))], in: library)
        #expect(!second.steps.contains { if case .createFolder = $0.operation { true } else { false } }, "the first change's folders are used")
        #expect(try await titles(library) == ["Italien", "Reisen", "Rom, Mai 2024", "Rom, September 2025"])
        let made = first.collectionsMade.union(second.collectionsMade)

        let firstUndone = try await undo(first, folders: made, in: library)
        #expect(Self.deleted(firstUndone) == ["Rom, Mai 2024"], "the second change's album still lies in the folders")
        #expect(try await titles(library) == ["Italien", "Reisen", "Rom, September 2025"])
        // The way it was: the folders of the other change are not this undo's.
        let before = UndoPlanner().undoPlan(for: second, current: try await library.currentInventory())
        #expect(Self.deleted(before) == ["Rom, September 2025"])

        let secondUndone = try await undo(second, folders: made, in: library)
        #expect(Self.deleted(secondUndone) == ["Rom, September 2025", "Italien", "Reisen"])
        #expect(try await titles(library).isEmpty)
    }

    /// Taken back the other way round, each undo leaves what the other change still has there,
    /// and the last one takes everything.
    @Test func undoneInTheOtherOrderNothingIsLeftEither() async throws {
        let library = InMemoryPhotoLibrary(assets: photos)
        let first = try await run([trip("r1", "Rom, Mai 2024", in: "Italien", ids("a", 0..<10)),
                                   trip("p1", "Porto, Juni 2024", in: "Portugal", ids("a", 20..<30))], in: library)
        let second = try await run([trip("r2", "Rom, September 2025", in: "Italien", ids("a", 10..<20))], in: library)
        let made = first.collectionsMade.union(second.collectionsMade)
        #expect(Self.deleted(try await undo(second, folders: made, in: library)) == ["Rom, September 2025"])
        #expect(Set(Self.deleted(try await undo(first, folders: made, in: library)))
                == ["Rom, Mai 2024", "Porto, Juni 2024", "Italien", "Portugal", "Reisen"])
        #expect(try await titles(library).isEmpty)
    }

    /// Only Albumist's folders go, and only empty ones: a folder of Albumist's that holds an album
    /// of the user's stays, and so does every folder above it; the user's own folder never goes,
    /// even when the undo leaves it empty.
    @Test func theUsersAlbumsAndTheUsersOwnFoldersStay() async throws {
        let library = InMemoryPhotoLibrary(assets: photos, collections: [CollectionSnapshot(id: "mine", title: "Reisen", kind: .folder)])
        let first = try await run([trip("r1", "Rom, Mai 2024", in: "Italien", ids("a", 0..<10)),
                                   trip("p1", "Porto, Juni 2024", in: "Portugal", ids("a", 20..<30))], in: library)
        let inventory = try await library.currentInventory()
        let portugal = try #require(inventory.folders.first { $0.title == "Portugal" })
        #expect(portugal.parentID == "mine", "the user's folder \"Reisen\" is used, not made again")
        #expect(!first.collectionsMade.contains("mine"))
        await library.userEdit { $0.upsert(CollectionSnapshot(id: "own", title: "Lieblingsfotos", parentID: portugal.id, assetIDs: ids("a", 40..<45))) }
        let second = try await run([trip("r2", "Rom, September 2025", in: "Italien", ids("a", 10..<20))], in: library)
        let made = first.collectionsMade.union(second.collectionsMade)

        _ = try await undo(first, folders: made, in: library)
        let undone = try await undo(second, folders: made, in: library)
        #expect(Self.deleted(undone) == ["Rom, September 2025", "Italien"])
        #expect(try await titles(library) == ["Lieblingsfotos", "Portugal", "Reisen"])
    }

    /// A folder only goes when it is empty at the moment of the deletion: an album the user
    /// puts into it after the undo was planned keeps it, and the folders above it.
    @Test func anAlbumPutIntoTheFolderAfterPlanningKeepsIt() async throws {
        let library = InMemoryPhotoLibrary(assets: photos)
        let first = try await run([trip("r1", "Rom, Mai 2024", in: "Italien", ids("a", 0..<10))], in: library)
        let second = try await run([trip("r2", "Rom, September 2025", in: "Italien", ids("a", 10..<20))], in: library)
        let made = first.collectionsMade.union(second.collectionsMade)
        _ = try await undo(first, folders: made, in: library)
        let plan = confirmed(UndoPlanner().undoPlan(for: second, current: try await library.currentInventory(), foldersByAlbumist: made))
        #expect(Self.deleted(plan) == ["Rom, September 2025", "Italien", "Reisen"])
        let italy = try #require(try await library.currentInventory().folders.first { $0.title == "Italien" })
        await library.userEdit { $0.upsert(CollectionSnapshot(id: "own", title: "Venedig", parentID: italy.id, assetIDs: ids("a", 50..<55))) }
        _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(try await titles(library) == ["Italien", "Reisen", "Venedig"])
    }

    // MARK: Folders cost nothing

    /// Folders never count toward the free albums (E30-23, A102): two trips in two countries
    /// make three folders and use two free albums.
    @Test func foldersNeverCountAsFreeAlbums() async throws {
        let library = InMemoryPhotoLibrary(assets: photos)
        let plan = planner.makePlan(from: [trip("r1", "Rom, Mai 2024", in: "Italien", ids("a", 0..<10)),
                                           trip("p1", "Porto, Juni 2024", in: "Portugal", ids("a", 20..<30))],
                                    inventory: try await library.currentInventory())
        #expect(plan.steps.filter { if case .createFolder = $0.operation { true } else { false } }.count == 3)
        #expect(plan.freeAlbumUse(applied: false) == 2)
        let done = try await run([trip("r1", "Rom, Mai 2024", in: "Italien", ids("a", 0..<10)),
                                  trip("p1", "Porto, Juni 2024", in: "Portugal", ids("a", 20..<30))], in: library)
        #expect(done.freeAlbumUse(applied: true) == 2)
    }

    // MARK: What "Neue Ordner" names

    /// The preview and the receipt name the new folders under "Neue Ordner" (draft A102):
    /// „„Reisen“ und darin „Portugal“ und „Italien““. A folder that is there already is not
    /// named; a new folder in it stands on its own. The receipt names what was made.
    @Test func theNewFoldersAreNamedWithTheNewFoldersInThem() async throws {
        let library = InMemoryPhotoLibrary(assets: photos)
        let items = [trip("r1", "Rom, Mai 2024", in: "Italien", ids("a", 0..<10)),
                     trip("p1", "Porto, Juni 2024", in: "Portugal", ids("a", 20..<30))]
        let plan = planner.makePlan(from: items, inventory: try await library.currentInventory())
        let both = [NewFolderGroup(title: "Reisen", inside: ["Portugal", "Italien"])]
        #expect(plan.newFolderGroups() == both)
        #expect(PlanReviewFacts(plan: plan, inventory: try await library.currentInventory()).newFolders == both)
        let done = try await run(items, in: library)
        #expect(PlanReceipt(plan: done, inventory: try await library.currentInventory()).newFolders == both)

        let next = try await run([trip("s1", "Sevilla, März 2025", in: "Spanien", ids("a", 30..<40)),
                                  trip("r2", "Rom, September 2025", in: "Italien", ids("a", 10..<20))], in: library)
        #expect(PlanReceipt(plan: next, inventory: try await library.currentInventory()).newFolders == [NewFolderGroup(title: "Spanien")])
        #expect(try await undo(next, folders: next.collectionsMade, in: library).newFolderGroups().isEmpty)
    }

    // MARK: Where a trip lies

    /// A trip without a known country (only photos far out at sea, say) lies in "Reisen" itself.
    @Test func aTripWithoutACountryLiesInReisen() {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let engine = ProposalEngine(settings: settings)
        #expect(engine.tripFolder([PlaceComponents(ocean: "Atlantischer Ozean"), PlaceComponents(ocean: "Atlantischer Ozean")]) == ["Reisen"])
        let portugal = PlaceComponents(isoCountryCode: "PT", country: "Portugal", locality: "Lissabon")
        #expect(engine.tripFolder([PlaceComponents(ocean: "Atlantischer Ozean"), portugal]) == ["Reisen", "Portugal"])
    }

    // MARK: Settings stored before

    /// Settings stored before E30-23 knew no switch of their own: countries were the levels
    /// stored, towns were on only when "Städte als eigene Alben" was. Read now, everyone has the
    /// new standard (towns on, countries on request, chosen 2.12.2026: one standard for all; the
    /// albums made before stay where they are). Further levels chosen with a preset stay.
    @Test func settingsStoredBeforeGetTheNewStandard() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        func stored(levels: [PlaceLevel]) throws -> PlaceSettings {
            var json = try #require(try JSONSerialization.jsonObject(with: encoder.encode(OrganizationSettings())) as? [String: Any])
            var places = try #require(json["places"] as? [String: Any])
            places["includesCities"] = nil
            places["includesCountries"] = nil
            places["levels"] = levels.map(\.rawValue)
            json["places"] = places
            let data = try JSONSerialization.data(withJSONObject: json)
            return try StoredDefaults.decode(OrganizationSettings.self, from: data, defaults: OrganizationSettings(),
                                             encoder: encoder, decoder: decoder).places
        }
        for old in [[PlaceLevel.country], [.country, .locality]] {
            let places = try stored(levels: old)
            #expect(places.includesCities && !places.includesCountries, "\(old)")
            #expect(places.albumLevels == [.locality], "\(old)")
        }
        let withRegions = try stored(levels: PlaceSettings.Preset.countriesRegionsCities.levels)
        #expect(withRegions.albumLevels == [.administrativeArea, .locality])
    }
}

// MARK: Second check of A102

extension ProposalCurationRuleTests {
    /// Routine outings to a place only its country names (a hut in the mountains; offline, any
    /// place in the home region) keep the one album of their destination with the standard
    /// settings: they have no trip albums, it is their only one (second check of A102, B1:
    /// without it, 48 of 48 photos had no album).
    @Test(arguments: [false, true])
    func routineOutingsNamedByTheirCountryKeepTheirAlbum(atHome: Bool) throws {
        var lib = everydayLibrary()
        let spot = atHome ? Self.lakeVillageSpot : Self.innsbruckSpot
        var outings = Set<AssetID>()
        for day in ["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17"] {
            outings.formUnion(trip(&lib, spot, from: day, to: day, perDay: 12))
        }
        // Offline the device knows the country and the region only; the home region names nothing.
        let destination = atHome ? place("DE", "Deutschland", "Bayern", nil) : place("AT", "Österreich", nil, nil)
        let a = analysis(lib, places: [(Fixture.Places.munichHome, place("DE", "Deutschland", "Bayern", nil)), (spot, destination)])
        let country = destination.country ?? ""
        for countries in [false, true] {
            let s = germanEngine { $0.places.includesCountries = countries }.suggestions(for: a)
            let holding = s.open.filter { !$0.assetIDs.isDisjoint(with: outings) }
            #expect(holding.count == 1, "countries \(countries): \(holding.map(\.title))")
            let album = try #require(holding.first)
            #expect(album.title == country && outings.isSubset(of: album.assetIDs) && album.folderPath == ["Reisen", country],
                    "countries \(countries): \(album.title) \(album.folderPath)")
            #expect(!s.open.contains { $0.kind == .trip })
        }
    }

    static let chiemseeSpot = GeoCoordinate(latitude: 47.8600, longitude: 12.3700)
    static let salzburgSpot = GeoCoordinate(latitude: 47.8095, longitude: 13.0550)

    /// Two regular destinations only the same country names (two lakes, offline) share one album:
    /// both albums would be "Österreich" in "Reisen › Österreich". Before, the second one was
    /// skipped and its 48 photos had no album at all (second check of A102, R2-1).
    @Test(arguments: [false, true])
    func routineDestinationsOnlyTheSameCountryNamesShareOneAlbum(atHome: Bool) throws {
        var lib = everydayLibrary()
        let spots = atHome ? [Self.lakeVillageSpot, Self.chiemseeSpot] : [Self.innsbruckSpot, Self.salzburgSpot]
        let sundays = [["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17"], ["2025-05-11", "2025-06-15", "2025-07-20", "2025-08-24"]]
        var outings = Set<AssetID>()
        for (spot, days) in zip(spots, sundays) {
            for day in days { outings.formUnion(trip(&lib, spot, from: day, to: day, perDay: 12)) }
        }
        let destination = atHome ? place("DE", "Deutschland", "Bayern", nil) : place("AT", "Österreich", nil, nil)
        let a = analysis(lib, places: [(Fixture.Places.munichHome, place("DE", "Deutschland", "Bayern", nil))] + spots.map { ($0, destination) })
        let country = destination.country ?? ""
        for countries in [false, true] {
            let s = germanEngine { $0.places.includesCountries = countries }.suggestions(for: a)
            let holding = s.open.filter { !$0.assetIDs.isDisjoint(with: outings) }
            #expect(holding.count == 1, "countries \(countries): \(holding.map { "\($0.title) \($0.assetIDs.count)" })")
            let album = try #require(holding.first)
            #expect(album.title == country && outings.isSubset(of: album.assetIDs) && album.folderPath == ["Reisen", country],
                    "countries \(countries): \(album.title) \(album.assetIDs.count) \(album.folderPath)")
            guard !countries else { continue }
            // Each of the eight outings has the album as its stand-in, once.
            let visits = s.standIns.filter { $0.reason == .routineVisit }
            #expect(visits.count == 8 && Set(visits.compactMap(\.dropped)).count == 8 && visits.allSatisfy { $0.suggestion == album.id })
            #expect(visits.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) } == outings)
        }
    }

    /// A town needs more photos for an album of its own since E30-23 (20, or 1 in 1,000) than
    /// before (10). A town in between is kept back: never shown, but the album Albumist made for
    /// it keeps counting (second check of A102, B2). Not the home town (rule 1), not a town of
    /// one trip (rule 2); towns and countries kept back apart.
    @Test func townsWithTooFewPhotosForAnAlbumAreKeptBack() throws {
        let weekends = [("2025-03-08", "2025-03-09"), ("2025-10-11", "2025-10-12")]
        let rome = [("2025-05-10", "2025-05-15"), ("2026-04-11", "2026-04-16")]
        let lisbon = ("2025-09-06", "2025-09-10")
        var lib = everydayLibrary(away: weekends + rome + [lisbon])
        for (from, to) in weekends { _ = trip(&lib, Self.innsbruckSpot, from: from, to: to, perDay: 4) }
        for (from, to) in rome { _ = trip(&lib, Fixture.Places.rome, from: from, to: to, perDay: 4) }
        _ = trip(&lib, Self.lisbonSpot, from: lisbon.0, to: lisbon.1, perDay: 3)
        let a = analysis(lib, places: places)
        func kept(_ s: Suggestions, _ level: PlaceLevel) -> [String] {
            s.withheld.filter { $0.kind == .placeCollection(level) }.map(\.title).sorted()
        }
        let standard = germanEngine().suggestions(for: a)
        // Innsbruck: 16 photos on two weekends, each one a trip album of its own (from five shots,
        // E30-58, R2), the town kept back. Rome: 48 on two trips, kept back since E30-116 because
        // those hold all its photos. Lisbon: 15 on one trip, that trip's album. Munich: home.
        #expect(kept(standard, .locality) == ["Innsbruck", "Rom"])
        #expect(!standard.open.contains { $0.kind == .placeCollection(.locality) })
        #expect(!standard.open.contains { $0.kind != .trip && ($0.title == "Innsbruck" || $0.title == "Lissabon") })
        #expect(standard.open.filter { $0.kind == .trip && $0.title.hasPrefix("Innsbruck") }.map(\.assetIDs.count) == [8, 8])
        #expect(kept(standard, .country) == ["Italien", "Österreich"])
        // The town has the id of the suggestion that made its album when 10 photos were enough.
        let before = germanEngine { $0.places.cityMinPhotos = 10 }.suggestions(for: a)
        let town = try #require((before.open + before.withheld).first { $0.title == "Innsbruck" })
        #expect(standard.withheld.first { $0.title == "Innsbruck" }?.id == town.id)
        // With countries on, the towns alone; with towns off no town, only the album of the two visits to Rome (E30-116).
        #expect(Set(germanEngine { $0.places.includesCountries = true }.suggestions(for: a).withheld.map(\.title)) == ["Innsbruck", "Rom"])
        let visits = germanEngine { $0.places.includesCities = false }.suggestions(for: a).withheld.filter { $0.kind == .placeCollection(.locality) }
        #expect(visits.map(\.title) == ["Rom"] && visits.allSatisfy { $0.madeOfTrips == true })
    }
}
