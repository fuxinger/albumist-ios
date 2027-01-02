import Foundation
import Observation
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistMap
import AlbumistStore
import AlbumistWorldMap
#if canImport(UIKit)
import UIKit
#endif

/// App state and use cases. Views read it; all work happens in the core/engine actors.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    init() {
        // The copies made from the facts go when iOS warns that memory runs low (P4-06), and the
        // previews loaded ahead for the analysis.
        MemoryPressure.shared.register("library caches", owner: self) { $0.dropCaches() }
        PreviewCache.registerForMemoryWarnings()
    }

    enum Phase: Equatable {
        case loading
        case onboarding
        /// The introduction was done, but the photo access was taken away later (plugin
        /// review W4): a screen of its own leads to Settings instead of the introduction.
        case noAccess
        case ready
        /// The start failed. `isDamaged`: the database itself is broken, so trying again cannot help (`SQLiteError.isDamaged`).
        case failed(String, isDamaged: Bool)
    }

    struct AnalysisState: Equatable {
        /// First run, a run that goes on after an interruption, or a check for new photos
        /// after everything was analysed once (the card shows each one differently).
        enum Kind: Equatable { case first, resume, check }

        var isRunning = false
        var stage: AnalysisPipeline.Stage?
        var completed = 0
        var total = 0
        var lastReport: AnalysisPipeline.Report?
        var lastRun: Date?
        var kind: Kind = .first
        /// The device asked for a break (very warm, battery nearly empty); the run goes on by
        /// itself (first device test 15.11.: a warm iPhone ended the analysis for good).
        var waiting: PauseReason?
        /// Pause was tapped and the run is finishing the photos in work.
        var pausing = false
        /// Where an unfinished earlier run got to. A run that goes on shows this instead of
        /// "Schritt 1" again until it is back there (first device test 15.11.).
        var resumeFrom: AnalysisMarker.Point?
        /// The same as rules for the card: catching up, the value never shown lower, the
        /// widths that continue once (`ResumedRun`, tested in AlbumistEngine).
        var resumed: ResumedRun?
        /// This run's workload, once said (after the trips step): the marker keeps the work
        /// left from it (`AnalysisWorkload.heavyLeft`).
        var workload: AnalysisWorkload?
        /// Photos in the library, from the library read (kept with the marker).
        var libraryPhotos: Int?
        /// How the last run ended, for the 100 % (`LastRunOutcome`): a run that threw has no
        /// outcome, so an earlier complete report never makes the details say 100 %.
        var outcome = LastRunOutcome()
        /// The places step's pass over the offline map: photos checked so far, of how many
        /// (the count of places only rises with the towns, review of d612bc0).
        var mapPass: AnalysisPipeline.MapPass?
        /// The last run ended before it was done without the user pausing it: opening the
        /// app again goes on by itself.
        var needsResume = false
        /// Pause was tapped and not taken back by "Fortsetzen" (`AppModel.setPausedByUser`): kept
        /// across launches in `AnalysisMarker.pausedByUser`, so neither opening the app nor the
        /// overnight refinement goes on with a paused analysis (decision of the second review of
        /// the app-speed branch, 18.11.2026).
        var pausedByUser = false
        /// The analysis stands paused by the user (the paused card, "Fortsetzen").
        var isPausedByUser: Bool {
            !isRunning && !needsResume && (pausedByUser || lastReport?.pausedBecause == .userPaused)
        }
        /// The bar's six segments, fixed for the whole analysis (from the first run's workload,
        /// kept with the marker over Pause and restarts: progress display S6).
        var widths: StepWidths = .standard
        /// Where the last run stood when it ended (the paused card: "Bei 2.433 von 5.683 Fotos").
        var stoppedAt: AnalysisCardState.Position?
        /// The places step waits for Apple's geocoder (only the overnight refinement does: a run
        /// in the app never waits for it): about how long still, for the card's countdown
        /// ("Ortsnamen: Apple erlaubt nur einige Abfragen pro Minute · weiter in 25 s").
        var appleWaitLeft: Duration?
        var appleWait: Bool { appleWaitLeft != nil }
        /// The run is the overnight refinement (`refinePass`): the card shows it as a run of its
        /// own (`RefinementCard`), not as the analysis going on: no catching up, no phase of its
        /// own, no quick check, the bar from the refinement's own start. It has no `kind` of its
        /// own and keeps the last run's (`TripWorkshop.shortCheck`).
        var refining = false
        /// The last run was the overnight refinement, stopped with everything analysed (`AnalysisRunEnd.leavesOnlyNightWork`).
        var onlyNightWorkLeft = false

        /// The step the card shows (six steps; the pipeline's groups belong to the last one).
        var step: AnalysisStep? { stage.map(AnalysisStep.init) }
        /// Progress over all steps: one bar that fills once instead of restarting per step.
        var overall: Double {
            step.map { widths.overall(step: $0, completed: completed, total: total) } ?? 0
        }
        var position: AnalysisCardState.Position? {
            step.map { AnalysisCardState.Position(step: $0, completed: completed, total: total) }
        }
        /// Still on the quick first steps of a run that goes on from further ahead.
        var isCatchingUp: Bool {
            !refining && (resumed?.isCatchingUp(running: isRunning, at: stage?.number) ?? false)
        }
        /// The value is held until the run passes where the run before stopped (`ResumedRun`).
        var isHolding: Bool { !refining && (resumed?.holds(running: isRunning) ?? false) }
        /// The last run finished the whole analysis: only then does the card say 100 %.
        var isComplete: Bool { outcome.isComplete(running: isRunning) }
        /// The label of a phase of its own ("Neue Fotos werden analysiert", "Analyse nach
        /// Update"): much more work than when the run it goes on from stopped (`ResumedRun`).
        /// A check whose work is mostly image labels for photos analysed before ("Themen" or
        /// "Dokumente" turned on since) is named for that too (second review of the labels fix,
        /// finding 7: right after "Alle 5.683 Fotos analysiert" it said "Bildinhalte werden
        /// erkannt · 0 von 5.683").
        var newWork: ResumedRun.NewWork? {
            if refining { return nil }
            if let newWork = resumed?.newWork { return newWork }
            return kind == .check && workload?.isMostlyLabels == true ? .newAreas : nil
        }
        /// The bar's value: never below where the interrupted run had got to, unless a phase
        /// of its own started (`ResumedRun`). A run that ended shows where it stopped (the
        /// paused card said "0 %" or the value the run started from, stress run 43833158673).
        /// Never 100 % before the analysis is complete (`AnalysisPercent`).
        var shownOverall: Double {
            if refining, isRunning { return AnalysisPercent.value(overall, isComplete: false) }
            let stopped = isRunning ? nil : stoppedAt.map { widths.overall(step: $0.step, completed: $0.completed, total: $0.total) }
            let value = resumed.map { $0.shown(running: isRunning, catchingUp: isCatchingUp, overall: overall, stopped: stopped) }
                ?? stopped ?? overall
            return AnalysisPercent.value(value, isComplete: isComplete)
        }
        /// Photos still to look at in the current stage (images or texts).
        var remaining: Int { max(0, total - completed) }
    }

    /// How many photos (in the chosen part of the library) are analysed: shown on the card,
    /// so "Analyse aktuell" says what it means (first device test 15.11.).
    struct AnalysisCounts: Equatable {
        var photos = 0
        var analyzed = 0
        /// Not readable yet (no local preview, still syncing): tried again in later runs.
        var unreadable = 0
        /// Of `unreadable`, those given up after three tries, newest first (Z490): the sheet "Analyse" shows them.
        var givenUp: [UnreadPhoto] = []
        /// Analysed before "Themen" or "Dokumente" was turned on, still without their image
        /// labels: said apart, the analysed count stays (`DerivedLibraryStatus.labelsMissing`).
        var labelsMissing = 0
        /// Analysed, but Vision's utility check failed (Z200): diagnostic report only.
        var utilityUnknown = 0
    }

    /// Whether a plan runs and how it ended. The step counter is `ExecutionProgress`.
    struct ExecutionState: Equatable {
        var isRunning = false
        /// The plan this state belongs to, and the one it takes back.
        var planID: AlbumistID?, reverts: AlbumistID?
        var finished: ChangePlan?
        var failure: String?
    }

    /// The steps of the running plan, apart from `ExecutionState`: they change after every
    /// step, and every screen that reads `execution` (the plan preview, the add-to-album sheet,
    /// the receipt, the settings) was drawn again each time. Only the progress bars and the
    /// sorting show read this.
    @MainActor @Observable
    final class ExecutionProgress {
        /// The plan these steps belong to: progress of an earlier run never lands on a later one.
        private(set) var planID: AlbumistID?
        private(set) var completedSteps = 0
        private(set) var totalSteps = 0
        /// Steps that failed or were skipped (the sorting show gives them no checkmark).
        private(set) var unsuccessfulSteps: Set<Int> = []

        func start(planID: AlbumistID, totalSteps: Int) {
            self.planID = planID
            completedSteps = 0
            self.totalSteps = totalSteps
            unsuccessfulSteps = []
        }

        /// Step `index` of plan `planID` has finished; ignored for any other plan.
        func stepFinished(_ index: Int, succeeded: Bool, planID: AlbumistID) {
            guard self.planID == planID else { return }
            if !succeeded { unsuccessfulSteps.insert(index) }
            // Never backwards, also if a step reports late.
            completedSteps = max(completedSteps, index + 1)
        }
    }

    // MARK: State

    var phase: Phase = .loading
    var access: LibraryAccess = .notDetermined
    var settings = OrganizationSettings() { didSet { libraryInputsChanged() } }
    /// Every change also reaches the background task's progress (read off the main thread).
    var analysis = AnalysisState() {
        didSet {
            ContinuedAnalysis.publish(analysis, finish: analysisFinish)
            if analysis.isRunning != oldValue.isRunning { AppStateReporter.shared.analysis(isRunning: analysis.isRunning) }
        }
    }

    // MARK: Analysis card (progress display v3)
    // Written by one tick every 250 ms while a run is busy (S2), never per progress report.
    // Kept as separate properties, so the gliding bar (4 changes a second) redraws only the bar.

    /// The card's state; the view only renders it.
    var analysisCard: AnalysisCardState?
    /// A run in the app shows as ended, and its end has not refreshed the overview yet (Z181):
    /// the counts, suggestions and the sorted count are still those of before. Until then the
    /// card keeps what the run showed last (`AnalysisCardState.settling`).
    private(set) var analysisSettling = false
    /// The card is that held card: its Pause is dimmed, and the overview reads the analysis as
    /// running (`analysisRunsOrSettles`).
    private(set) var analysisCardHeld = false
    /// The runs (`analysisGeneration`) whose end has not refreshed the overview yet.
    @ObservationIgnored private var unsettledRuns = AnalysisCardState.UnsettledEnds()
    /// Since when ends refresh the overview, and how long the last such wait took: in the
    /// diagnosis report, to measure the held card on an iPhone (review of Z181, M1).
    @ObservationIgnored private var settlingSince: ContinuousClock.Instant?
    @ObservationIgnored private var lastEndSettled: Duration?
    /// The analysis runs, or its card still shows a run whose end refreshes the overview (Z181):
    /// what the overview's cards read as "the analysis runs" (`SortedCountCard`,
    /// `EmptyLibraryState`, the end of the start page). Not after a run ended for a reason (the
    /// device, iOS, the photo access): the card says that reason at once, so do they (review of
    /// Z181, M2: the sorted count kept its spinner beside "Fortsetzen").
    var analysisRunsOrSettles: Bool { analysis.isRunning || analysisCardHeld }
    /// While a run that goes on catches up: the step it checks again, with that step's own
    /// count ("Vorher noch: Reisen werden erkannt · 12.000 von 38.234 Fotos", Z122); nil
    /// otherwise (`AnalysisCardState.rechecking`).
    var analysisRecheck: AnalysisCardState.Position?
    /// The bar as drawn: the real value plus the glide (point 2).
    var analysisBar: Double = 0
    /// "Fertig gegen 23:40" for the whole analysis (point 1); also on the Lock Screen.
    var analysisFinish: FinishEstimate? { didSet { if analysisFinish != oldValue { ContinuedAnalysis.publish(analysis, finish: analysisFinish) } } }
    /// Details: time left in the running step ("noch etwa 12 Min."), checked every 5 s.
    var analysisStepRemaining: Duration?
    /// Details: when this run started ("bisher 18 Min.").
    var analysisStartedAt: Date?
    /// "Gerade angesehen": the last photos of the image step, at most one change a second.
    var analysisRecent: [AssetID] = []
    /// The Lock Screen task really runs (the card's Details: "Läuft im Hintergrund weiter, dort
    /// aber langsamer"), or iOS refused it (the card: "Läuft, solange Albumist offen ist").
    var analysisBackground: ContinuedAnalysis.Status = .idle
    /// The towns still asked for beside the app (`askForOpenTowns`).
    let towns = TownsBeside()
    /// Albumist is on screen (scene active): no gliding, no thumbnails, no announcements otherwise.
    var isOnScreen = true
    /// „Deine Zeitreise“ over the start page, while the first analysis works (A195, `journeyForRun`).
    var timeJourney: TimeJourneyShow?
    /// The settings offer it again (`findJourneyAgain`).
    var hasJourney = false
    /// What the search for its photos did, for the diagnostic report.
    @ObservationIgnored var journeyReport: JourneyReport?
    /// A long run finished while the app was open: the card says so until the next run or until
    /// the suggestions are opened from it (point 4).
    var analysisFinished: AnalysisFinished?
    struct AnalysisFinished: Equatable {
        var photos: Int
        var proposals: Int
    }
    /// "Analyse fertig" is owed until seen, also when a short run slips in right after the run
    /// that finished (`FinishMoment`); its check mark and haptic play once, not on every return.
    @ObservationIgnored private var finishMoment = FinishMoment()

    /// True the first time the finished card is seen for this run: on screen only, so a run
    /// that ended while the app was in the background plays it when the user comes back
    /// (review minor: it was not shown at all then).
    func claimFinishMoment() -> Bool {
        guard analysisFinished != nil, isOnScreen, timeJourney == nil else { return false }
        return finishMoment.claim()
    }

    /// The start page goes off screen (another tab, a page on it, another app): "Analyse fertig" was seen, so the page gets its
    /// room back (E30-134). One not seen yet stays for the next visit. The answer on the question about the reminders goes too (A158).
    func startPageLeft() {
        TripReminderStore.shared.startPageLeft()
        guard analysisFinished != nil, finishMoment.played else { return }
        analysisFinished = nil
        updateCard()
    }

    @ObservationIgnored private var progressMailbox = ProgressMailbox()
    /// What the card shows of the overnight refinement (`refinePass`, `refinementTick`).
    @ObservationIgnored private var refinementCard = RefinementCard()
    @ObservationIgnored private var estimator = ProgressEstimator()
    @ObservationIgnored private var glide = BarGlide()
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var runClockStart = ContinuousClock.now
    @ObservationIgnored private var pausingSince: ContinuousClock.Instant?
    @ObservationIgnored private var lastRecentChange: ContinuousClock.Instant?
    @ObservationIgnored private var lastStepRemainingCheck: ContinuousClock.Instant?
    /// The widths came from a workload (this analysis), not the standard ones.
    @ObservationIgnored private var widthsFixed = false
    /// Seconds a run that goes on has worked (not waiting, not pausing, not held in the
    /// background): its time share moves the value from the floor (`ResumedRun.spend`).
    @ObservationIgnored private var resumedActive = 0.0
    /// When the overview last looked for the early suggestions without finding them.
    /// `refreshDerived` calls that overlap: a call assigns its result only over an older one.
    @ObservationIgnored private var derivedCalls = LatestCall()
    /// The open database's stamp (`AlbumistStore.identity`), written into the analysis marker.
    @ObservationIgnored private var databaseID: String?
    @ObservationIgnored private var lastEarlyLook: ContinuousClock.Instant?
    /// The fallback look still running (saving the early suggestions can take longer than
    /// 10 s: the looks must not pile up, re-review b).
    @ObservationIgnored private var earlyLookTask: Task<Void, Never>?
    /// Both clocks at the last tick, to tell a real clock jump (`timeChanged`).
    @ObservationIgnored private var lastTickClock: (ContinuousClock.Instant, Date)?
    /// The card showed this run as a full analysis at least once (not only the quick check).
    @ObservationIgnored private var runShowedBar = false
    var snapshot: ProposalSnapshot?
    var decisions: [AlbumistID: ProposalDecision] = [:]
    var userTitles: [AlbumistID: String] = [:]
    var facts: [AssetFacts] = [] { didSet { takeWhatComesWithTheFacts(); libraryInputsChanged(); countryCache = [:]; townCountsCache = nil; shortenedTrips = [:]; homeCandidatesCache = nil; homeCandidatesTask = nil; factsVersion &+= 1; detectedHomePlaceCache = nil; detectedHomeNameTask?.cancel(); detectedHomeNameTask = nil; resetSearchIndex() } }
    var states: [AssetID: AssetOrganizationState] = [:] { didSet { libraryInputsChanged() } }
    /// The photos the user ignored, and the state of each once it is no longer ignored, from
    /// the last count with the taps since laid over it (`IgnoreChange`): "Ignorieren" and
    /// "Nicht mehr ignorieren" are shown at once, before the recount.
    private(set) var ignoredIDs: Set<AssetID> = [] // Design W2 H7: read by the long press (`isIgnored`), observed so its menu follows a tap
    @ObservationIgnored private var statesIfNotIgnored: [AssetID: AssetOrganizationState] = [:]
    @ObservationIgnored private var ignoreChanges = IgnoreChange()
    /// The store writes of ignore taps, one after the other in the order of the taps, and how
    /// many are still to be done: one recount follows once all are (`writeIgnore`).
    @ObservationIgnored private var ignoreWrites: Task<Void, Never>?
    @ObservationIgnored private var ignoreWritesLeft = 0
    /// A count was assigned in this launch: `ignoredIDs` holds the photos ignored before. Until
    /// then "Rückgängig" waits for the store's answer (`ignore`).
    @ObservationIgnored private var ignoredKnown = false
    /// The library tab's areas, made off the main thread (`LibraryBuckets`): `nil` until the
    /// first pass is done, then kept while a newer pass runs, so the grid never empties.
    /// Stress run 44144011110: filtering and sorting 50,000 photos in the library's body
    /// stalled the main thread for 7.7 s at the first tap on "Mediathek".
    private(set) var libraryBuckets: LibraryBuckets?
    /// The library tab is on screen: its areas follow facts, states and settings only then.
    @ObservationIgnored private var libraryBucketsShown = false
    /// Ignore taps while a pass runs: their photos, and how many changes of the inputs they made.
    /// The pass's result gets them laid over (`makeLibraryBuckets`).
    @ObservationIgnored private var libraryTapsDuringPass: [AssetID] = []
    @ObservationIgnored private var libraryTapInputs = 0
    /// An ignore tap moves its photos itself (`moveInLibraryBuckets`): no pass for it.
    @ObservationIgnored private var movingInLibrary = false
    /// Counts the changes of facts, states and settings; `libraryBucketsMadeFor` is the one
    /// `libraryBuckets` shows.
    @ObservationIgnored private var libraryInputs = 0
    @ObservationIgnored private var libraryBucketsMadeFor = -1
    @ObservationIgnored private var libraryBucketsTask: Task<Void, Never>?
    /// The one count of trips, countries and towns (A159 point 4, rule P4-R1: one source for the
    /// overview's teaser, the atlas, its years, the country pages, the map and a film's end). Made
    /// off the main thread with every refresh (`DerivedLibrary.travelCount`) and assigned only when
    /// it changed: it follows the stored trips, the suggestions and the home as well as the facts.
    /// Observed: the atlas draws again with it.
    private(set) var travelCount = TravelCount()
    /// The stored trips `travelCount` was made from (`DerivedLibrary.trips`): the map draws them with it, so its trips
    /// and countries come from one state (Fable B1-W1). Nil until the first refresh.
    @ObservationIgnored private(set) var tripsOfCount: [Trip]?
    /// The photos taken out of each trip that `travelCount` leaves out: after "Aus Vorschlag entfernen" it follows `removedFromProposals` with
    /// the next refresh, and the maps made with the count before are made anew.
    private(set) var countedWithout: [AlbumistID: Set<AssetID>] = [:]
    /// The countries answered with yes („Warst du hier?“) that `travelCount` knows: a moment after the tap, and the maps and films made with
    /// the count before are made anew (Z789).
    private(set) var countedAnswers: Set<String> = []

    /// A screen asked for something made only on demand from the facts (the places of "Dein
    /// Zuhause", the name of the detected home), and it is made or being made: a refresh whose
    /// facts are unchanged keeps it, with no spinner and no lost VoiceOver focus (delta review, N2,
    /// `refreshDerived`).
    private var keepsOnDemand: Bool {
        homeCandidatesCache != nil || homeCandidatesTask != nil || detectedHomePlaceCache != nil || detectedHomeNameTask != nil
    }

    @ObservationIgnored private var countryCache: [String: CountryPhotos] = [:]
    @ObservationIgnored private var townCountsCache: [String: [String: Int]]?
    /// The days of the trips the user took photos out of (`days(of:)`).
    @ObservationIgnored var shortenedTrips: [AlbumistID: (key: ShortenedTrip, days: ClosedRange<Int>?)] = [:]
    @ObservationIgnored private var datesCache: [AssetID: Date]?
    @ObservationIgnored private var previewRanksCache: [AssetID: PreviewRank]?
    @ObservationIgnored private var factsIndex: FactsByID?

    /// What the engine made from all facts, off the main thread.
    private struct MadeFromFacts { var byID: FactsByID, ranks: [AssetID: PreviewRank]?, dates: [AssetID: Date]? }
    /// Set right before the facts it goes with (`showFacts`).
    @ObservationIgnored private var comesWithTheFacts: MadeFromFacts?

    /// The facts with what is made from them, in one step for everybody who reads them.
    private func showFacts(_ facts: [AssetFacts], with made: MadeFromFacts) {
        comesWithTheFacts = made
        self.facts = facts
    }

    /// The first thing that happens with new facts, before anything observed changes: SwiftUI may draw a page right at that change, and the
    /// page found new facts without their index (Z869: the app ended in UI run 53079817253, `factsVersion` → `ProposalDetailView` → `factsByID`).
    private func takeWhatComesWithTheFacts() {
        let made = comesWithTheFacts
        comesWithTheFacts = nil
        factsIndex = made?.byID
        previewRanksCache = made?.ranks
        datesCache = made?.dates
    }

    /// Facts by photo id (search hits, photo view): each id's place in the facts, made off the
    /// main thread with them and handed over by `refreshDerived`, the only place the facts are
    /// assigned (review P4-09: a dictionary of all facts was made here, on the main thread, at
    /// the first lookup after every refresh: 97 ms at 50,000 photos, 267 ms at 100,000). No second
    /// copy of the facts (review P4-06), so it is kept through memory warnings. Before the first
    /// refresh there are no facts.
    var factsByID: FactsByID {
        access(keyPath: \.facts)
        // Handed over with these facts, never with others (second review of P4-09, NIT-5).
        assert(factsIndex.map { DerivedLibrary.sameFacts($0.facts, facts) } ?? facts.isEmpty, "factsIndex is not made from the facts")
        return factsIndex ?? FactsByID()
    }

    /// Capture date of every photo, for time-ordered previews.
    var creationDates: [AssetID: Date] {
        access(keyPath: \.facts)
        if let datesCache { return datesCache }
        let dates = MainThreadWatch.shared.section("creation dates") { DerivedLibrary.creationDates(of: facts) }
        datesCache = dates
        return dates
    }

    /// How well each photo suits a preview or cover (`PreviewRank`): photos not analysed yet,
    /// screenshots and documents only when there are too few analysed ordinary photos, sensitive
    /// documents (bank cards, statements, IDs, medical papers, pictures taken for documents that
    /// their text does not explain) never. Ordinary photos are not listed (owner's iPhone, build
    /// 36: a bank card among the preview photos of "Häufiger Ort in Musterstadt"). Worked out off the
    /// main thread when the facts are refreshed; computed here only when that did not happen.
    var previewRanks: [AssetID: PreviewRank] {
        access(keyPath: \.facts)
        if let previewRanksCache { return previewRanksCache }
        let ranks = MainThreadWatch.shared.section("preview ranks") { PreviewRank.ranks(of: facts) }
        previewRanksCache = ranks
        return ranks
    }

    /// "Anlegen" (the sorting show, the result's stack), the preview before it, the history and
    /// the receipt (their covers): the capture dates and the preview ranks where they are not kept
    /// (before the first refresh, the dates after a memory warning), made off the main thread
    /// first, so none makes them here (verification review V13 of H13, and its remark on
    /// `previewCovers`).
    func makeDatesAndRanksOffMain() async { // Design W3 H13: "Anlegen" never makes the two tables on the main actor
        guard datesCache == nil || previewRanksCache == nil else { return }
        let facts = self.facts
        let needsDates = datesCache == nil, needsRanks = previewRanksCache == nil
        let made = await Task.detached(priority: .userInitiated) {
            (dates: needsDates ? DerivedLibrary.creationDates(of: facts) : nil, ranks: needsRanks ? PreviewRank.ranks(of: facts) : nil)
        }.value
        // Refreshed meanwhile: the new facts came with their own.
        guard DerivedLibrary.sameFacts(facts, self.facts) else { return }
        if datesCache == nil, let dates = made.dates { datesCache = dates }
        if previewRanksCache == nil, let ranks = made.ranks { previewRanksCache = ranks }
    }

    /// iOS warned that memory runs low (review 18.11., P4-06): every registered cache is emptied
    /// (`MemoryPressure`), and the warning is written for the diagnostic report at once, so the
    /// report has it even when iOS ends the app right after.
    func memoryWarning() {
        let emptied = MemoryPressure.shared.warning()
        BackgroundRunLog.memoryWarning(MemoryPressure.line(at: Date(), analysisRunning: analysis.isRunning, onScreen: isOnScreen,
                                                           availableMB: BackgroundRunLog.availableMemoryMB, emptied: emptied))
    }

    /// The copies made from the facts that are made again at their next use: the search index
    /// (off the main thread, at the next search), the capture dates and the atlas's country
    /// photos. Never the facts, states, suggestions or decisions. A search index still being
    /// made is left to finish: a search waits for it. Kept (second review of P4-06): the library
    /// tab's areas (a few MB; the grid under the photo view would lose its place), the atlas (a
    /// few KB, made off the main thread only when the facts are refreshed; each year's only
    /// when the year picker asks), the preview ranks
    /// (small, the same) and the facts by id (an index per photo, a few MB at 100,000 photos, no
    /// copy of the facts any more; made off the main thread only when the facts are refreshed,
    /// review P4-09).
    private func dropCaches() {
        let dropped = (searchIndexStore.dropCache(), datesCache, countryCache)
        datesCache = nil
        countryCache = [:]
        townCountsCache = nil
        // Freed off the main thread: letting go of 100,000 entries takes a moment.
        Task.detached(priority: .background) { withExtendedLifetime(dropped) {} }
    }

    /// Photos the user took out of a suggestion ("Aus Vorschlag entfernen").
    var removedFromProposals: [AlbumistID: Set<AssetID>] = [:]
    /// The user's decisions about single photos, as the last refresh read them
    /// (`DerivedLibrary.overrides`): a card and "Anpassen" count only the photos the plan adds,
    /// never one the user took out of an album by hand (second check of A101, N-1).
    var userOverrides = OverrideSet()

    /// The photos of a suggestion as the user sees them: without removed ones, oldest first.
    func members(of proposal: AlbumProposal) -> [AssetID] {
        PreviewPicker.chronological(photos(of: proposal), dates: creationDates)
    }

    /// The same photos in no order.
    func photos(of proposal: AlbumProposal) -> Set<AssetID> {
        proposal.assetIDs.subtracting(removedFromProposals[proposal.id] ?? [])
    }

    /// The suggestion's own cover, drawn by lot (`SuggestionCovers.own`): only where its card has no photo to try
    /// (`proposalCoverIDs`), as for a suggestion of screenshots. `nil` when it has nothing to show.
    func coverID(for proposal: AlbumProposal) -> AssetID? {
        SuggestionCovers.own(of: proposal, removed: removedFromProposals[proposal.id] ?? [], ranks: previewRanks)
    }

    /// Every photo of the suggestion is a sensitive document: its preview says "Vorschau
    /// ausgeblendet".
    func previewHidden(for proposal: AlbumProposal) -> Bool {
        let removed = removedFromProposals[proposal.id] ?? []
        let ranks = previewRanks
        let members = proposal.assetIDs.lazy.filter { !removed.contains($0) }
        return !members.isEmpty && !members.contains { ranks[$0] != .sensitive }
    }

    /// Takes photos out of one suggestion only; they stay in the library and in other suggestions. All of them in one
    /// write (`changeOverrides`); the suggestion shows them gone once it is stored. False: the store failed, nothing
    /// changed, and the app says so (second review of A159 D1, M3: each failure was swallowed, and the note said
    /// "entfernt" while the album would still take the photo).
    func removeFromProposal(_ assets: Set<AssetID>, proposal: AlbumProposal) async -> Bool {
        guard let store, !assets.isEmpty else { return false }
        let overrides = assets.map { UserOverride(scope: .assetInSource($0, proposal.id), decision: .neverAdd) }
        do {
            try await store.changeOverrides(adding: overrides)
        } catch {
            message = .failure(error.localizedDescription)
            return false
        }
        removedFromProposals[proposal.id, default: []].formUnion(assets)
        saveSafetyBackup()
        if let rematched = try? await pipeline?.rematch() { snapshot = rematched }
        // A trip split or merged just then is another one, and the photos are out of that one (Z594).
        if let stored = try? await store.overrides() { removedFromProposals = DerivedLibrary.removed(removedFromProposals, with: assets, as: stored) }
        choicesMade += 1
        // The passport, the map and Siri count anew: a country whose last photo went is gone at once (E30-168).
        Task { await refreshDerived() }
        return true
    }

    /// "Rückgängig" after "Aus Vorschlag entfernen" (A159 point 7): exactly these photos are in the suggestion again;
    /// every other photo taken out before stays out, and nothing else changes. In one write, like taking them out. False:
    /// the store failed, nothing changed, and the app says so.
    /// `earlier`: the IDs the suggestion had since (`ChangeNote.earlier`).
    func putBack(_ assets: Set<AssetID>, into proposal: AlbumProposal, earlier: Set<AlbumistID> = []) async -> Bool {
        guard !assets.isEmpty else { return true }
        guard let pipeline else { return false }
        do {
            // Said of the trips the photos were in since as well (Z594): the page of each has them again at once.
            let stored = try await pipeline.putBack(assets, into: proposal, earlier: earlier)
            removedFromProposals = DerivedLibrary.removed(removedFromProposals, with: assets, as: stored)
        } catch {
            message = .failure(error.localizedDescription)
            return false
        }
        saveSafetyBackup()
        if let rematched = try? await pipeline.rematch() { snapshot = rematched }
        choicesMade += 1
        Task { await refreshDerived() } // the count, as in `removeFromProposal`
        return true
    }

    /// The photos of one country, newest first. Its trips and its first visit are those of the one count (A159 point 4), as the
    /// passport shows them.
    func countryPhotos(_ code: String) -> CountryPhotos {
        access(keyPath: \.facts)
        access(keyPath: \.travelCount)
        if let cached = countryCache[code] { return cached }
        var photos = MainThreadWatch.shared.section("country photos") {
            CountryPhotos.collect(countryCode: code, facts: facts, offshore: travelCount.offshore[code.uppercased()] ?? [])
        }
        let counted = travelCount.countries.first { $0.code == code.uppercased() }
        photos.tripCount = counted?.tripIDs.count ?? 0
        photos.firstVisit = counted?.firstVisit.date ?? photos.firstVisit
        countryCache[code] = photos
        return photos
    }

    /// How many photos every town has, by country (`CountryPhotos.townCounts`): one pass over the photos, for the passport's places.
    var townCounts: [String: [String: Int]] {
        access(keyPath: \.facts)
        if let townCountsCache { return townCountsCache }
        let counts = MainThreadWatch.shared.section("town counts") { CountryPhotos.townCounts(of: facts) }
        townCountsCache = counts
        return counts
    }

    /// The open country suggestion that covers most of these photos, if there is one,
    /// so the atlas can offer "Album anlegen" right where the photos are shown.
    func countryProposal(for country: CountryPhotos) -> AlbumProposal? {
        let ids = country.assetIDs
        guard !ids.isEmpty else { return nil }
        return openProposals
            .filter { $0.kind == .placeCollection(.country) }
            .map { ($0, $0.assetIDs.intersection(ids).count) }
            .filter { $0.1 * 2 > $0.0.assetIDs.count }
            .max { $0.1 < $1.1 }?.0
    }
    var progress = OrganizationStatusResolver.Progress()
    /// How the sorted count came about, per reason (one line of the diagnostic report).
    @ObservationIgnored var statusReasons = LibraryStatus.Reasons()
    /// Photos with a place or a trip that the ring leaves out (taken at home, no album
    /// suggested), named under the ring so its smaller total is explained.
    var leftOut = LibraryStatus.LeftOut()
    /// "Analyse neu aufbauen" removes the proposals, and photos in the user's own matching
    /// albums count as sorted only through them: the ring fell to 0 % until new proposals came
    /// (device test 15.11., "Und oben null"). The last count stays on screen, marked as being
    /// recounted, until the first new proposals exist or the analysis ends; also while the
    /// photos analysed before "Themen" or "Dokumente" became a main area get their labels, until
    /// each was looked at once (`RecountState`, its rules in AlbumistEngine).
    var recount: RecountState? = RecountState.load() {
        didSet { RecountState.save(recount) }
    }
    /// The hold for the labels ended lower than the count it held: said once under the ring
    /// (`RecountState.LowerNote`; app-speed 18.11.2026, open point A of the labels fix). Kept
    /// across launches: it may end in the overnight refinement, before anyone looks.
    var recountNote: RecountState.LowerNote? = RecountState.LowerNote.load() {
        didSet { RecountState.LowerNote.save(recountNote) }
    }
    /// The photos waiting for labels when the count on screen was made
    /// (`RecountState.LabelsWaiting`): only a fall the labels can explain is held
    /// (`RecountState.next`, open point B). `nil` until the first status of this launch.
    @ObservationIgnored private var shownLabels: RecountState.LabelsWaiting?
    var inventory = CollectionInventory() { didSet { resetSearchIndex(); inventoryVersion &+= 1 } }
    /// Counts changes of `inventory`: a screen that works something out from the inventory off
    /// the main thread (the plan preview, `PlanReviewFacts`) watches this number instead.
    private(set) var inventoryVersion = 0
    var mergeSuggestions: [AlbumOverlapAnalyzer.MergeSuggestion] = []
    /// Executed plans, newest first. Undo runs are not listed on their own; they mark the
    /// plan they took back (see `undonePlans`).
    var history: [ChangePlan] = []
    /// Plans whose changes were taken back by a completed undo (over the whole journal).
    var undonePlans: Set<AlbumistID> = []
    /// How many finished plans the history shows; "Ältere anzeigen" loads more.
    var historyLimit = 50
    /// More finished plans exist than the history shows.
    var historyHasMore = false
    /// Albums Albumist created or extended, with exactly the media it added.
    var managedAlbums: [ManagedAlbumState] = [] { didSet { knownFolders.ownAlbums = albumistAlbums } }
    /// The folders of Albumist's albums by their names in both languages, for every plan and card (E30-128).
    private(set) var knownFolders = KnownFolders()
    /// A plan that stopped half way because the app was closed while it ran. Its free albums
    /// are held back until it is continued, kept or taken back (it continues without a new check).
    var interruptedPlan: ChangePlan? {
        didSet {
            Purchases.shared.reserve(for: interruptedPlan)
            // Something was cut off: no App Store rating question in this run (`ReviewPrompt`).
            if interruptedPlan != nil { ReviewPrompt.shared.interruptedPlanFound() }
        }
    }
    var analysisCounts = AnalysisCounts()
    /// The part of the library Albumist works on: everything, or the trial year chosen at
    /// the start (kept for every later run). The library tab's "Sortiert" and "Nicht sortiert"
    /// follow it like the ring (`LibraryBuckets.make(…scope:)`).
    var analysisScope: OrganizationScope = .all { didSet { if oldValue != analysisScope { libraryInputsChanged() } } }
    /// Photos changed while a run was busy (`LibraryChangeWatcher`): one more pass follows when
    /// it ends, unless the user paused it. Taken by the end of every run, in the app and the
    /// overnight refinement (`AnalysisRunEnd`). A change of the settings needs no request: the
    /// end of the run compares what the run read with the settings then.
    @ObservationIgnored var catchUpAfterRun = false
    /// A change of the user's (a trip change) asked for its run while another run was going: that
    /// run may have read the old state, so its end starts one more (`AnalysisStartCause
    /// .asksForARunAfter`, `AnalysisRunEnd` `changeRequested`; re-review of 7e8aba3).
    @ObservationIgnored private var changeAfterRun = false
    /// A start that the overnight refinement held back: the app was opened during it, or something asked for a run (finding Z634).
    @ObservationIgnored private var startHeldByRefinement = false
    /// Reads and clears the request in one step, so no end of a run can forget the clear (an
    /// uncleared request would start a follow-up after every later run; third review of d7da886).
    private func takeChangeRequest() -> Bool {
        defer { changeAfterRun = false }
        return changeAfterRun
    }
    /// The user's own trip splits and merges (I07), for the settings.
    private(set) var tripCorrections = TripCorrections()
    /// Whether the trips on screen include the user's trip changes (`TripChangeLedger`): the trip
    /// controls wait and the workshop says done only by it, not by the run's end alone.
    private(set) var tripChangeLedger = TripChangeLedger()
    /// The self-check after every complete analysis and at night (A157).
    let selfCheck = SelfCheckStore()
    /// The stored results, for the settings.
    func loadSelfCheck() async { await selfCheck.load(pipeline) }
    /// `TripChangeLedger.State` for the workshop.
    var tripChangeState: TripChangeLedger.State { tripChangeLedger.state }
    /// The user's answers to "Bist du hier öfter?", for the settings.
    private(set) var recurringPlaces = RecurringPlaceAnswers()
    /// What the latest analysis asks about recurring places, and where each trip mostly was.
    private(set) var recurringPlaceReport: RecurringPlaceReport?
    /// What the user set in "Dein Zuhause".
    private(set) var homeSettings = HomeSettings() { didSet { if homeSettings != oldValue { resetSearchIndex() } } }
    /// The home Albumist found by itself in the latest analysis.
    private(set) var detectedHome: DetectedHome?
    /// What the last change in "Dein Zuhause" did to the suggestions, until OK on the overview.
    private(set) var homeChangeNotice: HomeChangeNotice?
    /// A change in "Dein Zuhause" is being applied (the suggestions are made again).
    private(set) var homeChangeRunning = false
    /// An analysis was asked for while a change in "Dein Zuhause" was applied: it starts after,
    /// with what was asked for.
    @ObservationIgnored private var analysisAfterHomeChange: QueuedAnalysis?
    /// A change of the settings that only changes the suggestions was saved while they could not
    /// be made again (`remakeSuggestionsForSettings`): made when what held them back ends.
    @ObservationIgnored private var owedSuggestions = OwedSuggestions()
    struct QueuedAnalysis {
        var scope: OrganizationScope?
        var mode: AnalysisPipeline.Mode
        var cause: AnalysisStartCause
    }
    /// Observed: the screen that asked draws again when they are made (`homeCandidates`).
    private var homeCandidatesCache: [HomeCandidate]?
    @ObservationIgnored private var homeCandidatesTask: Task<Void, Never>?
    /// Counts the values of the facts (`makeHomeCandidates`): their revision. The photos' ranks
    /// and dates are made from the facts alone, so a screen that works something out of them keys
    /// it on this cheap number (`.task(id:)`: search tiles, change covers). Observed.
    private(set) var factsVersion = 0 // Design W3 H12 r2: observed and readable (review G2, G7)
    /// The detected home with its name, made when a screen asks (`detectedHomePlace`). Observed:
    /// the screen that asked draws again when it is named.
    private var detectedHomePlaceCache: HomePlace?
    @ObservationIgnored private var detectedHomeNameTask: Task<Void, Never>?
    var execution = ExecutionState() {
        didSet {
            let next = ErrorAnnouncement.afterChange(executionFailures, old: oldValue.failure, new: execution.failure)
            if next != executionFailures { executionFailures = next }
        }
    }
    /// For VoiceOver only (senior review 4, V-04; Fable round 1, M2): one more each time a run's
    /// failure comes, so the screens that show it say it once (`ErrorNote`, the preview's
    /// `ExecutionAnnouncements`). Read by nothing that plans, runs or undoes.
    private(set) var executionFailures = 0
    /// The runs that ended since launch, of any plan, also an undo and a quick create: a
    /// preview whose plan was made before the last of them makes it again (`PlanFreshness`).
    private(set) var runsEnded = 0
    /// The choices made since launch that change what a plan holds: a decision ("Nicht jetzt",
    /// another album under "Anpassen"), a name, photos taken out of a suggestion, an album that
    /// does not fit, decisions set back by a recheck, a photo ignored, trips split or merged, a change in "Dein Zuhause"
    /// or the settings (BEFUNDE Z642; once more when the suggestions made for it show). A preview open meanwhile makes its plan
    /// again (`PlanFreshness`; review B of design wave 1, finding 2: a suggestion set aside on
    /// another tab was made anyway by the preview left open).
    private(set) var choicesMade = 0
    /// The trips a split, a merge or its undo changed, until those on screen include it: no album is made of one that is
    /// none any more (Z642: the preview left open and "Album anlegen" made the trip as it was before).
    private var outdatedTrips: Set<AlbumistID> = []
    /// Suggestions were made again for a change in "Dein Zuhause" or the settings, and do not show yet.
    private var suggestionsRemade = false
    /// A constant: views observe its properties, not the model (see `ExecutionProgress`).
    let executionProgress = ExecutionProgress()
    var message: AppMessage?
    /// Where a notification, Siri, Shortcuts or a Spotlight result wants to go: what lies over the tabs closes first (`ArrivalGate`), then
    /// it is the `route`.
    var arrival: Arrival?
    /// The film asked for with it, until the trip's page plays it (`FilmAtArrival`).
    var filmAtArrival: AskedFilm?
    /// Where the app goes now; the overview opens it.
    var route: Route?

    enum Route: Hashable {
        case suggestion(AlbumistID)
        case country(String)
        /// All open suggestions: "Vorschläge prüfen" on the finished notification (point 4).
        case proposals
    }

    let library = AppPhotoLibrary()
    /// What the start page "Reisen" and a trip's page know of the trips: which play as a film, their words, their films.
    let travel = StartTravel()
    private(set) var store: AlbumistStore?
    /// What outlives the app when it is deleted (A173, `AppModel+AlbumMemory`); nil in UI runs that do not test it.
    @ObservationIgnored private(set) var albumMemory: AlbumMemoryKeeper?
    /// Offline country outlines, also used for the shareable travel atlas.
    private(set) var worldMap: OfflineWorldMap?
    private(set) var pipeline: AnalysisPipeline?
    private var analysisTask: Task<Void, Never>? {
        // The run before may still be at its end when the next one starts (the end of a run
        // starts the follow-up, `AnalysisRunEnd`): kept, so whoever waits for the runs waits for
        // both (`analysisTasksEnded`; third review of the labels fix, finding 4).
        didSet {
            guard let before = oldValue, before != analysisTask else { return }
            let older = earlierAnalysisTasks
            earlierAnalysisTasks = Task { await before.value; await older?.value }
        }
    }
    /// The tasks of the runs before `analysisTask`, as one (see there).
    @ObservationIgnored private var earlierAnalysisTasks: Task<Void, Never>?
    /// The run in progress: Pause reaches exactly this run, at once (no hop to the pipeline,
    /// so a Pause during the start of a run is not lost and a late one stops no later run).
    @ObservationIgnored private var analysisControl: AnalysisRunControl?
    /// Counts runs: progress that arrives late from an earlier run is dropped.
    @ObservationIgnored private(set) var analysisGeneration = 0
    /// Runs in a row that ended early by themselves (an error, Vision failing, Photos not
    /// answering): tried again a little later instead of only at the next start of the app, and
    /// the end of a plan keeps that wait (`UnattendedRetry`, open point D of the labels fix).
    @ObservationIgnored private var retry = UnattendedRetry()
    /// The last run ended because Photos did not answer (`PhotosNotResponding`, `.photos`): the
    /// card says "Fotos antwortet gerade nicht" until the next run starts, and that run comes by
    /// itself (`retryUnattendedRun`). `.busy`: a call into Photos never got a thread (Albumist's
    /// own work kept them all busy, nothing was asked of Photos): the card says so, and the run
    /// comes again the same way (review of f7439fb, MF1: it ended silently and stopped for good
    /// after two more such ends).
    @ObservationIgnored private var retryCause: UnattendedRetry.Cause?
    /// "Analyse neu aufbauen" is clearing the tables: no analysis starts meanwhile. Observed: the
    /// suggestion's "Ja, hier bin ich öfter" says why it waits.
    private(set) var analysisResetting = false
    /// One plan at a time (apply, resume, undo, take back): claimed before the first await of
    /// every entry point, released when it ends.
    @ObservationIgnored private var executionClaimed = false
    /// A plan has its claim: it runs, or is about to (`execution.isRunning` follows after an await).
    var isExecutionClaimed: Bool { executionClaimed }
    /// The picks of the previews opened straight from a button (`PreviewPicks`): decisions that
    /// exist only while their preview is open, kept in memory, never written to disk; each
    /// preview plans exactly its own (`buildPlan(for:)`).
    @ObservationIgnored private var previewPicks = PreviewPicks()

    private enum Key {
        static let settings = StartValues.key(.settings)
        static let decisions = StartValues.key(.decisions)
        static let titles = StartValues.key(.titles)
        static let onboardingDone = "onboarding.done"
        /// Plans that started and whose results are not stored yet (finished at the next launch).
        static let pendingFinalization = AlbumistStore.pendingFinalizationKey
    }

    var onboardingDone: Bool {
        get { UserDefaults.standard.bool(forKey: Key.onboardingDone) }
        set { UserDefaults.standard.set(newValue, forKey: Key.onboardingDone) }
    }

    var resolver: OrganizationStatusResolver { OrganizationStatusResolver(primaryAreas: settings.primaryAreas) }

    // MARK: Lifecycle

    /// Loads the app state once. The app and a Siri or Spotlight intent can both ask for
    /// it at launch; the second caller waits for the first instead of opening the database twice.
    func bootstrap() async {
        if let bootstrapTask { return await bootstrapTask.value }
        let task = Task { await load() }
        bootstrapTask = task
        await task.value
    }

    @ObservationIgnored private var bootstrapTask: Task<Void, Never>?

    #if DEBUG
    /// AlbumistTests only: the app as after `load`, on a store and a pipeline of the test (a
    /// temporary database, a library in memory), so the app's own run code (`startAnalysis`,
    /// the end of a run, `sceneBecameActive`) is tested without Photos (AppModelDiskFullRestartTests).
    func attachForTesting(store: AlbumistStore, pipeline: AnalysisPipeline, access: LibraryAccess = .full) {
        self.store = store
        self.pipeline = pipeline
        self.access = access
        phase = .ready
    }

    /// AlbumistTests only: facts with their index, as a refresh hands them over (`factsByID`
    /// asserts that the index is made from the facts on screen). The image tests' fixture set the
    /// facts alone and the suggestion's page ended the test host (Mac proof run 46355105217).
    func setFactsForTesting(_ facts: [AssetFacts]) {
        showFacts(facts, with: MadeFromFacts(byID: FactsByID(facts), ranks: nil, dates: nil))
    }

    /// AlbumistTests only: what the analysis found about places visited again and again.
    func setRecurringPlacesForTesting(_ report: RecurringPlaceReport) { recurringPlaceReport = report }

    /// AlbumistTests only: the stored trips the suggestions were made from (`tripsOfCount`).
    func setTripsForTesting(_ trips: [Trip]) { tripsOfCount = trips }

    /// AlbumistTests only: the one count, as a refresh hands it over (the passport's screens).
    func setTravelCountForTesting(_ count: TravelCount, answered: Set<String> = []) {
        (travelCount, countedAnswers) = (count, answered)
    }
    #endif

    private func load() async {
        guard phase == .loading else { return }
        FirstAnalysisMomentStore.shared.launched() // Design W3 H13: the first 100 % (DS-08), read before the marker may be reset below
        _ = FinishAnnouncementStore.shared // Design W3 H14: made at launch, iOS says long before a run ends if notifications are allowed (Q2)
        TimeJourneyStore.shared.launched() // „Deine Zeitreise“ (A195): before the marker may be reset below, too
        // Every start checks the copy anew (also after "Neu aufbauen"): until then it is not written.
        restoreChecked = false
        restoreFailed = nil
        libraryRestoreWaits = false
        analysisAfterRestore = nil
        // Each step's end in the UI test's watch file, with the CPU seconds so far
        // (`MainThreadWatch.noteStartStep`; the parts of "derived" in `refreshDerived`, Z12).
        let step = MainThreadWatch.shared.noteStartStep
        step("begin")
        do {
            // The folder is made and marked off the main thread: in UI run 45589509156 its file
            // calls (setResourceValues) held the main thread at launch.
            let real = try await Task.detached(priority: .userInitiated) { try Self.databaseURL() }.value
            if UITestSupport.rebuildsDatabase {
                AlbumistStore.quarantineDatabase(at: real)
                // Where the analysis got to belongs to the database set aside (review of d612bc0:
                // the stale "64 %" was the stress run's drop to 38 %).
                AnalysisMarker.reset()
            }
            // Opened off the main thread: the integrity check and migrations read the file.
            let url = UITestSupport.databaseURL(real)
            let store = try await Task.detached(priority: .userInitiated) { try AlbumistStore(url: url) }.value
            self.store = store
            // One set aside after a start error is there for support, not for good (finding Z602).
            Task.detached(priority: .background) { AlbumistStore.forgetQuarantined(at: real, olderThan: AlbumistStore.quarantineStays) }
            albumMemory = UITestSupport.albumMemory.map { AlbumMemoryKeeper(store: store, library: library, memory: $0) }
            step("store")
            // Where the analysis got to (UserDefaults, restored by a device backup) belongs to
            // this database only; the database folder is not backed up (review of 9f0bc40).
            let identity = try await store.identity()
            // Photos set aside under "Ausgewählte Fotos" count (review P1-07).
            let hasPhotos = try await ResumedRun.databaseHasPhotos(store)
            databaseID = identity.id
            if let marker = AnalysisMarker.unfinished,
               !ResumedRun.markerApplies(markerDatabase: marker.database, database: identity.id, databaseHasPhotos: hasPhotos) {
                AnalysisMarker.reset()
            } else if identity.isNew, !hasPhotos {
                // A new, empty database: its first analysis is a full one, not a quick check.
                AnalysisMarker.reset()
            }
            restorePause()
            // A UI run installed again: iOS forgot the access with the app (`UITestSupport.isReinstalled`).
            access = UITestSupport.isReinstalled ? .notDetermined : await library.access()
            // A rebuilt (or newly restored) database gets the user's decisions back first.
            await restoreFromBackupIfNeeded(store)
            step("restore")
            lastSafetyBackup = Self.safetyBackupDate()
            // A value of the user's this build cannot read is set aside unchanged before anything
            // reads it: it never ends the start, and "Neu aufbauen" never brings it back as it was
            // (audit 9.12.2026, N-03, BX149).
            try await setAsideUnreadableValues(store)
            do {
                // Fields added by an update come from the defaults (plugin review 15.11., K3). None stored: a new
                // database; after a copy nobody can read its choices on privacy are unknown, so the most private ones.
                settings = try await store.value(OrganizationSettings.self, forKey: Key.settings, defaults: OrganizationSettings())
                    ?? (restoredFromBackup?.setAside == true ? .afterUnreadable(nil) : OrganizationSettings())
            } catch {
                // Not readable even then: the app starts with the standard settings (the choices on
                // privacy the most private ones) and says so, instead of not starting at all.
                settings = .afterUnreadable(nil)
                message = .failure(String(localized: """
                    Deine Einstellungen ließen sich nicht lesen und stehen wieder auf den Standardwerten. \
                    Bitte prüfe sie in den Einstellungen.
                    """))
            }
            // "Nicht an diese Reise erinnern", chosen on a notification while Albumist was closed (A158).
            await followReminders(store)
            await followTitleLanguage(store)
            await dropOldRootFolderDefault(store)
            decisions = try await store.value([AlbumistID: ProposalDecision].self, forKey: Key.decisions) ?? [:]
            userTitles = try await store.value([AlbumistID: String].self, forKey: Key.titles) ?? [:]
            let map = await Task.detached(priority: .userInitiated) { try? WorldMapResource.load() }.value
            worldMap = map
            knownFolders.readCountries(of: map)
            step("settings-map")
            pipeline = AnalysisPipeline(
                store: store, reader: library,
                analyzer: UITestSupport.analyzer(VisionAnalyzer()),
                geocoder: UITestSupport.geocoder(SystemGeocoder()),
                map: map, conditions: UITestSupport.conditions(DeviceConditions()), settings: settings,
                foregroundOnlineBudget: 60,
                // UI tests slow each photo down to see a run in progress: one lane keeps that.
                contentLanes: UITestSupport.slowsAnalysis ? 1 : 4,
                findsRegularPlaces: Self.findsRegularPlaces
            )
            tripCorrections = (try? await pipeline?.tripCorrections()) ?? TripCorrections()
            recurringPlaces = (try? await pipeline?.recurringPlaceAnswers()) ?? RecurringPlaceAnswers()
            homeSettings = (try? await pipeline?.homeSettings()) ?? HomeSettings()
            analysisScope = (try? await pipeline?.storedScope()) ?? .all
            step("pipeline")
            // Deleted and installed again: Albumist's albums and history come back, before anything compares them (A173).
            _ = await bringBackAlbums()
            // A plan that finished right before the app was closed stores its results now,
            // before the album check in `refreshDerived` compares: what the plan changed is not
            // the user's doing (plugin review W2).
            await finishPendingFinalizations()
            step("finalize")
            await refreshDerived()
            step("derived")
            // A plan that stopped half way (app closed during "Jetzt umsetzen") is offered
            // on the overview: continue or take back.
            interruptedPlan = try? await store.openInterruptedPlan()
            // The first start after the update remembers every album the database knows.
            rememberAlbums()
            // Photo access taken away after the introduction: a screen of its own, not the
            // introduction again, whose "Analyse starten" would replace the part of the library
            // chosen before (plugin review W4).
            switch StartScreen.after(onboardingDone: onboardingDone, access: access) {
            case .introduction: phase = .onboarding
            case .noPhotoAccess: phase = .noAccess
            case .main: phase = .ready
            }
            step("ready")
            await nameSuggestionsInTheirLanguage()
        } catch {
            step("failed")
            phase = .failed(error.localizedDescription, isDamaged: (error as? SQLiteError)?.isDamaged == true)
        }
    }

    /// "Nicht an diese Reise erinnern" on a notification since the last start goes into the stored settings (`remindersRead`).
    private func followReminders(_ store: AlbumistStore) async {
        guard remindersRead(),
              ((try? await store.value(OrganizationSettings.self, forKey: Key.settings, defaults: OrganizationSettings())) ?? nil) != nil else { return }
        try? await store.setValue(settings, forKey: Key.settings)
    }

    /// The album names follow the iPhone's language unless the user picked another one (Z430). Settings stored by an earlier
    /// version keep from now on which of the two holds; without stored settings there is nothing to write.
    private func followTitleLanguage(_ store: AlbumistStore) async {
        let read = settings
        settings.followTitleLanguage(of: .deviceDefault)
        guard settings != read, ((try? await store.value(OrganizationSettings.self, forKey: Key.settings)) ?? nil) != nil else { return }
        try? await store.setValue(settings, forKey: Key.settings)
    }

    /// Decision 15.11. (Fuchs): no "Albumist" folder above the albums. Earlier installs that
    /// kept the old default switch once, unless albums were already made in that folder, so
    /// nothing ends up in two places.
    private func dropOldRootFolderDefault(_ store: AlbumistStore) async {
        let key = "settings.rootFolderDefaultDropped"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        guard settings.rootFolderTitle == "Albumist", (try? await store.managedAlbums())?.isEmpty ?? false else { return }
        settings.rootFolderTitle = ""
        try? await store.setValue(settings, forKey: Key.settings)
    }

    /// The run that goes on from where the marker says the one before stopped.
    private static func resumed(from point: AnalysisMarker.Point) -> ResumedRun {
        ResumedRun(stage: point.stage, completed: point.completed, shown: point.overall, left: point.left, photos: point.photos,
                   seconds: point.secondsLeft, updated: point.version.map { $0 != AnalysisPipeline.analysisVersion } ?? false,
                   newWork: ResumedRun.NewWork.fromMarker(point.newWork, flag: point.newAreas), caughtUp: point.caughtUp)
    }

    /// Paused by the user before this launch: the paused card where the analysis stood, with
    /// "Fortsetzen"; no run starts by itself (`AnalysisState.pausedByUser`).
    private func restorePause() {
        guard AnalysisMarker.pausedByUser else { return }
        analysis.pausedByUser = true
        analysis.needsResume = false
        if let point = AnalysisMarker.unfinished {
            // The bar and every number as they stood at the Pause (finding Z637: the bar was empty, "Details" said 0 % and VoiceOver
            // another number, worked out with the widths of a library not known yet).
            analysis.widths = point.widths ?? .standard
            analysis.resumed = Self.resumed(from: point)
            if let completed = point.completed, let total = point.total, AnalysisPipeline.Stage.allCases.indices.contains(point.stage - 1) {
                analysis.stoppedAt = AnalysisCardState.Position(step: AnalysisStep(AnalysisPipeline.Stage.allCases[point.stage - 1]),
                                                                completed: completed, total: total)
            }
            analysisBar = analysis.shownOverall
        }
        updateCard()
    }

    /// "Neu aufbauen" on the start error screen: the damaged database is set aside (one copy
    /// is kept for support) and Albumist starts fresh. Photos and albums are not touched.
    func rebuildAfterFailure() async {
        guard case .failed = phase else { return }
        if let url = try? Self.databaseURL() {
            AlbumistStore.quarantineDatabase(at: url)
            // The new database starts from nothing: no "Macht da weiter … 64 %" over an empty one. Where the old one could not be moved it may
            // open after all, and goes on where it was (BEFUNDE Z792).
            if !FileManager.default.fileExists(atPath: url.path) { AnalysisMarker.reset() }
        }
        await startOver()
    }

    /// "Erneut versuchen" on the start error screen, and by itself each time the app comes back (finding Z636): the start once more on the
    /// same database. With room on a full iPhone again, or a file that can be read again, everything is there as before; until then
    /// "Neu aufbauen" was the only way, and hours of analysis were gone.
    /// The night does so too (`refine`), without a run of the app's: else it did nothing until Albumist was opened (BEFUNDE Z792).
    func startAgain(analyses: Bool = true) async {
        guard case .failed = phase else { return }
        await startOver(analyses: analyses)
    }

    private func startOver(analyses: Bool = true) async {
        bootstrapTask = nil
        // The check of the failed start no longer counts: from here until the new start checked the
        // copy, nothing writes it, also not the database set aside (second review of PRIV-14, K5).
        restoreChecked = false
        phase = .loading
        await bootstrap()
        // The analysis starts right away, as at a normal launch.
        if phase == .ready && access.canRead && !UITestSupport.isRunning {
            LibraryChangeWatcher.shared.start()
            if analyses { startAnalysis() }
        }
    }

    // MARK: Safety backup

    /// When the decisions were last copied for the device backup (shown under Verlauf).
    private(set) var lastSafetyBackup: Date?
    /// Set when this start restored the decisions from the copy; the overview says so once.
    var restoredFromBackup: BackupRestore?
    /// Suggestions an update of the matching rules set back to open (re-check 16.11.): their
    /// "ergänzen" was accepted under the old rules and is no longer a certain match. The
    /// overview says so until the user taps OK. The count is stored by the pipeline in the
    /// same transaction as the reopened decisions (`AnalysisPipeline.recheckedSuggestionsKey`).
    var recheckedSuggestions = 0

    /// "OK" under the ring: the note that the count came back lower after the labels is gone.
    func dismissRecountNote() {
        recountNote = nil
    }

    /// "OK" on the card.
    func dismissRecheckNotice() {
        recheckedSuggestions = 0
        Task { try? await store?.setValue(0, forKey: AnalysisPipeline.recheckedSuggestionsKey) }
    }

    struct BackupRestore: Equatable {
        /// When the copy was made (when it was set aside, for a copy that could not be read).
        var date: Date
        var albums: Albums
        /// Something came back at this start.
        var restored = true
        /// What did not come back yet (`SafetyBackupRestore.failed`): the card says so and offers
        /// "Erneut versuchen" instead of "OK" (audit 9.12.2026, PRIV-14).
        var notYet: SafetyBackupRestore.Failure?
        /// The copy could not be read and was set aside unchanged; the app starts without it.
        var setAside = false

        enum Albums: Equatable {
            /// The copy had no album records or history.
            case noAlbums
            /// Album records and history came back too.
            case included
            /// The copy came from another library (new iPhone): only the decisions came back.
            case otherLibrary
            /// Album records wait until Albumist may see all photos (to check the library).
            case waiting
        }

        /// The card after a restore at launch or a new try: shown when something came back, when
        /// something did not come back yet, or when the copy was set aside; still shown from earlier
        /// in this start (album records that waited for photo access and followed). What became of
        /// album records and history replaces what the card said before, and so does what is still
        /// missing: a try that brought everything in turns "noch nicht" into "zurückgeholt".
        static func after(_ outcome: SafetyBackupRestore, date: Date, previous: BackupRestore?) -> BackupRestore? {
            if outcome.setAside != nil { return BackupRestore(date: date, albums: .noAlbums, restored: false, setAside: true) }
            var card = previous ?? BackupRestore(date: date, albums: .noAlbums, restored: false)
            card.date = date
            card.restored = card.restored || outcome.restored
            switch outcome.albums {
            case .included?: card.albums = .included
            case .otherLibrary?: card.albums = .otherLibrary
            case .waiting?: card.albums = .waiting
            case nil: break
            }
            card.notYet = outcome.failed
            guard card.restored || card.notYet != nil || card.setAside else { return nil }
            return card
        }
    }
    @ObservationIgnored private var safetyBackupTask: Task<Void, Never>?

    /// The copy of the user's decisions. Unlike the database it is part of the iPhone backup.
    static func safetyBackupURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("\(AppInfo.supportFolderName) Backup", isDirectory: true)
            .appendingPathComponent("decisions.json")
    }

    static func safetyBackupDate() -> Date? {
        guard let url = try? safetyBackupURL() else { return nil }
        return safetyBackupDate(at: url)
    }

    /// When the copy at `url` was last written ("Zuletzt gesichert" under the history); nil
    /// without a copy, and then the history says nothing about a backup.
    static func safetyBackupDate(at url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Copies the decisions shortly after a change (several changes in a row are one write),
    /// or at once.
    func saveSafetyBackup(immediately: Bool = false) {
        guard store != nil, UITestSupport.allowsSafetyBackup else { return }
        safetyBackupTask?.cancel()
        safetyBackupTask = Task { [weak self] in
            if !immediately {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
            }
            await self?.writeSafetyBackup()
        }
    }

    /// Writes the copy and returns once it is on disk (the app is going to the background).
    func writeSafetyBackupNow() async {
        safetyBackupTask?.cancel()
        await writeSafetyBackup()
    }

    private func writeSafetyBackup() async {
        // Only once this start checked the copy, never from a start that failed, and not while what
        // the copy holds did not come back (audit 9.12.2026, N-03, N-04, PRIV-14). The database's own
        // mark (`AlbumistStore.OpenRestore`) holds the copy as well, also while album records of the
        // copy wait for photo access and in a later start: the snapshot is refused then.
        guard let store, UITestSupport.allowsSafetyBackup,
              SafetyBackupWriter.mayWrite(startChecked: restoreChecked, startFailed: startFailed, restoreFailed: restoreFailed != nil),
              let snapshot = try? await store.safetyBackupSnapshot(), let url = try? Self.safetyBackupURL() else { return }
        // Nothing decided yet and no earlier copy: nothing to keep.
        if snapshot.backup.isEmpty && !FileManager.default.fileExists(atPath: url.path) { return }
        if safetyBackupWriter == nil {
            safetyBackupWriter = SafetyBackupWriter(url: url) { url in
                try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                                       ofItemAtPath: url.path)
            }
        }
        // One write at a time, and an older snapshot never replaces a newer one (audit 2, 3.2).
        let written = (try? await safetyBackupWriter?.write(snapshot.backup, sequence: snapshot.sequence)) ?? false
        if written { lastSafetyBackup = snapshot.backup.createdAt }
    }
    @ObservationIgnored private var safetyBackupWriter: SafetyBackupWriter?

    /// This start checked the copy (`restoreFromBackupIfNeeded`). Before that the copy is never
    /// written: a database opened a moment ago may still wait for what the copy holds (audit
    /// 9.12.2026, N-04: going to the background right after the database opened).
    @ObservationIgnored private var restoreChecked = false
    /// What of the copy did not come back (`SafetyBackupRestore.failed`): no run starts and the copy
    /// is not written until a new try brings it, at each return to the app and with "Erneut
    /// versuchen" on the card (audit 9.12.2026, PRIV-14). Set only from the outcome of a try, never
    /// before its awaits (N-07).
    @ObservationIgnored private(set) var restoreFailed: SafetyBackupRestore.Failure?
    /// Album records and history of the copy wait for photo access (`SafetyBackupRestore.Albums.waiting`).
    /// The database marks them as open, so the copy keeps them, also for a later start.
    @ObservationIgnored private var libraryRestoreWaits = false
    /// What a copy held about albums that were not there when it was restored (`bringBackAlbums`).
    @ObservationIgnored var albumsAside: AlbumsAside?
    /// The copy is settled and no change runs: what the memory of the albums holds may come back (`bringBackAlbums`).
    var mayBringBackAlbums: Bool { restoreChecked && restoreFailed == nil && !libraryRestoreWaits && !execution.isRunning }
    /// An analysis asked for while what of the copy did not come back held every run: it starts once
    /// everything is in, with what was asked for (`startAnalysisAfterRestore`).
    @ObservationIgnored private var analysisAfterRestore: QueuedAnalysis?
    /// A new try is running: a tap or a return to the app meanwhile starts no second one.
    private(set) var restoreRetrying = false

    /// The start ended on the error screen: the copy is never written from there (N-03).
    private var startFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    /// Restores the copy into a database that lacks what it holds (rebuilt after damage, a new
    /// install from an iPhone backup, or a start whose restore did not get through). The decisions
    /// come back at once; album records and history only when the copy belongs to this library,
    /// which needs photo access to check. The rules are `SafetyBackup.restoreAtLaunch`
    /// (AlbumistStore, tested on Linux: RebuildRestoreTests, SafetyBackupRestoreFailureTests).
    @discardableResult
    private func restoreFromBackupIfNeeded(_ store: AlbumistStore) async -> SafetyBackupRestore {
        guard UITestSupport.allowsSafetyBackup, let url = try? Self.safetyBackupURL() else {
            // Without a place for the copy nothing can be read or written.
            restoreChecked = true
            return SafetyBackupRestore()
        }
        let outcome = await SafetyBackup.restoreAtLaunch(from: url, into: store) { backup in await self.belongsToThisLibrary(backup) }
        // Set only now, from the outcome: nothing between the start of the try and its end changes
        // whether the copy may be written (N-07).
        restoreChecked = true
        restoreFailed = outcome.failed
        libraryRestoreWaits = outcome.albums == .waiting
        if outcome.albums == .otherLibrary {
            // Another library (new iPhone with new album identifiers): the old album records
            // would read as "deleted by you". The copy is renewed without them; they are kept beside it (`AlbumsAside`).
            saveSafetyBackup(immediately: true)
        }
        // What the overview's card says (AppModelRestoreCardTests).
        // A copy without a date (not even the day it was last written could be read): the day the card
        // named before, today only for a first card (second review of PRIV-14, K3).
        let date = outcome.copyDate ?? restoredFromBackup?.date ?? Date()
        restoredFromBackup = BackupRestore.after(outcome, date: date, previous: restoredFromBackup)
        return outcome
    }

    /// "OK" on the card "Entscheidungen zurückgeholt": it goes and does not come back at this start.
    func dismissRestoredFromBackup() {
        restoredFromBackup = nil
    }

    /// "Erneut versuchen" on the card, and a run the user asks for while what of the copy did not
    /// come back holds it: a new try; once everything is in, the run held meanwhile starts. When it
    /// did not work again, the card stays and a message says so. While a try runs (a return to the
    /// app), its outcome counts: no second try, and no message before it ended.
    func retryRestore() async {
        guard restoreFailed != nil, !restoreRetrying else { return }
        await restoreAgain()
        // What is still missing after this try (second review of PRIV-14, K2).
        switch restoreFailed {
        case nil: return
        case .decisions?:
            message = .failure(String(localized: """
                Deine Entscheidungen ließen sich noch immer nicht übernehmen. Die Sicherung bleibt unverändert. \
                Prüfe, ob auf dem iPhone Speicher frei ist, und versuch es dann noch einmal.
                """))
        case .albums?:
            message = .failure(String(localized: """
                Die Alben von Albumist und der Verlauf ließen sich noch immer nicht übernehmen. Die Sicherung bleibt unverändert. \
                Prüfe, ob auf dem iPhone Speicher frei ist, und versuch es dann noch einmal.
                """))
        }
    }

    /// A new try at what of the copy is still missing (`retryRestore`, a return to the app, the photo
    /// access granted or widened). What came back is read as a start reads it, and the run held
    /// meanwhile starts.
    private func restoreAgain() async {
        switch phase {
        case .loading, .failed: return
        case .onboarding, .noAccess, .ready: break
        }
        guard let store, !restoreRetrying else { return }
        restoreRetrying = true
        defer { restoreRetrying = false }
        let outcome = await restoreFromBackupIfNeeded(store)
        if outcome.restored { await reloadRestoredState(store) }
        startAnalysisAfterRestore()
    }

    /// A run asked for while what of the copy did not come back holds every run (PRIV-14) waits for
    /// it, as one with any asked for before (as during a change in "Dein Zuhause": one the user asked
    /// for keeps what it gets). One the user asks for tries the restore again at once.
    private func holdUntilRestored(scope: OrganizationScope?, mode: AnalysisPipeline.Mode, cause: AnalysisStartCause) {
        let queued = analysisAfterRestore
        analysisAfterRestore = QueuedAnalysis(scope: scope ?? queued?.scope,
                                              mode: mode == .incremental ? (queued?.mode ?? mode) : mode,
                                              cause: cause.joined(with: queued?.cause))
        if cause.isUserInitiated { Task { await retryRestore() } }
    }

    /// Everything of the copy is in: the run held meanwhile starts, with what was asked for.
    private func startAnalysisAfterRestore() {
        guard restoreFailed == nil, let queued = analysisAfterRestore else { return }
        analysisAfterRestore = nil
        startAnalysis(scope: queued.scope, mode: queued.mode, cause: queued.cause)
    }

    /// What a try brought back, read as a start reads it: the user's values (unreadable ones set
    /// aside first), the plans of the copy that ran but were not finished then, the overview.
    private func reloadRestoredState(_ store: AlbumistStore) async {
        do {
            try await setAsideUnreadableValues(store)
        } catch {
            // The database could not be asked: each read below keeps what the app holds.
        }
        let chosen = settings
        settings = (try? await store.value(OrganizationSettings.self, forKey: Key.settings, defaults: OrganizationSettings())) ?? settings
        // A more private choice the app holds and the database does not (storing it failed meanwhile)
        // stays, before any run reads the settings, and is stored anew (second review of PRIV-14, N3).
        settings.followTitleLanguage(of: .deviceDefault)
        let privacy = settings.privacy.keepingStricterChoices(of: chosen.privacy)
        let keepsChoice = privacy != settings.privacy
        settings.privacy = privacy
        // A reminder said no to meanwhile stays away too (A158).
        let reminders = settings.reminders.keepingQuieterChoices(of: chosen.reminders)
        let keepsReminders = reminders != settings.reminders
        settings.reminders = reminders
        decisions = (try? await store.value([AlbumistID: ProposalDecision].self, forKey: Key.decisions)) ?? decisions
        userTitles = (try? await store.value([AlbumistID: String].self, forKey: Key.titles)) ?? userTitles
        await pipeline?.update(settings: settings)
        if keepsChoice || keepsReminders { saveSettings() }
        tripCorrections = (try? await pipeline?.tripCorrections()) ?? tripCorrections
        recurringPlaces = (try? await pipeline?.recurringPlaceAnswers()) ?? recurringPlaces
        homeSettings = (try? await pipeline?.homeSettings()) ?? homeSettings
        analysisScope = (try? await pipeline?.storedScope()) ?? analysisScope
        // Plans of the copy that ran but were not finished then are finished now (audit 2, 3.1),
        // before the album check in `refreshDerived` compares (plugin review W2).
        await finishPendingFinalizations()
        await refreshDerived()
        interruptedPlan = try? await store.openInterruptedPlan()
        saveSafetyBackup()
    }

    /// Sets aside, unchanged, each value of the user's this build cannot read (`StartValues`) and
    /// says which; the app goes on without it.
    private func setAsideUnreadableValues(_ store: AlbumistStore) async throws {
        let setAside = try await StartValues.setAsideUnreadable(in: store)
        guard !setAside.isEmpty else { return }
        // Of the settings only the choices on privacy stay, and one nobody can read any more is off
        // (`OrganizationSettings.afterUnreadable`): with the places off the message says so.
        let kept = setAside.contains(.settings)
            ? try await store.value(OrganizationSettings.self, forKey: Key.settings, defaults: OrganizationSettings()) : nil
        message = Self.setAsideMessage(setAside, placesOff: kept?.privacy.allowOnlineGeocoding == false)
    }

    /// What the app says after values were set aside (`setAsideUnreadableValues`).
    static func setAsideMessage(_ values: [StartValues.Value], placesOff: Bool = false) -> AppMessage {
        let names = values.map { value -> String in
            switch value {
            case .settings: String(localized: "deine Einstellungen")
            case .decisions: String(localized: "deine Entscheidungen zu Vorschlägen")
            case .titles: String(localized: "deine eigenen Namen für Vorschläge")
            case .tripCorrections: String(localized: "deine Änderungen an Reisen")
            case .recurringPlaces: String(localized: "deine Antworten zu Orten, an denen du öfter bist")
            case .home: String(localized: "deine Angaben zu „Dein Zuhause“")
            case .scope: String(localized: "die Auswahl der Fotos für die Analyse")
            case .tripIdentities: String(localized: "die Zuordnung deiner Reisen")
            }
        }
        let list = names.formatted(.list(type: .and))
        let text = String(localized: """
            Albumist konnte \(list) nicht lesen, zum Beispiel nach dem Wechsel auf eine ältere Version. \
            Was sich nicht lesen ließ, ist unverändert aufbewahrt; Albumist arbeitet ohne es weiter. \
            Deine Fotos und Alben in Fotos bleiben, wie sie sind.
            """)
        guard placesOff else { return AppMessage(title: String(localized: "Nicht alles lesbar"), text: text) }
        // A paragraph of its own: this one asks for a look at the settings.
        let places = String(localized: "„Orte online genauer bestimmen“ ist jetzt aus. Einschalten kannst du es in den Einstellungen.")
        return AppMessage(title: String(localized: "Nicht alles lesbar"), text: text + "\n\n" + places)
    }

    /// Nil while that cannot be told yet: no photo access, or limited access that may hide
    /// the albums.
    private func belongsToThisLibrary(_ backup: SafetyBackup) async -> Bool? {
        // The rule for full, limited and no access is `SafetyBackup.belongsToLibrary` (tested), asked of more than one list.
        await backup.belongs(to: library, access: access)
    }

    /// A change to Photos was refused because the copy is not all back (`claimExecution`): the access
    /// is read anew (album records waiting for it follow, `restoreWaitingLibraryState`), and a try that
    /// failed is made again.
    private func restoreBeforeChanges() async {
        await refreshAccess()
        if restoreFailed != nil { await retryRestore() }
    }

    /// After the photo access was granted or widened: album records waiting in the copy
    /// come back now if they belong to this library.
    private func restoreWaitingLibraryState() async {
        guard libraryRestoreWaits, access.canRead else { return }
        await restoreAgain()
    }

    /// Off the main thread (it creates and marks the folder; `load`).
    nonisolated static func databaseURL() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent(AppInfo.supportFolderName, isDirectory: true)
        // The database holds recognized text of screenshots and documents: encrypted at rest
        // once the device was unlocked after boot (needed so background analysis still works).
        let protection: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: protection)
        try? FileManager.default.setAttributes(protection, ofItemAtPath: base.path)
        // The analysis can be rebuilt from the library; keep the whole folder out of backups.
        // (Set on the folder: a resource value on a file that does not exist yet is lost.)
        var folder = base
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        // Before anything opens it: a database an older build wrote under an earlier file name
        // moves to the current name once (the rename to Albumist); if that move fails, everything
        // goes back and the earlier file opens with its log, never a new empty database next to
        // it. If even the way back fails, the start fails (start error screen), nothing is deleted.
        let url = try DatabaseFile.prepare(in: base).url
        for suffix in ["", "-wal", "-shm"] {
            let path = url.path + suffix
            if FileManager.default.fileExists(atPath: path) {
                try? FileManager.default.setAttributes(protection, ofItemAtPath: path)
            }
        }
        return url
    }

    func requestAccess() async {
        access = await library.requestAccess()
        await restoreWaitingLibraryState()
        await bringBackAlbumsAfterAccessChange()
        followAccess()
    }

    /// Reads the access again, e.g. after the user came back from the Settings app.
    func refreshAccess() async {
        // Written only when it changed: screens call this whenever they appear, and every
        // write draws again each screen that reads the access.
        let current = await library.access()
        if access != current { access = current }
        await restoreWaitingLibraryState()
        await bringBackAlbumsAfterAccessChange()
        followAccess()
    }

    /// The access is back on the "Kein Zugriff" screen (plugin review W4): Albumist goes on
    /// where it was, with the part of the library chosen before. The scope is not touched.
    private func followAccess() {
        guard phase == .noAccess, StartScreen.noPhotoAccess.afterAccessChange(to: access) == .main else { return }
        phase = .ready
        LibraryChangeWatcher.shared.start()
        if !UITestSupport.isRunning { startAnalysis() }
    }

    /// The end of the onboarding: the first run starts with the settings as they are, place names from Apple included
    /// (Fuchs 21.12.2026, E30-98; the question of E30-20 is gone). It touches no setting: "Orte online genauer bestimmen"
    /// turned off before (an earlier version's choice, a restored copy) stays off, and the pipeline holds it already.
    func finishOnboarding(scope: OrganizationScope) {
        onboardingDone = true
        phase = .ready
        if access.canRead { LibraryChangeWatcher.shared.start() }
        // Design W1 H5 (decision 3B): no notification question at the start; the analysis card
        // asks with "Bescheid sagen, wenn fertig" once the analysis takes a while.
        startAnalysis(scope: scope, cause: .tap)
    }

    /// "Nur 2026" or the whole library, also later in Settings and on the overview. A run in
    /// progress stops first; the new one goes on from what is analysed already.
    func changeScope(_ scope: OrganizationScope) {
        guard scope != analysisScope else { return }
        analysisScope = scope
        // The ring counts the new part at once, over what is analysed already, like the lists
        // (`analysisScope` makes them anew): "Sortiert" and "x von y" agree right away, not only
        // once the run for the new part has ended (second review 18.11.).
        Task { await refreshDerived() }
        Task {
            // Stored first: whichever run starts next (this one, a catch-up, the next launch)
            // works on the new part, also if another run slips in before ours.
            try? await pipeline?.setScope(scope)
            if analysis.isRunning { analysisControl?.pause() }
            // Also the end of a run that started the one in progress, or that is still at its end.
            await analysisTasksEnded()
            // Changed again meanwhile: that call starts its own run.
            guard analysisScope == scope else { return }
            // Only now: late progress of the old run cannot mark the new part as half done.
            AnalysisMarker.reset()
            startAnalysis(cause: .tap)
        }
    }

    // MARK: Settings

    func saveSettings() {
        let settings = settings
        Task {
            // The analysis first, then the store: "Orte online genauer bestimmen" or the iCloud
            // download switched off holds for the next request at once, not only once a busy store
            // has written it (audit 9.12.2026, PRIV-11, second review, finding Z134).
            let previous = await pipeline?.update(settings: settings)
            try? await store?.setValue(settings, forKey: Key.settings)
            saveSafetyBackup()
            // Compared with the settings the runs used until now: "Themen" or "Dokumente" turned
            // on (labels for the photos analysed before), the text step, finer places, online
            // lookups or hidden photos need a run.
            if let previous {
                runAfterSettingsChange(from: previous, to: settings)
                // "Album fürs Zuhause vorschlagen", "Städte als eigene Alben", "Länder als eigene
                // Alben" and the areas need no run, only the suggestions again (review P1-10,
                // findings U-15 and Z426): the home, the towns, the countries or the trips come or
                // go at once. A run the change started makes them itself.
                if AnalysisPipeline.settingsChangeRemakesSuggestions(from: previous, to: settings),
                   !AnalysisPipeline.settingsChangeNeedsRun(from: previous, to: settings) {
                    await remakeSuggestionsForSettings()
                }
            }
            await refreshDerived()
        }
    }

    /// The suggestions made again for a change of the settings that needs no run (finding U-15),
    /// under the same guard as a change in "Dein Zuhause": the choices as they are now are stored
    /// first, and no analysis, plan or rebuild starts meanwhile (one asked for starts after).
    /// While one of them is busy, they are owed (`OwedSuggestions`) and made when it ends
    /// (second check of U-15: a run past reading the settings missed the switch, a plan writing
    /// its choices must not see the suggestions change under it, and a second switch during a
    /// remake was left out).
    private func remakeSuggestionsForSettings() async {
        guard owedSuggestions.saved(free: canChangeHome && pipeline != nil), let pipeline else { return }
        await remakeSuggestions(pipeline)
    }

    /// The iPhone's language changed since the suggestions were made (Z425): they are named again at
    /// once, on screen already, and the analysis of this start follows. Not while the user's choices
    /// wait for their copy (`restoreFailed`): suggestions are never made without them.
    private func nameSuggestionsInTheirLanguage() async {
        guard phase == .ready, restoreFailed == nil, await pipeline?.suggestionsAreInAnotherLanguage() == true else { return }
        await remakeSuggestionsForSettings()
        await refreshDerived()
    }

    /// An album that was missing for a while is there again, and with it its suggestion (new photos of the trip are offered for
    /// it; Z678). `now`: not while a change is being planned, nor in the app's start before the user's choices are read; then the
    /// suggestions are owed.
    private func suggestAgainWithWhatIsBack(now: Bool) {
        guard now, phase == .ready, restoreFailed == nil else {
            _ = owedSuggestions.saved(free: false)
            return
        }
        Task {
            await remakeSuggestionsForSettings()
            await refreshDerived()
        }
    }

    /// The suggestions owed to a change of the settings (`OwedSuggestions`), once what held
    /// them back has ended: an analysis, a plan, a remake or a change in "Dein Zuhause".
    private func makeOwedSuggestions() async {
        guard owedSuggestions.ended(free: canChangeHome && pipeline != nil), let pipeline else { return }
        await remakeSuggestions(pipeline)
    }

    private func remakeSuggestions(_ pipeline: AnalysisPipeline) async {
        homeChangeRunning = true
        defer {
            homeChangeRunning = false
            startAnalysisAfterHomeChange()
        }
        do {
            try await store?.setValue(storedDecisions(decisions), forKey: Key.decisions)
            _ = try await pipeline.resuggest(always: true)
            suggestionsRemade = true
        } catch {
            message = .failure(error.localizedDescription)
        }
    }

    /// The suggestions again with the towns that came beside the app (`askForOpenTowns`): as the end of a run makes them, so
    /// nothing on screen waits for it. False when it failed: owed, never an alert.
    func remakeSuggestionsWithTheTowns(_ pipeline: AnalysisPipeline, _ control: AnalysisRunControl) async -> Bool {
        do {
            try await store?.setValue(storedDecisions(decisions), forKey: Key.decisions)
            _ = try await pipeline.resuggest(always: true, onlyTowns: true, control: control)
            return true
        } catch {
            return false
        }
    }

    /// A home the user chose gets the town that is known there now (`HomeSettings.namingHomes`).
    func nameHomes(_ components: (HomePlace) -> PlaceComponents?) {
        let named = homeSettings.namingHomes(components)
        if named != homeSettings { homeSettings = named }
    }

    /// An analysis asked for while the suggestions were made again starts now, with what was
    /// asked for (its end makes what is owed); without one, suggestions owed meanwhile are made.
    private func startAnalysisAfterHomeChange() {
        if let queued = analysisAfterHomeChange {
            analysisAfterHomeChange = nil
            startAnalysis(scope: queued.scope, mode: queued.mode, cause: queued.cause)
        } else if owedSuggestions.owed {
            Task { await makeOwedSuggestions() }
        }
    }

    /// Starts the run a settings change needs. A run in progress is not asked for anything: its
    /// end compares what it read with the settings then and starts one more run right away if
    /// it missed the change (`AnalysisRunEnd`). A Pause stays: "Fortsetzen" does the new work
    /// too (`AnalysisPipeline.runAfterSettingsChange`). Started like a tap (the change is the
    /// user's): background time for a long run, and the retries count from nothing again.
    private func runAfterSettingsChange(from previous: OrganizationSettings, to settings: OrganizationSettings) {
        let next = AnalysisPipeline.runAfterSettingsChange(
            from: previous, to: settings, running: analysis.isRunning,
            pausedByUser: analysis.pausing || analysis.isPausedByUser, mayStart: runMayStartNow)
        switch next {
        case .now: startAnalysis(cause: .tap)
        case .afterCurrentRun, .whenResumed, .noRun: break
        }
    }

    /// A run may start now by itself: past the introduction, the photos readable, no plan claimed
    /// or being written (claimed before its first await, `isRunning` follows later: review of
    /// the labels fix, finding 10), no rebuild of the analysis. Each of those ends with a run.
    var runMayStartNow: Bool {
        phase == .ready && access.canRead && !executionClaimed && !execution.isRunning && !analysisResetting
    }

    // MARK: Analysis

    /// `cause`: why the run is asked for (`AnalysisStartCause`). One the user asked for (a tap,
    /// or a change of the user's that needs a run) asks iOS to go on in the background with
    /// progress on the Lock Screen (iOS 26 continued processing) for every long run, not only
    /// the first one (first device test 15.11.: shown once, then never again).
    /// `scope`: a new part of the library to work on; `nil` keeps the stored one.
    func startAnalysis(scope: OrganizationScope? = nil, mode: AnalysisPipeline.Mode = .incremental,
                       cause: AnalysisStartCause = .automatic) {
        MainThreadWatch.shared.section("start analysis") {
            startAnalysisNow(scope: scope, mode: mode, cause: cause)
        }
    }

    private func startAnalysisNow(scope: OrganizationScope?, mode: AnalysisPipeline.Mode, cause: AnalysisStartCause) {
        // A run slipped in between storing the user's change and this start (a change in Photos,
        // a retry): one more run follows it, so the change is always applied.
        if cause.asksForARunAfter(running: analysis.isRunning) { changeAfterRun = true }
        // What of the copy did not come back holds every run (audit 9.12.2026, PRIV-14): a run
        // would make suggestions without the user's decisions, or without Albumist's own albums.
        // The run waits; one the user asks for tries the restore again (`holdUntilRestored`).
        if restoreFailed != nil {
            holdUntilRestored(scope: scope, mode: mode, cause: cause)
            return
        }
        // The overnight refinement runs: what it does not finish goes on in the app (finding Z634, `AnalysisRunEnd.goesOnInApp`).
        if analysis.refining, cause.startsRun(pausedByUser: analysis.pausedByUser) { startHeldByRefinement = true }
        guard !analysis.isRunning, !analysisResetting, let pipeline else { return }
        // Paused by the user (`AnalysisStartCause`): a tap goes on ("Fortsetzen", "Analyse neu
        // aufbauen", another part of the library), and so does a change of the user's that needs
        // a run (a split, a merge, "Aufheben", "Reisen wieder automatisch erkennen"; owner
        // decision 18.11.2026: before, the change was stored and nothing applied it). The start
        // at every launch, follow-ups, retries, the end of a plan, changes in Photos or in the
        // settings wait for it (second review of the app-speed branch: the start at launch ended
        // the Pause; decision, reversible).
        let pausedBefore = analysis.pausedByUser
        guard cause.startsRun(pausedByUser: pausedBefore) else { return }
        // A change in "Dein Zuhause" is being applied: the run starts right after it, so it
        // never takes the run lock in the middle of the change. Several requests meanwhile are
        // one run; one the user asked for keeps what it gets (background time, retries reset,
        // the end of a Pause).
        if homeChangeRunning {
            let queued = analysisAfterHomeChange
            analysisAfterHomeChange = QueuedAnalysis(scope: scope ?? queued?.scope,
                                                     mode: mode == .incremental ? (queued?.mode ?? mode) : mode,
                                                     cause: cause.joined(with: queued?.cause))
            return
        }
        analysis.isRunning = true
        holdOpenTowns()
        // Its cause decides whether it may ask for background time (`BackgroundTimeGate`).
        ContinuedAnalysis.runStarted(cause: cause)
        retryCause = nil
        retry.runStarted()
        // A run goes on: the Pause no longer stands (only a cause that ends it starts under it).
        setPausedByUser(cause.pausedAfterStart(pausedByUser: pausedBefore))
        analysis.needsResume = false
        analysis.pausing = false
        analysis.stage = nil
        analysis.completed = 0
        analysis.total = 0
        analysis.waiting = nil
        analysis.appleWaitLeft = nil
        analysis.stoppedAt = nil
        analysis.resumeFrom = AnalysisMarker.unfinished
        analysis.resumed = analysis.resumeFrom.map(Self.resumed)
        analysis.workload = nil
        analysis.libraryPhotos = nil
        analysis.outcome.started()
        resumedActive = 0
        analysis.mapPass = nil
        HeatLog.reset()
        analysis.kind = analysis.resumeFrom != nil ? .resume : (AnalysisMarker.completedOnce ? .check : .first)
        // The widths of the analysis this run goes on with; a new analysis gets them from its
        // workload (said at the end of the trips step).
        let storedWidths = analysis.resumeFrom?.widths
        analysis.widths = storedWidths ?? .standard
        widthsFixed = storedWidths != nil
        analysisFinished = nil
        finishMoment.runStarted()
        beginCard()
        if cause.isUserInitiated {
            // A quick check for new photos ("Neu prüfen") needs no background time: asking for
            // it put "Albumist analysiert deine Fotos · Schritt 1 von 7" on the Lock Screen for
            // a few seconds after every check (device test 15.11. 23:16).
            if analysis.kind != .check {
                // Design W1 H5 (decision 3B): iOS asks about notifications only from the
                // analysis card ("Bescheid sagen, wenn fertig"), not at every start.
                ContinuedAnalysis.begin()
            }
            retry.reset()
        }
        analysisGeneration += 1
        let generation = analysisGeneration
        tripChangeLedger.runStarted(generation)
        let control = AnalysisRunControl()
        analysisControl = control
        let journey = journeyForRun(scope: scope, mode: mode)
        startTicks(run: generation)
        // The night is asked for from the start on (finding Z633): the first analysis of a large library rarely ends before iOS closes the
        // app, and asked for only at the end, no night ever came for the very run that needs it.
        BackgroundWork.scheduleRefinement()
        analysisTask = Task {
            if let scope {
                try? await pipeline.setScope(scope)
                analysisScope = scope
            }
            // The report of this run only: a run that fails never reuses the success of the
            // one before (audit 2, 4.2).
            var finished: AnalysisPipeline.Report?
            do {
                // Kept in the mailbox; the card's tick takes the newest every 250 ms (S2: no task
                // per report on the main actor).
                let mailbox = progressMailbox
                await selfCheck.runBegins(pipeline, settings: settings)
                let report = try await pipeline.run(mode: mode, control: control, journey: journey, onProgress: { progress in
                    mailbox.post(progress)
                }, onWaiting: { reason in
                    // Into the same mailbox as the progress, so the tick applies both in the
                    // order the pipeline said them (see `ProgressMailbox.wait`).
                    mailbox.wait(reason)
                })
                analysis.lastRun = Date()
                finished = report
            } catch is CancellationError {
                // Stopped on purpose ("Analyse neu aufbauen", a new scope): not an error to show
                // (plugin review N3: "Swift.CancellationError error 1").
            } catch let quiet as PhotosNotResponding {
                // Photos did not answer (app-speed): said on the card, not in an alert, and the
                // run comes again by itself. Nothing of it counts as done. A read that never
                // began waited for Albumist's own work, not for Photos: the card says that
                // instead of "Fotos antwortet gerade nicht", and the run comes again the same
                // way (reviews of 045f297, S1, and f7439fb, MF1).
                retryCause = quiet.neverBegan ? .busy : .photos
            } catch {
                message = .failure(error.localizedDescription)
            }
            if analysisControl === control { analysisControl = nil }
            journeyRunEnded(finished)
            // What follows this run (`AnalysisRunEnd`; second review of the labels fix): decided
            // against the settings it really read. A change it missed is never followed by
            // "Analyse fertig" but by one more run right away; a Pause tapped too late to stop it
            // keeps that work for "Fortsetzen"; changes in Photos meanwhile get their pass. The
            // request for that pass is taken here, whatever follows.
            let end = AnalysisRunEnd(report: finished, settings: settings, pauseTapped: control.isPaused,
                                     catchUpRequested: catchUpAfterRun, mayStart: runMayStartNow,
                                     changeRequested: takeChangeRequest())
            catchUpAfterRun = false
            // Also a Pause tapped before the run ended unfinished for another reason (an error,
            // the heat, Photos) stays (`AnalysisRunEnd.pauseHeld`).
            setPausedByUser(end.keepsPause)
            if let report = end.report { analysis.lastReport = report }
            analysis.onlyNightWorkLeft = false
            // This run's own outcome (nil when it threw): the 100 % follows only a finished analysis.
            analysis.outcome.ended(with: end.isFinished ? end.report : nil)
            BackgroundRunLog.runEnded(paused: finished?.pausedBecause?.rawValue,
                                      complete: finished?.isComplete == true,
                                      analyzerFailing: finished?.analyzerUnavailable == true,
                                      stage: analysis.stage?.number)
            // Ended early without the user's Pause (an error, the app's time ran out, the photo
            // access was changed in Settings), or with work left that goes on by itself: the next
            // time the app is opened it goes on by itself; with the access back, from where it
            // was. Set before isRunning, so the Lock Screen reads how this run ended, not the run
            // before (ContinuedAnalysis.ending), and never "Analyse fertig" while work is left.
            let reason = end.report?.pausedBecause
            // The last reports of this run, before it is shown as ended.
            tick(run: generation)
            let leg = firstAnalysisLeg(ended: end.isFinished, since: runClockStart, showedBar: runShowedBar) // Design W3 H13: the first 100 % (DS-08), X9
            let celebrate = AnalysisCardState.celebratesFinish(isComplete: end.isFinished,
                                                               wasQuickCheck: !leg.showedBar, // Design W3 H13: the first 100 % (DS-08), X9
                                                               ranFor: .seconds(leg.seconds)) // Design W3 H13: the first 100 % (DS-08), X9
            // Owed before the wait below: a run that starts meanwhile (a trip change, new photos,
            // "Neu prüfen") no longer drops "Analyse fertig" (`FinishMoment`).
            finishMoment.runEnded(finished: end.isFinished, celebrates: celebrate)
            firstAnalysisRunEnded(finished: end.isFinished, celebrates: celebrate) // Design W3 H13: the first 100 % (DS-08), decided before the wait below
            FinishAnnouncementStore.shared.runEnded(finished: end.isFinished, celebrates: celebrate) // Design W3 H14: "Analyse fertig" for VoiceOver
            // The trips it made are on screen only once its end has refreshed the overview.
            tripChangeLedger.runEnded(generation, madeSuggestions: finished.map { $0.earlyProposals || $0.completedStages.contains(.proposals) } == true)
            // Ended while it caught up (Pause in the first steps after "Fortsetzen"): where the run
            // before stopped, as the card said meanwhile and the marker keeps it, not the count of
            // the step it was checking again (second check of Z122).
            let held = analysis.isCatchingUp ? analysis.resumeFrom.flatMap {
                AnalysisCardState.held(stage: $0.stage, completed: $0.completed, total: $0.total)
            } : nil
            analysis.stoppedAt = held ?? analysis.position
            analysis.needsResume = end.needsResume
            // Its counts come only with the refresh below: until then the card keeps what the run
            // showed last, not the line with the counts from before the run (Z181).
            runEndBegins(generation)
            analysis.isRunning = false
            analysis.pausing = false
            analysis.stage = nil
            analysis.waiting = nil
            analysis.appleWaitLeft = nil
            endCard()
            if end.isFinished {
                AnalysisMarker.finished()
                analysis.resumeFrom = nil
                analysis.resumed = nil
            } else if end.report?.isComplete == true, analysis.kind == .check {
                // A check that missed a change of the settings: the run after it is a check too,
                // named for its work, not one that goes on from this check's position.
                AnalysisMarker.unfinished = nil
                analysis.resumeFrom = nil
                analysis.resumed = nil
            }
            // A change of the settings this run missed: one more run right away, which reads the
            // library and the settings anew (before: "Analyse fertig", and the next run about
            // 20 s later, in the background only once the app was opened again).
            if end.next == .followUp { startAnalysis() }
            // Suggestions owed to a change of the settings saved while this run, a plan or a
            // rebuild was busy (U-15): made now, or after the next run if one started.
            await makeOwedSuggestions()
            if reason == .accessRevoked {
                // Shown as it is now (limited or none), so the overview offers the way back.
                access = await library.access()
            }
            selfCheck.runEnds(finished: end.isFinished)
            await refreshDerived()
            tripChangeLedger.runSettled(generation)
            // Trip identities (names and corrections stay with their trip) are kept in the copy.
            saveSafetyBackup()
            // Another run started while this end waited (the follow-up, a change of the settings,
            // "Neu prüfen"): it shows its own state, and nothing of this run is said or scheduled
            // over it (second review of the labels fix, finding 4: this run's "Analyse fertig"
            // landed on the next run's card).
            let settled = end.afterWait(isNewest: analysisGeneration == generation)
            // "Analyse fertig" only when the analysis really finished (not paused, stopped,
            // failed, or with a change of the settings left), owed by a long run (point 4: never
            // for a quick check alone), also one whose own end a newer run overtook: in the app
            // the card, outside it the notification (once). Outside the app also the card, shown
            // once the app is on screen again.
            if !Task.isCancelled {
                let shown = finishMoment.afterWait(settled: settled.finishMoment,
                                                   appActive: UIApplication.shared.applicationState == .active)
                FinishAnnouncementStore.shared.afterWait(shown) // Design W3 H14: said by the notification, or owed by the card
                if shown.card {
                    analysisFinished = AnalysisFinished(photos: analysisCounts.analyzed, proposals: openProposals.count)
                    updateCard()
                }
                // Done only at night on the charger: without a sound, as the night's own work (Z639, Z792).
                if shown.notification { ContinuedAnalysis.notifyFinished(openSuggestions: openProposals.count, quietly: isAwaitedByRefinement) }
            }
            // The overview is refreshed after this end: the card shows the analysis as it is now (Z181).
            runEndSettled(generation)
            journeyRunSettled()
            selfCheck.look(afterRun: end.report, isNewest: analysisGeneration == generation, pipeline: pipeline)
            BackgroundWork.scheduleRefinement()
            if end.isFinished { retry.reset() }
            follow(settled.next, after: generation)
            if end.isFinished { openTownsWereTold() }
            await takeTownsOfHomes()
            askForOpenTowns()
        }
    }

    /// What the end of a run asked for (`AnalysisRunEnd.Next`), once that run has ended: one
    /// more run now, a pass after changes in Photos (after the usual gap), or the run again a
    /// little later. The same for runs in the app and the overnight refinement.
    private func follow(_ next: AnalysisRunEnd.Next, after run: Int) {
        switch next {
        case .nothing: break
        // The ends here do it themselves: a run in the app starts it at once, the refinement in
        // its own window (`refine`). Checked again all the same: a run that may not start now is
        // due anyway (after the plan, the rebuild, with the access back).
        case .followUp: if runMayStartNow { startAnalysis() }
        case .catchUp: LibraryChangeWatcher.shared.scheduleCatchUp()
        case .retry: retryUnattendedRun(after: run)
        }
    }

    /// A run that ended early by itself (an error, Vision failing, the app's time ran out)
    /// goes on a little later, a few times, instead of waiting until the app is opened again.
    /// Nothing happens when another run started meanwhile or the user paused.
    ///
    /// The waits are `UnattendedRetry`'s: 30 s, then 60 s, then none until a tap, the app on
    /// screen or a finished analysis; every minute without a cap when Photos did not answer (a
    /// try never sends a second call while the first still hangs, `PhotosDeadline`, so it costs
    /// nothing; the card says "Fotos antwortet gerade nicht" meanwhile). A try that comes due
    /// while a plan holds the analysis back does not start; the end of the plan starts it
    /// (`releaseExecution`).
    private func retryUnattendedRun(after run: Int) {
        guard let delay = retry.schedule(after: retryCause, now: .now) else { return }
        Task {
            try? await Task.sleep(for: delay)
            guard analysisGeneration == run, analysis.needsResume, !analysis.isRunning, runMayStartNow else { return }
            startAnalysis()
        }
    }

    /// Until the run in progress and the ends of the runs before it are done: a follow-up starts
    /// while the end of the run before still refreshes the overview and writes the safety copy
    /// (third review of the labels fix, finding 4: "Analyse neu aufbauen" and another part of the
    /// library waited for the follow-up only).
    private func analysisTasksEnded() async {
        await analysisTask?.value
        await earlierAnalysisTasks?.value
    }

    /// Progress of the running analysis, taken from the mailbox by the tick. A count never goes
    /// back within a stage, and a stage never goes back (late reports of the same run).
    private func receive(_ progress: AnalysisPipeline.Progress, at now: ContinuousClock.Instant) {
        guard analysis.isRunning else { return }
        if let stage = analysis.stage {
            if progress.stage.number < stage.number { return }
            if progress.stage == stage, progress.completed < analysis.completed { return }
        }
        // Trips and places are ready before the image analysis: show them now ("Schon fertig").
        // (Compared by number: with the tick, the report that starts the image step may be
        // replaced by a later one before it is taken.)
        if progress.stage.number >= AnalysisPipeline.Stage.content.number,
           (analysis.stage?.number ?? 0) < AnalysisPipeline.Stage.content.number, snapshot == nil {
            Task { await refreshDerived() }
        }
        // First scan: the photos are known after reading the library (for the scan show).
        if progress.stage == .patterns, analysis.stage == .inventory, facts.isEmpty {
            Task { await refreshDerived() }
        }
        analysis.stage = progress.stage
        analysis.completed = progress.completed
        analysis.total = progress.total
        // Not cleared here: a report sent just before a wait for the device began can be taken
        // after it (the tick runs every 250 ms); the wait comes and goes with the pipeline's
        // own word, taken in order from the mailbox (`tick`).
        analysis.appleWaitLeft = progress.waitLeft
        analysis.mapPass = progress.stage == .places ? progress.mapPass : nil
        let step = AnalysisStep(progress.stage)
        if !analysis.pausing {
            estimator.record(step: step, completed: progress.completed, total: progress.total, at: now,
                             appleWait: progress.waitLeft != nil)
        }
        if progress.stage == .inventory, progress.total > 0 {
            analysis.libraryPhotos = progress.total
            // A marker of an older version without the time left: the usual time for the
            // library's photos (`ResumedRun.library`, review of c772325).
            analysis.resumed?.library(photos: progress.total)
        }
        // A run that goes on (`ResumedRun`, reviews of 83db832 and 11ef3e1):
        // - the value never goes below the floor and moves with the time the run works
        //   (`ResumedRun.spend`, tick); the real value takes over once it is ahead;
        // - until the run passes the position the run before stopped at, the marker keeps
        //   that position and the card says "Macht da weiter" before that step;
        // - much more work starts a phase of its own with its label, with the workload (tick).
        if var resumed = analysis.resumed {
            resumed.back(at: progress.stage.number, completed: progress.completed, total: progress.total)
            analysis.resumed = resumed
        }
        // Kept across launches: a run that iOS ended goes on from here (see `resumeFrom`), with
        // the value shown, the position and the work left then. Before this run's workload is
        // known, the work left and the library of the run before are kept.
        // Before the run is back where the run before stopped, the marker keeps that position
        // (the furthest the analysis got) with the value shown now, so a run cut off meanwhile
        // goes on from here without counting work done before the stop again.
        // Not for a short look for new photos (finding Z638): cut off, it left a finished analysis "bei 5 %" at the next launch.
        if analysis.kind != .check || runShowedBar || !isQuickCheck {
            let held = analysis.isHolding ? analysis.resumeFrom : nil
            let carried = analysis.workload == nil ? analysis.resumeFrom : nil
            AnalysisMarker.unfinished = .init(
                stage: held?.stage ?? progress.stage.number, overall: analysis.shownOverall,
                widths: widthsFixed ? analysis.widths : nil, database: databaseID,
                left: analysis.workload.map { $0.heavyLeft(at: step, completed: progress.completed, total: progress.total) }
                    ?? carried?.left,
                photos: carried?.photos ?? analysis.libraryPhotos,
                version: carried?.version ?? AnalysisPipeline.analysisVersion,
                newWork: analysis.newWork?.markerValue, newAreas: analysis.newWork?.markerFlag,
                completed: held != nil ? held?.completed : progress.completed,
                total: held != nil ? held?.total : progress.total,
                secondsLeft: estimator.estimatedRemaining.map { Double($0.components.seconds) }
                    ?? (carried != nil ? analysis.resumed?.secondsThen ?? carried?.secondsLeft : nil),
                caughtUp: held != nil ? analysis.resumed?.caughtUp : nil)
        }
        glide.update(real: analysis.shownOverall, at: now, step: step, widths: analysis.widths,
                     itemsPerSecond: estimator.rate, total: progress.total)
        keepRunningInBackgroundIfLong()
    }

    // MARK: Analysis card tick

    /// A run starts: everything the card measured for the run before is forgotten.
    private func beginCard() {
        MainThreadWatch.shared.section("begin card") { beginCardNow() }
    }

    private func beginCardNow() {
        tickTask?.cancel()
        progressMailbox = ProgressMailbox()
        estimator.reset()
        // Going on with the same analysis: from the bar drawn last (never a step back).
        if analysis.resumeFrom != nil {
            glide.reset(keeping: max(analysisBar, analysis.shownOverall))
        } else {
            glide.reset()
        }
        runClockStart = .now
        pausingSince = nil
        lastRecentChange = nil
        lastStepRemainingCheck = nil
        lastEarlyLook = nil
        runShowedBar = false
        firstAnalysisLegStarted() // Design W3 H13: the first 100 % (DS-08), a leg of the first analysis starts (X9)
        analysisBar = glide.value(at: .now, gliding: false)
        analysisFinish = nil
        analysisStepRemaining = nil
        analysisStartedAt = Date()
        analysisRecent = []
        updateCard()
    }

    /// One tick every 250 ms for the run `run` (its generation), until the run ends.
    private func startTicks(run: Int) {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick(run: run)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// The run ended: the tick stops; the card shows how it ended.
    private func endCard() {
        tickTask?.cancel()
        tickTask = nil
        pausingSince = nil
        analysisFinish = nil
        analysisStepRemaining = nil
        analysisRecent = []
        analysisBackground = .idle
        updateCard()
    }

    /// Run `run` is about to show as ended; its end refreshes the overview next (Z181).
    private func runEndBegins(_ run: Int) {
        if !unsettledRuns.any { settlingSince = ContinuousClock.now }
        unsettledRuns.began(run)
        if !analysisSettling { analysisSettling = true }
    }

    /// The end of run `run` has refreshed the overview, or did what it could (Z181): the card
    /// leaves what the run showed last once no other end is still refreshing.
    private func runEndSettled(_ run: Int) {
        unsettledRuns.settled(run)
        let settling = unsettledRuns.any
        if !settling, let since = settlingSince {
            lastEndSettled = ContinuousClock.now - since
            settlingSince = nil
        }
        if settling != analysisSettling { analysisSettling = settling }
        updateCard()
    }

    /// One tick (every 250 ms while a run is busy, S2): takes the newest progress, measures the
    /// speed, moves the bar, and decides what the card says. Nothing here runs per report.
    private func tick(run: Int) {
        MainThreadWatch.shared.section("analysis tick") { tickNow(run: run) }
    }

    private func tickNow(run: Int) {
        guard run == analysisGeneration, analysis.isRunning else { return }
        let now = ContinuousClock.now
        if analysis.refining {
            refinementTick(at: now)
            return
        }
        let taken = progressMailbox.take()
        let previousTick = lastTickClock?.0
        lastTickClock = (now, Date())
        if let workload = taken.workload {
            estimator.setWorkload(workload)
            analysis.workload = workload
            // Much more work left than when the run it goes on from stopped, or new work the
            // number could not visibly move through: a phase of its own ("Analyse nach Update",
            // "Neue Fotos werden analysiert", "Weitere neue Fotos werden analysiert") with this
            // workload's widths, from its own start (`ResumedRun.workload`).
            var startsPhase = false
            if var resumed = analysis.resumed {
                startsPhase = resumed.workload(workload, remaining: estimator.estimatedRemaining.map {
                    Double($0.components.seconds) + Double($0.components.attoseconds) / 1e18
                })
                analysis.resumed = resumed
            }
            if startsPhase {
                analysis.widths = StepWidths(workload: workload)
                widthsFixed = true
                glide.reset()
                if let step = analysis.step {
                    glide.update(real: analysis.shownOverall, at: now, step: step, widths: analysis.widths,
                                 itemsPerSecond: nil, total: analysis.total)
                }
            } else if !widthsFixed {
                // Before this the first two steps used the standard widths. The bar goes on
                // under the new widths (review I3: holding the old value made it stand still
                // well into the places step). Where the new widths put the end of the trips
                // step below what was shown (8 % with the standard widths), they continue from
                // the value shown (`StepWidths.continuing`), so neither the bar nor the number
                // ever falls (review of 9f0bc40).
                let held = max(analysis.shownOverall, analysisBar)
                var widths = StepWidths(workload: workload)
                let at = taken.progress.map { (AnalysisStep($0.stage), $0.completed, $0.total) }
                    ?? analysis.step.map { ($0, analysis.completed, analysis.total) }
                // While a run that goes on holds its value, it is not continued from here: the
                // held value is drawn anyway, and the rest is spread from the stopped position
                // once the run is past it (`ResumedRun.back`, review of 11ef3e1).
                if !analysis.isHolding, let at, let continued = widths.continuing(held: held, step: at.0, completed: at.1, total: at.2) {
                    widths = continued
                }
                analysis.widths = widths
                widthsFixed = true
                glide.reset(keeping: analysisBar)
                if let step = analysis.step {
                    glide.update(real: analysis.shownOverall, at: now, step: step, widths: analysis.widths,
                                 itemsPerSecond: nil, total: analysis.total)
                }
            }
        }
        if let progress = taken.progress { receive(progress, at: now) }
        if let progress = taken.progress { tellJourney(progress) } // A195: how many photos are read, and its lights
        if taken.progress != nil { firstAnalysisLegRuns(since: runClockStart, showedBar: runShowedBar) } // Design W3 H13: the first 100 % (DS-08), X9
        // Hot iPhone, battery nearly empty: as the pipeline said last, after its reports.
        if taken.waiting != analysis.waiting { analysis.waiting = taken.waiting }
        // "Schon fertig": the early suggestions are read once they are saved (the report that
        // starts the image step comes before that, review I2). Should that read miss them,
        // it is tried again during the image step (the only step they are made in; refreshDerived
        // is not cheap, so not in the later ones): every 10 s for each full 5,000 photos,
        // at least every 10 s (`AnalysisCardState.earlyLookInterval`: 50,000 photos, every 100 s).
        if taken.earlyProposals {
            lastEarlyLook = now
            ProgressLineLog.mark("early suggestions saved")
            Task { await refreshDerived() }
        } else if snapshot == nil, analysis.stage == .content, earlyLookTask == nil,
                  lastEarlyLook.map({ now - $0 >= AnalysisCardState.earlyLookInterval(photos: analysis.total) }) ?? true {
            lastEarlyLook = now
            earlyLookTask = Task {
                await refreshDerived()
                earlyLookTask = nil
            }
        }
        // Thumbnails at most once a second, and only while someone can see them (S9).
        if isOnScreen, !taken.recent.isEmpty, analysis.stage == .content,
           lastRecentChange.map({ now - $0 >= .seconds(1) }) ?? true, taken.recent != analysisRecent {
            analysisRecent = taken.recent
            lastRecentChange = now
        }
        if analysis.stage != .content, !analysisRecent.isEmpty { analysisRecent = [] }
        // No time while it waits, is paused, or is held in the background (S4).
        let background = ContinuedAnalysis.status
        let idle = analysis.waiting != nil || analysis.pausing || (!isOnScreen && background != .running)
        if idle {
            estimator.idle()
        }
        // A run that goes on: the value moves from the floor with the time it works, as a
        // share of the time left by the best estimate now (`ResumedRun.spend`, review of
        // 0305d20: nothing stands still, neither the number nor the bar).
        if var resumed = analysis.resumed, !resumed.ownStart, analysis.stage != nil {
            if !idle, let previousTick {
                let d = (now - previousTick).components
                resumedActive += min(1, Double(d.seconds) + Double(d.attoseconds) / 1e18)
            }
            let before = analysis.shownOverall
            resumed.spend(active: resumedActive, remaining: estimator.estimatedRemaining.map {
                Double($0.components.seconds) + Double($0.components.attoseconds) / 1e18
            })
            if resumed != analysis.resumed {
                analysis.resumed = resumed
                if let step = analysis.step, analysis.shownOverall > before + 1e-9 {
                    glide.update(real: analysis.shownOverall, at: now, step: step, widths: analysis.widths,
                                 itemsPerSecond: estimator.rate, total: analysis.total)
                }
            }
        }
        let finish = estimator.finish(at: now, wall: Date())
        if finish != analysisFinish { analysisFinish = finish }
        if lastStepRemainingCheck.map({ now - $0 >= .seconds(5) }) ?? true {
            lastStepRemainingCheck = now
            let left = estimator.stepRemaining
            if left != analysisStepRemaining { analysisStepRemaining = left }
        }
        // The bar glides only while really working, on screen, without Reduce Motion (point 2).
        let gliding = analysis.waiting == nil && !analysis.pausing && isOnScreen && !UIAccessibility.isReduceMotionEnabled
        let bar = glide.value(at: now, gliding: gliding)
        if abs(bar - analysisBar) > 0.000_05 { analysisBar = bar }
        if background != analysisBackground { analysisBackground = background }
        updateCard(now: now)
    }

    /// The tick of the overnight refinement: its count, its waits (Apple's limit with the
    /// countdown, the device) and its bar, from `RefinementCard`. Nothing a run in the app does
    /// at its tick: no marker for a run that goes on, no finish time, no "Schon fertig", no
    /// request for background time (the refinement has its own task).
    private func refinementTick(at now: ContinuousClock.Instant) {
        let gliding = !analysis.pausing && isOnScreen && !UIAccessibility.isReduceMotionEnabled
        let shown = refinementCard.take(progressMailbox.take(), at: now, gliding: gliding)
        var next = analysis
        next.stage = shown.stage
        next.completed = shown.completed
        next.total = shown.total
        next.mapPass = shown.mapPass
        next.appleWaitLeft = shown.waitLeft
        next.waiting = shown.waiting
        next.widths = shown.widths
        if next != analysis { analysis = next }
        if abs(shown.bar - analysisBar) > 0.000_05 { analysisBar = shown.bar }
        updateCard(now: now)
    }

    /// Decides the card's state from the model (pure rules in `AnalysisCardState`).
    func updateCard(now: ContinuousClock.Instant = .now) {
        var i = AnalysisCardState.Inputs()
        i.isRunning = analysis.isRunning
        i.isQuickCheck = isQuickCheck
        i.runningFor = now - runClockStart
        i.position = analysis.position
        // The step it goes back to, and where in it the run before stopped: the card shows that
        // count, not the count of the step it is catching up in (TestFlight run 44461253154).
        if analysis.isCatchingUp, let resume = analysis.resumeFrom {
            i.catchingUp(stage: resume.stage, completed: resume.completed, total: resume.total)
        }
        i.waiting = analysis.waiting
        i.slower = analysis.isRunning ? DeviceState(
            thermal: DeviceState.Thermal(rawValue: ProcessInfo.processInfo.thermalState.rawValue) ?? .critical,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        ).slowerReason : nil
        i.appleWait = analysis.appleWait
        // Photos has had no answer for 10 s or more (still waiting), or the run ended on it.
        i.photosNotResponding = retryCause == .photos || (analysis.isRunning && PhotoKitLibrary.deadline.slowFor() != nil)
        // The run ended because Albumist's own work kept every thread busy (MF1).
        i.albumistBusy = retryCause == .busy
        i.pausingFor = analysis.pausing ? pausingSince.map { now - $0 } ?? .zero : nil
        i.pausedByUser = analysis.isPausedByUser
        i.pausedAt = analysis.stoppedAt
        i.finished = analysisFinished.map { (photos: $0.photos, proposals: $0.proposals) }
        let resolved = AnalysisCardState.resolve(i)
        // While the end of a run refreshes the overview, the card the run showed last, in place
        // of the line with the counts from before the run (Z181).
        let state = AnalysisCardState.settling(resolved, shown: analysisCard, endPending: analysisSettling,
                                               endedForAReason: analysisEnded)
        let held = state != resolved
        if held != analysisCardHeld { analysisCardHeld = held }
        if analysis.isRunning, let state, state != .quickCheck(showsPause: true), state != .quickCheck(showsPause: false) {
            runShowedBar = true
        }
        if state != analysisCard { analysisCard = state }
        let recheck = AnalysisCardState.rechecking(i)
        if recheck != analysisRecheck { analysisRecheck = recheck }
    }

    /// The photo mosaic under the card: during the first analysis only (`ScanShowRule`), and only where it had no journey
    /// to show (A195, which takes the mosaic's place).
    var showsScanShow: Bool {
        timeJourney == nil && TimeJourneyStore.shared.occasion != .shown
            && ScanShowRule.shows(isRunning: analysis.isRunning, firstAnalysis: !AnalysisMarker.completedOnce, isQuickCheck: isQuickCheck)
    }

    /// The mosaic's light sweep moves (`ScanShowRule.animates`). Read with the card's state,
    /// which changes when the heat does (`slower`, `waiting`), so the view follows it.
    func scanShowAnimates(reduceMotion: Bool) -> Bool {
        ScanShowRule.animates(card: analysisCard, isOnScreen: isOnScreen,
                              thermal: DeviceState.Thermal(rawValue: ProcessInfo.processInfo.thermalState.rawValue) ?? .critical,
                              reduceMotion: reduceMotion)
    }

    /// A check for new photos after everything was analysed once: no step numbers and no bar
    /// that starts at zero again, only "Sucht neue Fotos", unless there is real work to show.
    var isQuickCheck: Bool {
        guard analysis.kind == .check, !analysis.refining else { return false }
        if let stage = analysis.stage, [.content, .text].contains(stage), analysis.remaining >= 50 { return false }
        return true
    }

    /// The clock or the time zone was changed (`significantTimeChangeNotification`): the
    /// finish time is a clock time, so it is measured anew (review minor).
    func timeChanged() {
        resetSearchIndex() // A search reads the day („heute“, „letzte Woche“), and the index the zone it was made in (Z836)
        guard analysis.isRunning, let last = lastTickClock else { return }
        let now = (ContinuousClock.now, Date())
        lastTickClock = now
        // Midnight and small carrier corrections send this too: only a real jump counts.
        guard ProgressEstimator.clockJumped(wallThen: last.1, wallNow: now.1, elapsed: now.0 - last.0) else { return }
        estimator.idle()
        analysisFinish = nil
    }

    /// Scene changes (`AlbumistApp`): gliding, thumbnails and announcements only on screen.
    func sceneChanged(onScreen: Bool) {
        guard onScreen != isOnScreen else { return }
        isOnScreen = onScreen
        if onScreen {
            askForOpenTowns()
        } else {
            holdOpenTowns()
            analysisRecent = []
            // A rating question that waits is dropped: never when the user comes back (`ReviewPrompt`).
            ReviewPrompt.shared.sceneLeft()
        }
    }

    /// A run with real work left asks iOS to go on after the user leaves the app, only when the
    /// user started it (`ContinuedAnalysis.begin` asks `BackgroundTimeGate`: Apple wants a
    /// person's action; App Store review 29.11.2026). A run the app started by itself stays in
    /// the foreground, and the Lock Screen shows nothing.
    func keepRunningInBackgroundIfLong() {
        // Only real image or text work counts. The places step reports every town still
        // missing as "remaining" although a run in the app looks up at most a few, so every
        // quick check asked iOS for background time (device test 15.11. 23:16: the Lock Screen
        // and the Dynamic Island showed the analysis every few seconds).
        // Never for the overnight refinement seen in the app: the user did not start it, and its
        // end must not read "Analyse wartet auf dich" on the Lock Screen (review of d744b74).
        guard analysis.isRunning, !analysis.refining, let stage = analysis.stage,
              [.content, .text].contains(stage), analysis.remaining >= 100 else { return }
        ContinuedAnalysis.begin()
    }

    /// The app is on screen again: a run that iOS ended goes on by itself (a run the app started:
    /// no background time), and a run still busy asks for background time again if the user
    /// started it (the last request may have run out).
    func sceneBecameActive() {
        // A call into Photos that waited while the app was suspended gets its limit again from
        // now: Photos could not answer it meanwhile (second review of the PhotoKit limits, 3).
        PhotoKitLibrary.deadline.cameBack()
        if case .failed(_, isDamaged: false) = phase {
            Task { await startAgain() }
            return
        }
        // Back from the Settings app on the "Kein Zugriff" screen: the access may be back (W4).
        // What of the copy did not come back is tried again at each return to the app (PRIV-14),
        // from there too; the run it holds starts once everything is in.
        if phase == .noAccess {
            Task {
                await refreshAccess()
                if restoreFailed != nil { await restoreAgain() }
            }
            return
        }
        if restoreFailed != nil {
            Task { await restoreAgain() }
            return
        }
        // Album records of the copy that wait (no answer from Photos, or the access): read the access
        // anew, they follow once it allows (S3).
        if libraryRestoreWaits { Task { await refreshAccess() } }
        if analysis.isRunning {
            if analysis.refining { startHeldByRefinement = true }
            keepRunningInBackgroundIfLong()
            return
        }
        guard analysis.needsResume, phase == .ready, !execution.isRunning, !analysisResetting else { return }
        retry.reset()
        guard access.canRead else {
            // The run ended because the access was taken away: it may be back from Settings.
            Task {
                await refreshAccess()
                if access.canRead { startAnalysis() }
            }
            return
        }
        startAnalysis()
    }

    func pauseAnalysis() {
        // The Pause stands from the tap on, also when the app is closed before the run ends;
        // only when something is left to pause (a run, or one that will go on by itself).
        if analysis.isRunning || analysis.needsResume { setPausedByUser(true) }
        holdOpenTowns()
        analysis.needsResume = false
        // Shown at once: the photos in work are finished first, which can take a moment
        // (device test 15.11.: "Pause reagiert nicht"). The card changes in this same call, not
        // with the next tick (limit: a visible reaction in under 1 s).
        if analysis.isRunning, !analysis.pausing {
            analysis.pausing = true
            pausingSince = .now
            estimator.idle()
            updateCard()
        }
        analysisControl?.pause()
    }

    /// Called by the background task while charging.
    func runBackgroundRefinement() async -> Bool {
        NightRunStore.begin()
        let (succeeded, next) = await refine()
        NightRunStore.end(succeeded: succeeded, heldByPause: refinementHeldByPause)
        // With nothing left to do in this window: whether the trips stay when nothing that matters changes (A157).
        if succeeded, next == .nothing, !refinementHeldByPause, let pipeline { await selfCheck.lookAtNight(pipeline) }
        #if ALBUMIST_OWNER
        if succeeded, next == .nothing, !refinementHeldByPause { await OwnerCheckStore.shared.night(self) }
        #endif
        // What the end of the refinement asked for, once it has ended (`analysis.isRunning` is
        // false again): changes in Photos meanwhile get their pass. Before, only runs in the app
        // took that request, and a change during the refinement waited for some later run
        // (second review of the labels fix, finding 3). A change of the settings it missed was
        // done in this same window (`refine`).
        follow(next, after: analysisGeneration)
        return succeeded
    }

    /// The refinement itself: whether it went through, and what follows it (`AnalysisRunEnd`,
    /// decided like the end of a run in the app; a run cut off goes on in the next window).
    /// A pass that missed a change of the settings is followed by one more right away, in this
    /// same window: it has the charging time, and nothing runs on after the window (third review
    /// of the labels fix, finding 3: started after the window, that run had no time to work in and
    /// went on only when the app was opened). At most three passes; what is left then goes on in
    /// the next window or when the app is opened (`needsResume`).
    private func refine() async -> (succeeded: Bool, next: AnalysisRunEnd.Next) {
        if case .failed(_, isDamaged: false) = phase { await startAgain(analyses: false) }
        if phase == .loading { await bootstrap() }
        // What of the copy did not come back holds the refinement like every run (second review of
        // PRIV-14, S2): it would analyse with the standard settings, place names online included. The
        // charging window tries the restore once more first.
        if restoreFailed != nil { await restoreAgain() }
        // Paused by the user: nothing to do in this window (open point C).
        if refinementHeldByPause { return (true, .nothing) }
        var outcome: (succeeded: Bool, next: AnalysisRunEnd.Next) = (false, .nothing)
        var generation: Int?
        for _ in 0..<3 {
            guard let pass = await refinePass(after: generation) else { break }
            outcome = (pass.succeeded, pass.next)
            generation = pass.generation
            guard pass.next == .followUp else { return outcome }
        }
        if outcome.next == .followUp { outcome.next = .nothing }
        return outcome
    }

    /// One run of the refinement; `nil` when none starts. `after`: the generation of the pass
    /// before it, for one more pass only while no other run came in between (a run from the app
    /// reads the settings anew, and its own end decides what follows: also a Pause tapped on it).
    private func refinePass(after previous: Int?) async -> (succeeded: Bool, next: AnalysisRunEnd.Next, generation: Int)? {
        // A run from the app that iOS held in the background goes on while this charging
        // window keeps the app awake, instead of the window being handed back at once. It is
        // not ended when the window closes; it is held again and goes on later. Its end is waited
        // for too: begun during it, this run made it skip its "Analyse fertig" (third review of
        // the labels fix, finding 6).
        isAwaitedByRefinement = true
        await runsEnded()
        isAwaitedByRefinement = false
        if let previous, analysisGeneration != previous { return nil }
        guard let pipeline, !analysis.isRunning, !analysisResetting, access.canRead, !refinementHeldByPause,
              restoreFailed == nil, !Task.isCancelled else { return nil }
        // Seen in the app, the card shows the refinement as a run of its own, fed and ticked like
        // a run in the app (`RefinementCard`): its count and the countdown while it waits for
        // Apple's limit (heat or a low battery stop it, they never make it wait). Before, its reports reached no one and the card stood on
        // the last run's position without a word (second review of the no-wait fix, device test
        // 18.11., build 36). What the card showed of the analysis comes back when it ends.
        let shownBefore = analysis
        let barBefore = analysisBar
        analysis.isRunning = true
        holdOpenTowns()
        analysis.refining = true
        // The user did not start it: it never asks for background time (`BackgroundTimeGate`).
        ContinuedAnalysis.runStarted(cause: .automatic)
        analysis.stage = nil
        analysis.completed = 0
        analysis.total = 0
        analysis.mapPass = nil
        analysis.appleWaitLeft = nil
        analysis.waiting = nil
        analysisFinish = nil
        analysisStepRemaining = nil
        analysisRecent = []
        analysisBar = 0
        refinementCard = RefinementCard()
        progressMailbox = ProgressMailbox()
        // Late progress of the run before must not show up during this one. The tick of this
        // refinement ends with it (its end below), or when a newer run's `startTicks` or
        // `beginCard` cancels it; `tickNow` only skips a tick that is not the newest run's.
        analysisGeneration += 1
        let generation = analysisGeneration
        tripChangeLedger.runStarted(generation)
        let control = AnalysisRunControl()
        analysisControl = control
        startTicks(run: generation)
        updateCard()
        // Held like a foreground run, so "Analyse neu aufbauen" can wait until this run has
        // really ended before it clears the tables (audit 2, 4.1).
        let mailbox = progressMailbox
        let run = Task {
            await selfCheck.runBegins(pipeline, settings: settings)
            return try await pipeline.run(mode: .refinement, control: control, onProgress: { progress in
                mailbox.post(progress)
            }, onWaiting: { reason in
                mailbox.wait(reason)
            })
        }
        analysisTask = Task { await withTaskCancellationHandler { _ = try? await run.value } onCancel: { run.cancel() } }
        // `nil`: cut off (iOS ended the background time); what was analysed stays analysed.
        let report = try? await withTaskCancellationHandler { try await run.value } onCancel: { run.cancel() }
        // Decided at once, and the run ends here, before anything is awaited (as a run in the
        // app does): a Pause tapped until now is in the decision, and after it no run is shown
        // that a Pause could be meant for (third review of the labels fix, finding 1: tapped while
        // the overview was refreshed, the Pause was lost and one more run started).
        if analysisControl === control { analysisControl = nil }
        let end = AnalysisRunEnd(report: report, settings: settings, pauseTapped: control.isPaused,
                                 catchUpRequested: catchUpAfterRun, mayStart: runMayStartNow, background: true,
                                 changeRequested: takeChangeRequest())
        let goesOn = end.goesOnInApp(startHeld: startHeldByRefinement)
        startHeldByRefinement = false
        catchUpAfterRun = false
        setPausedByUser(end.keepsPause)
        // An analysis the user waits for, finished while the iPhone lay on the charger: said without a sound (finding Z639).
        let finishedAway = end.isFinished && (AnalysisMarker.unfinished != nil || !AnalysisMarker.completedOnce)
        if let ended = end.report {
            let nothingOpen = AnalysisMarker.unfinished == nil && AnalysisMarker.completedOnce && !analysis.needsResume && !goesOn
            analysis.lastReport = ended
            analysis.onlyNightWorkLeft = end.leavesOnlyNightWork(nothingOpen: nothingOpen)
            NightRunStore.pass(ended)
            if end.isFinished, analysis.outcome.refined(with: ended) {
                // Complete now: nothing to go on with (review of c772325: the card read 100 %
                // and then "Macht da weiter · 37 %" from the marker of the run before).
                firstAnalysisCompletedAway() // Design W3 H13: the first 100 % (DS-08) happened unseen
                AnalysisMarker.finished()
                analysis.resumeFrom = nil
                analysis.resumed = nil
            }
        }
        // Finished: nothing to go on with; paused by the user: the Pause stays; a change of the
        // settings it missed: not done (the next pass, or the app when opened); cut off or
        // stopped by the device: as it was.
        analysis.needsResume = goesOn || end.needsResume(afterRefinement: analysis.needsResume)
        // The card's tick for this refinement ends with it, also when it was cut off or stopped
        // (a newer run's tick is left alone).
        if analysisGeneration == generation {
            tickTask?.cancel()
            tickTask = nil
        }
        // The trips it made are on screen only once its end has refreshed the overview.
        tripChangeLedger.runEnded(generation, madeSuggestions: report.map { $0.earlyProposals || $0.completedStages.contains(.proposals) } == true)
        analysis.isRunning = false
        analysis.pausing = false
        pausingSince = nil
        // The refinement's own step, count, waits and bar go; the card shows the analysis as
        // before (a wait for Apple's limit ends with the refinement, also one cut off).
        analysis.refining = false
        analysis.stage = shownBefore.stage
        analysis.completed = shownBefore.completed
        analysis.total = shownBefore.total
        analysis.mapPass = shownBefore.mapPass
        analysis.widths = shownBefore.widths
        analysis.appleWaitLeft = nil
        analysis.waiting = nil
        analysisBar = barBefore
        updateCard()
        // Suggestions owed to a change of the settings saved meanwhile (U-15), as after a run in the app.
        await makeOwedSuggestions()
        guard let ran = report else {
            tripChangeLedger.runSettled(generation)
            if goesOn { goOnAfterRefinement(generation) }
            return (false, end.next, generation)
        }
        selfCheck.runEnds(finished: end.isFinished)
        await refreshDerived()
        selfCheck.look(afterRun: end.report, isNewest: analysisGeneration == generation, pipeline: pipeline)
        tripChangeLedger.runSettled(generation)
        saveSafetyBackup(immediately: true)
        if finishedAway { ContinuedAnalysis.notifyFinished(openSuggestions: openProposals.count, quietly: true) }
        if goesOn { goOnAfterRefinement(generation) }
        return (ran.pausedBecause == nil, end.next, generation)
    }

    /// The refinement ended unfinished and the app is on screen: the analysis goes on there at once, as the user sees it. Off the screen it
    /// waits for the app to come back (`needsResume`).
    private func goOnAfterRefinement(_ generation: Int) {
        guard UIApplication.shared.applicationState == .active, analysisGeneration == generation, runMayStartNow else { return }
        startAnalysis()
    }

    /// The analysis stands paused by the user, in this launch or before it (iOS often starts
    /// the app in the night for the refinement alone, `AnalysisMarker.pausedByUser`): the
    /// refinement does not run, the Pause stays until "Fortsetzen" (app-speed 18.11.2026, open
    /// point C of the labels fix: before, the refinement went on with a paused analysis). Also
    /// a Pause tapped on a run from the app that this window waited for.
    private var refinementHeldByPause: Bool {
        analysis.pausing || analysis.pausedByUser || analysis.isPausedByUser
    }

    /// Pause tapped (true), or a run going on (false): in the model and kept across launches.
    private func setPausedByUser(_ paused: Bool) {
        if analysis.pausedByUser != paused { analysis.pausedByUser = paused }
        AnalysisMarker.pausedByUser = paused
    }

    /// The refinement's charging window, mostly at night, waits for the end of a run begun in the app.
    @ObservationIgnored private var isAwaitedByRefinement = false

    /// Until no run is busy and the end of the last one is done too (its overview refresh, its
    /// "Analyse fertig"), or the refinement's window ends.
    private func runsEnded() async {
        while !Task.isCancelled {
            if analysis.isRunning {
                try? await Task.sleep(for: .seconds(5))
                continue
            }
            await analysisTasksEnded()
            if !analysis.isRunning { return }
        }
    }

    /// `afterFailure`: the one more refresh after a failed one (`TripChangeLedger.refreshFailed`).
    /// `unless`: it is paused when the user opens a suggestion or makes an album; nothing is shown then (`showTowns`).
    func refreshDerived(afterFailure: Bool = false, unless held: AnalysisRunControl? = nil) async {
        guard store != nil, let pipeline else {
            // A refresh asked for after a failure must not leave the trip controls waiting.
            tripChangeLedger.refreshCouldNotStart()
            return
        }
        let call = derivedCalls.begin()
        // The trip changes in the suggestions the store holds now (`TripChangeLedger`), until
        // this call is over, whichever way it ends.
        tripChangeLedger.refreshBegan(call)
        defer { tripChangeLedger.refreshEnded(call) }
        // In the app's start, the end of each part in the UI test's watch file, as the start's
        // steps (`load`): Z12, the step "derived" took 45 s after a relaunch (PR #103, job
        // 148277308090), and which await waited was not in the log. Nothing outside UI runs.
        let starting = phase == .loading
        let part: @Sendable (String) -> Void = { name in
            if starting { MainThreadWatch.shared.noteStartStep(name) }
        }
        await reconcileManagedAlbums(quiet: true)
        part("derived-albums")
        do {
            // Everything is read and worked out off the main actor in one call and comes back as
            // one package (`DerivedRefresh`), assigned together and only when the call is newer
            // than the result on screen: an older call that finished later put back older
            // suggestions or facts next to newer states until the next refresh (reviews G4-03,
            // P4-10); a newer call that failed does not throw away an older call's result that is
            // still newer than what is shown (second review, NIT-1). Everything that grows with the
            // library is read once there, its passes side by side (review P4-02), and what the
            // first screens make from all photos comes with it (review P4-09). The reopenings
            // after a recheck are decisions, applied once whichever call gets them; the plans
            // taken back are settled with the free albums before the library is read, so a read
            // that fails there does not skip it.
            let settings = settings
            let managed = managedAlbums, scope = analysisScope
            // The facts on screen, when a screen has something made only on demand from them:
            // when the new ones equal them, the engine hands them back (comparing them costs
            // 150 ms at 50,000 photos off the main thread, so only then).
            let shownFacts = keepsOnDemand ? facts : []
            let once = DerivedRefresh.Once(
                reopened: { [weak self] reopened in
                    part("derived-matches")
                    await self?.reopenAfterRecheck(reopened)
                },
                undone: { undone in
                    part("derived-plans")
                    await Purchases.shared.settleUndone(undone)
                })
            let refreshed = try await pipeline.derivedRefresh(settings: settings, managed: managed, scope: scope,
                                                              historyLimit: historyLimit, once: once, shown: shownFacts)
            let renamed = await pipeline.renamedPlaces(shownIn: refreshed.snapshot?.generatedAt)
            // A newer call showed its result meanwhile, or the part of the library changed: this
            // result is older than what is shown (review of 9f0bc40). Noted at once, so an older
            // call that ends later sees it.
            guard derivedCalls.mayShow(call), scope == analysisScope, held?.isPaused != true else { return }
            derivedCalls.shown(call)
            // Equal to facts on screen that an older call replaced meanwhile (it showed in
            // between): the package lacks what only the facts make (`factsOnScreen`). Nothing of
            // it is shown; one more refresh reads anew.
            if refreshed.library.factsOnScreen, !DerivedLibrary.sameFacts(refreshed.library.facts, facts) {
                refreshAgain()
                return
            }
            // From here to the end of the assignments there is no await: nothing of another call
            // comes in between.
            let snapshot = refreshed.snapshot, derived = refreshed.library
            MainThreadWatch.shared.section("refresh: snapshot") { self.snapshot = snapshot }
            followRenamedPlaces(renamed)
            recheckedSuggestions = refreshed.rechecked
            recurringPlaceReport = refreshed.recurringReport
            detectedHome = refreshed.detectedHome
            homeChangeNotice = refreshed.homeNotice
            MainThreadWatch.shared.section("refresh: facts") {
                // The facts on screen themselves (`DerivedLibrary.sameFacts`, one look): nothing
                // made from them is emptied or made again, not the atlas of a year nor the name
                // of the home a screen shows (delta review, N2: a spinner and VoiceOver's focus
                // lost at every refresh).
                if DerivedLibrary.sameFacts(derived.facts, facts) { return }
                // Made with the facts off the main thread: the first draw of the overview, the photo view and the search hits do
                // not go over all photos on the main thread (review P4-09). Not what only one screen needs (the name of the detected
                // home): made when it asks (second review of P4-09, SHOULD-1).
                showFacts(derived.facts, with: MadeFromFacts(byID: derived.factsByID, ranks: derived.previewRanks, dates: derived.creationDates))
            }
            // The one count (A159 point 4) follows the stored trips, the suggestions and the home
            // as well as the facts, so it comes with every refresh; only a count that changed is
            // assigned: the passport is not drawn again for nothing, nor loses VoiceOver's focus.
            if derived.travelCount != travelCount {
                travelCount = derived.travelCount
                countryCache = [:]
            }
            tripsOfCount = derived.trips
            if derived.removed != countedWithout { countedWithout = derived.removed }
            if derived.answered != countedAnswers { countedAnswers = derived.answered }
            self.inventory = derived.inventory
            mergeSuggestions = derived.merges
            historyHasMore = refreshed.historyHasMore
            history = refreshed.history
            undonePlans = refreshed.undone
            removedFromProposals = derived.removed
            userOverrides = derived.overrides
            MainThreadWatch.shared.section("refresh: status") { assignDerived(derived.status, snapshot: snapshot, call: call) }
            tripChangeLedger.refreshShown(call)
            countNewSuggestions(refreshed.outdatedTrips)
            selfCheck.overviewShown(derived, snapshot: snapshot, settings: settings)
        } catch {
            // An older call that fails says nothing: a newer one shows its result or its error.
            if derivedCalls.isNewest(call) { message = .failure(error.localizedDescription) }
            // The newest refresh failed with a trip change written but not on screen: one more,
            // once per failure chain (the controls wait for it meanwhile).
            if tripChangeLedger.refreshFailed(call, newest: derivedCalls.isNewest(call), retry: afterFailure) {
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    await refreshDerived(afterFailure: true)
                }
            }
        }
        SpotlightIndex.scheduleUpdate(self)
    }

    /// One more `refreshDerived`, started from a call that could not show its result.
    private func refreshAgain() {
        Task { await refreshDerived() }
    }

    /// `snapshot`: the one the status was derived from (read before the await).
    /// `call`: the `refreshDerived` call that made `derived`; ignore taps it does not include yet
    /// are laid over it (`IgnoreChange.settle`).
    private func assignDerived(_ derived: DerivedLibraryStatus, snapshot: ProposalSnapshot?, call: Int) {
        var visible = IgnoreChange.Shown(derived)
        ignoreChanges.settle(&visible, call: call)
        states = visible.states
        ignoredIDs = visible.ignored
        statesIfNotIgnored = visible.ifNotIgnored
        ignoredKnown = true
        statusReasons = derived.reasons
        let shown = progress
        progress = derived.progress
        leftOut = derived.leftOut
        // The ring's count held while it is made anew: after "Analyse neu aufbauen", and while
        // the photos analysed before "Themen" or "Dokumente" became a main area get their labels
        // (`RecountState`; third review of the labels fix, finding 2: the sorted count fell photo
        // by photo). Not ended by the early set of a first run (trips and places only): the count
        // would be shown as final hours before the image analysis is done (review minor). Nor by
        // the report of the run before "Analyse neu aufbauen": its own refresh ended the hold at
        // once when that run was complete.
        // Only a fall the labels can explain is held (open point B): a photo taken out of its
        // album in Photos, or other main areas, show their count at once.
        let held = RecountState.next(recount, shown: shown, shownLabels: shownLabels, derived: derived, settings: settings,
                                     newSuggestions: snapshot?.isEarly == false && !proposals.isEmpty,
                                     ended: (analysis.isRunning || analysisResetting) ? nil : analysis.lastReport)
        shownLabels = RecountState.LabelsWaiting(derived)
        // Ended lower than it held: said once under the ring (open point A).
        let note = RecountState.LowerNote.next(recountNote, before: recount, after: held, progress: derived.progress,
                                               settings: settings)
        if note != recountNote { recountNote = note }
        if held != recount { recount = held }
        analysisCounts = AnalysisCounts(photos: derived.photos, analyzed: derived.analyzed, unreadable: derived.unreadable,
                                        givenUp: derived.givenUp, labelsMissing: derived.labelsMissing, utilityUnknown: derived.utilityUnknown)
    }

    // MARK: Proposals and decisions

    var proposals: [AlbumProposal] { snapshot?.proposals ?? [] }

    func match(for proposal: AlbumProposal) -> MatchResult? { snapshot?.matches[proposal.id] }

    func decision(for proposal: AlbumProposal) -> ProposalDecision {
        decisions[proposal.id] ?? .undecided
    }

    func recommendedDecision(for proposal: AlbumProposal) -> ProposalDecision {
        ProposalDecision.recommended(for: proposal, match: match(for: proposal), userTitle: userTitles[proposal.id])
    }

    /// Proposals that contain this photo (shown on the photo so it can be opened directly).
    func proposals(containing id: AssetID) -> [AlbumProposal] {
        proposals.filter { $0.assetIDs.contains(id) }
            .sorted { ($0.reliability, $0.assetIDs.count) > ($1.reliability, $1.assetIDs.count) }
    }

    var openProposals: [AlbumProposal] {
        proposals.filter { decisions[$0.id] == nil && match(for: $0)?.status != .alreadyComplete }
    }

    /// The best suggestions for a first round ("Deine ersten Alben"): safe ones only (at least
    /// likely, nothing sensitive, no name needed, a clear action), trips and places first,
    /// then the biggest. Returned in display order, the order the preview lists them in.
    /// A possible match is no clear action: a similar album of the user exists, so the user
    /// looks at it first (review 16.11.).
    func starterSet(limit: Int) -> [AlbumProposal] {
        func rank(_ p: AlbumProposal) -> Int {
            switch p.kind.area {
            case .trips: 2
            case .places: 1
            default: 0
            }
        }
        return Array(openProposals
            .filter { ProposalDecision.isSafeToAcceptUnseen($0, match: match(for: $0)) }
            .sorted { (rank($0), $0.assetIDs.count, $1.title) > (rank($1), $1.assetIDs.count, $0.title) }
            .prefix(limit)).inDisplayOrder()
    }

    /// "Die ersten N jetzt anlegen": the preview keeps its biggest suggestions within the free
    /// albums; the others are given back as if never picked (nothing is lost: they show what
    /// they showed before) and its plan is made again.
    func keepFirst(_ limit: Int, in selection: PreviewSelection) async -> ChangePlan? {
        let planned = plannedProposals(in: selection).sorted { ($0.assetIDs.count, $1.title) > ($1.assetIDs.count, $0.title) }
        let others = Set(planned.dropFirst(max(0, limit)).map(\.id))
        show(previewPicks.giveBack(selection, only: others, shown: decisions))
        return await buildPlan(for: selection)
    }

    /// The picks of one preview opened straight from a button ("Deine ersten Alben", "N Alben
    /// anlegen", "Ergänzen …", "Anlegen", "Album anlegen"): its route carries it, and the
    /// preview plans exactly these picks (`buildPlan(for:)`).
    typealias PreviewSelection = PreviewPicks.Selection

    /// Selects suggestions for a preview. Leaving the preview without creating anything must
    /// undo this with `endPreview(_:)`: nothing may stay selected that the user never chose
    /// (Fuchs, 14.11.: "Ich hatte aber noch nichts ausgewählt"). In memory only: if the app is
    /// closed during the preview, nothing stays selected.
    func selectForPreview(_ items: [(AlbumProposal, ProposalDecision)]) -> PreviewSelection {
        let (selection, changes) = previewPicks.select(items.map { PreviewPicks.Pick($0.0.id, $0.1) }, shown: decisions)
        show(changes)
        return selection
    }

    /// Back from a preview: a suggestion that still shows its pick shows the pick of the latest
    /// preview still open for it, or, with none left, what was there before them all
    /// (`PreviewPicks.giveBack`). In any order: back from "Album anlegen" inside the starter
    /// set's preview, the suggestion is the starter set's pick again, and leaving the starter
    /// set then gives back what was there before both. Chosen on purpose meanwhile, applied
    /// (cleared by the execution) or set back by a recheck: stays as it is.
    func endPreview(_ selection: PreviewSelection) {
        show(previewPicks.giveBack(selection, shown: decisions))
    }

    /// The suggestions the preview of `selection` plans, in the app's order of suggestions:
    /// exactly its picks that still stand. A suggestion chosen under "Anpassen", or left
    /// selected by an older version's basket, joins no preview it was not picked for (second
    /// review of design wave 1, 20.11.).
    func plannedProposals(in selection: PreviewSelection) -> [AlbumProposal] {
        let planned = previewPicks.planned(in: selection, shown: decisions)
        return proposals.filter { planned[$0.id] != nil }.inDisplayOrder()
    }

    /// Shows what a call to `previewPicks` changed.
    private func show(_ changes: [PreviewPicks.Change]) {
        for change in changes { decisions[change.proposal] = change.decision }
    }

    var acceptedProposals: [AlbumProposal] {
        proposals.filter { decisions[$0.id]?.isAccepted == true }
    }

    func setDecision(_ decision: ProposalDecision, for proposal: AlbumProposal) {
        let wasRejected = decisions[proposal.id] == .reject
        decisions[proposal.id] = decision
        previewPicks.unmark(proposal.id) // chosen on purpose now
        choicesMade += 1
        persistDecisions()
        if decision == .reject {
            let override = UserOverride.notNow(proposal)
            Task {
                try? await store?.addOverride(override)
                saveSafetyBackup()
            }
        } else if wasRejected || decision.isAccepted {
            // "Nicht jetzt" is reversible: accepting later lifts the stored rejection.
            Task { await removeRejection(of: [proposal.id]) }
        }
    }

    /// Removes stored "Nicht jetzt" rejections, so the suggestions can be offered and applied again.
    func removeRejection(of sources: Set<AlbumistID>?) async {
        try? await liftRejection(of: sources)
    }

    /// The same in one write (`takeBackNotNow`): throws when the store failed, and then every rejection stays.
    func liftRejection(of sources: Set<AlbumistID>?) async throws {
        guard let store else { return }
        try await store.takeBackNotNow(sources)
        saveSafetyBackup()
    }

    /// Number of suggestions the user put aside with "Nicht jetzt", as the list has them: a place that got its town's name since is
    /// noted under both, and was counted twice (BEFUNDE Z654).
    func rejectedProposalCount() async -> Int {
        guard let all = try? await store?.overrides() else { return 0 }
        let said = OverrideSet(all)
        return snapshot?.dismissed.count { said.isRejected($0.id) } ?? 0
    }

    /// "Rückgängig" after "Nicht jetzt" (A159 point 15): the suggestion is open again as it was stored before, its stored
    /// rejection lifted first. Nothing to do when it was set aside already before, or chosen otherwise since. False: not
    /// now (a plan writes albums) or the store failed; the suggestion stays set aside, and the app says why.
    /// `earlier`: the IDs the suggestion had since (`ChangeNote.earlier`).
    func reopenAfterNotNow(_ proposal: AlbumProposal, before: ProposalDecision?, runs: UndoNote.NotNowRuns,
                           earlier: Set<AlbumistID> = []) async -> Bool {
        guard decisions[proposal.id] == .reject, before != .reject else { return true }
        // Brought back by an analysis, and none starts next to a plan that writes albums (`runMayStartNow`): not now, said,
        // and the note stays for another try (Fable review of A159 D1, M2: it started one while a plan ran).
        guard !runNeeded(toShow: proposal, runs: runs) || (!executionClaimed && !execution.isRunning) else {
            message = .busy
            return false
        }
        do {
            try await liftRejection(of: earlier.union([proposal.id]))
        } catch {
            message = .failure(error.localizedDescription)
            return false
        }
        // Chosen otherwise while the rejection was lifted: that choice stays (Fable review of A159 D1, K1).
        guard decisions[proposal.id] == .reject else { return true }
        decisions[proposal.id] = before
        previewPicks.unmark(proposal.id)
        choicesMade += 1
        persistDecisions()
        // An analysis that read the stored rejection left the suggestion out: one more shows it again. One running now asks
        // for one more after it (`AnalysisStartCause.userChange`; second review of A159 D1, M1). A plan that began during
        // the lift ends with a run of its own.
        if runNeeded(toShow: proposal, runs: runs), !executionClaimed, !execution.isRunning { startAnalysis(cause: .userChange) }
        return true
    }

    /// Whether `proposal`, set aside with "Nicht jetzt", needs an analysis to show again (`UndoNote.NotNowRuns`).
    private func runNeeded(toShow proposal: AlbumProposal, runs: UndoNote.NotNowRuns) -> Bool {
        runs.runNeeded(started: analysisGeneration, running: analysis.isRunning, listed: proposals.contains { $0.id == proposal.id })
    }

    /// "Abgelehnte Vorschläge wieder zeigen": every rejection is lifted and the suggestions
    /// are built again. When the store fails, every rejection and every "Nicht jetzt" stays, and the app says so (Fable
    /// review of A159 D1, K8: the failure was swallowed, the choices cleared, and the suggestions then stood nowhere).
    func restoreRejectedProposals() async {
        do {
            try await liftRejection(of: nil)
        } catch {
            message = .failure(error.localizedDescription)
            return
        }
        for (id, decision) in decisions where decision == .reject { decisions[id] = nil }
        persistDecisions()
        startAnalysis(cause: .tap)
    }

    // MARK: Trip workshop (I07)

    /// A trip can be split or merged while Albumist has not made its album yet: an album that
    /// exists would lose the trip it stands for (take it back first, then reshape), and so would one a plan that was cut off is making.
    func canReshape(_ proposal: AlbumProposal) -> Bool {
        guard case .trip = proposal.kind, proposal.dateRange != nil, !PlanGate.holds(proposal.id, interrupted: interruptedPlan) else { return false }
        return !managedAlbums.contains { $0.allSourceIDs.contains(proposal.id) }
    }

    /// The suggestions that are trips with days.
    private var tripsWithDays: [AlbumProposal] {
        proposals.filter { if case .trip = $0.kind { $0.dateRange != nil } else { false } }
    }

    /// The trips right before and after this one that it could be merged with: none beyond a trip that has its album or was put away.
    func tripNeighbours(of proposal: AlbumProposal) -> (before: AlbumProposal?, after: AlbumProposal?) {
        guard let span = proposal.dateRange else { return (nil, nil) }
        let trips = tripsWithDays, shown = Set(trips.map(\.id))
        let putAway = (tripsOfCount ?? []).filter {
            !shown.contains($0.id) && (userOverrides.isRejected($0.id) || userOverrides.mustNotRecreate($0.id))
        }
        let around = TripWorkshop.partners(of: span, among: trips.compactMap(\.dateRange),
                                           apart: putAway.map { DateInterval(start: $0.start, end: $0.end) }) { canReshape(trips[$0]) }
        return (around.before.map { trips[$0] }, around.after.map { trips[$0] })
    }

    /// Whether the trip that lasted `span` is two suggestions now (`TripWorkshop.madeTwo`).
    func splitMadeTwo(of span: DateInterval) -> Bool {
        TripWorkshop.madeTwo(of: span, trips: tripsWithDays.compactMap(\.dateRange))
    }

    /// "Reise aufteilen": a new trip starts on `day`. The analysis runs again right away.
    func splitTrip(at day: TripWorkshop.Day) async -> Bool {
        await changeTrips { $0.splitting(at: TripWorkshop.splitInstant(before: day)) }
    }

    /// "Zusammenlegen": two neighbouring trips become one, also in every later analysis.
    func mergeTrips(_ a: AlbumProposal, _ b: AlbumProposal) async -> Bool {
        guard let first = a.dateRange, let second = b.dateRange else { return false }
        let interval = TripWorkshop.mergeInterval(first, second, members: Array(a.assetIDs) + Array(b.assetIDs), dates: creationDates)
        return await changeTrips { $0.merging(interval) }
    }

    /// The user's own splits and merges at this trip, so they can be undone where they were made.
    func tripChanges(around proposal: AlbumProposal) -> [TripChange] {
        guard let span = proposal.dateRange else { return [] }
        return tripCorrections.changes(around: span)
    }

    /// "Aufheben" in the workshop: one split or merge is forgotten.
    func undoTripChange(_ change: TripChange) async -> Bool {
        await changeTrips { $0.removing(change) }
    }

    /// "Reisen wieder automatisch erkennen" in the settings.
    func resetTripCorrections() async {
        _ = await changeTrips { $0.withoutSplitsAndMerges() }
    }

    /// Why a split, a merge, "Aufheben" or the reset in the settings waits now, nil when one can
    /// be made. `changeTrips` refuses exactly then; the workshop and the settings grey these
    /// controls and say why next to them (`TripChangeWaitNote`).
    var tripChangeWait: TripWorkshop.Wait? {
        TripWorkshop.wait(creatingAlbums: execution.isRunning,
                          analysing: analysis.isRunning, settling: tripChangeLedger.settling, check: runIsShortCheck)
    }

    /// What the workshop does once `changeTrips` stored a change and asked for its run: wait for
    /// a short check, or say the change is saved and stay free to close. A change during a Pause
    /// starts the run that goes on with the paused analysis, which can take tens of minutes
    /// (review of 163d656: the sheet waited for it with no way to close).
    var afterTripChange: TripWorkshop.AfterChange {
        TripWorkshop.afterChange(running: analysis.isRunning, check: runIsShortCheck)
    }

    /// The run in progress is a short check: not one with work of its own (labels after "Themen"
    /// or "Dokumente", many new photos), not the refinement (review of b240899: each said
    /// "Gleich wieder möglich").
    private var runIsShortCheck: Bool {
        TripWorkshop.shortCheck(kind: analysis.kind == .check, newWork: analysis.newWork != nil, refinement: analysis.refining)
    }

    /// Stores the change (it is part of the decisions copy in the backup) and starts the
    /// analysis that applies it. Not while an analysis already read the old corrections.
    /// The change is the user's own: its run starts at once, like a tap, and ends a Pause
    /// (`AnalysisStartCause.userChange`; owner decision 18.11.2026, "Analyse läuft dann weiter").
    /// Before, a Pause held the run back: the change was stored, and the workshop or the
    /// settings kept the old trips with no word why until "Fortsetzen".
    private func changeTrips(_ change: (TripCorrections) -> TripCorrections) async -> Bool {
        guard let pipeline, tripChangeWait == nil else { return false }
        do {
            let before = try await pipeline.tripCorrections(), updated = change(before)
            try await pipeline.setTripCorrections(updated)
            tripCorrections = updated
            tripChangeLedger.changeStored()
            outdatedTrips.formUnion(proposals.filter { $0.isChanged(from: before, to: updated) }.map(\.id))
            choicesMade += 1
            saveSafetyBackup()
            startAnalysis(cause: .userChange)
            return true
        } catch {
            message = .failure(error.localizedDescription)
            return false
        }
    }

    /// The suggestions a change of the user's asked for show now: a preview open since before makes its plan of them.
    /// - Parameter outdated: the trips among them that a change is at which they were not made with, also from before this launch.
    private func countNewSuggestions(_ outdated: Set<AlbumistID>) {
        let waited = !outdatedTrips.isEmpty
        // Until the change is in the suggestions on screen (`TripChangeLedger`), a refresh that read before it may know nothing of it.
        outdatedTrips = tripChangeState == .applied ? outdated : outdatedTrips.union(outdated)
        guard suggestionsRemade || waited && outdatedTrips.isEmpty else { return }
        suggestionsRemade = false
        choicesMade += 1
    }

    /// Why no album is made of this trip now: it was just split or merged, and the trips on screen are the ones before.
    private var tripIsOutdated: AppMessage {
        let text = switch tripChangeWait {
        case .tripsAgain?: String(localized: "Albumist rechnet die Reisen gerade neu. Gleich wieder möglich.")
        case .analysis?: String(localized: "Albumist analysiert gerade deine Fotos. Danach wieder möglich.")
        case .creatingAlbums?, nil: AppMessage.busy.text
        }
        return AppMessage(title: AppMessage.busy.title, text: text)
    }

    // MARK: Places the user is often at

    /// A trip, or the album that gathers several trips to one place ("Reisen › Deutschland › Garmisch"):
    /// the suggestions where "Keine Reise, hier bin ich öfter" makes sense. Like the trip
    /// workshop, only while Albumist has not made the album yet: an album that exists would
    /// lose the trips it stands for.
    private func isTripLike(_ proposal: AlbumProposal) -> Bool {
        let tripFolder = Labels(settings.titleLanguage).folder(for: .trips)
        switch proposal.kind {
        case .trip: break
        case .placeCollection where proposal.isMadeOfTrips(legacyTripFolder: tripFolder): break
        default: return false
        }
        return !managedAlbums.contains { $0.allSourceIDs.contains(proposal.id) }
    }

    /// The open question "Bist du hier öfter?" on this suggestion: asked once per place, on
    /// any of its trips, until the user answers it there or on another trip.
    func recurringPlaceQuestion(for proposal: AlbumProposal) -> RecurringPlaceCandidate? {
        guard isTripLike(proposal), let report = recurringPlaceReport else { return nil }
        let facts = factsByID
        guard let question = report.question(for: proposal, tripOf: { facts[$0]?.tripID }) else { return nil }
        // Answered since the last analysis ("Nein" starts none): not asked again.
        return recurringPlaces.answer(near: question.center) == nil ? question : nil
    }

    /// How the question on this suggestion names its place: nil for „hier“, the place the trip mostly was at; else the
    /// town of another of its destinations („Bist du öfter in Barcelona?“ on „Japan & Spanien“, Z266); "" (no card) while
    /// the name is worked out, and for a place without a town's name, left out as on the start page.
    func recurringPlaceName(_ question: RecurringPlaceCandidate, for proposal: AlbumProposal) -> String? {
        guard proposal.kind == .trip, let report = recurringPlaceReport, !report.isMainPlace(question, ofTrip: proposal.id) else {
            return nil
        }
        return homeQuestionPlaceName(question) ?? ""
    }

    /// Whether "Keine Reise, hier bin ich öfter" can be offered: the place of the trip is known.
    func canMarkRecurringPlace(_ proposal: AlbumProposal) -> Bool {
        guard isTripLike(proposal), let report = recurringPlaceReport else { return false }
        let facts = factsByID
        return report.place(for: proposal, tripOf: { facts[$0]?.tripID }) != nil
    }

    /// "Ja, hier bin ich öfter" and "Keine Reise, hier bin ich öfter" (`oftenHere`), or "Nein,
    /// das sind Reisen", for the place of this suggestion. The answer is kept by position,
    /// stored next to the trip corrections and part of the decisions copy in the backup. A
    /// "Ja" changes the trips, so the analysis runs again. A "Nein" keeps the place's stays trips,
    /// which they mostly are when Albumist asks: only the question goes then, and later analyses keep them
    /// trips (Z219, with the limits in docs/KNOWN_LIMITATIONS.md). Those that were none come at once (Z829).
    /// `question`: the question the card asks, which can be about another destination of the trip, with its `named`
    /// place (Z266); without it, the place the suggestion mostly was at (`RecurringPlaceReport.placeToMark`, never
    /// another destination: Fable review of Z266, S1).
    func answerRecurringPlace(_ oftenHere: Bool, for proposal: AlbumProposal, about question: RecurringPlaceCandidate? = nil,
                              named: String? = nil) async -> Bool {
        guard let report = recurringPlaceReport else { return false }
        let facts = factsByID
        guard let center = question?.center ?? report.placeToMark(for: proposal, tripOf: { facts[$0]?.tripID }) else { return false }
        // The place's name as the suggestion shows it, for the settings only; never what the
        // place is to the user.
        let name: String? = named ?? proposal.reasons.lazy.compactMap { reason -> String? in
            switch reason {
            case .photosInPlaceDuringPeriod(_, let place, _, _), .photosInPlace(_, let place): place
            default: nil
            }
        }.first ?? (proposal.kind == .trip ? nil : proposal.title)
        return await answerRecurringPlace(oftenHere, at: center, name: name)
    }

    /// The answer for the place at `center`, from a suggestion or from the question after the
    /// first analysis (A154, `HomeQuestion`, which asks about the open candidates of the report).
    /// `name` is the place's name for the settings only. False: not stored.
    func answerRecurringPlace(_ oftenHere: Bool, at center: GeoCoordinate, name: String?) async -> Bool {
        // "Ja" changes the trips: applied like every change in "Dein Zuhause" (only the
        // suggestions are made again, what the user chose stays, the overview is told).
        if oftenHere {
            return await changeHome(places: { $0.answering(true, at: center, name: name, date: .now) })
        }
        guard await changeRecurringPlaces(rerun: false, { $0.answering(false, at: center, name: name, date: .now) }) else { return false }
        // Where some stays there counted as time at home, they are trips now (Z829): made at once beside the next question, or as soon
        // as an analysis or a plan lets them.
        if (try? await pipeline?.homeChangeWaits()) == true {
            Task {
                await remakeSuggestionsForSettings()
                await refreshDerived()
            }
        }
        return true
    }

    /// The album suggestion of a place the user is often at, for its name in the settings.
    func recurringPlaceProposal(for answer: PlaceAnswer) -> AlbumProposal? {
        let id = RecurringPlaces.proposalID(for: answer.id)
        return proposals.first { $0.id == id }
    }

    /// "Wieder als Reisen zeigen" in "Dein Zuhause": the stays there are trips again. Remembered
    /// as "Nein", so the question does not come right back. Like every change there, only the
    /// suggestions are made again.
    func withdrawRecurringPlace(_ answer: PlaceAnswer) async -> Bool {
        await changeHome(places: { $0.withdrawing(answer.id, date: .now) })
    }

    /// "Rückgängig" after "Keine Reise, hier bin ich öfter" (A159 point 13): the place as before the tap, with its earlier
    /// answer or none (`RecurringPlaceAnswers.restoring`), applied like every change in "Dein Zuhause". Nothing to do
    /// when the answer was changed there since. False: not now (it says why).
    func restoreRecurringPlace(_ given: PlaceAnswer, to previous: PlaceAnswer?) async -> Bool {
        guard recurringPlaces.places.contains(given) else { return true }
        return await changeHome(places: { $0.restoring(given, to: previous) })
    }

    /// Like `changeTrips`: an answer that changes the trips is not stored while an analysis
    /// already read the old answers, and its run starts at once and ends a Pause (the user's own
    /// change, `AnalysisStartCause.userChange`).
    private func changeRecurringPlaces(rerun: Bool, _ change: (RecurringPlaceAnswers) -> RecurringPlaceAnswers) async -> Bool {
        guard let pipeline, !rerun || (!analysis.isRunning && !execution.isRunning) else { return false }
        do {
            let updated = change(try await pipeline.recurringPlaceAnswers())
            try await pipeline.setRecurringPlaceAnswers(updated)
            recurringPlaces = updated
            saveSafetyBackup()
            if rerun { startAnalysis(cause: .userChange) }
            return true
        } catch {
            message = .failure(error.localizedDescription)
            return false
        }
    }

    // MARK: Dein Zuhause

    /// Changes in "Dein Zuhause" wait while an analysis or a plan runs: the analysis already
    /// read the old settings, and a plan must not see its suggestions change under it.
    var canChangeHome: Bool {
        pipeline != nil && !analysis.isRunning && !execution.isRunning && !executionClaimed && !homeChangeRunning && !analysisResetting
    }

    /// The detected home with its name from the user's own photos (town, or offline the region;
    /// `components` `nil` when no photo near it has a place yet). `nil` without a detected home,
    /// and while it is named (`detectedHomeNaming`): off the main thread (it goes over all photos,
    /// review P4-09), once for each value of the facts, only when a screen asks ("Dein Zuhause",
    /// the settings), never at a refresh (second review of P4-09, SHOULD-1: 299 ms at 50,000
    /// photos, 590 ms at 100,000).
    var detectedHomePlace: HomePlace? {
        detectedHome == nil ? nil : askedHomePlace
    }

    /// The home „Dein Zuhause?“ asks about: the detected one, or where the photos tell none, the place the user is at most
    /// (`RecurringPlaceReport.likelyHome`), which nothing but the question may take for their home (Fuchs 28.12.2026, E30-172).
    var askedHome: DetectedHome? { detectedHome ?? recurringPlaceReport?.likelyHome }

    /// `askedHome` with its name, made as the detected home's.
    var askedHomePlace: HomePlace? {
        access(keyPath: \.facts)
        guard let askedHome else { return nil }
        if let cached = detectedHomePlaceCache, cached.center == askedHome.center { return cached }
        nameDetectedHome()
        return nil
    }

    /// The detected home is being named (`detectedHomePlace`): the screens show that it loads,
    /// not "Noch kein Zuhause erkannt" or "Ort ohne Namen".
    var detectedHomeNaming: Bool {
        detectedHome != nil && detectedHomePlace == nil
    }

    /// Starts naming the detected home for the facts as they are, unless that is under way
    /// (`makeHomeCandidates`): observed `detectedHomePlaceCache` draws the screen again when it is
    /// named; facts that change meanwhile (and with them the detected home) cancel the naming
    /// (it stops early and gives nothing, delta review N3) and drop any result (`factsVersion`).
    private func nameDetectedHome() {
        guard detectedHomeNameTask == nil, let center = askedHome?.center else { return }
        let facts = facts, version = factsVersion
        detectedHomeNameTask = Task { [weak self] in
            let naming = Task.detached(priority: .userInitiated) { DerivedLibrary.namedHome(at: center, facts: facts) }
            let named = await withTaskCancellationHandler { await naming.value } onCancel: { naming.cancel() }
            guard let named, !Task.isCancelled, let self, version == self.factsVersion else { return }
            self.detectedHomeNameTask = nil
            self.detectedHomePlaceCache = named
        }
    }

    /// The places of the library the user can choose from, most photo days first. `nil` while
    /// they are made off the main thread: once for each value of the facts, only when a screen
    /// asks for them ("Dein Zuhause"), never at a refresh (review P4-09: 322 ms on the main
    /// thread at 50,000 photos when the screen opened; at every refresh it would cost battery).
    var homeCandidates: [HomeCandidate]? {
        access(keyPath: \.facts)
        if let homeCandidatesCache { return homeCandidatesCache }
        makeHomeCandidates()
        return nil
    }

    /// Starts making `homeCandidates` for the facts as they are, unless that is under way.
    /// Observed `homeCandidatesCache` draws the screen again when they are there; facts that
    /// change meanwhile drop the result (`factsVersion`) and the next ask starts anew.
    private func makeHomeCandidates() {
        guard homeCandidatesTask == nil else { return }
        let facts = facts, version = factsVersion
        homeCandidatesTask = Task { [weak self] in
            let made = await Task.detached(priority: .userInitiated) { HomeCandidates.make(facts: facts) }.value
            guard let self, version == self.factsVersion else { return }
            self.homeCandidatesTask = nil
            self.homeCandidatesCache = made
        }
    }

    /// The places the user is often at ("Eltern", "Zweitwohnung", answers to "Bist du hier öfter?").
    var personalPlaces: [PlaceAnswer] { recurringPlaces.oftenHere }

    /// "Stimmt" on the detected home: from now on; the past stays as the detection sees it
    /// (`HomeSettings.confirmedFrom`). Not offered while the home has no name yet (or is still
    /// being named).
    func confirmDetectedHome() async {
        guard let place = detectedHomePlace, place.components != nil else { return }
        _ = await changeHome(home: { $0.confirming(place, date: .now) })
    }

    /// A place the user chose under "Ändern", their home since `since` ("Seit wann wohnst du
    /// dort?"). Before that day the detection decides, as after "Stimmt", so the years in the old
    /// town never become a trip; former homes the user entered win for their periods. Also the
    /// answer "Stimmt" to the question after the first analysis (A154, `HomeQuestion`), which
    /// asks with the home Albumist found and its proposed day. False: not stored (busy, an error;
    /// the user was told).
    @discardableResult
    func chooseHome(_ candidate: HomeCandidate, since: Date) async -> Bool {
        let from = Calendar.current.startOfDay(for: since)
        return await changeHome(home: { $0.choosing(candidate.homePlace, from: from, date: .now) })
    }

    /// The proposed answer to "Seit wann wohnst du dort?": the first move to the place in the
    /// user's photos (E30-77, `HomeCandidates.stayStart`); today without one. It goes
    /// over every photo: worked out off the main thread (review P4-09).
    func homeStayStart(_ candidate: HomeCandidate) async -> Date {
        let facts = facts, center = candidate.center
        let start = await Task.detached(priority: .userInitiated) {
            HomeCandidates.stayStart(near: center, assets: facts.lazy.map { $0.asset })
        }.value
        return start ?? Calendar.current.startOfDay(for: .now)
    }

    /// "Kein Zuhause festlegen". False: not stored.
    @discardableResult
    func chooseNoHome() async -> Bool {
        await changeHome(home: { $0.withoutHome(date: .now) })
    }

    /// "Automatisch erkennen": Albumist's detection decides again (former homes stay).
    func chooseAutomaticHome() async {
        _ = await changeHome(home: { $0.automatic(date: .now) })
    }

    /// "Früheres Zuhause hinzufügen": the user lived at `candidate` up to and including the day `until`.
    func addFormerHome(_ candidate: HomeCandidate, until: Date) async -> Bool {
        let day = Calendar.current.startOfDay(for: until)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        return await changeHome(home: { $0.addingFormer(FormerHome(place: candidate.homePlace, until: end), date: .now) })
    }

    /// Several at once (a multiple delete in the list) is one change.
    func removeFormerHomes(_ ids: Set<AlbumistID>) async {
        _ = await changeHome(home: { $0.removingFormer(ids, date: .now) })
    }

    /// "Ort hinzufügen": a place of the user's where stays are not trips.
    func addPersonalPlace(_ candidate: HomeCandidate, kind: PersonalPlaceKind, label: String?) async -> Bool {
        let name = candidate.components.locality ?? candidate.components.administrativeArea
        return await changeHome(places: { $0.addingPersonalPlace(at: candidate.center, name: name, kind: kind, label: label, date: .now) })
    }

    /// "OK" on the overview card.
    func dismissHomeChangeNotice() {
        homeChangeNotice = nil
        Task { try? await pipeline?.dismissHomeChangeNotice() }
    }

    /// Stores the change (part of the decisions copy in the backup) and makes the suggestions
    /// again from what the analysis already knows (`AnalysisPipeline.resuggest`): no photo is
    /// analysed again, no album changes, and suggestions the user already chose stay as they
    /// were. What changed shows on the overview.
    ///
    /// The change is stored with a pending mark (`PendingHomeChange`) in one transaction: if the
    /// app is ended before the suggestions are made, or making them fails, the next analysis
    /// makes them the same way. No analysis, plan or rebuild starts while this runs; one asked
    /// for meanwhile starts after it.
    /// While it cannot run (an analysis or a plan is busy) the user is told, nothing is stored.
    func changeHome(home: (HomeSettings) -> HomeSettings = { $0 },
                    places: (RecurringPlaceAnswers) -> RecurringPlaceAnswers = { $0 }) async -> Bool {
        guard let pipeline else { return false }
        guard canChangeHome else {
            message = .busy
            return false
        }
        homeChangeRunning = true
        // A little time in the background, so leaving the app does not cut the change short
        // (if it does, the next analysis finishes it).
        let assertion = BackgroundAssertion(name: "Dein Zuhause")
        defer {
            assertion.end()
            homeChangeRunning = false
            startAnalysisAfterHomeChange()
        }
        do {
            // The choices as they are now, before the change: a suggestion chosen a moment ago is
            // held like the others, whichever step makes the suggestions.
            try await store?.setValue(storedDecisions(decisions), forKey: Key.decisions)
            let updatedHome = home(try await pipeline.homeSettings())
            let updatedPlaces = places(try await pipeline.recurringPlaceAnswers())
            try await pipeline.setHomeChange(home: updatedHome, places: updatedPlaces)
            homeSettings = updatedHome
            recurringPlaces = updatedPlaces
            saveSafetyBackup()
            _ = try await pipeline.resuggest()
            suggestionsRemade = true
            await refreshDerived()
            saveSafetyBackup()
            return true
        } catch {
            message = .failure(error.localizedDescription)
            // What was stored stays; the next analysis makes the suggestions for it.
            await refreshDerived()
            return false
        }
    }

    /// Overrides for planning. A suggestion the user accepted after "Nicht jetzt" is not
    /// skipped, even if its stored rejection has not been removed yet.
    private func planningOverrides(_ store: AlbumistStore) async throws -> OverrideSet {
        let accepted = Set(decisions.filter { $0.value.isAccepted }.map(\.key))
        return OverrideSet(try await store.overrides().filter { o in
            if o.decision == .rejectProposal, case .source(let s) = o.scope, accepted.contains(s) { return false }
            return true
        })
    }

    /// "Passt nicht": this album is never offered for this suggestion again. A decision that
    /// pointed at the album is dropped, and the matching runs again right away.
    func rejectMatch(_ album: CollectionID, for proposal: AlbumProposal) async {
        guard let store else { return }
        // Counted once the matching ran again (or failed): a preview made again before would
        // still plan with the album.
        defer { choicesMade += 1 }
        do {
            try await store.addOverride(UserOverride(scope: .albumForSource(album, proposal.id), decision: .notMatchingAlbum))
            saveSafetyBackup()
            let usesAlbum = switch decisions[proposal.id] {
            case .extendExisting(album)?, .keepExisting(album)?: true
            case .renameExisting(let id, _, _)?, .moveExisting(let id, _, _)?: id == album
            default: false
            }
            if usesAlbum {
                decisions[proposal.id] = nil
                // Settled: a preview open for it neither plans that album nor gives it back.
                previewPicks.unmark(proposal.id)
                persistDecisions()
            }
            if let rematched = try await pipeline?.rematch() { snapshot = rematched }
        } catch {
            message = .failure(error.localizedDescription)
        }
    }

    /// Decisions the pipeline set back to open after a rule update (already saved, together
    /// with the count the overview shows): dropped here too, and the backup copy follows.
    private func reopenAfterRecheck(_ ids: Set<AlbumistID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            decisions[id] = nil
            previewPicks.unmark(id)
        }
        choicesMade += 1
        persistDecisions()
    }

    /// A blank title removes the name (the suggestion says "Name fehlt" again).
    func setUserTitle(_ title: String, for proposal: AlbumProposal) {
        userTitles[proposal.id] = UserTitle.stored(title)
        choicesMade += 1
        Task { [userTitles] in
            try? await store?.setValue(userTitles, forKey: Key.titles)
            saveSafetyBackup()
        }
        SpotlightIndex.scheduleUpdate(self)
    }

    /// What the user decided about these suggestions, and named them, is said of the ones they are now (`followRenamedPlaces`), and
    /// the note on screen takes back that. Not a pick only an open preview shows.
    func goOn(with renamed: [RenamedPlace]) {
        if changeNote != nil {
            let shown = proposals + (snapshot?.dismissed ?? [])
            for place in renamed {
                if let now = shown.first(where: { $0.id == place.now }) { changeNote?.goOn(place, as: now) }
            }
        }
        var stored = storedDecisions(decisions), titles = userTitles
        for place in renamed {
            let was = stored[place.before]
            place.goOn(decisions: &stored, titles: &titles)
            if let decision = stored[place.now], (decisions[place.now] ?? .undecided) == .undecided { decisions[place.now] = decision }
            if was != nil, stored[place.before] == nil { decisions[place.before] = nil }
        }
        choicesMade += 1
        persistDecisions()
        guard titles != userTitles else { return }
        userTitles = titles
        Task {
            try? await store?.setValue(titles, forKey: Key.titles)
            saveSafetyBackup()
        }
    }

    private func persistDecisions() {
        let decisions = storedDecisions(decisions)
        Task {
            try? await store?.setValue(decisions, forKey: Key.decisions)
            saveSafetyBackup()
        }
        SpotlightIndex.scheduleUpdate(self)
    }

    /// What may be written to disk: preview-only selections are replaced by what was there before.
    private func storedDecisions(_ current: [AlbumistID: ProposalDecision]) -> [AlbumistID: ProposalDecision] {
        previewPicks.stored(current)
    }

    /// What `proposal` holds as stored: a pick only an open preview shows counts as what was there before it
    /// (`PreviewPicks`), so "Rückgängig" after "Nicht jetzt" never turns such a pick into a choice (Fable review of A159
    /// D1, M1: the pick came back as a stored choice and stayed after the preview ended).
    func storedDecision(of proposal: AlbumProposal) -> ProposalDecision? {
        storedDecisions(decisions)[proposal.id]
    }

    // MARK: Plan and execution

    /// What every plan is made with: the user's root folder and the folders that are there already.
    private var planner: OrganizationPlanner {
        OrganizationPlanner(rootFolderTitle: settings.rootFolderTitle, knownFolders: knownFolders)
    }

    /// The plan of a preview of suggestions: exactly the picks of `selection` that still stand
    /// (`PreviewPicks.planned`), each as the preview picked it. The preview keeps it itself
    /// (`PlanReviewView`), so a preview on another tab never replaces it.
    func buildPlan(for selection: PreviewSelection) async -> ChangePlan? {
        guard let store else { return nil }
        // The user's latest changes in Photos count before anything is planned.
        guard let current = await reconcileManagedAlbums() else { return nil }
        do {
            let overrides = try await planningOverrides(store)
            let planned = previewPicks.planned(in: selection, shown: decisions)
            let confirmed = proposals.compactMap { proposal -> ConfirmedProposal? in
                guard var decision = planned[proposal.id], !outdatedTrips.contains(proposal.id) else { return nil }
                if case .createNew(nil, let path) = decision, let title = userTitles[proposal.id], !title.isEmpty {
                    decision = .createNew(title: title, folderPath: path)
                }
                return ConfirmedProposal(proposal: proposal, decision: decision)
            }
            return MainThreadWatch.shared.section("make plan") {
                planner.makePlan(from: confirmed, inventory: current, overrides: overrides)
            }
        } catch {
            message = .failure(error.localizedDescription)
            return nil
        }
    }

    /// Plan for one proposal only, so "Album anlegen" in a suggestion does it right away
    /// (still through the normal preview, with undo).
    func singlePlan(for proposal: AlbumProposal) async -> ChangePlan? {
        guard let store else { return nil }
        guard !outdatedTrips.contains(proposal.id) else {
            message = tripIsOutdated
            return nil
        }
        guard let current = await reconcileManagedAlbums() else { return nil }
        do {
            let overrides = try await planningOverrides(store)
            var decision = decisions[proposal.id] ?? .undecided
            if case .createNew(nil, let path) = decision, let title = userTitles[proposal.id], !title.isEmpty {
                decision = .createNew(title: title, folderPath: path)
            }
            let plan = planner.makePlan(from: [ConfirmedProposal(proposal: proposal, decision: decision)], inventory: current, overrides: overrides)
            return plan.steps.isEmpty ? nil : plan
        } catch {
            message = .failure(error.localizedDescription)
            return nil
        }
    }

    /// Applies a reviewed plan. Only one plan runs at a time. True when it ran (it started, and
    /// may have ended with errors); false when it was refused or another plan had the turn.
    @discardableResult
    func execute(_ plan: ChangePlan) async -> Bool {
        guard await changesHaveFullAccess() else { return false }
        guard claimExecution() else { return false }
        defer { releaseExecution() }
        await run(plan)
        // Still this run's: the claim is held until the end of this function.
        return executionProgress.planID == plan.id
    }

    /// Undo, "Rest rückgängig machen" and finishing or taking back an interrupted plan change
    /// Photos without a review, so they ask here for what the review asks with `FullAccessCard`
    /// (second review of P1-07, S2): with "Ausgewählte Fotos" the album list shows only the
    /// shared photos of each album, and an album the user also filled with photos that are not
    /// shared would look like Albumist's alone and be deleted. Asked of Photos now, not from
    /// `access` as last seen. UI tests keep their way, as in the review.
    /// Also asked by the undo buttons before their dialog opens, so a confirmed dialog is never
    /// answered with "not possible" (second look at S2), and by `execute`: the review goes by
    /// `access` as last seen.
    func changesHaveFullAccess() async -> Bool {
        let now = await library.access()
        // Written only when it changed: every write redraws the screens that read it.
        if access != now { access = now }
        guard now == .limited, !UITestSupport.isRunning else { return true }
        message = AppMessage(title: String(localized: "Voller Zugriff nötig"),
                             text: String(localized: "Dafür braucht Albumist Zugriff auf alle Fotos. Gerade sind nur ausgewählte Fotos freigegeben, und Albumist sieht nicht, was sonst in deinen Alben liegt. Ändern kannst du das unter Einstellungen › Apps › Albumist › Fotos › Voller Zugriff."))
        return false
    }

    #if ALBUMIST_OWNER
    /// The big self-test's real albums (`OwnerAlbums`): a change to Photos like any plan's, one at a time and only with full access.
    func changingPhotos(_ work: () async -> Void) async {
        guard await changesHaveFullAccess(), claimExecution() else { return }
        defer { releaseExecution() }
        await work()
    }
    #endif

    private func claimExecution() -> Bool {
        // Not while a change in "Dein Zuhause" makes the suggestions again: a plan must not see
        // its suggestions change under it. Said, not silently ignored (apply, undo, resume).
        if homeChangeRunning {
            message = .busy
            return false
        }
        // Not while what of the copy is not back yet (album records and history waiting for Photos, or
        // a try that failed): a plan's own records would keep the copy's out for good, and the next
        // copy would lose them (second review of PRIV-14, S3). Said, and tried again at once.
        if libraryRestoreWaits || restoreFailed != nil {
            message = AppMessage(title: String(localized: "Noch nicht möglich"), text: String(localized: """
                Albumist holt zuerst zurück, was noch in der Sicherung liegt, damit nichts davon verloren geht. \
                Versuch es gleich noch einmal.
                """))
            Task { await restoreBeforeChanges() }
            return false
        }
        guard !executionClaimed, !execution.isRunning else { return false }
        executionClaimed = true
        keepSuggestions()
        return true
    }

    /// The claim ends. A run that ended while this plan held it and could not go on then (a
    /// change of the settings it missed, `AnalysisRunEnd`; a retry that found the plan busy) goes
    /// on now, not only when the app is opened next (third review of the labels fix, finding 5:
    /// "So lassen", a refused plan or a missing write access ended the claim without a run). A
    /// plan that ran started its run already (`run(_:)`); a Pause stays (`needsResume` is false).
    ///
    /// A run that ended early by itself keeps its wait (`UnattendedRetry`; app-speed 18.11.2026,
    /// open point D of the labels fix): before, the end of a plan started it at once, and a Vision
    /// that had just failed on a hot iPhone was asked again within seconds. Its try starts it when
    /// due; a try that came due during the plan starts here.
    private func releaseExecution() {
        executionClaimed = false
        guard analysis.needsResume, !analysis.isRunning, runMayStartNow, retry.startsOnRelease(now: .now) else {
            // No run after the plan: suggestions owed to a change of the settings meanwhile (U-15).
            if owedSuggestions.owed { Task { await makeOwedSuggestions() } }
            return
        }
        startAnalysis()
    }

    /// Runs a plan; the caller holds the execution claim. `resume`: an interrupted plan that
    /// was confirmed before (its free albums were checked then).
    /// Why `plan` may not run on the free albums left (nil: it may): an undo and a continuation
    /// always run, without waiting for the App Store (Fable 9.12.2026 F5); every plan waits for the
    /// keychain's count (after a new install it comes from there, read off the main thread). A new plan
    /// also waits until the purchase is read (`Purchases.ready()`, KAUF-02, N-01), then counts per album
    /// (KAUF-03: adding to an album already counted costs nothing). With the purchase still not read it
    /// says so, never that the free albums are used up.
    private func freeAlbumsRefusal(_ plan: ChangePlan, resume: Bool) async -> String? {
        await Purchases.shared.keychainRead()
        guard plan.reverts == nil, !resume else { return nil }
        await Purchases.shared.ready()
        switch Purchases.shared.decide(plan.freeAlbums(applied: false)) {
        case .runs:
            return nil
        case .unlock:
            return String(localized: """
                Die Gratis-Alben reichen für diese Änderungen nicht. Schalte Albumist frei, um weiterzumachen.
                """)
        case .waitForPurchase:
            return AppMessage.purchaseNotRead.text
        }
    }

    private func run(_ plan: ChangePlan, resume: Bool = false) async {
        guard let store else { return }
        // One plan at a time, also when one was cut off: that one is settled first (plugin
        // review K2). Its continuation and its undo are the ways out and always run. And a trip split or merged
        // while its plan waited for the tap: the plan would make the one before (Z642).
        let isCutOff = PlanGate.refusal(for: plan, interrupted: interruptedPlan) != nil
        if isCutOff || !resume && plan.fills(outdatedTrips) {
            execution = ExecutionState(planID: plan.id, reverts: plan.reverts, failure: isCutOff ? interruptedPlanFirst : tripIsOutdated.text)
            return
        }
        // The free albums are checked here too, not only on the review screen.
        if let refusal = await freeAlbumsRefusal(plan, resume: resume) {
            execution = ExecutionState(planID: plan.id, reverts: plan.reverts, failure: refusal)
            return
        }
        // Every plan runs only once the results of finished plans are stored (after a full disk
        // they may still wait), so album records are written in run order: for an undo, the
        // albums of the plan it takes back are Albumist's records (review of 6c6ef79); for any
        // other plan, results stored late would rebuild a shared album's record without this
        // plan's photos, and undoing both would leave the album behind (review of 6b34b20).
        if !(await storeWaitingResults()) { return }
        var confirmed = plan
        if confirmed.status == .draft { confirmed.status = .confirmed }
        if confirmed.confirmedAt == nil { confirmed.confirmedAt = Date() }
        let planID = confirmed.id
        executionProgress.start(planID: planID, totalSteps: plan.steps.count)
        execution = ExecutionState(isRunning: true, planID: planID, reverts: plan.reverts)
        // No auto-lock in the middle of a plan, and a little time to finish a step if the
        // user switches away (see `ExecutionGuard`).
        let keepAwake = ExecutionGuard()
        let executor = ChangeExecutor(library: library, store: changeJournal(store))
        // For the App Store rating question: how this run ended (`ReviewPrompt`).
        var ended: ChangePlan?
        var resultsStored = false
        do {
            // Remembered before anything runs: if the app is closed after the plan finished
            // but before its results were stored, the next launch stores them.
            try await setPendingFinalization(adding: planID)
            let result = try await executor.execute(confirmed) { event in
                if case .stepFinished(let index, let state) = event {
                    let succeeded: Bool = if case .succeeded = state { true } else { false }
                    Task { @MainActor in
                        AppModel.shared.executionProgress.stepFinished(index, succeeded: succeeded, planID: planID)
                    }
                }
            }
            ended = result
            let finished = result.status == .completed || result.status == .completedWithErrors
            // The free albums first: the result (an undo's "Rückgängig gemacht") shows only once
            // the count is written, not after the slow part of `finalize` (Photos may take
            // seconds to answer). `finalize` does it again, which changes nothing; a store that
            // cannot be read now leaves it to `finalize`.
            if finished { try? await settleFreeAlbums(result) }
            execution.finished = result
            if finished {
                resultsStored = await finalize(result)
            }
        } catch {
            execution.failure = failureText(error)
            // "Rest anlegen" waited for an album that may still land: goes on by itself then.
            if resume { retryAfterLateCreateWait(error, plan: planID) { await self.resumeInterruptedPlan() } }
        }
        ReviewPrompt.shared.planEnded(ended, resultsStored: resultsStored)
        // A plan that stopped half way in this session (its journal could not be written, a
        // full disk) is offered at once, and nothing new runs next to it (review of 6c6ef79, K2).
        await reloadInterruptedPlan()
        keepAwake.end()
        execution.isRunning = false
        runsEnded += 1
        // A run that ended early by itself keeps its wait here too (like `releaseExecution`):
        // only a try that came due during the plan starts now (second review of the PhotoKit
        // limits, 5).
        if !analysis.needsResume || retry.startsOnRelease(now: .now) { startAnalysis() }
    }

    /// What the user reads when a plan could not run: a plan stopped by a change in Photos
    /// (an album changed since the preview, access reduced) says which, in the words of the
    /// review screen, instead of "AlbumistCore.ChangeExecutor.ExecutionError error 1".
    private func failureText(_ error: any Error) -> String {
        // Photos did not answer a change in time: said as such (`PhotosNotResponding`'s text);
        // the plan stays open in the overview, neither done nor undone.
        if let stopped = error as? ChangeExecutor.ExecutionError, case .blocked(let conflicts) = stopped, !conflicts.isEmpty {
            return conflicts.prefix(3).map { ConflictText.text($0, inventory: inventory) }.joined(separator: "\n")
        }
        return error.localizedDescription
    }

    /// Why nothing new runs while a plan that was cut off is open (plugin review K2).
    /// Names what was cut off: creating albums, or taking them back (review of the design
    /// branch: an interrupted undo was called "Anlegen" too).
    private var interruptedPlanFirst: String {
        interruptedPlan?.reverts != nil
            ? String(localized: """
                Ein früheres Rückgängigmachen wurde unterbrochen. \
                Entscheide auf der Seite „Reisen“, wie es weitergeht; danach geht es hier weiter.
                """)
            : String(localized: """
                Ein früheres Anlegen wurde unterbrochen. \
                Entscheide auf der Seite „Reisen“, wie es weitergeht; danach geht es hier weiter.
                """)
    }

    /// The plan offered to continue, take back or keep, read again from the store after every
    /// run and every way out (review of 6c6ef79): also a plan that failed half way in this
    /// session, and the next one once one is settled.
    private func reloadInterruptedPlan() async {
        guard let store else { return }
        do {
            interruptedPlan = try await store.openInterruptedPlan()
        } catch {
            // Not readable now: the offer stays as it is, and so does the wait for it.
        }
    }

    /// Stores the results of plans that finished but whose results still wait (after a full
    /// disk). Before an undo is planned or run: without them, the albums of the plan it takes
    /// back would count as the user's (review of 6c6ef79). False if that did not work.
    private func storeWaitingResults() async -> Bool {
        guard let store else { return false }
        do {
            for waiting in try await store.plansAwaitingFinalization() {
                guard await finalize(waiting) else { return false }
            }
            return true
        } catch {
            message = .failure(error.localizedDescription)
            return false
        }
    }

    /// Everything that follows a finished plan, stored in one transaction: Albumist's albums,
    /// applied suggestions leaving the open list, and the plan marked as finalized. The free
    /// albums are counted once per plan, from what really changed. Returns whether the
    /// results were stored.
    @discardableResult
    /// Internal, not private: AlbumistTests `AppModelFinalizeUsageTests` calls it.
    func finalize(_ result: ChangePlan) async -> Bool {
        guard let store else { return false }
        var undone: AlbumistID?
        var stored = false
        do {
            // Counted, or given back after a completed undo, before the store write and before
            // Photos is asked: counting twice or giving back twice is impossible (per plan id,
            // written as one value), and a crash in between is completed at the next launch.
            try await settleFreeAlbums(result)
            let after = try await library.currentInventory()
            try await store.saveInventory(after)
            inventory = after
            let states = ManagedAlbumTracker().record(result, into: try await store.managedAlbums(), inventory: after)
            var newDecisions = decisions
            if result.reverts == nil {
                // Applied proposals leave the open list; other accepted ones stay accepted, also
                // those of this plan whose steps never ran (review of 6c6ef79).
                for id in result.appliedSources where newDecisions[id]?.isAccepted == true {
                    newDecisions[id] = nil
                    previewPicks.unmark(id)
                }
            } else if let original = result.reverts, result.status == .completed, let executed = try await store.plan(original) {
                // A completed undo (its free albums came back above, audit 2, 6.3).
                // A removal that is taken back lets its suggestions come back as well.
                let sources = executed.removalSources
                if !sources.isEmpty { try await store.takeBackNotNow(sources) }
                undone = original
            }
            // "So lassen" for an album this undo deleted leaves nothing to keep: the suggestion is
            // open again (UI run 43823834271). Only by the undo's own verified deletions, never
            // by an album list that may lack albums (limited access, iCloud sync).
            for id in ProposalDecision.keepsOfAlbumsDeleted(by: result, in: newDecisions) {
                newDecisions[id] = nil
                previewPicks.unmark(id)
            }
            var done = result
            done.finalizedAt = Date()
            let pending = (try await store.value([AlbumistID].self, forKey: Key.pendingFinalization) ?? []).filter { $0 != result.id }
            try await store.finalize(done, managedAlbums: states, values: [
                Key.decisions: storedDecisions(newDecisions),
                Key.pendingFinalization: pending,
            ])
            stored = true
            decisions = newDecisions
            managedAlbums = states
            if let undone { undonePlans.insert(undone) }
            saveSafetyBackup()
            rememberAlbums()
            SpotlightIndex.scheduleUpdate(self)
            // Suggestions see the new albums at once (e.g. "Album vollständig").
            if let rematched = try await pipeline?.rematch() { snapshot = rematched }
        } catch {
            message = .failure(error.localizedDescription)
        }
        return stored
    }

    /// The free albums of a finished plan: counted from what it really changed, or, after a
    /// completed undo, given back for the plan it took back (audit 2, 6.3). Part of the
    /// recoverable finalization: idempotent per plan id (`FreeAlbumLedger`), so running it
    /// again after a crash, at launch or from `finalize` changes nothing.
    /// "Rückgängig machen" on one album (`undoAlbum`) takes back no plan: the album it let go of gives its place back
    /// itself (BEFUNDE Z641), before its record goes with the results. Taken back in turn, the album counts again.
    private func settleFreeAlbums(_ result: ChangePlan) async throws {
        if result.reverts == nil {
            freeAlbums.recordUsage(plan: result.id, use: result.freeAlbums(applied: true))
        } else if let original = result.reverts, result.status == .completed, let executed = try await store?.plan(original) {
            freeAlbums.returnUsage(plan: executed.id, albums: executed.freeAlbumUse(applied: true))
        }
        if let original = result.reverts { freeAlbums.takeAgain(result, undoing: original) }
        if let states = try await store?.managedAlbums() {
            freeAlbums.letGo(of: ManagedAlbumTracker().ended(by: result, in: states, inventory: inventory), by: result.id)
        }
    }

    /// The purchase state the end of a plan counts its free albums in: `Purchases.shared`;
    /// AlbumistTests give one on defaults of their own (`AppModelFinalizeUsageTests`).
    @ObservationIgnored var freeAlbums: Purchases = .shared

    private func setPendingFinalization(adding id: AlbumistID? = nil, removing gone: Set<AlbumistID> = []) async throws {
        guard let store else { return }
        var pending = try await store.value([AlbumistID].self, forKey: Key.pendingFinalization) ?? []
        if let id, !pending.contains(id) { pending.append(id) }
        pending.removeAll { gone.contains($0) }
        try await store.setValue(pending, forKey: Key.pendingFinalization)
    }

    /// At launch: plans that finished but whose results were not stored yet are finalized now;
    /// plans that never started or were dropped leave the list. An interrupted plan stays
    /// (it is offered to continue or take back).
    private func finishPendingFinalizations() async {
        guard let store, let pending = try? await store.value([AlbumistID].self, forKey: Key.pendingFinalization), !pending.isEmpty else { return }
        var drop = Set<AlbumistID>()
        for id in pending {
            guard let plan = try? await store.plan(id) else { drop.insert(id); continue }
            switch plan.status {
            case .completed, .completedWithErrors:
                if plan.finalizedAt == nil { await finalize(plan) } else { drop.insert(id) }
            case .running, .confirmed:
                continue
            case .draft, .cancelled:
                drop.insert(id)
            }
        }
        if !drop.isEmpty { try? await setPendingFinalization(removing: drop) }
    }

    /// Merge plan for overlapping albums: the largest album receives the missing media of
    /// the others. The other albums stay unless the user removes them later (prompt §3).
    /// The target keeps its name exactly as it is.
    func mergePlan(_ suggestion: AlbumOverlapAnalyzer.MergeSuggestion) async -> ChangePlan? {
        guard let store else { return nil }
        guard let current = await reconcileManagedAlbums() else { return nil }
        do {
            let albums = suggestion.albumIDs.compactMap { current[$0] }
            guard let target = albums.max(by: { $0.assetIDs.count < $1.assetIDs.count }) else { return nil }
            let proposal = AlbumProposal(id: AlbumistID(), kind: .rule, title: target.title, assetIDs: [], reliability: .certain)
            let decision = ProposalDecision.merge(target: target.id, sources: albums.map(\.id), title: nil, folderPath: nil)
            let overrides = OverrideSet(try await store.overrides())
            return planner.makePlan(from: [ConfirmedProposal(proposal: proposal, decision: decision)], inventory: current, overrides: overrides)
        } catch {
            message = .failure(error.localizedDescription)
            return nil
        }
    }

    /// Plan for photos the user put into an album by hand: an existing album is extended,
    /// otherwise a new album is created (in the Albumist folder). Goes through the normal review.
    func manualPlan(assets: [AssetID], target: CollectionID?, newTitle: String?) async -> ChangePlan? {
        guard let store, !assets.isEmpty else { return nil }
        // "Nicht mehr ignorieren" just before (`IgnoredPhotosNote`): no plan takes a photo that is still stored as ignored.
        await ignoreWrites?.value
        guard let current = await reconcileManagedAlbums() else { return nil }
        do {
            let title = newTitle ?? target.flatMap { current[$0]?.title } ?? ""
            guard !title.trimmingCharacters(in: .whitespaces).isEmpty, target != nil || UserTitle.stored(title) != nil else { return nil }
            let proposal = AlbumProposal(id: AlbumistID(), kind: .rule, title: title, assetIDs: Set(assets), reliability: .certain)
            let decision: ProposalDecision = target.map { .extendExisting($0) } ?? .createNew(title: title, folderPath: nil)
            let overrides = OverrideSet(try await store.overrides())
            return planner.makePlan(from: [ConfirmedProposal(proposal: proposal, decision: decision)], inventory: current, overrides: overrides)
        } catch {
            message = .failure(error.localizedDescription)
            return nil
        }
    }

    // MARK: Albums created by Albumist

    /// Detects changes the user made in the Photos app (renamed, deleted, photos removed)
    /// and turns them into overrides, so Albumist never undoes a manual decision. Returns the
    /// album list it compared with: planning uses exactly that snapshot, so nothing the user
    /// changed between two reads slips through (audit 2, 1.5). Nil if the albums could not be
    /// read or what was found could not be stored; planning then waits.
    @discardableResult
    private func reconcileManagedAlbums(quiet: Bool = false) async -> CollectionInventory? {
        guard let store else { return nil }
        do {
            // While a plan runs, its own changes are not compared.
            guard !execution.isRunning else {
                managedAlbums = try await store.managedAlbums()
                return try await library.currentInventory()
            }
            // Only with full access. Albums of plans that are unfinished or whose results are
            // not stored yet are left alone (W2: the same answer before and after those results
            // are stored, so the order at launch does not matter), and an album only the list
            // lacks is looked up on its own first (W3). The list that comes back is the one
            // everything works with. See `ManagedAlbumCheck`.
            let checked = try await ManagedAlbumCheck(store: store, library: library).run(access: await library.access())
            if checked.foundChanges {
                saveSafetyBackup()
                rememberAlbums()
            }
            managedAlbums = checked.managedAlbums
            if checked.tookWordsBack { suggestAgainWithWhatIsBack(now: quiet) }
            // An album that was missing when Albumist was installed again is there now (A173).
            _ = await bringBackAlbums(visible: checked.inventory)
            return checked.inventory
        } catch {
            // Fails closed (audit 2, 1.5): without knowing what the user changed in Photos,
            // nothing is planned, so a photo they took out is never put back by mistake.
            if !quiet { message = .failure(String(localized: "Albumist konnte deine Alben gerade nicht lesen. Versuche es gleich noch einmal.")) }
            return nil
        }
    }

    /// After a removal the suggestions behind the album are not offered again.
    func forgetProposals(_ sources: Set<AlbumistID>, of album: ManagedAlbumState) async {
        guard !sources.isEmpty else { return }
        try? await store?.forget(sources, of: album)
        saveSafetyBackup()
        await refreshDerived()
    }

    /// Finishes an interrupted plan. Steps that already ran are skipped; a step that was
    /// running is checked against the library first, so nothing is created twice. Photos the
    /// user has taken out of an album since then are not added anymore. An album the plan
    /// created itself is filled when none of the interrupted step's photos reached it (the
    /// request never got to Photos); the user's own albums get nothing without a preview
    /// (`ChangeExecutor`, docs/DECISIONS.md).
    func resumeInterruptedPlan() async {
        guard await changesHaveFullAccess() else { return }
        guard let pipeline, let interrupted = interruptedPlan, claimExecution() else { return }
        defer { releaseExecution() }
        guard await reconcileManagedAlbums() != nil else { return }
        let rest: ChangePlan
        do {
            rest = interrupted.respecting(try await pipeline.overrides(for: interrupted))
        } catch {
            // Not without what the user decided since: photos they took out would come into the album.
            message = .failure(error.localizedDescription)
            return
        }
        execution = ExecutionState()
        await run(rest, resume: true)
        // The card goes away once the plan is done; what is left (photos for the user's own
        // albums that wait for a preview, a step Photos refused) is said, not left to be found
        // in the history.
        if let finished = execution.finished, finished.id == interrupted.id, finished.status == .completedWithErrors {
            // Keeps a reason said before, e.g. that the results could not be stored (finalize
            // put it into `message`), as the undo of an interrupted plan does (second review of
            // resume-fill, D2).
            let reasons = [execution.failure, message?.text].compactMap { $0 }
            message = .failure(([String(localized: "Der Rest ist angelegt, aber nicht alles hat geklappt. Der Vorgang steht unter Alben › Verlauf und Rückgängig. Dort siehst du, was fehlt, und kannst es mit „Fehlendes erneut versuchen“ nachholen.")]
                                + reasons.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }).joined(separator: "\n\n"))
        }
        // Read again, not cleared: a plan that stopped once more stays offered, and so does
        // another one that is still open (review of 6c6ef79).
        await reloadInterruptedPlan()
    }

    /// "Rest anlegen" or "Rückgängig" on an interrupted plan waited for an album that may still
    /// land (`ChangeExecutor.ExecutionError.earlierCreateMayLand`): the same way out runs again
    /// by itself once the wait is over, while the app is open and the plan still waits (round-3
    /// review of the PhotoKit limits, L1). The message says from when.
    private func retryAfterLateCreateWait(_ error: any Error, plan: AlbumistID, _ action: @escaping @MainActor () async -> Void) {
        guard let stopped = error as? ChangeExecutor.ExecutionError, case .earlierCreateMayLand(let until) = stopped else { return }
        lateCreateRetry?.cancel()
        lateCreateRetry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, until.timeIntervalSinceNow) + 1))
            guard !Task.isCancelled, self.interruptedPlan?.id == plan else { return }
            await action()
        }
    }

    @ObservationIgnored private var lateCreateRetry: Task<Void, Never>?

    /// Takes back what an interrupted plan already did, and drops the rest. Steps the
    /// interruption left open are first checked against the library (an album created or
    /// photos added right before the app was closed are taken back too).
    ///
    /// What the plan did is first kept and recorded like "So lassen" (history, receipt, free
    /// albums) and then taken back by an ordinary undo of it. Only a completed undo cancels the
    /// plan; when the undo does not get everything back ("Nicht erlauben" in the iOS question),
    /// the plan stays in the history and the rest can be taken back there (plugin review K1).
    /// Before, it was cancelled first and its albums stayed in Photos without a trace. The
    /// order, and what each ending leaves, is `InterruptedPlanUndo.carryOut`.
    func undoInterruptedPlan() async {
        // An interrupted undo cannot itself be taken back: Photos cannot bring deleted albums
        // back, and undo plans put no photos back. What it already did is kept and recorded
        // instead (as with "So lassen"), so the receipt offers "Rest rückgängig machen".
        // Before, it was cancelled unrecorded, and the next check took the albums it had
        // deleted for albums the user deleted, so their suggestions never came back.
        if interruptedPlan?.reverts != nil {
            await keepInterruptedPlanAsIs()
            return
        }
        guard await changesHaveFullAccess() else { return }
        guard let store, let interrupted = interruptedPlan, claimExecution() else { return }
        defer { releaseExecution() }
        // Without write access nothing could be taken back: nothing changes, the card stays.
        guard await library.canWrite() else {
            execution = ExecutionState(planID: interrupted.id, reverts: nil, failure: ConflictText.text(.writeAccessMissing, inventory: inventory))
            return
        }
        execution = ExecutionState()
        // The selection before: a completed undo gives it back to the suggestions the plan
        // carried out (they leave it with the plan's results).
        let (selection, previews) = (decisions, previewPicks)
        do {
            let settled = try await ChangeExecutor(library: library, store: store).reconcileInterrupted(interrupted)
            // An album the list lacks for a moment is not gone (Z830).
            let current = try await ManagedAlbumTracker.completed(library.currentInventory(), with: settled.touchedCollections.sorted(), in: library)
            let way = InterruptedPlanUndo(settled: settled, current: current)
            // If the app ends before the plan's results are stored, the next launch stores them.
            try await setPendingFinalization(adding: interrupted.id)
            let outcome = try await way.carryOut(journal: store, finalize: { await self.finalize($0) }, run: { await self.run($0) })
            switch outcome {
            case .nothingToTakeBack:
                try? await setPendingFinalization(removing: [interrupted.id])
            case .leftUnclear:
                // Something the plan may have done stays in Photos (review P2-01), or the undo kept
                // an album that holds the user's own photos now, and the folders around it (Z204):
                // the plan stays in the history, and the user is told what stays and where.
                let reasons = [execution.failure, message?.text].compactMap { $0 }
                let kept = await keptOnPurpose(by: way.undo?.id)
                if let said = Self.remainderMessage(way.remainder, kept: kept, inHistory: true) {
                    message = AppMessage(title: said.title, text: ([said.text] + reasons.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } })
                        .joined(separator: "\n\n"))
                }
            case .undone:
                for id in way.selectionToRestore(after: outcome) {
                    decisions[id] = previewPicks.restore(id, shownBefore: selection[id], from: previews)
                }
                persistDecisions()
            case .partlyUndone:
                // The receipt offers "Rest rückgängig machen".
                message = .failure([String(localized: "Nicht alles ließ sich rückgängig machen. Der unterbrochene Vorgang steht jetzt unter Alben › Verlauf und Rückgängig. Dort kannst du den Rest rückgängig machen."),
                                    execution.failure].compactMap { $0 }.joined(separator: "\n\n"))
            case .notStarted:
                // Nothing was taken back: the receipt offers "Rückgängig machen" (review of 6c6ef79).
                // Keeps the reason storing earlier results failed (e.g. a full disk), which
                // finalize put into `message` (review of 6b34b20).
                let reasons = [execution.failure, message?.text].compactMap { $0 }
                message = .failure(([String(localized: "Albumist konnte den unterbrochenen Vorgang gerade nicht rückgängig machen. Er steht jetzt unter Alben › Verlauf und Rückgängig. Dort kannst du ihn rückgängig machen.")]
                                    + reasons.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }).joined(separator: "\n\n"))
            case .undoInterrupted, .resultsNotStored:
                // Offered on the overview again: the undo that was cut off, or the one that
                // runs once the plan's results are stored. Run and finalization said why.
                break
            }
        } catch {
            message = .failure(error.localizedDescription)
            // Waited for an album that may still land: the undo goes on by itself then.
            retryAfterLateCreateWait(error, plan: interrupted.id) { await self.undoInterruptedPlan() }
        }
        // What is still open, from the store: nothing, or the undo itself.
        await reloadInterruptedPlan()
        await refreshDerived()
    }

    /// What the finished undo `id` kept on purpose (Z204), as the journal has it, named with the
    /// album list now (`InterruptedPlanUndo.keptOnPurpose`).
    private func keptOnPurpose(by id: AlbumistID?) async -> [InterruptedPlanUndo.Kept] {
        guard let id, let ended = try? await store?.plan(id) else { return [] }
        return InterruptedPlanUndo.keptOnPurpose(by: ended, current: inventory)
    }

    // MARK: Guided repair (I16)

    /// "So lassen" for an interrupted plan: what already happened stays and is recorded like
    /// a finished plan (Albumist's albums, history, undo later); the rest is dropped. An album
    /// without a photo yet is removed. If nothing happened yet, the plan simply goes away.
    /// With full access only, as every other way out of it: what happened is read from the albums, and photos not shared would look taken
    /// out by the user, so a later undo left the album (BEFUNDE Z644).
    func keepInterruptedPlanAsIs() async {
        guard await changesHaveFullAccess() else { return }
        guard let store, let interrupted = interruptedPlan, claimExecution() else { return }
        defer { releaseExecution() }
        do {
            // Steps the interruption left open are checked against the library first. An album
            // that may still land is not waited for: "So lassen" makes nothing, and its id stays
            // recorded, so the album records and undo take it as Albumist's (round-3 review, L1).
            let executor = ChangeExecutor(library: library, store: store)
            let settled = try await executor.reconcileInterrupted(interrupted, keeping: true)
            // Also an album Photos made before its check failed is recorded (plugin review K1).
            var kept = settled.keptAsIs(current: try await library.currentInventory())
            // An album it made and never filled goes again, which iOS asks about (E30-92 T2-F6, BEFUNDE Z643). Not with only
            // "Ausgewählte Fotos": the user's own photos in it would not show.
            if kept.reverts == nil, await library.access() == .full || UITestSupport.isRunning {
                kept = await executor.removingLeftEmpty(of: kept)
            }
            try await store.save(kept)
            if kept.status == .cancelled {
                try? await setPendingFinalization(removing: [interrupted.id])
            } else {
                await finalize(kept)
            }
            // Read again, not cleared: another plan still open is offered next (review of 6c6ef79).
            await reloadInterruptedPlan()
            await refreshDerived()
        } catch {
            message = .failure(error.localizedDescription)
        }
    }

    /// "Erneut versuchen" for a plan that did not finish everything: a plan with only the
    /// steps that did not happen, for the normal review. Nil when nothing is left to do.
    func retryPlan(for original: ChangePlan) async -> ChangePlan? {
        let said = message
        guard let pipeline, let store, claimExecution() else {
            if message == said { message = .busy }
            return nil
        }
        defer { releaseExecution() }
        // The results that still wait first: what is Albumist's in an album is read from its records (Z825).
        guard await storeWaitingResults(), let current = await reconcileManagedAlbums() else { return nil }
        let executed: ChangePlan
        do {
            executed = RetryPlanner.standing(for: original, plans: try await store.finishedPlans(), undone: try await store.undoneTargets())
        } catch {
            message = .failure(error.localizedDescription)
            return nil
        }
        let owned = Dictionary(managedAlbums.map { ($0.albumID, $0.addedByAlbumist) }) { $0.union($1) }
        // A new album the plan asked for whose request got no answer may still land: nothing
        // is retried before then, so it is never made twice (`RetryPlanner.waitsForLateCreate`).
        var answered = Set<CollectionID>()
        for id in Set(executed.record?.maybeCreated.values.map { $0 } ?? []) {
            if await library.createAnswered(id) { answered.insert(id) }
        }
        if let until = RetryPlanner().waitsForLateCreate(executed, current: current, answered: answered) {
            let time = until.formatted(date: .omitted, time: .shortened)
            message = AppMessage(title: String(localized: "Gerade nicht möglich"),
                                 text: String(localized: "Ein Album, das Albumist vorhin anlegen wollte, ist in Fotos noch nicht angekommen und kann noch kommen. Damit es nicht doppelt entsteht, versuche es ab \(time) noch einmal."))
            return nil
        }
        do {
            guard let retry = RetryPlanner().retryPlan(for: executed, current: current, answered: answered, owned: owned) else { return nil }
            // Photos the user took out of an album since then are not added again.
            return RetryPlanner.offered(retry, of: executed, respecting: try await pipeline.overrides(for: retry))
        } catch {
            message = .failure(error.localizedDescription)
            return nil
        }
    }

    /// A text for support: app, device, photo access and the state of every recent plan, with
    /// counts and reason codes only. No album names, places or photos (I16).
    func diagnosticReport(device: String, system: String) async -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["Albumist diagnostic report", "created \(iso.string(from: Date()))", ""]
        lines.append("app \(AppInfo.version), \(system), \(device), language \(Locale.current.language.languageCode?.identifier ?? "?")")
        lines.append("photo access \(access.rawValue), onboarding done \(onboardingDone), place names online \(settings.privacy.allowOnlineGeocoding)")
        // The two switches for place albums (E30-23): trips lie in their country's folder either way.
        let placeAlbums = settings.places
        let levels = placeAlbums.albumLevels.map { String(describing: $0) }.joined(separator: " ")
        lines.append("place albums towns \(placeAlbums.includesCities), countries \(placeAlbums.includesCountries), levels \(levels)")
        // Where the question after the first analysis stands (A154), no places, no names.
        lines.append(HomeQuestionStore.shared.diagnosticLine)
        if Self.findsRegularPlaces { lines.append((recurringPlaceReport?.regular ?? []).diagnosticLine(answers: recurringPlaces)) }
        lines.append(reminderReport)
        lines.append(TripVoiceStore.shared.use.report)
        lines.append("photos \(progress.total), fully sorted \(progress.fully), partly \(progress.partially), unsorted \(progress.unorganized), pending \(progress.pending), ignored \(progress.ignored), excluded \(progress.excluded)")
        // Where the sorted count comes from, per main area (device test 15.11.: 811 sorted before
        // "Analyse neu aufbauen", 141 after it).
        var areaLines: [String] = []
        for area in OrganizationArea.allCases where settings.primaryAreas.contains(area) {
            var counts: [AreaStatus: Int] = [:]
            for state in states.values { if let status = state.areas[area] { counts[status, default: 0] += 1 } }
            let parts = AreaStatus.allCases.compactMap { status in counts[status].map { "\(status.rawValue) \($0)" } }
            areaLines.append("\(area.rawValue): " + parts.joined(separator: ", "))
        }
        lines.append("main areas " + areaLines.joined(separator: "; ") + "; outside main areas \(progress.outsideMainAreas)")
        lines.append(statusReasons.line)
        lines.append(ForwardedMedia.diagnosticLine(facts: facts, proposals: proposals) { inventory[$0]?.title })
        // The learned album rule beside the one before it (E30-149): only numbers.
        if let rule = try? await pipeline?.albumRuleReport(of: facts) { lines += rule.lines }
        if let report = analysis.lastReport {
            let last = analysis.lastRun.map { iso.string(from: $0) } ?? "?"
            lines.append("analysis last \(last), complete \(report.isComplete), paused \(report.pausedBecause?.rawValue ?? "no"), stages \(report.completedStages.count), content \(report.contentAnalyzed), labels only \(report.labelsAdded), text \(report.textRecognized), text waiting \(report.textWaitingForOriginal), text seconds \(Int(report.textSeconds)), places pending online \(report.placesPendingOnline) (asked in vain \(report.placesAskedInVain)), places throttled \(report.placesThrottled), analyzer failing \(report.analyzerUnavailable), utility check failed \(report.utilityCheckFailed)")
        } else {
            lines.append("analysis not run in this session")
        }
        // Which way the photos given up could not be read (Z490).
        let reasons = analysisCounts.givenUp.map(\.onlyInCloud)
        let givenUpText = "given up \(reasons.count), only in iCloud \(reasons.count { $0 == true }), file \(reasons.count { $0 == false })"
        let scopeText: String
        switch analysisScope {
        case .all: scopeText = "all"
        case .year(let year): scopeText = "year \(year)"
        case .album: scopeText = "album"
        }
        lines.append("analysis scope \(scopeText), photos \(analysisCounts.photos), analysed \(analysisCounts.analyzed), unreadable \(analysisCounts.unreadable) (\(givenUpText)), utility unknown \(analysisCounts.utilityUnknown), running \(analysis.isRunning), waiting \(analysis.waiting?.rawValue ?? "no"), needs resume \(analysis.needsResume), background task \(ContinuedAnalysis.isActive)")
        lines += journeyLines // A195: how the photos of „Deine Zeitreise“ were found and how evenly it was drawn, only numbers
        // How long the card waited for the end of the last run to refresh the overview (Z181).
        let settled = lastEndSettled.map { "\(Int(($0 / .milliseconds(1)).rounded())) ms" } ?? "none"
        lines.append("analysis end refreshing \(analysisSettling), last end refreshed in \(settled)")
        lines.append("image loads \(ImageLoadStats.summary)")
        // The line says how the keychain copies read, so it waits a while for their answer (BEFUNDE Z210).
        await Purchases.shared.copiesRead(within: .seconds(5))
        lines.append(Purchases.shared.diagnosticLine)
        lines += CoverStats.reportLines() // Design W1 H2: how many photo-card covers were sharp, without photo ids
        lines += BrightCopies.shared.reportLines() // A194: photos in their own light, counts only
        lines.append("decisions copy \(lastSafetyBackup.map { iso.string(from: $0) } ?? "none"), albums waiting for access \(libraryRestoreWaits), "
                     + "restore not done \(restoreFailed.map { "\($0)" } ?? "no")")
        if let store {
            let overrides = (try? await store.overrides().count) ?? -1
            let rules = (try? await store.currentRules().count) ?? -1
            lines.append("managed albums \(managedAlbums.count), overrides \(overrides), rules \(rules)")
            // Values of the user's set aside unreadable (`StartValues`): how many, never what.
            let setAside = (try? await store.setAsideValueKeys().count) ?? -1
            if setAside != 0 { lines.append("values set aside unreadable \(setAside)") }
            lines.append("")
            if let interrupted = interruptedPlan { lines.append("interrupted: " + PlanDiagnostics.describe(interrupted)) }
            let plans = (try? await store.planHistory(limit: 20)) ?? []
            lines.append("recent plans \(plans.count)")
            lines += plans.map(PlanDiagnostics.describe)
        }
        if let failure = execution.failure { lines.append("last execution failure: \(PlanDiagnostics.reasonCode(failure))") }
        if let deletion = DeletionLog.last { lines.append("last deletion \(deletion)") }
        // Database files of the other name that stay (never deleted silently): e.g. an older
        // build ran again after the rename and wrote its own database, which keeps its data.
        if let folder = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent(AppInfo.supportFolderName, isDirectory: true) {
            let beside = DatabaseFile.filesLeftBeside(existing: DatabaseFile.existing(in: folder))
            if !beside.isEmpty {
                let sizes = beside.map { file in
                    let bytes = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(file).path)[.size] as? Int) ?? 0
                    return "\(file) \(bytes / 1_000) kB"
                }
                lines.append("database files kept beside \(DatabaseFile.name): " + sizes.joined(separator: ", "))
            }
        }
        // The self-check (A157): only kinds, numbers and made-up examples (`SelfCheckRecord.reportLines`).
        if let pipeline { lines += await pipeline.selfCheckRecord().reportLines }
        lines += BackgroundRunLog.summary
        lines += NightRunStore.reportLines()
        // How the towns came: in a run, beside the app, overnight, for "Dein Zuhause" (Z508).
        if let lookups = try? await pipeline?.townLookups() { lines.append(lookups.reportLine) }
        lines += BatteryLog.summary + EnergyMetricsSubscriber.summary
        lines += WorldMapDiagnostics.lines() + EarthDiagnostics.lines()
        // The passport (E30-109): how many, never which.
        lines.append("passport countries \(travelCount.countries.count), trips \(travelCount.trips.count), towns \(travelCount.towns.count), "
                     + "countries seen stamped \(PassportMomentStore.shared.seen)")
        // „Warst du hier?“ (E30-173): how many it asks about and why, and how many got a yes or a no.
        let asked = travelCount.openCountries.filter { !$0.isDeclined }
        func number(_ reason: TravelCount.OpenReason) -> Int { asked.count { $0.reason == reason } }
        lines.append("passport asks about \(asked.count) countries: few photos \(number(.few)), change of planes \(number(.planes)), only from the "
                     + "water \(number(.water)); yes \(settings.countedTransfers.count), no \(settings.declinedCountries.count)")
        lines.append(await albumMemoryLine())
        #if ALBUMIST_OWNER
        lines += OwnerMemoryWatch.shared.lines
        lines += await SunWidgetMaker.shared.lines()
        lines.append(VoyageSwitch.reportLine)
        #endif
        return lines.joined(separator: "\n")
    }

    func undo(_ executed: ChangePlan) async {
        guard await changesHaveFullAccess() else { return }
        // Asked to take it back: never an App Store rating question for this plan (`ReviewPrompt`).
        ReviewPrompt.shared.undoStarted(executed.id)
        // Taking back the same plan twice would find nothing to do (or remove what the user
        // added in the meantime), so a plan is undone once.
        // A partial undo (completedWithErrors) does not count as undone: running it again takes
        // back only what is still Albumist's (audit 2, 1.6).
        guard !undonePlans.contains(executed.id), executed.reverts == nil, let store, claimExecution() else { return }
        defer { releaseExecution() }
        // Results that still wait (after a full disk) are stored first: the undo goes by
        // Albumist's records, and an album without one is the user's (review of 6c6ef79). An
        // earlier undo stored that way may have taken the plan back already.
        guard await storeWaitingResults(), !undonePlans.contains(executed.id) else { return }
        // What the user changed by hand since counts first: a photo they took out and put back
        // is theirs now and stays.
        guard let current = await reconcileManagedAlbums() else { return }
        // The album records of this reconciliation, one snapshot for the whole plan.
        let albums = managedAlbums
        // Undos of this plan that did not get everything back (plugin review W1): an album one
        // of them brought back gets the photos still missing, never a second album.
        let earlier: [ChangePlan]
        // Photos other changes the user still has want in the same albums stay (review P2-09).
        let wishes: UndoPlanner.Wishes
        // Folders any change of Albumist made: one this undo leaves empty goes too (E30-23).
        let folders: Set<CollectionID>
        do {
            earlier = try await store.reverts(of: executed.id)
            wishes = try await store.wishes(undoing: executed)
            folders = try await store.collectionsMadeByAlbumist()
        } catch { message = .failure(error.localizedDescription); return }
        // The same planning as the question before it (`DeleteQuestion.undo`).
        let undoPlan = UndoPlanner().undoPlan(for: executed, albums: albums, current: current, foldersByAlbumist: folders,
                                              wishes: wishes, earlierUndos: earlier)
        // A plan that was cut off is settled first (plugin review K2).
        if PlanGate.refusal(for: undoPlan, interrupted: interruptedPlan) != nil {
            message = interruptedFirstMessage
            return
        }
        // Free albums and suggestions come back in `finalize`, with the undo itself.
        await run(undoPlan)
        // What the undo left because Albumist cannot prove it was its own (an album found by its
        // name after an interruption, photos in the user's own album) is said, not left to be
        // found in Photos (review P2-01), and so is what it kept for the user's photos (Z208).
        if let finished = execution.finished, finished.id == undoPlan.id, finished.status == .completed,
           let said = Self.undoEndMessage(executed: executed, finished: finished, inventory: inventory) {
            message = said
        }
    }

    /// A plan was cut off: it is settled before anything is taken back (plugin review K2).
    private var interruptedFirstMessage: AppMessage {
        AppMessage(title: interruptedPlan?.reverts != nil
                   ? String(localized: "Erst das unterbrochene Rückgängigmachen abschließen")
                   : String(localized: "Erst das unterbrochene Anlegen abschließen"),
                   text: interruptedPlanFirst)
    }

    /// How "Rückgängig machen" on one album ended (`undoAlbum`).
    enum AlbumUndoEnd {
        /// Nothing of Albumist's is left in the album. The suggestions behind it, from the record
        /// the removal went by: a change whose result had waited may have added one.
        case done(sources: Set<AlbumistID>)
        /// Nothing of Albumist's was in it any more, so nothing ran.
        case nothingToDo
        /// It does not count as taken back; `message` says why.
        case notDone
    }

    /// "Rückgängig machen" on one album of Albumist's (`AlbumUndo`), at the tap, without a question
    /// or a preview (E30-118). In the order of `undo`: full access, one plan at a time, the results
    /// that still wait, what the user changed in Photos since, and only then the removal is made.
    /// Made before the waiting results were stored, it took out a photo the user had put back
    /// themselves after an earlier undo, or left photos of Albumist's behind and called it done
    /// (second check of E30-118, S1). `willDelete`: the album goes, so iOS asks next.
    func undoAlbum(_ state: ManagedAlbumState, willDelete: () -> Void) async -> AlbumUndoEnd {
        guard await changesHaveFullAccess() else { return .notDone }
        guard !analysisResetting, claimExecution() else { return albumUndoRefused() }
        defer { releaseExecution() }
        guard await storeWaitingResults(), let current = await reconcileManagedAlbums() else { return albumUndoRefused() }
        // The record may have changed with both (photos the user took out, an undo stored late).
        guard let fresh = managedAlbums.first(where: { $0.albumID == state.albumID }) else { return .nothingToDo }
        let removal: ChangePlan
        do {
            let folders = try await store?.folders(around: fresh.albumID)
            removal = ManagedAlbumTracker().removalPlan(for: fresh, current: current, foldersByAlbumist: folders?.byAlbumist ?? [],
                                                        madeIn: folders?.madeIn)
        } catch {
            message = .failure(error.localizedDescription)
            return .notDone
        }
        guard !removal.steps.isEmpty else { return .nothingToDo }
        guard PlanGate.refusal(for: removal, interrupted: interruptedPlan) == nil else {
            message = interruptedFirstMessage
            return .notDone
        }
        if removal.deletesCollections { willDelete() }
        await run(removal)
        let ended = execution
        // The result belongs to this album, not to a preview opened later.
        if ended.planID == removal.id, !ended.isRunning { execution = ExecutionState() }
        return albumUndoEnd(ended, of: removal, album: fresh)
    }

    /// What the app says once "Rückgängig machen" for `executed` completed (`finished`): what stays
    /// because Albumist cannot prove it was its own (review P2-01), what the undo kept on purpose
    /// for the user's photos, each album and folder by name and why (Z208; before, only "Alles
    /// rückgängig machen" named it, Fable round 1 on Z204, B1), and the photos another change of
    /// the user's still wants (review P2-09). Nil when nothing stays.
    static func undoEndMessage(executed: ChangePlan, finished: ChangePlan, inventory: CollectionInventory) -> AppMessage? {
        let kept = InterruptedPlanUndo.keptOnPurpose(by: finished, current: inventory)
        let remainder = remainderMessage(UndoRemainder(plan: executed, current: inventory), kept: kept, inHistory: false)
        return joined(remainder, keptMessage(finished.notes, inventory: inventory))
    }

    /// Both messages of an undo in one, the remainder's title first. Nil when neither applies.
    static func joined(_ remainder: AppMessage?, _ kept: AppMessage?) -> AppMessage? {
        guard let remainder else { return kept }
        guard let kept else { return remainder }
        return AppMessage(title: remainder.title, text: remainder.text + "\n\n" + kept.text)
    }

    /// Photos the undo left because another change of the user's still wants them there
    /// (review P2-09), in words. Nil when it left none.
    static func keptMessage(_ notes: [PlanNote], inventory: CollectionInventory) -> AppMessage? {
        var lines: [String] = []
        for note in notes {
            guard case .keptForOtherPlans(let album, let count) = note, count > 0 else { continue }
            let title = inventory[album]?.title ?? String(localized: "Album ohne Namen")
            lines.append(count == 1
                         ? String(localized: "1 Foto bleibt im Album „\(title)“.")
                         : String(localized: "\(count) Fotos bleiben im Album „\(title)“."))
        }
        guard !lines.isEmpty else { return nil }
        lines.append(String(localized: "Ein anderer Vorschlag, den du angenommen hast, hat sie auch dort hingelegt. Nimmst du ihn zurück, gehen sie mit."))
        return AppMessage(title: String(localized: "Einige Fotos bleiben"), text: lines.joined(separator: "\n"))
    }

    // MARK: Announcing the iOS question (review 18.11., P3-07)
    //
    // iOS asks once more before Albumist deletes albums or folders ("delete 15 albums and 9
    // folders"). The screen with the button says so first (`DeleteQuestionNote`), but only when the
    // change deletes one. `DeleteQuestion` works it out at the tap, the way the change itself
    // plans: from the album list read from Photos (the app's list lacks albums an interrupted
    // plan made), an album of the plan the list lacks looked up on its own, and the results of
    // plans still waiting to be stored folded in. Within a few seconds; when Photos does not
    // answer by then, it says that iOS may ask.

    /// Whether taking back `executed` ("Rückgängig machen", "Rest rückgängig machen") deletes
    /// an album or folder.
    func undoDeletesCollections(_ executed: ChangePlan) async -> Bool {
        let albums = managedAlbums
        let waiting = (try? await store?.plansAwaitingFinalization()) ?? []
        let earlier = (try? await store?.reverts(of: executed.id)) ?? []
        let wishes = (try? await store?.wishes(undoing: executed)) ?? .init()
        let folders = (try? await store?.collectionsMadeByAlbumist()) ?? []
        return await DeleteQuestion(library: library).undo(executed, albums: albums, waiting: waiting, earlierUndos: earlier,
                                                           foldersByAlbumist: folders, wishes: wishes, cached: inventory)
    }

    /// Whether "Alles rückgängig machen" for the interrupted plan deletes an album or folder.
    func interruptedUndoDeletesCollections() async -> Bool {
        guard let interrupted = interruptedPlan, interrupted.reverts == nil else { return false }
        return await DeleteQuestion(library: library).interruptedUndo(interrupted, cached: inventory)
    }

    /// What an undo left in Photos because Albumist cannot prove it was its own doing
    /// (`UndoRemainder`, review P2-01), in words: which album or folder, how many photos where.
    /// Also what the undo kept on purpose (`kept`, Z204): an album that holds the user's own
    /// photos now and the folders around it, with the receipt's sentence why ("Alles rückgängig
    /// machen" promised to say what stays; Fable round 1 on Z204, B1). Nil when nothing stays.
    static func remainderMessage(_ remainder: UndoRemainder, kept: [InterruptedPlanUndo.Kept] = [], inHistory: Bool) -> AppMessage? {
        guard !remainder.isEmpty || !kept.isEmpty else { return nil }
        func name(_ path: [String], _ title: String) -> String { (path + [title]).joined(separator: " › ") }
        var lines = [String(localized: "Albumist hat rückgängig gemacht, was sicher von Albumist war.")]
        lines += remainder.collections.map(ReceiptText.stays)
        for p in remainder.photos {
            lines.append(String(localized: "\(p.assets.count) Fotos bleiben im Album „\(name(p.folderPath, p.title))“."))
        }
        let unsure = String(localized: "Albumist kann nicht sicher sagen, ob das von Albumist ist oder von dir, und lässt es deshalb, wie es ist. Sieh in Fotos nach, ob du es behalten möchtest.")
        if !remainder.isEmpty { lines.append(unsure) }
        lines += kept.map { ReceiptText.stays($0.collection) }
        lines += StepProblemText.texts(kept.map(\.reason))
        if inHistory { lines.append(String(localized: "Der Vorgang bleibt unter Alben › Verlauf und Rückgängig.")) }
        return AppMessage(title: String(localized: "Etwas bleibt in Fotos"), text: lines.joined(separator: "\n"))
    }

    /// The change receipt of an executed plan (I01) and, if it was taken back, of its undo.
    /// Several undos when the first one was only partial: newest first.
    func receipt(for plan: ChangePlan) async -> (plan: PlanReceipt, undos: [PlanReceipt]) {
        let undos = (try? await store?.reverts(of: plan.id)) ?? []
        return MainThreadWatch.shared.section("receipt") {
            (PlanReceipt(plan: plan, inventory: inventory, ranks: previewRanks),
             undos.map { PlanReceipt(plan: $0, inventory: inventory, ranks: previewRanks) })
        }
    }

    /// "Ältere anzeigen" in the history.
    func loadMoreHistory() async {
        historyLimit += 50
        await refreshDerived()
    }

    // MARK: Library and search

    /// The library tab appeared: its areas are made now if they are not up to date, and follow
    /// every later change while it is on screen.
    func showLibraryBuckets() {
        libraryBucketsShown = true
        if libraryBucketsMadeFor != libraryInputs { makeLibraryBuckets() }
    }

    /// The library tab is no longer on screen: no passes for it until it is back.
    func hideLibraryBuckets() {
        libraryBucketsShown = false
    }

    private func libraryInputsChanged() {
        libraryInputs += 1
        searchRevision &+= 1 // Design W3 H14: a search for "Unsortiert" reads these too (Q1)
        if libraryBucketsShown && !movingInLibrary { makeLibraryBuckets() }
    }

    /// One pass over all photos off the main thread. A pass that runs is not cancelled for a
    /// newer change: it finishes and is shown, the ignore taps since are laid over it, and one more
    /// pass follows if anything else changed meanwhile (second review of the app-speed branch, 6:
    /// cancelled and started anew at every change, the passes could starve during an analysis and
    /// "Fotos werden zusammengestellt …" stood for more than 10 s).
    private func makeLibraryBuckets() {
        guard libraryBucketsTask == nil else { return }
        let inputs = libraryInputs
        let facts = facts, states = states, resolver = resolver, scope = analysisScope
        libraryTapsDuringPass = []
        libraryTapInputs = 0
        libraryBucketsTask = Task { [weak self] in
            let made = await Task.detached(priority: .userInitiated) {
                // The ring's part of the library: "Sortiert" shows the ring's number (Fuchs 18.11.).
                LibraryBuckets.make(facts: facts, states: states, resolver: resolver, scope: scope)
            }.value
            guard let self else { return }
            self.libraryBucketsTask = nil
            if let made {
                MainThreadWatch.shared.section("library buckets") {
                    let taps = self.libraryTapsDuringPass
                    self.libraryBuckets = taps.isEmpty ? made : made.updating(taps, to: self.states, resolver: self.resolver)
                    // Up to date when nothing but those taps came since.
                    self.libraryBucketsMadeFor = inputs + self.libraryTapInputs == self.libraryInputs ? self.libraryInputs : inputs
                }
            }
            self.libraryTapsDuringPass = []
            self.libraryTapInputs = 0
            if self.libraryBucketsShown, self.libraryBucketsMadeFor != self.libraryInputs { self.makeLibraryBuckets() }
        }
    }

    /// After "Ignorieren" or "Nicht mehr ignorieren": only the tapped photos move in the grid,
    /// at once (`LibraryBuckets.updating`, which looks up where each photo is, so areas from a
    /// little older states stay right; a large selection is merged, not inserted photo by photo).
    /// `upToDate`: the areas were up to date before the tap; then they are after it too.
    private func moveInLibraryBuckets(_ assets: [AssetID], upToDate: Bool) {
        if libraryBucketsTask != nil {
            libraryTapsDuringPass += assets
            libraryTapInputs += 1
        }
        if let current = libraryBuckets {
            libraryBuckets = current.updating(assets, to: states, resolver: resolver)
        }
        if upToDate {
            libraryBucketsMadeFor = libraryInputs
        } else if libraryBucketsShown {
            makeLibraryBuckets()
        }
    }

    /// The photos the last "Ignorieren" newly ignored, for "Rückgängig" right after it
    /// (design review D4: ignoring could not be taken back). A new id per action, so the
    /// note shows again; it stays until the next tap elsewhere (`UndoNote`).
    struct IgnoreUndo: Identifiable, Equatable {
        let id: UUID
        let assets: [AssetID]

        init(id: UUID = UUID(), assets: [AssetID]) {
            self.id = id
            self.assets = assets
        }
    }

    var lastIgnored: IgnoreUndo?

    /// The note with "Rückgängig" after a choice that changes no photo: "Nicht jetzt", "Namen vorschlagen", "Keine Reise,
    /// hier bin ich öfter", "Aus Vorschlag entfernen" (A159 points 7, 13, 15; `ChangeNote`). One at a time, the newest.
    var changeNote: ChangeNote?

    /// "Ignorieren": no confirmation, because it can be taken back right away ("Rückgängig")
    /// and later in the "Ignoriert" area ("Nicht mehr ignorieren").
    ///
    /// Shown at once (app-speed, 18.11.2026: UI runs measured 1.2 to 1.3 s to the note, the
    /// time of the store write and the whole recount): the photos move to "Ignoriert" and the
    /// note comes on the main actor, from what is shown (`IgnoreChange`); the store write and
    /// the recount follow in the background and give the same states. The ring's numbers come
    /// with the recount, once, so none moves back. A write that fails says so, and the recount
    /// shows the photos where they really are.
    func ignore(_ assets: [AssetID]) {
        guard store != nil else { return }
        // Before the first count of this launch the photos ignored earlier are not known here:
        // "Rückgängig" then waits for the store's answer, so it never brings back photos that
        // were ignored before (second review of the app-speed branch, 8).
        let known = ignoredKnown
        let added = IgnoreChange.newlyIgnored(assets, ignored: ignoredIDs)
        let step = showIgnore(assets, ignore: true)
        let undo = added.isEmpty || !known ? nil : IgnoreUndo(assets: added)
        lastIgnored = undo
        if let undo { announce(undo) }
        writeIgnore(step, undo: undo?.id) { store in
            let stored = try await store.ignoreAssets(assets)
            // The store decides what was new; "Rückgängig" takes back exactly that. Differs
            // only if the shown set was behind the store (then the note says the store's count).
            if let undo {
                if stored != added, self.lastIgnored?.id == undo.id {
                    self.lastIgnored = stored.isEmpty ? nil : IgnoreUndo(id: undo.id, assets: stored)
                }
            } else if !known, !stored.isEmpty, self.lastIgnored == nil {
                // Not over the note of a later tap, which answered first (review of the ignore
                // fix, c).
                let later = IgnoreUndo(assets: stored)
                self.lastIgnored = later
                self.announce(later)
            }
        }
    }

    /// "Nicht mehr ignorieren" and "Rückgängig": Albumist counts and suggests these photos
    /// again. Shown at once like `ignore`.
    func unignore(_ assets: [AssetID]) {
        guard store != nil else { return }
        if let last = lastIgnored, !Set(last.assets).isDisjoint(with: assets) { lastIgnored = nil }
        let step = showIgnore(assets, ignore: false)
        writeIgnore(step) { store in
            _ = try await store.unignoreAssets(assets)
        }
    }

    /// Lays one tap over what is shown; cheap: only the tapped photos change.
    private func showIgnore(_ assets: [AssetID], ignore: Bool) -> Int {
        MainThreadWatch.shared.section("ignore shown") {
            let upToDate = libraryBucketsMadeFor == libraryInputs
            var shown = IgnoreChange.Shown(states: states, ignored: ignoredIDs, ifNotIgnored: statesIfNotIgnored)
            let step = ignoreChanges.record(assets, ignore: ignore, in: &shown)
            movingInLibrary = true
            states = shown.states
            movingInLibrary = false
            ignoredIDs = shown.ignored
            statesIfNotIgnored = shown.ifNotIgnored
            moveInLibraryBuckets(assets, upToDate: upToDate)
            return step
        }
    }

    /// Writes one tap to the store after the taps before it; once no write is left, counts
    /// again in the background, outside the chain (second review of the app-speed branch, 1:
    /// with the count inside, each write waited for the full count of the one before, so a
    /// "Rückgängig" within a second reached the store seconds later, and N taps were N counts).
    /// Counts that begin after a write read it (`IgnoreChange.stored`). A write that fails, or
    /// finds no store, is no longer laid over the counts, and its "Rückgängig" note ends.
    private func writeIgnore(_ step: Int, undo: UUID? = nil,
                             _ write: @escaping @Sendable @MainActor (AlbumistStore) async throws -> Void) {
        let previous = ignoreWrites
        ignoreWritesLeft += 1
        ignoreWrites = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            var failure: (any Error)?
            if let store = self.store {
                do {
                    try await write(store)
                    self.ignoreChanges.stored(step, nextCall: self.derivedCalls.newest + 1)
                    self.choicesMade += 1 // no plan takes an ignored photo (Z642)
                    self.saveSafetyBackup()
                } catch {
                    failure = error
                }
            } else {
                failure = CancellationError()
            }
            if let failure {
                self.ignoreChanges.failed(step)
                if let undo, self.lastIgnored?.id == undo { self.lastIgnored = nil }
                if !(failure is CancellationError) { self.message = .failure(failure.localizedDescription) }
            }
            self.ignoreWritesLeft -= 1
            if self.ignoreWritesLeft == 0 {
                Task { await self.refreshDerived() }
            }
        }
    }

    /// Said once by VoiceOver. The note stays until the next tap elsewhere (A159 point 20, `UndoNote`), which also ends
    /// it when the viewer it showed in closes: before, a timer ended it (6 s, 20 s with VoiceOver and in UI tests), and a
    /// note in a viewer that closed within seconds came back later on another screen (review of the design branch).
    private func announce(_ undo: IgnoreUndo) {
        #if canImport(UIKit)
        UIAccessibility.post(notification: .announcement, argument: String(localized: "\(undo.assets.count) Fotos ignoriert"))
        #endif
    }

    /// Search index over the current facts, album names and the names the user gave places,
    /// built once per change and off the main thread (a large library takes a moment); every
    /// search then only combines prepared sets. A change while an index is being built gives
    /// every search the index of the new state, also one already waiting (review G4-05).
    private let searchIndexStore = SearchIndexStore()
    /// The names of places the index was made with.
    @ObservationIgnored private var searchIndexPlaceNames: [NamedPlace] = []
    /// The revision of everything a search reads, which the search page's answer keys on
    /// (`SearchAnswer`, review Q1 of H14's round 3): raised where the index is emptied (the facts,
    /// the albums, the home, the names of places), where the library's inputs change (the facts,
    /// the photos' states, the settings and the part of the library, which a search for
    /// "Unsortiert" reads too), and at a new day or clock (`timeChanged`: "heute", "letzte
    /// Woche"). Not observed: the page asks as its task starts, never while it stays open.
    @ObservationIgnored private var searchRevision = 0 // Design W3 H14: the search page's answer keys on it (Q1)

    private func resetSearchIndex() {
        searchIndexStore.invalidate()
        searchRevision &+= 1 // Design W3 H14: what the index is made from changed (Q1)
    }

    /// The revision as a search reads now: the names of places are compared as the index is asked
    /// for (`searchIndex()`), so a name typed since counts before the revision is read.
    func searchRevisionNow() async -> Int { _ = await searchIndex(); return searchRevision } // Design W3 H14: asked by the search page (Q1)

    func searchIndex() async -> SearchIndex {
        // The names the user gave places, as their suggestions show them (`userTitles`): read
        // at every search, so a name typed, changed or taken back counts at once, also before
        // the place's album exists (review G1-05). They stay on the iPhone: only this index in
        // memory reads them.
        let placeNames = NamedPlace.resolve(titles: userTitles, settings: settings.frequentPlaces, suggestions: proposals)
        if placeNames != searchIndexPlaceNames {
            resetSearchIndex()
            searchIndexPlaceNames = placeNames
        }
        // The inputs as they are when a build starts (again, after a change while waiting).
        return await searchIndexStore.index {
            let facts = facts, inventory = inventory, home = homeSettings, placeNames = searchIndexPlaceNames
            return { SearchIndex(facts: facts, inventory: inventory, namedPlaces: placeNames, home: home) }
        }
    }

    /// Keywords Apple Intelligence derived from the last sentence-style query (shown in the UI).
    var lastSearchRewrite: String?

    func search(_ query: String) async -> SearchResult {
        lastSearchRewrite = nil
        let direct = await plainSearch(query)
        let wordCount = query.split(whereSeparator: \.isWhitespace).count
        // Sentences ("Fotos vom Strand in Italien letzten Sommer") get help from the on-device
        // model when the rule-based reading left words out or found nothing for all of them.
        let incomplete = direct.ids.isEmpty || direct.isRelaxed || direct.tokens.contains { $0.kind == .ignored }
        guard wordCount >= 3, incomplete, SmartAssistant.isAvailable,
              let keywords = await SmartAssistant.searchKeywords(for: query) else { return direct }
        let assisted = await plainSearch(keywords)
        guard !assisted.ids.isEmpty, !assisted.isRelaxed || direct.ids.isEmpty else { return direct }
        lastSearchRewrite = keywords
        return assisted
    }

    private func plainSearch(_ query: String) async -> SearchResult {
        let index = await searchIndex()
        // Reading the query compares unknown words with every word on screenshots (typos);
        // off the main thread, so typing stays smooth in a large library.
        let parsed = await Task.detached(priority: .userInitiated) { index.parse(query) }.value
        // The organization state of every photo only when the query asks for it ("nicht sortiert"),
        // by the ring's rule over the chosen part of the library: the search finds exactly the
        // photos of the list "Nicht sortiert" (`LibraryStatus.searchStatuses`, Fuchs 18.11.).
        let wantsStatus = parsed.usesStatus
        let facts = wantsStatus ? self.facts : [], states = wantsStatus ? self.states : [:]
        let resolver = self.resolver, scope = analysisScope
        return await Task.detached(priority: .userInitiated) {
            let statuses = wantsStatus
                ? LibraryStatus.searchStatuses(facts: facts, states: states, resolver: resolver, scope: scope) : [:]
            return SearchEngine().run(parsed, in: index, statuses: statuses)
        }.value
    }

    /// Completions for the word being typed, from the user's own places, topics and albums.
    func searchSuggestions(for query: String, limit: Int = 6) async -> [SearchSuggestion] {
        let index = await searchIndex()
        return index.suggestions(for: query, limit: limit)
    }

    /// Starting points for the empty search field, from the user's own library.
    func featuredSearches() async -> [SearchSuggestion] {
        let index = await searchIndex()
        let english = !(Bundle.main.preferredLocalizations.first?.hasPrefix("de") ?? true)
        return index.featuredSuggestions(english: english)
    }

    // MARK: Reset

    /// "Analyse neu aufbauen": a running analysis stops first and is waited for, so it cannot
    /// write old results into the fresh tables; Spotlight forgets the old results too.
    /// Clears the analysis for "Analyse neu aufbauen". false when it was refused (a change in
    /// "Dein Zuhause" is being applied; the busy message is shown): the caller starts no run.
    @discardableResult
    func resetAnalysis() async -> Bool {
        // Not while a change in "Dein Zuhause" makes the suggestions again (the pipeline would
        // wait for it; the settings screen and the overview would show it half done).
        if homeChangeRunning {
            message = .busy
            return false
        }
        // No new run starts while the tables are cleared.
        analysisResetting = true
        holdOpenTowns()
        defer { analysisResetting = false }
        if analysis.isRunning {
            analysisControl?.pause()
            analysisTask?.cancel()
        }
        // Foreground and background runs both have a task: waited for until they really
        // ended, not for a fixed time (audit 2, 4.1); also the end of a run that started the
        // one in progress (finding 4 of the third review of the labels fix).
        await analysisTasksEnded()
        MainThreadWatch.shared.section("rebuild: marker reset") {
            AnalysisMarker.reset()
            // The count held while the analysis is made anew (`RecountState.forRebuild`).
            let hold = RecountState.forRebuild(held: recount, shown: progress)
            if hold != recount { recount = hold }
            // The last run's report is of the analysis just reset: kept, it said "went through"
            // until the new run began, and the overview showed "0 von 176" or "Nichts zu
            // sortieren" meanwhile, once no count of 0 was held (second check of U-01, Fable).
            analysis.lastReport = nil
        }
        do {
            // Through the pipeline: it waits for a run or a change in "Dein Zuhause" that is
            // still writing, so nothing old lands in the fresh tables.
            try await pipeline?.resetAnalysis()
        } catch {
            message = .failure(error.localizedDescription)
        }
        // A database set aside after a start error holds the old places and texts too (finding Z602).
        await Task.detached(priority: .utility) { if let url = try? Self.databaseURL() { AlbumistStore.forgetQuarantined(at: url) } }.value
        MainThreadWatch.shared.section("rebuild: clear snapshot and Spotlight") {
            snapshot = nil
            SpotlightIndex.clear()
            TileGlobeStore.shared.forget()
        }
        #if ALBUMIST_OWNER
        await SunWidgetMaker.shared.forget()
        VoyageKeptStore.forget()
        #endif
        await refreshDerived()
        return true
    }
}

