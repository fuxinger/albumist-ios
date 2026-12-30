#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistMap
import AlbumistStore

/// One pass of the big self-test: reads the library as the app does, looks at it with the rules, tries edits on a copy of the database
/// (`OwnerEdits`) and makes the report. It writes nothing, neither in Photos nor in Albumist's database, and runs away from the main
/// thread. Cancelling its task stops it soon; what was not looked at then says so, and nothing is kept.
struct OwnerCheckWork: Sendable {
    /// What only the app knows, taken as the pass begins.
    struct Surroundings: Sendable {
        var app: OwnerReport.App
        var diagnosis: [String] = []
        /// The numbers on screen right now.
        var numbers: [OwnerReport.Count] = []
        var settings = OrganizationSettings()
        var managed: [ManagedAlbumState] = []
        var scope: OrganizationScope = .all
        var renamed = 0
        /// The names the user gave places, as the search knows them: none of them is in the report.
        var placeNames: [NamedPlace] = []
        /// The iPhone's own map of the countries.
        var map: OfflineWorldMap?
        /// What each view of the app says of each trip; nil: nobody asked them, and the report says nothing of it.
        var views: [AlbumistID: [TripFigures]]?
        /// The edits to try; nil: none, and the report says nothing of them.
        var edits: Edits?
        /// The films that played so far; nil: none, and the report says nothing of them.
        var films: [OwnerFilm]?
        /// The pages that were opened so far; nil: none, and the report says nothing of them.
        var screens: [OwnerScreen]?
        /// The covers and film photos to read again; nil: none, and the report says nothing of them.
        var pictures: OwnerPictures?
        /// Draws a made-up paper and reads it as the analysis does; nil: the report says nothing of it.
        var readsPaper: (@Sendable (OwnerPaper) async throws -> String)?
        /// Apple's prints of a photo, the whole picture and its parts (`OwnerRooms`); none: it has none. nil: the report says nothing of rooms.
        var rooms: (@Sendable (AssetID) async throws -> [PhotoPrint])?
        /// When Photos says that each of these came into the library; nil: the report says nothing of it.
        var added: (@Sendable ([AssetID]) async throws -> [AssetID: Date])?
        /// What the last trial with real albums found; nil: this build made none.
        var albums: OwnerAlbumTrial.Outcome?
        var answers = OwnerAnswers()
        /// What each step did with the memory, asked at the end (`OwnerMemoryLog`); nil: the report says nothing of it.
        var memory: (@Sendable () -> [String])?
    }

    /// Which edits are tried and how long.
    struct Edits: Sendable {
        /// Goes on where the last pass ended, so each one tries others.
        var firstSeed = 1
        var seconds: Double
        var most = Int.max
        var folder = OwnerCopy.usualFolder
        /// The tests' own.
        var calendar = Calendar.albumistDefault
        var now: @Sendable () -> Date = { Date() }
    }

    enum Stage: String, Sendable, CaseIterable {
        /// The library is read and worked out as for the overview.
        case reading
        case rules
        /// The trips are found again on changed copies.
        case detection
        /// Trips are split, merged and taken apart on a copy. Before the photos: reading those takes most of the room (4.5 of about 7 GB of
        /// addresses on 30.12.2026), and nothing was left for this (BEFUNDE Z803).
        case edits
        /// A few photos of rooms are compared, small, so before the large ones.
        case rooms
        /// The photos shown as covers and in films are read once more, large.
        case pictures
        case report

        /// Where a pass stands when `part` of this step is done, 0 to 1: the trips, the photos and the edits take nearly all of the time.
        func fraction(_ part: Double) -> Double {
            let (start, length) = switch self {
            case .reading: (0.0, 0.05)
            case .rules: (0.05, 0.1)
            case .detection: (0.15, 0.25)
            case .edits: (0.4, 0.22)
            case .rooms: (0.62, 0.03)
            case .pictures: (0.65, 0.3)
            case .report: (0.95, 0.05)
            }
            return start + length * min(max(part, 0), 1)
        }
    }

