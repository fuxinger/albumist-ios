import Photos
import PhotosUI
import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The start page "Reisen" (the big trip as its stage since A204, E30-142; draft 1 of A95 with the film offer A92, Fuchs 4.12.2026; before it "Vorschläge", design
/// wave 1, drafts E1, E6, E7; overview draft B of 19.11.): what needs the user first (an interrupted plan, a restore,
/// limited access, the analysis while it runs with "Bescheid sagen, wenn fertig" …; `StartTopCards`), then the trips and "Alben in Fotos"
/// (`StartSections`, decided in `StartPage`; Entwurf A „Plakat“, E30-100). With a big trip its photo comes first, from edge to edge under
/// the clock, and all the rest lies on a sheet over it (`TravelStagePage`).
///
/// How much is sorted and the analysis once it is done are the first section of the settings (`LibraryStatusSection`): on
/// this page they only took room (E30-134, Fuchs 23.12.2026). The analysis is here while it works or needs the user
/// (`AnalysisPlace`), and goes by itself afterwards.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false
    /// The sheet "Analyse" behind "Analyse fertig".
    @State private var showAnalysis = false
    /// The film of a trip, played from the big trip or a trip's "▶" (A92). Presented here, not from the card: the card goes
    /// away for a moment while a run counts the trips again, and would take the film with it.
    @State private var film: FilmRequest?
    /// The page's stage and the way from it into the film (A204), kept by the page: the stage goes away while a run counts the trips again.
    @State private var stage = TravelStageState()
    @State private var flight = TravelStageFlight()
    @State private var notifications = FinishNotificationAsk.shared
    /// Design W2 H7: what a suggestion card's long press opens, kept by the page, made when the
    /// page is made, not at each of its drawings (`suggestionMenuFlows(_:)`; review C2, N2).
    @State private var menuFlows = SuggestionMenuFlowAction() // Design W2 H7
    /// The overview tab's stack (`MainTabs`). The suggestions, the plan, the starter plan and
    /// the passport are pushed onto it, not from a NavigationLink inside the condition that shows
    /// its button: a run that starts while one is open (a check for new photos after the
    /// library changed) hides the button, and a link that leaves the screen takes its pushed
    /// screen with it (contrast UI run 44038288087: suggestions and atlas closed by
    /// themselves). A path, not `navigationDestination(isPresented:)`: with four of those on
    /// this stack, the atlas in landscape was presented again and again for 352 s (UI run
    /// 44055738268). See `AppScreen`.
    @Environment(Navigator.self) private var navigator: Navigator?

    var body: some View {
        let _ = MainThreadWatch.shared.count("overview body")
        // Nothing to sort or suggest: say why and how to go on instead of "0 von 0" (K6).
        let empty = EmptyLibraryCard.state(for: model)
        let place = model.analysisPlace
        ScrollView {
            // The cards read plain values from here: the analysis' many changes redraw its
            // card, not every suggestion.
            StartSections(libraryHint: empty != nil, analysedOnce: model.analysedOnce, showsMosaic: model.showsScanShow,
                          rebuilding: model.suggestionsRebuilding, analysing: model.analysisMayBringSuggestions,
                          travel: model.travel, stage: stage, flight: flight, playFilm: { film = $0 }, showsNote: noteShows(place), note: {
                // At the end of "Alben in Fotos": the analysis while it goes on quietly, and the trial year.
                RingCardFrame { StartAnalysisRows(empty: nil, withAnalysis: place == .startEnd, showAnalysis: $showAnalysis) }
            }, top: {
                StartTopCards(empty: empty, place: place, showAnalysis: $showAnalysis)
            }, foot: {
                #if targetEnvironment(simulator)
                // A tool of the simulator, never on an iPhone: the UI runs seed their library with it. Not in the screen
                // images (the unit tests' host), which show the start page as an iPhone has it; a review of them took
                // its line "Demo" for part of the page (design panel A144, D-19).
                if !DemoLibrary.shared.isDone && !Purchases.hostsUnitTests {
                    DemoLibraryCard()
                        .padding(.horizontal, Theme.Spacing.l)
                }
                #endif
            })
            .accessibilityElement(children: .contain)
        }
        // On the scroll view itself, before the sheets of a card's long press below: no scroll in
        // "Anpassen" or the trip workshop can reach it.
        .quickCreateMomentScrollTrail() // Design W2 H6: scroll trail
        // Design W2 H7: what a suggestion card's long press opens ("Anpassen", the trip workshop,
        // "Keine Reise?"), on the scroll view, so the question comes from the screen, not from the
        // middle of all the cards (review C of design wave 2, M1).
        .suggestionMenuFlows(menuFlows)
        .background(Theme.background)
        .navigationTitle("Reisen")
        // The bar with the gear, clear over the stage's photo.
        .modifier(TravelStagePage(stage: stage, flight: flight) { showSettings = true })
        .background(alignment: .topLeading) { AnalysisAtRestMarker() }
        .sheet(isPresented: $showSettings) {
            NavigationRoot { SettingsView() }
                .sheetSize(.page)
        }
        .sheet(isPresented: $showAnalysis) {
            AnalysisSummarySheet()
                .sheetSize(.short)
        }
        // A trip's film over the whole screen, from the stage without a cut (A204); "Nochmal" plays it again.
        .travelStageFilm(flight, film: $film, again: { model.travel.film($0, home: model.homes) })
        // Which trips play as a film and their favourites: once the first analysis went through, again when the
        // suggestions are made anew or the switch for the map changes.
        .task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }
        // What iOS knows about the notifications, for "Bescheid sagen, wenn fertig" (3B); again
        // when Albumist comes back from the Settings app.
        .task { await notifications.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await notifications.refresh() } }
            if phase == .background { model.startPageLeft() }
        }
        // "Analyse fertig" was seen: the next visit has the page's room back (E30-134).
        .onDisappear { model.startPageLeft() }
        .refreshable { await model.refreshDerived() }
        // "Dein Reisepass ist da", "Neues Land!" (E30-109).
        .modifier(PassportMomentGate(isFree: !showSettings && !showAnalysis && film == nil && !flight.isBusy && model.timeJourney == nil, playFilm: { film = $0 }))
    }

    /// The card at the end of "Alben in Fotos" has a row to show.
    private func noteShows(_ place: AnalysisPlace) -> Bool {
        place == .startEnd || StartAnalysisRows.trialNoteShows(empty: nil, scope: model.analysisScope)
    }
}

