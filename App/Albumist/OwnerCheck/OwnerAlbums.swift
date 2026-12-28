#if ALBUMIST_OWNER
import Foundation
import Observation
import AlbumistCore
import AlbumistStore

/// The trial with real albums on Fuchs' iPhone (`OwnerAlbumTrial`): only after his tap and his yes, never by itself. iOS asks once more before
/// the test albums go.
@MainActor @Observable
final class OwnerAlbums {
    static let shared = OwnerAlbums()

    enum State: Equatable { case resting, running, tidying }

    private(set) var state = State.resting
    private(set) var last: OwnerAlbumTrial.Outcome?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let journal: @Sendable () throws -> AlbumistStore
    private static let key = "ownerCheck.albums"

    /// `journal`: the tests' own database.
    init(defaults: UserDefaults = .standard, journal: @escaping @Sendable () throws -> AlbumistStore = OwnerAlbums.usualJournal) {
        self.defaults = defaults
        self.journal = journal
        last = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(OwnerAlbumTrial.Outcome.self, from: $0) }
    }

    /// Beside the app's database, never in it.
    nonisolated static func usualJournal() throws -> AlbumistStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let folder = support.appendingPathComponent("Albumist Owner Albums", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try AlbumistStore(url: folder.appendingPathComponent("journal.sqlite"))
    }

    /// Not beside anything else that reads or changes the albums.
    func canStart(_ model: AppModel) -> Bool {
        state == .resting && !model.analysis.isRunning && !model.execution.isRunning && model.interruptedPlan == nil
    }

    /// Makes the test albums, looks at them, takes them back and looks again. `library`: the tests' own.
    func run(_ model: AppModel, on library: (any PhotoLibraryWriting)? = nil) async {
        guard canStart(model), let trial = trial(on: library ?? model.library) else { return }
        state = .running
        defer { state = .resting }
        let trips = model.openProposals.filter { $0.kind == .trip }.map { trip in
            var trip = trip
            trip.assetIDs.subtract(model.removedFromProposals[trip.id] ?? [])
            return trip
        }
        // Cut off before it is known how it went, the test albums count as left.
        keep(.init(made: Date(), build: AppInfo.version, end: .stopped, found: [OwnerAlbumTrial.Rule.ended.rawValue: 1], isLeft: true))
        // The screen stays on, and a little time is left to finish a step if he leaves the app.
        let keepAwake = ExecutionGuard()
        keep(await trial.run(trips, build: AppInfo.version))
        keepAwake.end()
    }

    /// Takes away what a trial left.
    func tidyUp(_ model: AppModel, on library: (any PhotoLibraryWriting)? = nil) async {
        guard canStart(model), var last, let trial = trial(on: library ?? model.library) else { return }
        state = .tidying
        defer { state = .resting }
        try? await trial.tidyUp()
        last.isLeft = await trial.isLeft()
        keep(last)
    }

    private func trial(on library: any PhotoLibraryWriting) -> OwnerAlbumTrial? { try? OwnerAlbumTrial(library: library, journal: journal()) }

    private func keep(_ outcome: OwnerAlbumTrial.Outcome) {
        last = outcome
        defaults.set(try? JSONEncoder().encode(outcome), forKey: Self.key)
    }
}
#endif