    /// The library is empty or was never analysed: nothing to check.
    struct NothingToCheck: Error {}

    var pipeline: AnalysisPipeline
    var store: AlbumistStore
    /// The iPhone got hot, or iOS has little memory left for the app: what can stop does, and the report says why.
    var halts: @Sendable () -> OwnerStop.Reason? = { nil }

    /// `progress`: the stage and how much of it is done, 0 to 1.
    func run(_ surroundings: Surroundings, made: Date = Date(),
             progress: @escaping @Sendable (Stage, Double) -> Void = { _, _ in }) async throws -> OwnerReport {
        progress(.reading, 0)
        guard let snapshot = try await pipeline.latestProposals() else { throw NothingToCheck() }
        let library = try await pipeline.derivedLibrary(snapshot: snapshot, settings: surroundings.settings, managed: surroundings.managed,
                                                        scope: surroundings.scope, ownAlbums: Set(surroundings.managed.map(\.albumID)))
        guard !library.facts.isEmpty else { throw NothingToCheck() }
        let owned = try await owned(library, snapshot, surroundings)
        var calendar = Calendar.albumistDefault
        calendar.timeZone = try await pipeline.homeTimeZone()
        // As the pass of the night has it (`AnalysisPipeline.nightInput`): the photos of the database, not those of the facts.
        let detection = surroundings.settings.enabledAreas.contains(.trips)
            ? SelfCheckDetection(assets: try await store.allAssets(), configuration: surroundings.settings.trips.advanced, calendar: calendar,
                                 corrections: owned.corrections, answers: owned.answers, home: owned.home) : nil
        try Task.checkCancellation()
        let input = SelfCheckInput(library, snapshot: snapshot, settings: surroundings.settings,
                                   kept: await pipeline.suggestionsKept(in: snapshot, trips: library.trips), calendar: calendar)
        let trips = library.trips, stop = OwnerStop(halts), count = library.travelCount, store = store
        let home = Self.home(owned.home, detected: owned.detectedHome, at: made)
        let around = TakenOutCheck.Surroundings(albums: library.inventory, home: home, calendar: calendar)
        let work = Task.detached(priority: .utility) { () async throws -> OwnerReport in
            let numbers = OwnerNumbers(owned)
            progress(.rules, 0)
            let started = ContinuousClock.now
            guard let found = SelfCheck.findings(in: input, stoppingWhen: { Task.isCancelled }) else { throw CancellationError() }
            var checks = OwnerChecks.rules(found, numbers: numbers, seconds: (started.duration(to: .now) / .milliseconds(1)).rounded() / 1_000)
            checks += OwnerSameNumbers.checks(library, snapshot, with: around, numbers: numbers) + OwnerSameNumbers.views(surroundings.views, numbers: numbers)
            checks += stop.named(Self.searches(library, names: surroundings.placeNames, home: owned.home, now: made, stoppingWhen: stop.isNow))
            try Task.checkCancellation()
            progress(.detection, 0)
            checks += stop.named(Self.detected(detection, trips: trips, stoppingWhen: stop.isNow, progress: { progress(.detection, $0) }))
            try Task.checkCancellation()
            if let tried = await Self.tried(on: store, surroundings, trips: trips, stoppingWhen: stop.isNow, progress: { progress(.edits, $0) }) {
                checks += stop.named(tried.outcome.checks(numbers, seconds: tried.seconds))
            }
            try Task.checkCancellation()
            let rooms = try await Self.rooms(surroundings, owned, trips: trips, home: home, store: store, stoppingWhen: stop.isNow,
                                             progress: { progress(.rooms, $0) })
            _ = stop.named([])
            try Task.checkCancellation()
            let pictures = await Self.pictures(surroundings, facts: owned.facts, numbers: numbers, stoppingWhen: stop.isNow,
                                               progress: { progress(.pictures, $0) })
            checks += stop.named(pictures.checks)
            try Task.checkCancellation()
            progress(.report, 0)
            let counted = MapInput.countedTrips(shown: snapshot.proposals, dismissed: snapshot.dismissed)
            let countries = OwnerCountries(facts: owned.facts, count: count, counted: counted, least: owned.settings.trips.advanced.minPhotos,
                                           map: surroundings.map, precision: try await store.places().compactMapValues(\.precisionMeters))
            let films = surroundings.films ?? [], screens = surroundings.screens ?? []
            checks += OwnerFilm.checks(films, numbers: numbers) + OwnerScreen.checks(screens, numbers: numbers)
            checks += (surroundings.albums?.checks ?? []) + [surroundings.answers.check(numbers)].compactMap { $0 }
            return OwnerReport(owned, numbers: numbers, checks: checks, countries: countries, films: OwnerReport.Film.all(films, numbers: numbers),
                               screens: OwnerReport.Screen.all(screens, numbers: numbers), pictures: pictures.found,
                               diagnosis: try await Self.diagnosis(surroundings, owned.facts, trips, count) + rooms, app: surroundings.app, made: made)
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    private static func diagnosis(_ surroundings: Surroundings, _ facts: [AssetFacts], _ trips: [Trip], _ count: TravelCount) async throws -> [String] {
        // Those of the pass until now, in place of those from its beginning.
        let diagnosis = surroundings.memory.map { lines in surroundings.diagnosis.filter { !$0.hasPrefix(OwnerMemoryLog.mark) } + lines() }
            ?? surroundings.diagnosis
        guard let added = surroundings.added else { return diagnosis }
        var dates: [AssetID: Date] = [:], came = ["photos added later than taken: Photos did not say"]
        do {
            dates = try await added(facts.map(\.id))
            came = OwnerArrivals(facts, trips: trips, added: dates).lines
        } catch { try Task.checkCancellation() }
        return diagnosis + came + OwnerFileNumbers(facts, trips: trips, countries: Set(count.countryCodes), added: dates).lines
    }

    /// The search page's own index (`AppModel.searchIndex`), asked for each country, town, month and year.
    private static func searches(_ library: DerivedLibrary, names: [NamedPlace], home: HomeSettings, now: Date,
                                 stoppingWhen stop: @Sendable () -> Bool) -> [OwnerReport.CheckResult] {
        let index = SearchIndex(facts: library.facts, inventory: library.inventory, namedPlaces: names, home: home)
        return OwnerSearches(library.facts, calendar: .albumistDefault).checks(in: index, now: now, stoppingWhen: stop)
    }

    /// The trips found once more; nil: „Reisen“ is off.
    private static func detected(_ detection: SelfCheckDetection?, trips: [Trip], stoppingWhen stop: @Sendable () -> Bool,
                                 progress: @Sendable (Double) -> Void) -> [OwnerReport.CheckResult] {
        guard let detection else { return OwnerChecks.noDetection(because: .tripsOff) }
        return OwnerChecks.detection(detection, stored: Set(trips.map { Set($0.geotaggedAssetIDs) }), stoppingWhen: stop,
                                     progress: { progress(Double($0) / Double(OwnerChecks.changes.count + 1)) })
    }

    /// The made-up papers, then the covers and film photos read large; nil: none to read.
    private static func pictures(_ surroundings: Surroundings, facts: [AssetFacts], numbers: OwnerNumbers, stoppingWhen stop: @escaping @Sendable () -> Bool,
                                 progress: @escaping @Sendable (Double) -> Void) async -> OwnerPictures.Looked {
        progress(0)
        var papers: [OwnerReport.CheckResult] = []
        if let read = surroundings.readsPaper { papers = await OwnerPaper.checks(reading: read, stoppingWhen: stop) }
        guard let pictures = surroundings.pictures else { return .init(checks: papers) }
        let begun = ContinuousClock.now, kept = await pictures.looked(stoppingWhen: stop, progress: progress)
        // Also where iOS held the app in the background: its clock goes on.
        let isOver = begun.duration(to: .now) >= .seconds(pictures.seconds)
        var looked = OwnerPictures.checks(pictures.shown, kept, facts: facts, numbers: numbers, isOver: isOver)
        looked.checks = papers + looked.checks
        return looked
    }

    /// The library with what the user decided, as the report tells it.
    private func owned(_ library: DerivedLibrary, _ snapshot: ProposalSnapshot, _ surroundings: Surroundings) async throws -> OwnerLibrary {
        OwnerLibrary(
            facts: library.facts, snapshot: snapshot, overrides: try await store.overrides(), corrections: try await pipeline.tripCorrections(),
            answers: try await pipeline.recurringPlaceAnswers(), home: try await pipeline.homeSettings(),
            detectedHome: try await pipeline.detectedHome()?.center, settings: surroundings.settings, scope: snapshot.scope,
            renamed: surroundings.renamed, albums: library.inventory.albums.count, numbers: surroundings.numbers + Self.numbers(of: library)
        )
    }

    /// The edits tried on a copy, which is gone when this returns, and how long that took; nil: none are to be tried.
    private static func tried(on store: AlbumistStore, _ surroundings: Surroundings, trips: [Trip],
                              stoppingWhen stop: @escaping @Sendable () -> Bool,
                              progress: (Double) -> Void) async -> (outcome: OwnerEdits.Outcome, seconds: Double)? {
        guard let edits = surroundings.edits else { return nil }
        progress(0)
        let setting = OwnerCopy.Setting(settings: surroundings.settings, managed: surroundings.managed, map: surroundings.map, calendar: edits.calendar,
                                        now: edits.now, trips: trips.compactMap(\.geotaggedAssetIDs.first))
        let begun = ContinuousClock.now
        let outcome: OwnerEdits.Outcome
        do {
            guard setting.settings.enabledAreas.contains(.trips) else {
                return (.init(firstSeed: edits.firstSeed, why: SelfCheckKind.Skip.tripsOff.rawValue), 0)
            }
            let copy = try await OwnerCopy(of: store, in: edits.folder, setting: setting)
            defer { copy.remove() }
            outcome = await OwnerEdits.tried(on: copy, firstSeed: edits.firstSeed, seconds: edits.seconds, most: edits.most, stoppingWhen: stop,
                                             progress: progress)
        } catch {
            OwnerCopy.remove(edits.folder)
            outcome = .init(firstSeed: edits.firstSeed, why: error is OwnerCopy.NoSpace ? "no space for a copy" : "no copy could be made")
        }
        return (outcome, (begun.duration(to: .now) / .milliseconds(1)).rounded() / 1_000)
    }

    /// Where home is now: as the user says, else as found; nil: nowhere.
    static func home(_ settings: HomeSettings, detected: GeoCoordinate?, at date: Date) -> GeoCoordinate? {
        switch settings.home(at: date) {
        case .none: nil
        case .chosen(let place): place.center
        case .detected: detected
        }
    }

    /// The numbers worked out now, beside those on screen: both should be the same.
    static func numbers(of library: DerivedLibrary) -> [OwnerReport.Count] {
        let progress = library.status.progress
        return [("photos", progress.total), ("sorted", progress.fully), ("partly", progress.partially), ("unsorted", progress.unorganized),
                ("pending", progress.pending), ("ignored", progress.ignored), ("excluded", progress.excluded), ("in library", library.facts.count),
                ("trips", library.travelCount.trips.count), ("countries", library.travelCount.countries.count), ("towns", library.travelCount.towns.count)]
            .map { .init(name: "now " + $0.0, count: $0.1) }
    }
}
#endif
