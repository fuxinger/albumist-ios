#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistMap
import AlbumistStore

/// One pass of the big self-test: reads the library as the app does, looks at it with the rules and makes the report. It writes
/// nothing, neither in Photos nor in Albumist's database, and runs away from the main thread. Cancelling its task stops it soon; what
/// was not looked at then says so, and nothing is kept.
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
        /// The iPhone's own map of the countries.
        var map: OfflineWorldMap?
    }

    enum Stage: String, Sendable, CaseIterable {
        /// The library is read and worked out as for the overview.
        case reading
        case rules
        /// The trips are found again on changed copies.
        case detection
        case report

        /// Where a pass stands when `part` of this step is done, 0 to 1: the trips take nearly all of the time.
        func fraction(_ part: Double) -> Double {
            let (start, length) = switch self {
            case .reading: (0.0, 0.05)
            case .rules: (0.05, 0.1)
            case .detection: (0.15, 0.8)
            case .report: (0.95, 0.05)
            }
            return start + length * min(max(part, 0), 1)
        }
    }

    /// The library is empty or was never analysed: nothing to check.
    struct NothingToCheck: Error {}

    var pipeline: AnalysisPipeline
    var store: AlbumistStore
    /// The iPhone got hot: the detections stop, and the report says so.
    var tooHot: @Sendable () -> Bool = { false }

    /// `progress`: the stage and how much of it is done, 0 to 1.
    func run(_ surroundings: Surroundings, made: Date = Date(),
             progress: @escaping @Sendable (Stage, Double) -> Void = { _, _ in }) async throws -> OwnerReport {
        progress(.reading, 0)
        guard let snapshot = try await pipeline.latestProposals() else { throw NothingToCheck() }
        let library = try await pipeline.derivedLibrary(snapshot: snapshot, settings: surroundings.settings, managed: surroundings.managed,
                                                        scope: surroundings.scope, ownAlbums: Set(surroundings.managed.map(\.albumID)))
        guard !library.facts.isEmpty else { throw NothingToCheck() }
        let corrections = try await pipeline.tripCorrections(), answers = try await pipeline.recurringPlaceAnswers()
        let home = try await pipeline.homeSettings(), overrides = try await store.overrides()
        var calendar = Calendar.albumistDefault
        calendar.timeZone = try await pipeline.homeTimeZone()
        // As the pass of the night has it (`AnalysisPipeline.nightInput`): the photos of the database, not those of the facts.
        let detection = surroundings.settings.enabledAreas.contains(.trips)
            ? SelfCheckDetection(assets: try await store.allAssets(), configuration: surroundings.settings.trips.advanced, calendar: calendar,
                                 corrections: corrections, answers: answers, home: home) : nil
        let owned = OwnerLibrary(
            facts: library.facts, snapshot: snapshot, overrides: overrides, corrections: corrections, answers: answers, home: home,
            detectedHome: try await pipeline.detectedHome()?.center, settings: surroundings.settings, scope: snapshot.scope,
            renamed: surroundings.renamed, albums: library.inventory.albums.count,
            numbers: surroundings.numbers + Self.numbers(of: library)
        )
        try Task.checkCancellation()
        let input = SelfCheckInput(library, snapshot: snapshot, settings: surroundings.settings, kept: Self.kept(snapshot, trips: library.trips),
                                   calendar: calendar)
        let trips = library.trips, tooHot = tooHot, count = library.travelCount
        let work = Task.detached(priority: .utility) { () throws -> OwnerReport in
            let numbers = OwnerNumbers(owned)
            progress(.rules, 0)
            let started = ContinuousClock.now
            guard let found = SelfCheck.findings(in: input, stoppingWhen: { Task.isCancelled }) else { throw CancellationError() }
            var checks = OwnerChecks.rules(found, numbers: numbers, seconds: (started.duration(to: .now) / .milliseconds(1)).rounded() / 1_000)
            progress(.detection, 0)
            if let detection {
                checks += OwnerChecks.detection(detection, stored: Set(trips.map { Set($0.geotaggedAssetIDs) }), stoppingWhen: { Task.isCancelled || tooHot() },
                                                progress: { progress(.detection, Double($0) / Double(OwnerChecks.changes.count + 1)) })
            } else {
                checks += OwnerChecks.noDetection(because: .tripsOff)
            }
            try Task.checkCancellation()
            progress(.report, 0)
            let counted = MapInput.countedTrips(shown: snapshot.proposals, dismissed: snapshot.dismissed)
            let countries = OwnerCountries(facts: owned.facts, count: count, counted: counted, least: owned.settings.trips.advanced.minPhotos,
                                           map: surroundings.map)
            return OwnerReport(owned, numbers: numbers, checks: checks, countries: countries, diagnosis: surroundings.diagnosis, app: surroundings.app,
                               made: made)
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    /// Trips kept as the user chose them, which are none of today's (`AnalysisPipeline.selfCheck(afterRunOn:)` does the same).
    static func kept(_ snapshot: ProposalSnapshot, trips: [Trip]) -> Set<AlbumistID> {
        let today = Set(trips.map(\.id))
        return Set(snapshot.proposals.lazy.filter { $0.kind == .trip && !today.contains($0.id) }.map(\.id))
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
