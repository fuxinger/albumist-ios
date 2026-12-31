#if ALBUMIST_OWNER
import Foundation
import Observation
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistStore

/// The big self-test in Fuchs' own builds (A226, A228, E30-164): one tap looks at everything Albumist made of his library and packs
/// what it found with the diagnostic report and one line for each photo (time, place, kind) into one encrypted file
/// (`OwnerReport`, `OwnerEnvelope`), which goes to the project's inbox (`OwnerInbox`) or, where a build has none or it does not answer,
/// out with the share sheet. After the first tap each new build does it once by itself, at night on power (`OwnerSending`). It only
/// reads: no photo, album or suggestion changes.
///
/// It is in no build for testers or the App Store: the code is compiled only with `ALBUMIST_OWNER` (`App/project.yml`), and the gate big
/// stops while the app holds it (`.github/hidden-switches.json`). A UI run and the unit tests' host never show or start it.
@MainActor @Observable
final class OwnerCheckStore {
    static let shared = OwnerCheckStore()

    /// Whether this run of the app has it at all.
    static var isOffered: Bool { !(UITestSupport.isRunning || Purchases.hostsUnitTests) }

    enum State: Equatable {
        case resting
        /// The step and how far the whole pass is, 0 to 1.
        case running(OwnerCheckWork.Stage, Double)
        case failed(Problem)
    }

    enum Problem: Equatable {
        /// No photos, or no analysis yet.
        case nothingToCheck
        case somethingElse
    }

    private(set) var state = State.resting
    /// The last pass that ended, also from an earlier run of the app.
    private(set) var last: OwnerCheckSummary?
    /// Whether its report waits to be handed on.
    private(set) var hasReport = false

    /// Whether and when it sends by itself, and what became of it.
    private(set) var sending = OwnerSending() {
        didSet { if sending != oldValue { defaults.set(try? JSONEncoder().encode(sending), forKey: Self.sendingKey) } }
    }
    private(set) var isSending = false
    /// What he said to the short questions.
    private(set) var answers: OwnerAnswers
    /// Where the reports go; nil: this build only shares them.
    @ObservationIgnored let inbox: OwnerInbox?
    @ObservationIgnored private let carrier: OwnerInbox.Carrier

    @ObservationIgnored private var pass: Task<Void, Never>?
    /// Which pass runs: a late word of an earlier one says nothing.
    @ObservationIgnored private var number = 0
    /// While a pass he tapped for runs the iPhone does not lock itself: on 30.12.2026 it did, iOS held the app, and 75 s of reading photos took 20
    /// minutes (BEFUNDE Z803). The one of the night runs in the dark.
    @ObservationIgnored let screen = ScreenHold()
    @ObservationIgnored private let file: OwnerReportFile
    @ObservationIgnored private let defaults: UserDefaults
    /// How long a pass tries edits, and where its copy of the database lies meanwhile.
    @ObservationIgnored private let editSeconds: Double
    @ObservationIgnored private let copies: URL
    /// How long a pass reads covers and film photos; the next one goes on with what is left.
    @ObservationIgnored private let pictureSeconds: Double
    /// Whether a pass has made-up papers read: over a minute on a Mac's simulator (BEFUNDE Z757).
    @ObservationIgnored private let readsPapers: Bool
    /// The public key the report is encrypted for.
    @ObservationIgnored private let recipient: String
    /// Writes down what each step does with the memory, and says when there is too little of it.
    @ObservationIgnored private let memory: OwnerMemoryWatch
    /// Whether the app has to be started again before a pass has enough room (`OwnerMemory.needsNewStart`).
    @ObservationIgnored let needsNewStart: @MainActor () -> Bool
    /// How many passes there were: each tries edits the ones before did not.
    private static let passesKey = "ownerCheck.passes"
    private static let key = "ownerCheck.last", sendingKey = "ownerCheck.sending", picturesKey = "ownerCheck.pictures", answersKey = "ownerCheck.answers"

    var isRunning: Bool { if case .running = state { true } else { false } }

