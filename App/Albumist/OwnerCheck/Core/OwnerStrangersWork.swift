#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistMap
import AlbumistStore

/// Works out each stranger's library as if it were the only one on this iPhone (A243): the app's own analysis with what the iPhone said about the
/// pictures, on a database in memory, and then everything the big self-test checks. Nothing here knows Photos or Albumist's own database.
struct OwnerStrangersWork: Sendable {
    var strangers: OwnerStrangers
    var answers: [OwnerStrangers.Photo: OwnerStrangersAnswer]
    /// The iPhone's own map of the countries.
    var map: OfflineWorldMap?
    var app: OwnerReport.App
    var halts: @Sendable () -> OwnerStop.Reason? = { nil }
    /// Returns when the next library may begin (`OwnerStrangersWait`).
    var isReady: @Sendable () async throws -> Void = {}
    /// Told the number of each library as it begins, from 1: never its name.
    var begins: @Sendable (Int) -> Void = { _ in }

    struct Unfinished: Error {}

    /// `progress`: 0 to 1.
    func run(made: Date = Date(), stretches: [OwnerStrangersStretch] = [],
             progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> OwnerStrangersResult {
        var libraries: [OwnerStrangersResult.Library] = []
        let count = Double(strangers.libraries.count)
        for (index, library) in strangers.libraries.enumerated() {
            try await isReady()
            try Task.checkCancellation()
            begins(index + 1)
            do { libraries.append(try await worked(library) { progress((Double(index) + $0) / count) }) } catch {
                // Stopped in the middle, each part of it ends in its own way.
                try Task.checkCancellation()
                throw error
            }
        }
        return OwnerStrangersResult(id: strangers.id, made: made, app: app, libraries: libraries, stretches: stretches)
    }

    private func worked(_ library: OwnerStrangers.Library, progress: @escaping @Sendable (Double) -> Void) async throws -> OwnerStrangersResult.Library {
        let begun = ContinuousClock.now
        let own = Dictionary(uniqueKeysWithValues: answers.values.filter { $0.photo.library == library.id }.map { (AssetID($0.photo.id), $0) })
        let settings = Self.settings(library.library.settings), scope = library.library.settings.scopeYear.map(OrganizationScope.year) ?? .all
        let store = try AlbumistStore(url: nil), clock = strangers.clock, time = OwnerStrangersTime()
        var calendar = Calendar.albumistDefault
        // As the same libraries are worked out on Linux, wherever the iPhone is.
        calendar.timeZone = .gmt
        for asset in library.library.assets where asset.ignored || asset.excluded {
            try await store.addOverride(UserOverride(scope: .asset(AssetID(asset.id)), decision: asset.ignored ? .ignoreAsset : .excludeFromAnalysis))
        }
        let pipeline = AnalysisPipeline(
            store: store, reader: OwnerStrangersReader(assets: Self.assets(library.library, own)), analyzer: OwnerStrangersAnalyzer(answers: own),
            geocoder: OwnerStrangersGeocoder(library.library), map: map, conditions: OwnerStrangersConditions(), settings: settings, calendar: calendar,
            time: time.source, batchSize: 200, now: { clock }
        )
        guard try await pipeline.run(scope: scope).isComplete else { throw Unfinished() }
        let analysed = begun.duration(to: .now) / .seconds(1)
        progress(0.2)
        let work = OwnerCheckWork(pipeline: pipeline, store: store, halts: halts)
        let report = try await work.run(.init(app: app, settings: settings, scope: scope, map: map), made: clock) { stage, part in
            progress(0.2 + 0.8 * stage.fraction(part))
        }
        guard let snapshot = try await pipeline.latestProposals() else { throw Unfinished() }
        let derived = try await pipeline.derivedLibrary(snapshot: snapshot, settings: settings, managed: [], scope: scope, ownAlbums: [])
        return .init(id: library.id, photos: library.library.assets.map(\.id),
                     looks: own.values.sorted { $0.photo.id < $1.photo.id }.map(OwnerStrangersResult.Look.init),
                     suggestions: Self.suggestions(snapshot.proposals, facts: derived.facts, trips: derived.trips), report: report,
                     analysisSeconds: (analysed * 10).rounded() / 10)
    }

    // MARK: What the app shows of it

    /// Each suggestion with its photos, those its cover would try first, and what the trip's film shows (without the likeness of two photos, which
    /// needs the pictures).
    static func suggestions(_ proposals: [AlbumProposal], facts: [AssetFacts], trips: [Trip]) -> [OwnerStrangersResult.Suggestion] {
        let dates = Dictionary(facts.compactMap { f in f.asset.creationDate.map { (f.id, $0) } }) { first, _ in first }
        let ranks = PreviewRank.ranks(of: facts), covers = SuggestionCovers(dates: dates, ranks: ranks, facts: FactsByID(facts))
        let tripOf = Dictionary(facts.compactMap { f in f.tripID.map { (f.id, $0) } }) { first, _ in first }
        let own = Dictionary(grouping: facts.filter { $0.tripID != nil }) { $0.tripID ?? AlbumistID("") }
        let map = MapSummary.make(MapInput(facts: facts, trips: trips)).summary
        return proposals.map { proposal in
            var film: OwnerStrangersResult.Film?
            if proposal.kind == .trip, let id = proposal.assetIDs.lazy.compactMap({ tripOf[$0] }).first, let geometry = map.trip(id)?.geometry {
                let photos = TripPhotos.collect(geometry: geometry, ownFacts: own[id] ?? [], looks: true)
                let journey = FilmJourney(geometry: geometry, photos: photos, choices: 3)
                film = .init(plays: TripFilm(geometry: geometry, ownFacts: own[id] ?? []).kind == .film,
                             places: geometry.places.count, stops: journey.direction.stops.count,
                             shown: journey.shownPhotos.map(\.rawValue), left: photos.unfit.count)
            }
            return .init(kind: String(describing: proposal.kind), title: proposal.title, photos: proposal.assetIDs.map(\.rawValue).sorted(),
                         covers: covers.candidates(of: proposal).prefix(5).map(\.rawValue), film: film)
        }
    }

    // MARK: The list as the app reads it

    static func assets(_ library: OwnerReport.Library, _ answers: [AssetID: OwnerStrangersAnswer]) -> [AssetSnapshot] {
        let instants = ISO8601DateFormatter()
        return library.assets.map { photo in
            let id = AssetID(photo.id), kinds: [String: MediaKind] = ["photo": .image, "video": .video]
            let subtypes: [String: MediaSubtypes] = ["screenshot": .screenshot, "live": .livePhoto, "screen_recording": .screenRecording]
            // The shape is the picture's, the size a camera's: the pictures of the list are small copies.
            let shape = answers[id].flatMap { $0.width > 0 && $0.height > 0 ? ($0.width * 8, $0.height * 8) : nil } ?? (4_032, 3_024)
            return AssetSnapshot(id: id, kind: kinds[photo.kind] ?? .image, subtypes: photo.subtypes.reduce(into: []) { $0.formUnion(subtypes[$1] ?? []) },
                                 creationDate: photo.capturedAt.flatMap(instants.date(from:)),
                                 location: photo.location.map { GeoCoordinate(latitude: $0.lat, longitude: $0.lon) },
                                 locationAccuracy: photo.location?.accuracy, pixelWidth: shape.0, pixelHeight: shape.1)
        }
    }

    /// As the export of the same libraries on Linux has them (`WorldExportTests.settings`), so that both can be compared.
    static func settings(_ s: OwnerReport.Settings) -> OrganizationSettings {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        for (area, isOn) in [(OrganizationArea.trips, s.trips), (.places, s.cities), (.chronology, s.months)] {
            if isOn { settings.enabledAreas.insert(area) } else { settings.enabledAreas.remove(area) }
        }
        settings.places.includesCities = s.cities
        if s.months, !settings.chronology.levels.contains(.month) { settings.chronology.levels.append(.month) }
        settings.frequentPlaces.suggestHome = s.homeAlbum
        let areas: [String: OrganizationArea] = ["trips": .trips, "cities": .places, "months": .chronology]
        settings.primaryAreas = Set(s.mainAreas.compactMap { areas[$0] })
        return settings
    }
}

// MARK: What the analysis is given in place of the iPhone

/// The list in place of Photos.
struct OwnerStrangersReader: PhotoLibraryReading {
    var assets: [AssetSnapshot]

