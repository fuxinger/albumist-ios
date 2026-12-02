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
