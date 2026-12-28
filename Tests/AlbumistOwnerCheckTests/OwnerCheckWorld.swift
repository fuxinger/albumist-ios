import Foundation
import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistStore
import AlbumistTestSupport
import AlbumistWorldMap

/// An analysed library with everything planted that must never be in the report (`secrets`): the big self-test of Fuchs' own builds
/// (A226, A228) reads it as the app does.
struct OwnerCheckWorld {
    let store: AlbumistStore
    let reader: InMemoryLibraryReader
    let pipeline: AnalysisPipeline
    var settings: OrganizationSettings
    var managed: [ManagedAlbumState] = []
    let assets: [AssetSnapshot]

    /// What only the user knows or what says something about a picture, each a word of its own.
    static let secrets = ["asset-", "GEHEIM_0815", "Kontoauszug", "Hüttengaudi", "Dolce Vita", "Uroma", "Schwiegermutter", "burst-key", "album-key",
                          "Notizzettel", "Rechnung", "IBAN"]

    /// A year in Munich with ten photos of two days in Rome and in Sydney, a day in Florence, a screenshot, a burst, a video, photos of
    /// letters, one without a date and one without a place.
    static func library() -> [AssetSnapshot] {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-01", to: "2025-12-30", at: Fixture.Places.munichHome, everyNthDay: 2,
                      skipping: [("2025-04-30", "2025-05-08"), ("2025-06-10", "2025-06-12"), ("2025-08-01", "2025-08-12")])
        builder.daily(from: "2025-05-03", to: "2025-05-04", at: Fixture.Places.rome, perDay: 5)
        builder.daily(from: "2025-08-05", to: "2025-08-06", at: Fixture.Places.sydney, perDay: 5)
        for minute in 0..<6 { _ = builder.photo(at: Fixture.date("2025-06-11 12:00") + Double(minute) * 600, Fixture.Places.florence) }
        _ = builder.photo(at: Fixture.date("2025-07-01 12:00"), nil, subtypes: .screenshot, filename: "GEHEIM_0815.PNG")
        _ = builder.photo(at: Fixture.date("2025-07-02 12:00"), Fixture.Places.munichHome, kind: .video, subtypes: .slowMotion)
        var assets = builder.assets
        for index in 0..<4 { assets[index].burstIdentifier = index < 2 ? "burst-key-A" : "burst-key-B" }
        for index in assets.indices { assets[index].originalFilename = assets[index].originalFilename ?? "GEHEIM_0815_\(index).JPG" }
        assets[5].locationAccuracy = 12.4
        for page in 0..<12 {
            assets.append(AssetSnapshot(id: AssetID("asset-letter-\(page)"), creationDate: Fixture.date("2025-07-03 12:00") + Double(page) * 60,
                                        location: Fixture.Places.munichHome, pixelWidth: 2_000, pixelHeight: 3_000,
                                        originalFilename: "GEHEIM_0815_letter.HEIC"))
        }
        assets.append(AssetSnapshot(id: "asset-undated", location: Fixture.Places.munichHome, pixelWidth: 2_000, pixelHeight: 3_000))
        return assets
    }

    /// `decided`: the user decided things and gave names; the analysis ran again after that.
    init(_ assets: [AssetSnapshot] = Self.library(), storeURL: URL? = nil, decided: Bool = false) async throws {
        self.assets = assets
        store = try AlbumistStore(url: storeURL)
        let album = CollectionSnapshot(id: "album-key-1", title: "Hüttengaudi", kind: .userAlbum, assetIDs: Set(assets.prefix(9).map(\.id)))
        reader = InMemoryLibraryReader(assets: assets, inventory: CollectionInventory([album]))
        settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.enabledAreas.formUnion([.documents, .chronology])
        let time = ManualTime()
        pipeline = AnalysisPipeline(
            store: store, reader: reader,
            analyzer: FakeContentAnalyzer(labels: {
                $0.id.rawValue.hasPrefix("asset-letter") ? [LabelScore("document", 0.95), LabelScore("Notizzettel", 0.9)] : []
            }, text: { _ in "Rechnung Nr. 4711 Kontoauszug der Schwiegermutter IBAN DE89 3704 0044 0532 0130 00 Betrag 12,50 EUR" }),
            geocoder: FakeGeocoder(), map: try WorldMapResource.load(), conditions: FakeConditions(), settings: settings,
            calendar: Fixture.calendar, time: time.source, batchSize: 200, now: { Fixture.date("2026-01-05 12:00") }
        )
        guard try await pipeline.run().isComplete else { throw NotAnalysed() }
        if decided { try await decide() }
    }

    struct NotAnalysed: Error {}

    private static func found<T>(_ value: T?) throws -> T {
        guard let value else { throw NotAnalysed() }
        return value
    }

    /// What a user decides, with names of their own.
    private func decide() async throws {
        let rome = try await trip(in: "Rom"), sydney = try await trip(notIn: ["Rom"])
        try await store.setValue([rome.id: "Dolce Vita"], forKey: AnalysisPipeline.Key.titles)
        try await store.addOverride(UserOverride(scope: .assetInSource(try Self.found(rome.assetIDs.first), rome.id), decision: .neverAdd))
        try await store.addOverride(UserOverride(scope: .assetInSource(assets[0].id, AlbumistID("gone")), decision: .neverAdd))
        try await store.addOverride(UserOverride(scope: .source(sydney.id), decision: .rejectProposal))
        try await store.addOverride(UserOverride(scope: .source(AlbumistID("gone")), decision: .doNotRecreateAlbum))
        _ = try await store.ignoreAssets([assets[7].id])
        let munich = PlaceComponents(isoCountryCode: "DE", country: "Germany", locality: "München")
        let answer = PlaceAnswer(id: AlbumistID("answer"), center: Fixture.Places.lakeVillage, oftenHere: true, name: "Hüttengaudi",
                                 answeredAt: Fixture.date("2026-01-05 12:00"), label: "Uroma")
        try await pipeline.setHomeChange(home: HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Fixture.Places.munichHome, components: munich)),
                                         places: RecurringPlaceAnswers(places: [answer]))
        guard try await pipeline.run().isComplete else { throw NotAnalysed() }
    }

    /// The photos as a pass has them.
    func facts() async throws -> [AssetFacts] {
        try await pipeline.derivedLibrary(snapshot: Self.found(try await pipeline.latestProposals()), settings: settings, managed: [], scope: .all,
                                          ownAlbums: []).facts
    }

    func trips() async throws -> [AlbumProposal] {
        let trips = try await pipeline.latestProposals()?.proposals.filter { $0.kind == .trip } ?? []
        return trips.sorted { ($0.dateRange?.start ?? .distantPast) < ($1.dateRange?.start ?? .distantPast) }
    }

    private func trip(in town: String) async throws -> AlbumProposal { try Self.found(try await trips().first { $0.title.contains(town) }) }
    private func trip(notIn towns: [String]) async throws -> AlbumProposal {
        try Self.found(try await trips().last { trip in !towns.contains { trip.title.contains($0) } })
    }

    var work: OwnerCheckWork { OwnerCheckWork(pipeline: pipeline, store: store) }

    static let app = OwnerReport.App(version: "1.0 (7)", commit: "0123456789ab", device: "iPhone19,1", system: "27.2", language: "de")
    static let made = Fixture.date("2026-01-05 13:00")

    func surroundings() -> OwnerCheckWork.Surroundings {
        .init(app: Self.app, diagnosis: ["one line", "and another"], numbers: [.init(name: "screen photos", count: assets.count)],
              settings: settings, managed: managed, renamed: 1)
    }

    func report() async throws -> OwnerReport { try await work.run(surroundings(), made: Self.made) }
}