    func access() async -> LibraryAccess { .full }
    func fetchAssets(includeHidden: Bool, knownDetails: [AssetID: Date]) async throws -> [AssetSnapshot] { assets }
    func currentInventory() async throws -> CollectionInventory { CollectionInventory() }
}

/// The answers this iPhone gave before, in place of Vision.
struct OwnerStrangersAnalyzer: ContentAnalyzing {
    var answers: [AssetID: OwnerStrangersAnswer]

    func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
        guard let answer = answers[asset.id], answer.problem == nil else { throw AnalysisError.unreadable }
        var analysis = answer.analysis
        if !request.classify { analysis.labels = [] }
        return analysis
    }

    func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
        guard let text = answers[asset.id]?.text else { throw AnalysisError.unreadable }
        return TextAnalysis(text: text.words, barcodePayloads: text.codes, openCode: text.openCode, source: .original)
    }

    func previewShowsNoText(_ asset: AssetSnapshot) async throws -> Bool {
        guard let nothing = answers[asset.id]?.text?.nothingOnPreview else { throw AnalysisError.unreadable }
        return nothing
    }
}

/// The names in the list in place of Apple's map service: no place of a stranger is ever asked for. Places by a grid of a hundredth of a degree;
/// more than a kilometre from every photo there is no answer.
struct OwnerStrangersGeocoder: ReverseGeocoding {
    private struct Cell: Hashable {
        var lat: Int
        var lon: Int
    }