/// What needs the user first on the start page, above everything else: an interrupted plan, a restore, the question about the home,
/// limited access, an empty library, the analysis while it runs, waits or was stopped. With a stage it stands first on its sheet (A204).
struct StartTopCards: View {
    /// Nothing to sort or suggest, and why (`EmptyLibraryCard.state`).
    var empty: EmptyLibraryState?
    var place: AnalysisPlace
    /// The sheet "Analyse" behind "Analyse fertig".
    @Binding var showAnalysis: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        StackIfAny(spacing: Theme.Spacing.m, margin: Theme.Spacing.l) {
            if let interrupted = model.interruptedPlan {
                InterruptedPlanCard(plan: interrupted)
            }
            if let restore = model.restoredFromBackup {
                RestoredFromBackupCard(restore: restore)
            }
            // After the first analysis: "Dein Zuhause?", then the places the user keeps coming back
            // to (A154). Its own view: it reads the facts to name the home.
            HomeQuestionSlot()
            if model.recheckedSuggestions > 0 {
                RecheckedSuggestionsCard(count: model.recheckedSuggestions)
            }
            if let notice = model.homeChangeNotice {
                HomeChangeCard(notice: notice)
            }
            if model.access == .limited { LimitedAccessCard() }
            if let empty {
                EmptyLibraryCard(state: empty)
                // Only with something to say: the card says it all for an empty library (D-19).
                if place != .settingsOnly || StartAnalysisRows.trialNoteShows(empty: empty, scope: model.analysisScope) {
                    RingCardFrame { StartAnalysisRows(empty: empty, withAnalysis: place != .settingsOnly, showAnalysis: $showAnalysis) }
                }
            } else if place == .startTop {
                // The analysis while it runs, waits or was stopped: on top, with "Bescheid sagen".
                RingCardFrame { StartAnalysisRows(empty: nil, withAnalysis: true, withTrial: false, showAnalysis: $showAnalysis) }
            } else if firstFinishAgain {
                // The first 100 % cut short by a run that replaced "Analyse fertig" (V12): that card once more.
                RingCardFrame {
                    FirstAnalysisMomentHeader(again: true) // Design W3 H13: the first 100 %
                    AnalysisFinishedView { showAnalysis = true }
                }
            }
            // The last and never beside another one: whether Albumist may remind of trips (A158).
            TripReminderSlot(isBusy: needsTheUser)
        }
    }

    /// One of the cards above stands there.
    private var needsTheUser: Bool {
        model.interruptedPlan != nil || model.restoredFromBackup != nil || model.homeQuestionStep != nil || model.recheckedSuggestions > 0
            || model.homeChangeNotice != nil || model.access == .limited || empty != nil || place == .startTop || firstFinishAgain
    }

    /// The first 100 % was cut short by a run that replaced "Analyse fertig", and that run is over: it plays once more
    /// (`FirstAnalysisMoment.cutShort`, verification review V12), then its card goes.
    private var firstFinishAgain: Bool {
        guard model.analysisCard == nil else { return false }
        let moment = FirstAnalysisMomentStore.shared.moment
        return moment.playing || (moment.cutShort && moment.isDue(at: .now))
    }
}