/// The ring's last count while it is made anew (`RecountState` in AlbumistEngine, where its rules
/// are tested): kept across launches.
extension RecountState {
    private static let key = "overview.recount"

    static func load() -> RecountState? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(RecountState.self, from: data)
    }

    static func save(_ state: RecountState?) {
        if let state, let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// The note that the count came back lower after the labels (`RecountState.LowerNote`): kept
/// across launches until it is tapped away or no longer true.
extension RecountState.LowerNote {
    private static let key = "overview.recountLower"

    static func load() -> RecountState.LowerNote? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(RecountState.LowerNote.self, from: data)
    }

    static func save(_ note: RecountState.LowerNote?) {
        if let note, let data = try? JSONEncoder().encode(note) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// An alert with its own title (design review W15: every message, error or not, came with
/// the title "Hinweis"). The text says what happened and what the user can do.
struct AppMessage: Equatable {
    var title: String
    var text: String

    /// Something did not work.
    static func failure(_ text: String) -> AppMessage {
        AppMessage(title: String(localized: "Das hat nicht geklappt"), text: text)
    }

    /// Asked for while Albumist cannot do it (a change in "Dein Zuhause", an analysis or a plan
    /// is busy): try again in a moment.
    static var busy: AppMessage {
        AppMessage(title: String(localized: "Gerade nicht möglich"),
                   text: String(localized: "Albumist ist gerade beschäftigt. Versuch es gleich noch einmal."))
    }
}
