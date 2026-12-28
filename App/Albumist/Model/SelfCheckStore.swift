import Foundation
import Observation
import AlbumistCore
import AlbumistEngine

/// The self-check in the app (A157, `SelfCheck`): when it looks, and what the settings show of it. After every complete
/// analysis it looks at the result the overview shows, at night on power at the trip detection. It only reads: no album,
/// suggestion or photo changes, nothing leaves the iPhone, and the user never waits for it.
@MainActor @Observable
final class SelfCheckStore {
    /// What it found so far (`SelfCheckRecord`); empty until `load`.
    private(set) var record = SelfCheckRecord()
    /// The hints the user answered with „Stimmt“.
    private(set) var confirmed = SelfCheckSummary.Confirmed()
    /// Whether the stored results were read: before, the settings say nothing instead of „Noch nicht geprüft“.
    private(set) var isLoaded = false

    /// What the user had set and decided as the run began (`AnalysisPipeline.selfCheckUserState`).
    @ObservationIgnored private var userState: UInt64?
    @ObservationIgnored private var settingsOfRun: OrganizationSettings?
    /// A run ended complete, and the overview is being refreshed after it.
    @ObservationIgnored private var waitsForOverview = false
    /// What that refresh showed, held only until the pass has begun.
    @ObservationIgnored private var overview: SelfCheckInput?
    @ObservationIgnored private var pass: Task<Void, Never>?
    /// Where the answers are stored; known once the settings showed the row (`load`).
    @ObservationIgnored private var pipeline: AnalysisPipeline?

    func load(_ pipeline: AnalysisPipeline?) async {
        guard let pipeline else { return }
        self.pipeline = pipeline
        // An answer that cannot be read asks once more, it hides nothing.
        confirmed = (try? await pipeline.selfCheckConfirmed()) ?? confirmed
        record = await pipeline.selfCheckRecord()
        isLoaded = true
    }

    #if DEBUG
    /// AlbumistTests only: the results as `load` reads them.
    func showForTesting(_ record: SelfCheckRecord, confirmed: SelfCheckSummary.Confirmed = .init()) {
        self.record = record
        self.confirmed = confirmed
        isLoaded = true
    }
    #endif

    /// Stores the user's answers; false, and nothing changes on screen, when there is nothing to store them in.
    func store(_ answers: SelfCheckSummary.Confirmed) async throws -> Bool {
        guard let pipeline else { return false }
        try await pipeline.setSelfCheckConfirmed(answers)
        confirmed = answers
        return true
    }

    /// A run begins: a pass still looking at the result before it ends, and what it found so far is dropped.
    func runBegins(_ pipeline: AnalysisPipeline, settings: OrganizationSettings) async {
        pass?.cancel()
        pass = nil
        settingsOfRun = settings
        overview = nil
        waitsForOverview = false
        userState = await pipeline.selfCheckUserState()
    }

    /// A run ended; its overview comes next (`overviewShown`).
    func runEnds(finished: Bool) { waitsForOverview = finished }

    /// The overview shows `library`: everything in it was read and worked out together (`DerivedLibrary`), so no view in it
    /// has moved on before another.
    func overviewShown(_ library: DerivedLibrary, snapshot: ProposalSnapshot?, settings: OrganizationSettings) {
        guard waitsForOverview, let snapshot else { return }
        overview = SelfCheckInput(library, snapshot: snapshot, settings: settings)
    }

    /// The pass after a run whose overview is shown; nothing when it did not end complete or a newer run began.
    func look(afterRun report: AnalysisPipeline.Report?, isNewest: Bool, pipeline: AnalysisPipeline) {
        let shown = overview
        overview = nil
        waitsForOverview = false
        guard isNewest, let report, let shown, let settings = settingsOfRun else { return }
        let state = userState
        pass = Task(priority: .utility) { [weak self] in
            let record = await pipeline.selfCheck(afterRunOn: shown, startedWith: settings, userState: state,
                                                  offeredEarly: report.earlyProposals, build: AppInfo.version)
            if let record, !Task.isCancelled { self?.record = record }
        }
    }

    /// The pass of the night, in the charging window after everything else. It ends with the window (its task is cancelled),
    /// when a run begins or when the iPhone gets hot.
    func lookAtNight(_ pipeline: AnalysisPipeline) async {
        await pass?.value
        // The window closed while it waited: the library is not read any more.
        guard !Task.isCancelled else { return }
        let night = Int(Date().timeIntervalSinceReferenceDate / 86_400)
        let look = Task(priority: .utility) { [weak self] in
            let record = await pipeline.selfCheck(atNight: night, build: AppInfo.version, stoppingWhen: {
                [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
            })
            if let record { self?.record = record }
        }
        pass = look
        await withTaskCancellationHandler { await look.value } onCancel: { look.cancel() }
    }
}