/// The rows of the start page's cards for the analysis: above everything while it runs, at the page's end while it goes on quietly.
struct StartAnalysisRows: View {
    var empty: EmptyLibraryState?
    /// The analysis itself, not only the trial year.
    var withAnalysis: Bool
    /// The trial year under it: not above everything, where it stands at the page's end.
    var withTrial = true
    /// The sheet "Analyse" behind "Analyse fertig".
    @Binding var showAnalysis: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Asked by the page (`OverviewView`), so it is known before the card comes.
    @State private var notifications = FinishNotificationAsk.shared

    var body: some View { analysisRows(empty: empty, withAnalysis: withAnalysis) }

    /// The rows of a card for the analysis (`withAnalysis`), "Bescheid sagen, wenn fertig" while it may be asked (3B), and
    /// the trial year, unless the card of an empty trial year above already says it and offers the whole library
    /// (`EmptyLibraryState.offersAllYears`). A line only between two rows (D-19).
    @ViewBuilder
    private func analysisRows(empty: EmptyLibraryState?, withAnalysis: Bool) -> some View {
        if withAnalysis {
            analysisCard
            finishRow
        }
        if withTrial, case .year(let year) = model.analysisScope, Self.trialNoteShows(empty: empty, scope: model.analysisScope) {
            if withAnalysis { RingCardSeparator() }
            trialNote(year)
        }
    }

    /// The note of the trial year under the analysis: with a trial year, unless the card of an empty trial year
    /// above says it and offers the whole library.
    static func trialNoteShows(empty: EmptyLibraryState?, scope: OrganizationScope) -> Bool {
        guard case .year = scope else { return false }
        return empty?.offersAllYears != true
    }

