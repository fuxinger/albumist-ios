import Foundation
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A library of 900 real photos of `AlbumRuleReference` with a date each (`Fixtures/AlbumRule/bibliothek.json`): what the motif albums
/// were until E30-149 and what they have to be now, worked out without the app's code.
struct AlbumRuleLibrary {
    let file: AlbumRuleLibraryFile
    let assets: [AssetSnapshot]
    let contents: [AssetID: ContentAnalysis]

    static func stored() throws -> AlbumRuleLibrary { try AlbumRuleLibrary() }

    private init() throws {
        file = try JSONDecoder().decode(AlbumRuleLibraryFile.self, from: AlbumRuleReference.file("bibliothek.json"))
        let photos = Dictionary(uniqueKeysWithValues: try AlbumRuleReference.stored().photos.map { ($0.nr, $0.content) })
        // Two or three photos a day, hours apart.
        assets = file.photos.enumerated().map { index, photo in
            AssetSnapshot(id: AssetID(photo.id), kind: .image, creationDate: Fixture.date("\(photo.day) \(9 + index / 336 * 4):00"),
                          pixelWidth: 4032, pixelHeight: 3024)
        }
        contents = Dictionary(uniqueKeysWithValues: file.photos.map { (AssetID($0.id), photos[$0.nr] ?? ContentAnalysis()) })
    }

    /// The facts by the learned rule, or by the one until E30-149.
    func facts(before: Bool = false) -> [AssetFacts] {
        assets.map { asset in
            let labels = (contents[asset.id]?.labels ?? []).map { (identifier: $0.identifier, confidence: $0.confidence) }
            return AssetFacts(asset: asset, categories: before ? ImageTaxonomy.categoriesByOwnLabels(from: labels) : ImageTaxonomy.categories(from: labels))
        }
    }

    /// The photos surely of a motif, by either rule.
    func photos(of motif: String, before: Bool = false) -> Set<AssetID> {
        Set(facts(before: before).filter { ($0.categories[motif] ?? .uncertain) >= .likely }.map(\.id))
    }

    static func id(_ motif: String) -> AlbumistID { .stable("category", motif) }

    /// The suggestion for a motif as a build before E30-149 made it, however few its photos.
    func suggestionBefore(_ motif: String) -> AlbumProposal {
        let labels = Labels(.german), category = ImageTaxonomy.byID[motif]!, photos = photos(of: motif, before: true)
        return AlbumProposal(id: Self.id(motif), kind: .imageCategory(motif), title: labels.name(category),
                             folderPath: [labels.folder(for: .imageCategories)], assetIDs: photos, reliability: .likely,
                             reasons: [.recognizedContent(count: photos.count, label: labels.name(category))])
    }

    /// The library in the app. `albums`: what already lies in Photos.
    func world(albums: [CollectionSnapshot] = [], settings: OrganizationSettings = Self.german,
               conditions: FakeConditions = FakeConditions(), analyzer: FakeContentAnalyzer? = nil) throws -> DecisionLifecycleTests.World {
        let contents = contents, initial = CollectionInventory(albums), all = Set(assets.map(\.id))
        let store = try AlbumistStore(url: nil), reader = InMemoryLibraryReader(assets: assets, inventory: initial)
        let pipeline = AnalysisPipeline(
            store: store, reader: reader, analyzer: analyzer ?? FakeContentAnalyzer(labels: { contents[$0.id]?.labels ?? [] }),
            geocoder: FakeGeocoder(), map: DecisionLifecycleTests.map, conditions: conditions, settings: settings, calendar: Fixture.calendar,
            time: ManualTime().source, batchSize: 100)
        return DecisionLifecycleTests.World(store: store, reader: reader, library: InMemoryPhotoLibrary(assets: all, collections: albums), pipeline: pipeline,
                                            rome: [], paris: [], all: all, initial: initial)
    }

    static var german: OrganizationSettings {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        return settings
    }
}

struct AlbumRuleLibraryFile: Decodable {
    var photos: [AlbumRuleLibraryEntry]
    var today: AlbumRuleLibrarySide
    var new: AlbumRuleLibrarySide
    var existingAlbums: [String: AlbumRuleLibraryAlbum]
}

/// What one rule makes of the library.
struct AlbumRuleLibrarySide: Decodable {
    /// Motif → its photos, for those with enough of them.
    var enough: [String: Int]
    var suggested: [String]
    /// The motifs suggested once this one has its album.
    var suggestedWithAnAlbumOf: [String: [String]]?
}

/// An album with the photos of the rule until E30-149, and what the learned one suggests for it.
struct AlbumRuleLibraryAlbum: Decodable {
    var had: Int, suggested: Int, added: Int, removed: Int, after: Int
}

struct AlbumRuleLibraryEntry: Decodable {
    var id: String, nr: Int, day: String

    init(from decoder: any Decoder) throws {
        var values = try decoder.unkeyedContainer()
        id = try values.decode(String.self)
        nr = try values.decode(Int.self)
        day = try values.decode(String.self)
    }
}

extension ProposalSnapshot {
    /// The motifs suggested now.
    var motifs: Set<String> {
        Set(proposals.compactMap { if case .imageCategory(let id) = $0.kind { id } else { nil } })
    }

    func motif(_ id: String) -> AlbumProposal? { proposals.first { $0.kind == .imageCategory(id) } }
}