    /// `folder`, `defaults`, `recipient`, `editSeconds`, `pictureSeconds`, `readsPapers`, `inbox`, `carrier`, `memory`, `needsNewStart`: the
    /// tests' own, which have no photos to read.
    init(folder: URL? = nil, defaults: UserDefaults = .standard, recipient: String = OwnerEnvelope.recipient, editSeconds: Double = 90,
         pictureSeconds: Double = Purchases.hostsUnitTests ? 0 : 300, readsPapers: Bool = true,
         inbox: OwnerInbox? = OwnerInbox(Bundle.main.object(forInfoDictionaryKey: OwnerInbox.infoKey) as? String),
         carrier: @escaping OwnerInbox.Carrier = OwnerInbox.network(), memory: OwnerMemoryWatch = .shared,
         needsNewStart: @escaping @MainActor () -> Bool = { OwnerMemory.needsNewStart() }) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        file = OwnerReportFile(folder: folder ?? support.appendingPathComponent("Albumist Owner Check", isDirectory: true))
        self.defaults = defaults
        self.recipient = recipient
        (self.editSeconds, self.pictureSeconds, self.readsPapers) = (editSeconds, pictureSeconds, readsPapers)
        copies = folder.map { $0.deletingLastPathComponent().appendingPathComponent($0.lastPathComponent + "-copy") } ?? OwnerCopy.usualFolder
        self.inbox = inbox
        (self.carrier, self.memory, self.needsNewStart) = (carrier, memory, needsNewStart)
        sending = defaults.data(forKey: Self.sendingKey).flatMap { try? JSONDecoder().decode(OwnerSending.self, from: $0) } ?? OwnerSending()
        answers = OwnerAnswers(defaults.data(forKey: Self.answersKey))
        last = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(OwnerCheckSummary.self, from: $0) }
        hasReport = file.isThere
        // A share sheet, or a pass, the app ended under.
        file.removeCopies()
        OwnerCopy.remove(copies)
    }

    #if DEBUG
    /// AlbumistTests only: a page as it stands after a pass.
    func showForTesting(_ state: State, last: OwnerCheckSummary?, hasReport: Bool, sending: OwnerSending = OwnerSending()) {
        self.state = state
        self.sending = sending
        self.last = last
        self.hasReport = hasReport
    }

    /// AlbumistTests only: until the pass that runs has ended.
    func ended() async { await pass?.value }
    #endif

    // MARK: Everything

    /// The tap „Alles prüfen und senden“: every page and every film that is left, then the pass and its report. Stopped in between, by „Aufhören“ or the X of a
    /// film, it goes straight to the pass, so what was measured until then is never lost.
    func everything(_ model: AppModel, screens: OwnerScreens = .shared, films: OwnerFilms = .shared) {
        guard !isRunning, !isSending, !model.analysis.isRunning, !screens.isOpen, !films.isOpen, !needsNewStart() else { return }
        if inbox != nil { sending.hasBegun = true }
        let again = screens.left.isEmpty && films.left.isEmpty
        screens.open(model, again: again) { [weak self] isWhole in
            guard isWhole else { self?.start(model, sends: true); return }
            films.play(model, again: again) { _ in self?.start(model, sends: true) }
        }
    }

    /// An answer to one of the short questions; after the last one a pass brings them on their way.
    func answer(_ question: OwnerQuestion, _ isRight: Bool, _ model: AppModel) {
        answers.answer(question, isRight, build: AppInfo.version)
        defaults.set(try? JSONEncoder().encode(answers), forKey: Self.answersKey)
        if questions(model).isEmpty { start(model) }
    }

    func questions(_ model: AppModel) -> [OwnerQuestion] {
        let films = OwnerFilms.shared.trips ?? []
        return answers.questions(trips: model.openProposals, hasFilm: !films.isEmpty, build: AppInfo.version)
    }

    // MARK: One pass

    /// The tap: a pass now. `sends`: the button said that its report goes to the inbox; from then on each new build does it once by itself. After any
    /// other tap it goes only if it does so by itself, else it waits for „Bericht jetzt senden“.
    func start(_ model: AppModel, sends: Bool = false) {
        if sends, inbox != nil { sending.hasBegun = true }
        look(at: model, priority: .userInitiated, sends: sends)
    }

    /// Starts a pass; nothing while one runs or the analysis works, or while the app has too little room for it: what a new build owes it does after its
    /// next start.
    private func look(at model: AppModel, priority: TaskPriority, sends: Bool = false) {
        guard !isRunning, !isSending, !model.analysis.isRunning, let pipeline = model.pipeline, let store = model.store,
              !needsNewStart() else { return }
        state = .running(.reading, 0)
        number += 1
        let number = number, recipient = recipient, memory = memory, screen = screen
        let work = OwnerCheckWork(pipeline: pipeline, store: store, halts: { memory.halts() })
        screen.isOn = priority == .userInitiated
        pass = Task(priority: priority) { [weak self] in
            let begun = ContinuousClock.now
            memory.enters("pass begins")
            defer {
                memory.ends()
                screen.isOn = false
            }
            do {
                var surroundings = await Self.surroundings(of: model)
                surroundings.edits = self?.edits(on: model)
                surroundings.pictures = await self?.pictures(of: model)
                if self?.readsPapers == true { surroundings.readsPaper = { try await OwnerPictureReader.text(on: $0) } }
                if self?.readsPapers == true { surroundings.rooms = { try await OwnerRoomReader.prints($0) } }
                surroundings.added = { try await OwnerArrivalDates.read($0) }
                let albums = OwnerAlbums.shared
                surroundings.albums = albums.state == .resting ? albums.last.flatMap { $0.build == AppInfo.version ? $0 : nil } : nil
                surroundings.answers = self?.answers ?? .init()
                surroundings.memory = { memory.lines }
                let films = OwnerFilms.shared.kept.items
                surroundings.films = films.isEmpty ? nil : films
                let screens = OwnerScreens.shared.kept.items
                surroundings.screens = screens.isEmpty ? nil : screens
                let report = try await work.run(surroundings) { stage, part in
                    memory.enters("pass \(stage.rawValue)")
                    Task { @MainActor in self?.moved(to: stage, stage.fraction(part), of: number) }
                }
                let sealed = try await Task.detached(priority: priority) { try OwnerEnvelope.seal(report.encoded(), for: recipient) }.value
                try Task.checkCancellation()
                self?.ended(report, sealed, seconds: begun.duration(to: .now) / .seconds(1))
                if self?.sending.mayGo(asked: sends) == true { await self?.send() }
            } catch is CancellationError {
                self?.state = .resting
            } catch is OwnerCheckWork.NothingToCheck {
                self?.state = .failed(.nothingToCheck)
            } catch {
                self?.state = .failed(.somethingElse)
            }
            self?.pass = nil
        }
    }

    /// Which edits this pass tries on its copy: others than the passes before it.
    private func edits(on model: AppModel) -> OwnerCheckWork.Edits {
        let passes = defaults.integer(forKey: Self.passesKey)
        defaults.set(passes + 1, forKey: Self.passesKey)
        return .init(firstSeed: passes * 10_000 + 1, seconds: editSeconds, most: 10_000, folder: copies)
    }

    /// The covers and film photos, and what the passes before read of them.
    private func pictures(of model: AppModel) async -> OwnerPictures? {
        guard pictureSeconds > 0, case let shown = await OwnerPictures.shown(model), !shown.isEmpty else { return nil }
        return .init(shown: shown, kept: .init(defaults.data(forKey: Self.picturesKey), build: AppInfo.version), seconds: pictureSeconds,
                     look: { try await OwnerPictureReader.look($0) }, isBehind: { [weak model] in await model?.isOnScreen == false },
                     keep: { [weak self] kept in await self?.keep(kept) })
    }

    private func keep(_ pictures: OwnerKept<OwnerPicture>) { defaults.set(try? JSONEncoder().encode(pictures), forKey: Self.picturesKey) }

    /// Stops the pass; the last report stays as it was.
    func cancel() { pass?.cancel() }

    private func moved(to stage: OwnerCheckWork.Stage, _ fraction: Double, of pass: Int) {
        // Never backwards: the words of the pass come one by one, each on its own way here.
        guard pass == number, case .running(_, let before) = state, fraction >= before else { return }
        state = .running(stage, fraction)
    }

    private func ended(_ report: OwnerReport, _ sealed: Data, seconds: Double) {
        do {
            try file.write(sealed)
        } catch {
            state = .failed(.somethingElse)
            return
        }
        let summary = OwnerCheckSummary(report, seconds: seconds, bytes: sealed.count, wasShort: memory.isShort())
        last = summary
        hasReport = true
        defaults.set(try? JSONEncoder().encode(summary), forKey: Self.key)
        sending.checked = report.app.version
        sending.failure = nil
        state = .resting
    }

    // MARK: Sending it

    /// The switch „Von selbst senden“.
    func sendsByItself(_ isOn: Bool) { sending.isOn = isOn }

    /// Sends the report that waits; it goes from the iPhone only when the inbox said it has it.
    func send() async {
        guard let inbox, hasReport, !isSending, let last, let report = try? file.read() else { return }
        isSending = true
        defer { isSending = false }
        do throws(OwnerInbox.Failure) {
            try await inbox.send(report, named: OwnerInbox.name(made: last.made, version: last.version), by: carrier)
        } catch {
            sending.failure = error
            return
        }
        sending.failure = nil
        sending.sent = .init(date: Date(), version: last.version, bytes: report.count)
        try? file.remove()
        hasReport = file.isThere
    }

    /// The charging window of the night, after everything else: the pass a new build owes, or a report that did not arrive yet. It ends
    /// with the window.
    func night(_ model: AppModel) async {
        guard Self.isOffered else { return }
        await doWhatIsOwed(model)
        await OwnerStrangersStore.shared.night(model)
    }

    /// `night`, which the tests' host never does by itself.
    func doWhatIsOwed(_ model: AppModel) async {
        guard inbox != nil, !Task.isCancelled else { return }
        switch sending.next(version: AppInfo.version, hasReport: hasReport) {
        case .nothing: return
        case .sendAgain: await send()
        case .check:
            // One that did not arrive yet goes first: the new one takes its place.
            if hasReport { await send() }
            look(at: model, priority: .utility)
            await withTaskCancellationHandler { await pass?.value } onCancel: { Task { @MainActor in self.cancel() } }
        }
    }

    /// What only the app knows, taken at the tap.
    private static func surroundings(of model: AppModel) async -> OwnerCheckWork.Surroundings {
        let progress = model.progress
        let shown = [("photos", progress.total), ("sorted", progress.fully), ("partly", progress.partially), ("unsorted", progress.unorganized),
                     ("pending", progress.pending), ("ignored", progress.ignored), ("excluded", progress.excluded),
                     ("open suggestions", model.openProposals.count), ("open trips", model.openProposals.count { $0.kind == .trip })]
        let app = OwnerReport.App(version: AppInfo.version, commit: Bundle.main.object(forInfoDictionaryKey: "AlbumistCommit") as? String ?? "?",
                                  device: DeviceInfo.model, system: DeviceInfo.system, language: Locale.current.language.languageCode?.identifier ?? "?")
        let settings = model.settings, managed = model.managedAlbums, scope = model.analysisScope, renamed = model.userTitles.count
        let diagnosis = await model.diagnosticReport(device: app.device, system: app.system)
        let placeNames = NamedPlace.resolve(titles: model.userTitles, settings: settings.frequentPlaces, suggestions: model.proposals)
        // Without the map there is no map and no film to ask; the start page may not have been there yet.
        await model.travel.load(model, for: model.startTravelKey)
        return .init(app: app, diagnosis: diagnosis.components(separatedBy: "\n"), numbers: shown.map { .init(name: "screen " + $0.0, count: $0.1) },
                     settings: settings, managed: managed, scope: scope, renamed: renamed, placeNames: placeNames, map: model.worldMap,
                     views: model.tripFigures())
    }

    // MARK: Handing it on

    /// The report for the share sheet (`shared` when that closes); nil: it could not be read.
    func archive() -> URL? { try? file.archive(made: last?.made ?? Date()) }

    /// The share sheet closed. Once it was handed on, the report goes from the iPhone.
    func shared(handedOn: Bool) {
        file.removeCopies()
        guard handedOn else { return }
        try? file.remove()
        hasReport = file.isThere
    }
}
#endif