    /// "Bescheid sagen, wenn fertig" under the analysis while it may be asked (3B). Known only once iOS answered
    /// (`FinishNotificationAsk.refresh`), a moment after the page appears: the row fades in and the card grows
    /// smoothly, not with a jump.
    private var finishRow: some View {
        VStack(spacing: 0) {
            if let notice = finishNotice {
                RingCardSeparator()
                FinishNotificationRow(notice: notice)
                    .transition(.opacity)
            }
        }
        .clipped()
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35), value: finishNotice)
    }

    /// The analysis on its card: running, waiting, pausing, paused by the user and the
    /// quick check as the analysis card shows them (P3-08: five parts and "Details"); just
    /// finished as one line with its check mark, which opens the sheet "Analyse", the first time on
    /// screen with the moment of 100 % above it (DS-08); ended by the device or iOS with the reason
    /// and "Fortsetzen".
    @ViewBuilder
    private var analysisCard: some View {
        Group {
            if let state = model.analysisCard {
                // Running, waiting, pausing, paused by the user, just finished, quick check.
                VStack(alignment: .leading, spacing: 0) {
                    // The first full analysis reached 100 % on screen: once per installation, above
                    // "Analyse fertig" (DS-08, `FirstAnalysisMomentHeader`).
                    if case .finished = state { FirstAnalysisMomentHeader() } // Design W3 H13: the first 100 %
                    AnalysisProgressCard(state: state) { showAnalysis = true }
                }
            } else if model.analysisEnded, let reason = model.analysis.lastReport?.pausedBecause {
                // Ended by the device, iOS or the photo access: the reason and the way on.
                VStack(alignment: .leading, spacing: 0) {
                    RingCardRow(title: Text(reason.label)) {
                        Image(systemName: "pause.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.noteText)
                            .accessibilityHidden(true)
                    } detail: {
                        Text("Die Analyse setzt genau dort fort, wo sie aufgehört hat.")
                    }
                    Button("Fortsetzen") { model.startAnalysis(cause: .tap) }
                        .buttonStyle(CardActionButtonStyle())
                        .accessibilityIdentifier("analysis.resume")
                        .padding(.horizontal, Theme.Spacing.l)
                        .padding(.bottom, Theme.Spacing.m)
                }
            }
        }
        // A crossfade between states (running, paused, finished …), not with every count.
        .animation(reduceMotion ? nil : .smooth, value: model.analysisCard?.phase)
    }

    /// "Bescheid sagen, wenn fertig" (3B): while the analysis goes on by itself and takes a
    /// while (`FinishNotice`); never before iOS said what it knows.
    private var finishNotice: FinishNotice? {
        guard let permission = notifications.permission else { return nil }
        // Not on the card a run that has ended keeps until the overview is refreshed (Z181).
        let goesOn: Bool = switch model.analysisCard {
        case .running?, .waiting?: !model.analysis.refining && !model.analysisCardHeld
        default: false
        }
        let finish: Date? = switch model.analysisFinish {
        case .at(let date)?: date
        case .soon?: .now
        case .none: nil
        }
        return FinishNotice.make(runGoesOn: goesOn, finish: finish, now: .now, firstAnalysis: !model.analysedOnce,
                                 permission: permission, allowedHere: notifications.allowedHere)
    }

    /// The trial year chosen at the start stays until the user takes in the whole library.
    private func trialNote(_ year: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Label("Albumist arbeitet nur mit Fotos aus \(String(year))", systemImage: "calendar").font(.subheadline)
                Spacer()
                Button { model.changeScope(.all) } label: { TapTarget("Alle Jahre") }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Label("Albumist arbeitet nur mit Fotos aus \(String(year))", systemImage: "calendar").font(.subheadline)
                Button { model.changeScope(.all) } label: { TapTarget("Ganze Mediathek dazunehmen") }
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityIdentifier("analysis.trial")
    }
}

extension OrganizationArea {
    /// Same texts as `title`, as a resource for string interpolation.
    var titleResource: LocalizedStringResource {
        switch self {
        case .places: "Länder und Orte"
        case .trips: "Reisen"
        case .frequentPlaces: "Häufige Orte"
        case .peopleAndPets: "Personen und Tiere"
        case .messenger: "Messenger"
        case .screenshots: "Screenshots"
        case .imageCategories: "Themen"
        case .documents: "Dokumente"
        case .chronology: "Jahre und Monate"
        case .mediaTypes: "Medientypen"
        }
    }
}