    private var cells: [Cell: [(place: GeoCoordinate, name: PlaceComponents)]] = [:]

    init(_ library: OwnerReport.Library) {
        var known: Set<GeoCoordinate> = []
        for place in library.assets.compactMap(\.location) {
            let at = GeoCoordinate(latitude: place.lat, longitude: place.lon)
            guard place.city != nil || place.country != nil || place.timezone != nil, known.insert(at).inserted else { continue }
            let iso = place.country.flatMap { $0.count == 2 && $0.allSatisfy(\.isUppercase) ? $0 : nil }
            cells[Self.cell(at), default: []].append((at, PlaceComponents(isoCountryCode: iso, country: iso == nil ? place.country : nil, locality: place.city,
                                                                          timeZoneIdentifier: place.timezone)))
        }
    }

    private static func cell(_ at: GeoCoordinate) -> Cell {
        Cell(lat: Int((at.latitude * 100).rounded(.down)), lon: Int((at.longitude * 100).rounded(.down)))
    }

    func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
        let middle = Self.cell(coordinate)
        let near = (-1...1).flatMap { lat in (-1...1).flatMap { lon in cells[Cell(lat: middle.lat + lat, lon: middle.lon + lon)] ?? [] } }
        let nearest = near.map { (GeoMath.distance(coordinate, $0.place), $0.name) }.min { $0.0 < $1.0 }
        return nearest.flatMap { $0.0 <= 1_000 ? $0.1 : nil }
    }
}

/// Whether the iPhone may go on was asked before; the pause between two questions to the map service, which this one does not need, is no time.
struct OwnerStrangersConditions: AnalysisConditions {
    func pauseReason() async -> PauseReason? { nil }
    func isOnWiFi() async -> Bool { true }
}

final class OwnerStrangersTime: @unchecked Sendable {
    private let lock = NSLock()
    private var now = Duration.zero

    var source: TimeSource {
        TimeSource(elapsed: { self.lock.withLock { self.now } }, sleep: { pause in
            try Task.checkCancellation()
            self.lock.withLock { self.now += pause }
        })
    }
}
#endif
