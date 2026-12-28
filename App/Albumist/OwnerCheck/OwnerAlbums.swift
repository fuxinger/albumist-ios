#if ALBUMIST_OWNER
import Foundation
import Observation
import AlbumistCore
import AlbumistStore

/// The trial with real albums on Fuchs' iPhone (`OwnerAlbumTrial`): only after his tap and his yes, never by itself. iOS asks once more before
/// the test albums go. While it runs it holds the turn of the app's own changes to Photos (`AppModel.changingPhotos`): no album is made or
/// taken back meanwhile, and no analysis starts because of the test albums; one check follows them.
@MainActor @Observable
final class OwnerAlbums {
    static let shared = OwnerAlbums()

    enum State: Equatable { case resting, running, tidying }

    private(set) var state = State.resting
    private(set) var last: OwnerAlbumTrial.Outcome?
    /// The journal cannot be read: what is left of a trial is not known, and there is no new one.
    private(set) var isUnreadable = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let folder: URL
    private static let key = "ownerCheck.albums"
    private var journal: URL { folder.appendingPathComponent("journal.sqlite") }

    /// `folder`: where the journal of the trials lies, beside the app's database, never in it; the tests have their own.
    init(defaults: UserDefaults = .standard, folder: URL? = nil) {
        self.defaults = defaults
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        self.folder = folder ?? support.appendingPathComponent("Albumist Owner Albums", isDirectory: true)
        last = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(OwnerAlbumTrial.Outcome.self, from: $0) }
    }

    /// Not beside anything else that reads or changes the albums.
    func canStart(_ model: AppModel) -> Bool {
        state == .resting && !model.analysis.isRunning && !model.execution.isRunning && !model.isExecutionClaimed && model.interruptedPlan == nil
    }

    /// Makes the test albums, looks at them, takes them back and looks again. `library`: the tests' own.
    func run(_ model: AppModel, on library: (any PhotoLibraryWriting)? = nil) async {
        let trips = model.openProposals.filter { $0.kind == .trip }.map { trip in
            var trip = trip
            trip.assetIDs.subtract(model.removedFromProposals[trip.id] ?? [])
            return trip
        }
        await alone(.running, model, on: library) { trial in
            self.keepAsCutOff()
            self.keep(await trial.run(trips, build: AppInfo.version))
        }
    }

    /// Takes away what a trial left.
    func tidyUp(_ model: AppModel, on library: (any PhotoLibraryWriting)? = nil) async {
        await alone(.tidying, model, on: library) { trial in
            await trial.tidyUp()
            self.keep(isLeft: await trial.isLeft())
        }
    }

    /// Whether something is left, asked of Photos again: he may have removed it himself, or the app ended in the middle.
    func look(_ model: AppModel, on library: (any PhotoLibraryWriting)? = nil) async {
        let before = last
        // Without a word of an earlier trial the journal alone tells; none of either: he never tapped, and no file is made.
        guard state == .resting, before != nil || FileManager.default.fileExists(atPath: journal.path),
              let trial = trial(on: library ?? model.library) else { return }
        let isLeft = await trial.isLeft()
        guard state == .resting, last == before else { return }
        if before == nil, isLeft { return keepAsCutOff() }
        keep(isLeft: isLeft)
    }

    /// The work, with nothing else at Photos' albums; the screen stays on, and a little time is left to finish a step if he leaves the app.
    private func alone(_ kind: State, _ model: AppModel, on library: (any PhotoLibraryWriting)?, _ work: (OwnerAlbumTrial) async -> Void) async {
        guard canStart(model), let trial = trial(on: library ?? model.library) else { return }
        state = kind
        await model.changingPhotos {
            let keepAwake = ExecutionGuard()
            await work(trial)
            keepAwake.end()
        }
        state = .resting
        // What changed in Photos meanwhile, and that the test albums are gone.
        if library == nil { LibraryChangeWatcher.shared.scheduleCatchUp() }
    }

    private func trial(on library: any PhotoLibraryWriting) -> OwnerAlbumTrial? {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let journal = try AlbumistStore(url: journal)
            isUnreadable = false
            return OwnerAlbumTrial(library: library, journal: journal)
        } catch {
            isUnreadable = true
            return nil
        }
    }

    /// Before it is known how a trial went, its test albums count as left.
    private func keepAsCutOff() {
        keep(.init(made: Date(), build: AppInfo.version, end: .stopped, found: [OwnerAlbumTrial.Rule.ended.rawValue: 1], isLeft: true))
    }

    private func keep(isLeft: Bool) {
        guard var last, last.isLeft != isLeft else { return }
        last.isLeft = isLeft
        keep(last)
    }

    private func keep(_ outcome: OwnerAlbumTrial.Outcome) {
        last = outcome
        defaults.set(try? JSONEncoder().encode(outcome), forKey: Self.key)
    }
}
#endif