/// A short text action with Apple's minimum tap area of 44 pt (the label alone is ~18 pt tall).
struct TapTarget: View {
    var title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Shown once after Albumist started with an empty database (rebuilt after damage, or a new
/// iPhone) and took the user's decisions back from the copy in the device backup. Also when what
/// the copy holds did not come back yet (with "Erneut versuchen"; the analysis waits for it), and
/// when the copy could not be read and was set aside (audit 9.12.2026, PRIV-14, N-03).
struct RestoredFromBackupCard: View {
    @Environment(AppModel.self) private var model
    var restore: AppModel.BackupRestore

    var body: some View {
        Card {
            heading.font(.headline)
            note
            if restore.notYet != nil {
                // No "OK" meanwhile: the card stays until everything is back.
                Button("Erneut versuchen") { Task { await model.retryRestore() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(model.restoreRetrying)
                    .accessibilityIdentifier("overview.restoredFromBackup.retry")
            } else {
                Button("OK") { model.dismissRestoredFromBackup() }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("overview.restoredFromBackup.ok")
            }
        }
    }

    @ViewBuilder private var heading: some View {
        if restore.setAside {
            Label("Sicherung nicht lesbar", systemImage: "exclamationmark.circle")
        } else if restore.notYet == .decisions {
            Label("Entscheidungen noch nicht zurückgeholt", systemImage: "exclamationmark.circle")
        } else if restore.notYet == .albums {
            Label("Noch nicht alles zurückgeholt", systemImage: "exclamationmark.circle")
        } else {
            Label("Entscheidungen zurückgeholt", systemImage: "arrow.clockwise.circle")
        }
    }

    /// That the copy was set aside, or what did not come back yet (the analysis waits for it): two
    /// lines, the rest behind "Mehr erfahren" (decision 8A). Else what came back.
    @ViewBuilder private var note: some View {
        let date = restore.date.formatted(date: .long, time: .omitted)
        if restore.setAside {
            LearnMore(short: Text("Albumist startet ohne die Sicherung. Sie bleibt unverändert aufbewahrt."),
                      full: Text("""
                          Albumist konnte die Sicherung deiner Entscheidungen nicht lesen und beginnt darum ohne sie. \
                          Die Sicherung bleibt unverändert aufbewahrt. Deine Fotos und Alben in Fotos bleiben, wie sie sind. \
                          „Orte online genauer bestimmen“ ist darum aus, bis du es in den Einstellungen einschaltest.
                          """),
                      title: Text("Sicherung nicht lesbar"))
        } else if restore.notYet == .decisions {
            LearnMore(short: Text("Die Sicherung bleibt unverändert. Die Analyse wartet, bis deine Entscheidungen zurück sind."),
                      full: Text("""
                          Albumist konnte deine Entscheidungen aus der Sicherung vom \(date) noch nicht übernehmen, \
                          zum Beispiel weil der Speicher voll ist. Die Sicherung bleibt unverändert, und die Analyse wartet, \
                          bis deine Entscheidungen zurück sind. Albumist versucht es jedes Mal neu, wenn du die App öffnest. \
                          Mit „Erneut versuchen“ geht es sofort.
                          """),
                      title: Text("Entscheidungen noch nicht zurückgeholt"))
        } else if restore.notYet == .albums {
            LearnMore(short: Text("Die Alben von Albumist und der Verlauf fehlen noch. Die Analyse wartet, bis alles zurück ist."),
                      full: Text("""
                          Die Alben von Albumist und der Verlauf aus der Sicherung vom \(date) ließen sich noch nicht \
                          übernehmen, zum Beispiel weil der Speicher voll ist. Deine Alben in Fotos bleiben, wie sie sind, \
                          und die Sicherung bleibt unverändert. Die Analyse wartet, bis alles zurück ist. Albumist versucht \
                          es jedes Mal neu, wenn du die App öffnest. Mit „Erneut versuchen“ geht es sofort.
                          """),
                      title: Text("Noch nicht alles zurückgeholt"))
        } else {
            restored(date: date)
        }
    }

    /// What came back (`restore.albums`).
    private func restored(date: String) -> some View {
        Group {
            switch restore.albums {
            case .included:
                Text("Albumist hat deine Entscheidungen, Einstellungen, Alben und den Verlauf aus der Sicherung vom \(date) übernommen. Die Analyse deiner Fotos läuft neu.")
            case .noAlbums:
                Text("Albumist hat deine Entscheidungen und Einstellungen aus der Sicherung vom \(date) übernommen. Die Analyse deiner Fotos läuft neu.")
            case .waiting:
                Text("Albumist hat deine Entscheidungen und Einstellungen aus der Sicherung vom \(date) übernommen. Die Alben von Albumist und der Verlauf folgen, sobald Albumist alle Fotos sehen darf.")
            case .otherLibrary:
                Text("Albumist hat deine Entscheidungen und Einstellungen aus der Sicherung vom \(date) übernommen. Die Alben von Albumist sind in dieser Mediathek gerade nicht zu sehen, darum beginnt der Verlauf hier neu. Tauchen sie wieder auf, kommt er zurück. Deine Alben in Fotos bleiben, wie sie sind.")
            }
        }
        .font(.subheadline).foregroundStyle(.noteText)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shown once after an update made the rules for the user's own albums stricter (re-check
/// 16.11.): suggestions whose "ergänzen" was chosen under the old rules are open again, so
/// nothing changes in an album without the user looking again.
struct RecheckedSuggestionsCard: View {
    @Environment(AppModel.self) private var model
    var count: Int

    var body: some View {
        Card {
            Label("Vorschläge neu geprüft", systemImage: "checklist").font(.headline)
            Text("\(count) Vorschläge neu geprüft: bitte noch einmal ansehen.")
                .font(.subheadline).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
            Text("""
                Albumist ergänzt deine eigenen Alben jetzt nur noch, wenn sie sicher passen. \
                Diese Vorschläge sind wieder offen; an deinen Alben hat sich nichts geändert.
                """)
                .font(.subheadline).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
            Button("OK") { model.dismissRecheckNotice() }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("overview.rechecked.ok")
        }
    }
}

/// Shown after the app was closed while a plan ran: the rest can be done now, or what
/// already happened can be taken back. Each button says what it does (design review W17:
/// "Fortsetzen / Rückgängig machen / So lassen" needed a paragraph to explain them).
struct InterruptedPlanCard: View {
    @Environment(AppModel.self) private var model
    var plan: ChangePlan
    @State private var confirmUndo = false
    /// "Alles rückgängig machen" deletes albums or folders: the confirmation says that iOS asks
    /// next (P3-07). Worked out once on the tap, not while the dialog is drawn.
    @State private var undoDeletes = false
    /// Albumist reads the albums to see whether the undo deletes any: a spinner beside the
    /// button, and no second tap meanwhile (third review of P3-07, SHOULD-2).
    @State private var askingUndo = false

    var body: some View {
        let done = plan.steps.filter { if case .succeeded = $0.state { true } else { false } }.count
        let isUndo = plan.reverts != nil
        // A removal from "Alben von Albumist" (or its retry) is called one: "Rest anlegen" above
        // "iOS fragt … löschen" read as a contradiction (third review of P3-07, NIT-5).
        let isRemoval = !isUndo && !plan.removalSources.isEmpty
        Card {
            Group {
                if isUndo {
                    Label("Rückgängig wurde unterbrochen", systemImage: "pause.circle")
                } else if isRemoval {
                    Label("Entfernen wurde unterbrochen", systemImage: "pause.circle")
                } else {
                    Label("Anlegen wurde unterbrochen", systemImage: "pause.circle")
                }
            }
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            Text("Erledigt: \(done) von \(plan.steps.count) Schritten")
                .font(.subheadline).foregroundStyle(.noteText).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if model.execution.isRunning {
                ExecutionProgressBar()
            } else {
                // The ways out (I16). An interrupted undo cannot itself be taken back (Photos
                // cannot bring deleted albums back): it can only go on or stay as it is.
                Button(isUndo ? LocalizedStringKey("Rest rückgängig machen") : isRemoval ? LocalizedStringKey("Rest entfernen") : LocalizedStringKey("Rest anlegen")) { Task { await model.resumeInterruptedPlan() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("interrupted.resume")
                if !isUndo {
                    Button {
                        guard !askingUndo else { return }
                        askingUndo = true
                        Task {
                            // Full access first: not "not possible" after the dialog was confirmed.
                            guard await model.changesHaveFullAccess() else { askingUndo = false; return }
                            undoDeletes = await model.interruptedUndoDeletesCollections()
                            askingUndo = false
                            confirmUndo = true
                        }
                    } label: {
                        Text("Alles rückgängig machen").checkingBeside(askingUndo)
                    }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(askingUndo)
                        .accessibilityIdentifier("interrupted.undo")
                }
                Button { Task { await model.keepInterruptedPlanAsIs() } } label: {
                    Group {
                        if isUndo { Text("So lassen") } else { Text("Nur Erledigtes behalten") }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("interrupted.keep")
                Group {
                    // Going on deletes albums (an undo, or a removal from "Alben von
                    // Albumist"): iOS asks right after the button (P3-07).
                    if plan.deletesCollections {
                        DeleteQuestionNote.text(albums: plan.albumsThatMayGo(in: model.inventory))
                    } else if plan.keepingLeavesAnEmptyAlbum {
                        DeleteQuestionNote.emptyAlbum
                    } else {
                        Text("Deine Fotos bleiben in jedem Fall unverändert.")
                    }
                }
                // What stays safe, in the text's own size and colour, not as a grey footnote (A144, D-65).
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            }
            if let failure = model.execution.failure {
                ErrorNote(text: failure, event: model.executionFailures, source: .execution)
            }
        }
        .confirmationDialog("Alles rückgängig machen?", isPresented: $confirmUndo, titleVisibility: .visible) {
            Button("Alles rückgängig machen", role: .destructive) {
                Task { await model.undoInterruptedPlan() }
            }
        } message: {
            DeleteQuestionNote.message(Text("Albumist entfernt, was sicher von Albumist ist, und sagt dir, falls etwas bleibt."),
                                       deletes: undoDeletes, albums: plan.albumsThatMayGo(in: model.inventory))
        }
    }
}

/// Limited photo access: says how many photos Albumist sees, so nobody wonders where the
/// suggestions come from, and lets the user change the selection or allow everything.
struct LimitedAccessCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Card {
            Label("Nur ausgewählte Fotos", systemImage: "photo.badge.checkmark").font(.headline).accessibilityAddTraits(.isHeader)
            // Every photo Albumist reads, not the ring's: with "Nur 2026" those are only the
            // photos of 2026, and the card said "sieht nur die 12 Fotos" of 40 shared (P3-03).
            Text("Albumist sieht nur die \(model.facts.count) \(model.facts.count.formatted()) Fotos, die du freigegeben hast. Für Alben aus deiner ganzen Mediathek braucht Albumist vollen Zugriff.")
                .font(.subheadline).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
            #if targetEnvironment(simulator)
            if DemoLibrary.shared.isDone {
                Text("Die Beispielfotos zählen mit: Fotos, die eine App selbst gespeichert hat, gibt iOS automatisch für sie frei.")
                    .font(.footnote).foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #endif
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.s) { buttons }
                VStack(spacing: Theme.Spacing.s) { buttons }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Back from the Settings app: with full access the whole library is analysed.
            guard phase == .active else { return }
            Task {
                let before = model.access
                await model.refreshAccess()
                // A Pause stays: "Fortsetzen" is the only way on (review of the Pause fix, b).
                if model.access != before, !model.analysis.pausedByUser, !model.analysis.pausing {
                    model.startAnalysis(cause: .tap)
                }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button("Auswahl ändern") { presentPicker() }
            .buttonStyle(SecondaryButtonStyle())
        if let url = URL(string: UIApplication.openSettingsURLString) {
            Button("Alle Fotos erlauben") { openURL(url) }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func presentPicker() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.compactMap({ $0.keyWindow?.rootViewController }).first else { return }
        while let presented = top.presentedViewController { top = presented }
        let model = model
        // @Sendable: PhotoKit may call this from its own queue.
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) { @Sendable _ in
            Task { @MainActor in
                // A Pause stays: "Fortsetzen" is the only way on (review of the Pause fix, b).
                guard !model.analysis.pausedByUser, !model.analysis.pausing else { return }
                model.startAnalysis(cause: .tap)
            }
        }
    }
}
