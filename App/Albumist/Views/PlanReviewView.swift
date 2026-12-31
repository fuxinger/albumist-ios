import SwiftUI
import AlbumistCore
import AlbumistEngine

/// Final preview before anything changes (prompt §7, Schritt 8–10): summary, guarantees,
/// conflicts, execution with progress, result and undo.
///
/// The button that runs the plan stands at the bottom of the screen, above the tab bar, with the
/// promise in one line above it (`applyBar`; review P3-05 = G3-05: it was the last thing of the
/// plan, below the fold, and so were the promises). It is there only while the plan is on screen
/// and can run; what stops the plan stands at the top of the plan instead (`Obstacle`).
///
/// The body only reads what it shows. Everything worked out from the plan (summary, album
/// list, conflict texts, free albums, the albums of the sorting show) is `PlanReviewFacts`,
/// made off the main thread once per plan and album list; the step counter while the plan
/// runs is drawn by `ExecutionProgressBar` alone. UI run 44038288087 saw the main thread busy
/// for 52 and 68 s drawing this screen again and again, right after "Anlegen" in the
/// add-to-album sheet.
struct PlanReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    /// A plan built elsewhere (an album merge, a removal, one suggestion right away).
    var prebuilt: ChangePlan?
    /// Otherwise the picks the preview plans ("Deine ersten Alben", "N Alben anlegen", "Ergänzen …"
    /// in a list): exactly these (`AppModel.buildPlan(for:)`); leaving gives them back.
    var selection: AppModel.PreviewSelection?
    /// The plan this preview shows: its own, so a preview opened on another tab (a removal
    /// under "Alben", "Ergänzen …" on a card) never replaces it.
    @State private var plan: ChangePlan?
    /// When `plan` was made, and whether it went to its run: a plan made before another run
    /// ended, or before a choice made elsewhere, is made again or taken away before it can run
    /// (`makePlanIfNeeded`).
    @State private var freshness = PlanFreshness()
    /// The run this preview began, with its result: that of another tab's never stands here (Z813).
    @State private var ownRun = PlanReviewRun()
    /// Why there is no plan any more (`makePlanIfNeeded`, `take`).
    @State private var dropped: Dropped?
    @State private var loading = true
    /// Albums of the plan that is running, for the "photos fly into albums" show.
    @State private var show: [SortingShow.Album]?
    /// "Anlegen" was tapped and its run has not ended yet: the show's albums are cast first
    /// (`applyButton`), and a second tap meanwhile starts nothing.
    @State private var starting = false
    /// The result's moment is still to come (`ResultCard.onMoment`): the success tap waits for
    /// the main cover to lie down on the stack (draft E3), as it waits for the show's end, but
    /// never longer than `ResultCoverFan.successDeadline` once the result shows (`momentDue`).
    @State private var momentPending = false
    /// The covers of the result's stack loading while the plan runs (`beginMoment`); cancelled as
    /// the result shows, which takes only what is kept by then, or when the run has no result.
    @State private var prefetch: Task<Void, Never>?
    /// The covers that loaded, kept here as they arrive: the covers' store may be emptied
    /// meanwhile (review E2 of design wave 2, N3). Not observed: nothing is drawn again for them.
    @State private var momentCovers = ResultMomentCovers()
    /// What the result's stack of covers knows of the suggestions the plan came from, taken as
    /// it starts (`AppModel.resultCoverSources`).
    @State private var coverSources: ResultCoverSources?
    /// What the screen shows of `plan`, made by `makeFacts()`.
    @State private var facts: PlanReviewFacts?
    /// The plan and album list `facts` were made for.
    @State private var factsMadeFor: FactsKey?
    /// The covers of the albums the plan lists (design wave 3, DS-15 part 2), as its receipt will
    /// show them, with the plan they were worked out for.
    @State private var albumCovers: AlbumCovers?
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28
    @Environment(\.scenePhase) private var scenePhase
    /// At the accessibility text sizes and in landscape on an iPhone the bar is compact (`compactBar`).
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.displayScale) private var displayScale
    /// The screen loads once; coming back from another tab keeps the result and its undo.
    @State private var didLoad = false
    private static let top = "plan.top"
    /// Padding around the screen's content; the sorting show keeps it free when it fits itself
    /// to the screen (`SortingShow.screenPadding`).
    private static let contentPadding = Theme.Spacing.l

    /// The facts are made again for another plan, or when the albums in Photos changed.
    private struct FactsKey: Equatable {
        var plan: AlbumistID?
        var steps: Int
        var conflicts: Int
        var inventory: Int

        /// The same plan (id, steps and conflicts), whatever the album list.
        func samePlan(as other: FactsKey?) -> Bool {
            guard let other else { return false }
            return plan == other.plan && steps == other.steps && conflicts == other.conflicts
        }
    }

    var body: some View {
        let _ = MainThreadWatch.shared.count("plan review body")
        // A reader, not `scrollPosition(_:)`: that binding is written by the scroll view while
        // it moves, and each write drew the whole screen again.
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    if let show {
                        SortingShow(albums: show, screenPadding: Self.contentPadding) {
                            withAnimation(.smooth(duration: 0.45)) { self.show = nil }
                        }
                        .transition(.opacity)
                    } else if let result, !model.execution.isRunning {
                        resultCard(result)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else if model.execution.isRunning {
                        runningCard
                    } else if loading || isStale || needsFirstPlan || (plan != nil && !factsKey.samePlan(as: factsMadeFor)) {
                        // Facts of another plan (or of this plan before "Nur die Gratis-Alben"
                        // or a change of steps) are never shown. After a change of the album
                        // list alone the shown facts stay until the new ones are made, so the
                        // screen neither jumps to the top nor takes away "Anlegen" while Photos
                        // reports a change. A plan made before another change is being made
                        // again; one that waited for a run to end is being made.
                        ProgressView("Plan wird erstellt").frame(maxWidth: .infinity).padding(.top, 60)
                    } else if let previewed {
                        planContent(previewed.plan, previewed.facts, obstacle: previewed.obstacle)
                    } else if let dropped {
                        switch dropped {
                        case .changed:
                            ContentUnavailableView("Inzwischen hat sich etwas geändert", systemImage: "arrow.triangle.2.circlepath",
                                                   description: Text("Öffne die Vorschau noch einmal, dann zeigt sie den neuen Stand."))
                        case .nothingLeft:
                            ContentUnavailableView("Nichts zu tun", systemImage: "checkmark.circle",
                                                   description: Text("Die Vorschläge dieser Vorschau sind inzwischen erledigt oder nicht mehr aktuell."))
                        }
                    } else {
                        ContentUnavailableView("Nichts zu tun", systemImage: "checkmark.circle",
                                               description: Text("Es gibt gerade keine ausgewählten Vorschläge."))
                    }
                    if let failure {
                        Card {
                            Label("Nicht alles hat geklappt", systemImage: "exclamationmark.triangle").font(.headline)
                            Text(failure).font(.subheadline).foregroundStyle(.noteText)
                        }
                    }
                }
                .padding(Self.contentPadding)
                .id(Self.top)
            }
            // The button in reach while the plan scrolls under it (review P3-05 = G3-05). In the
            // safe area, so above the tab bar and never behind it; only while the plan is on
            // screen and can run: not during the sorting show, the run or over the result.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let previewed, previewed.obstacle == nil {
                    applyBar(previewed.plan, previewed.facts) {
                        reader.scrollTo(Self.top, anchor: .top)
                    }
                    .motionAwareTransition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .background(Theme.background)
        // One name for one step (design review W2), and it follows the step: the preview, the
        // run with its sorting show, the result (review P3-15, `PlanReviewPhase`).
        .navigationTitle(phase.title)
        // Leaving mid-way would look like cancelling; the work goes on either way.
        .navigationBarBackButtonHidden(model.execution.isRunning)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(ExecutionHaptics(finished: model.execution.isRunning ? nil : result?.id, failure: failure, holdSuccess: show != nil || momentPending))
        .modifier(ExecutionAnnouncements(shown: shownResult, result: result, failure: failure))
        // Also what was taken back elsewhere, in the history: kept before the next run replaces it.
        .onChange(of: model.execution.finished) { _, finished in ownRun.keep(finished) }
        .readsSuggestion(model)
        .task(id: momentDue) { await holdMomentAtMost() }
        .task {
            await model.refreshAccess()
            guard !didLoad else { return }
            didLoad = true
            if !model.execution.isRunning {
                // A new visit starts clean (the last result stays while the user only switched
                // tabs). Written only when there is something to clear: every write redraws
                // every screen that reads `execution`.
                if model.execution.finished != nil { model.execution.finished = nil }
                if model.execution.failure != nil { model.execution.failure = nil }
                // Read before the plan is made: a change meanwhile makes it stale.
                let seen = changes
                if let prebuilt {
                    plan = prebuilt
                } else if let selection {
                    take(await model.buildPlan(for: selection))
                }
                freshness.made(after: seen)
            }
            // While a run is on, no plan is made: its end makes it (`makePlanIfNeeded`).
            loading = false
        }
        .task(id: factsKey) { await makeFacts() }
        // The albums' covers (DS-15 part 2), worked out off the main thread from what the plan
        // sets out to add, again for another plan or when the facts change (the photos' dates and
        // ranks with them), as the receipt's: a photo the analysis finds to be a sensitive
        // document leaves its cover at once. Not while the plan runs (`albumCoverInputs`).
        .task(id: albumCoverInputs) {
            guard albumCoverInputs != nil, let plan else { return }
            let made = await model.previewCovers(for: plan)
            guard !Task.isCancelled else { return }
            albumCovers = AlbumCovers(plan: plan.id, covers: made)
        }
        // Each change (a run that ended, a choice made elsewhere), each change of `freshness`
        // and the end of loading check the plan again.
        .task(id: StaleCheck(changes: changes, freshness: freshness, loading: loading)) { await makePlanIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            // Back from the Settings app: the full-access card disappears by itself.
            if phase == .active { Task { await model.refreshAccess() } }
        }
    }

    /// What the screen shows, in the order of the body: a run (the sorting show or the
    /// progress card), its result, the preview.
    private var phase: PlanReviewPhase {
        PlanReviewPhase(running: model.execution.isRunning, runningPlan: model.execution.planID,
                        previewedPlan: plan?.id, hasResult: result != nil)
    }

    /// What this preview's own run brought, or taking that back: the app has one run for all previews, and each tab keeps its own open.
    private var result: ChangePlan? { ownRun.result(model.execution.finished) }

    /// Why this preview's own run, or taking it back, stopped.
    private var failure: String? {
        ownRun.owns(model.execution.planID, reverts: model.execution.reverts) ? model.execution.failure : nil
    }

    private var factsKey: FactsKey {
        FactsKey(plan: plan?.id, steps: plan?.steps.count ?? 0, conflicts: plan?.conflicts.count ?? 0,
                 inventory: model.inventoryVersion)
    }

    /// The plan on screen, with what stops it: nil during the sorting show, the run, over a
    /// result and while the plan is made (also again, `makePlanIfNeeded`). One value for the
    /// plan and the bar under it, so the button never stands where the plan is not shown.
    private var previewed: (plan: ChangePlan, facts: PlanReviewFacts, obstacle: Obstacle?)? {
        guard show == nil, !model.execution.isRunning, result == nil, !loading,
              !freshness.isStale(changes: changes),
              let plan, let facts, factsKey.samePlan(as: factsMadeFor) else { return nil }
        return (plan, facts, obstacle(for: plan, facts))
    }

    /// What makes the plan stale once it moved on (`PlanFreshness`): each run that ended, and
    /// each choice made elsewhere that changes what a plan holds (`AppModel.choicesMade`: a
    /// suggestion set aside, photos taken out of it, another album under "Anpassen", a name).
    /// Also for a plan built elsewhere: the suggestion it makes may have been set aside.
    private var changes: Int {
        model.runsEnded + model.choicesMade
    }

    /// A plan is on screen that was made before another change (`PlanFreshness`), or the words that none is left: a trip split
    /// meanwhile is one again once its new suggestions show (Z642).
    private var isStale: Bool {
        (plan != nil || dropped == .nothingLeft) && freshness.isStale(changes: changes)
    }

    /// The preview opened while a run was on and has made no plan yet; the run's end makes it
    /// (`makePlanIfNeeded`). Review B of design wave 1, finding 3: opened while a quick create
    /// or its "Rückgängig" still ran, it stayed on "Nichts zu tun".
    private var needsFirstPlan: Bool {
        didLoad && !freshness.wasMade && dropped == nil
    }

    /// Why a preview shows no plan any more.
    private enum Dropped {
        /// A plan built elsewhere went stale: it cannot be made again here.
        case changed
        /// The plan made again plans nothing: its suggestions were made or set aside meanwhile.
        case nothingLeft
    }

    /// What `makePlanIfNeeded` looks at.
    private struct StaleCheck: Equatable {
        var changes: Int
        var freshness: PlanFreshness
        var loading: Bool
    }

    /// The plan is made again, or for the first time, when it may not fit any more:
    /// - a run ended after it was made, which may have done part of it already (second review of
    ///   design wave 1: "Jetzt anlegen" in a preview left open made an album a second time that
    ///   "Album anlegen" had made on another tab meanwhile), or a choice was made elsewhere
    ///   meanwhile (review B, finding 2: a suggestion set aside on another tab was made anyway);
    /// - none was made, because a run was on when the preview opened (finding 3).
    /// A preview of picks makes its plan again: what was applied or set aside meanwhile plans
    /// nothing more, and a plan with nothing left says so (`take`). A plan built elsewhere
    /// cannot be made again here and is taken away, with a word why. Not while a run is on or
    /// the screen loads: their end checks again.
    private func makePlanIfNeeded() async {
        guard !loading, !model.execution.isRunning, isStale || needsFirstPlan else { return }
        guard prebuilt == nil, let selection else {
            plan = nil
            dropped = .changed
            return
        }
        let seen = changes
        let made = await model.buildPlan(for: selection)
        // Another change came meanwhile, or the screen went: the next check makes it again.
        guard !Task.isCancelled else { return }
        take(made)
        freshness.made(after: seen)
    }

    /// The plan of the picks, made on opening or again: one that plans nothing is no plan, and
    /// the screen says why instead of a plan of zeros with a grey button (review B of design
    /// wave 1, finding 8).
    private func take(_ made: ChangePlan?) {
        if let made, made.steps.isEmpty, made.conflicts.isEmpty {
            plan = nil
            dropped = .nothingLeft
        } else {
            plan = made
            dropped = nil
        }
    }

    /// What stops the plan before it runs; shown at the top of the plan instead of the button.
    private enum Obstacle {
        /// Only selected photos are shared: Photos lets an app make albums only with all.
        case fullAccess
        /// A plan that was cut off is settled first (plugin review K2).
        case interruptedPlan
        /// More albums than are still free.
        case unlock
    }

    /// In the order the preview has always asked (`AppModel.execute` and `run` ask the same).
    private func obstacle(for plan: ChangePlan, _ facts: PlanReviewFacts) -> Obstacle? {
        if model.access == .limited && !UITestSupport.isRunning { return .fullAccess }
        if PlanGate.refusal(for: plan, interrupted: model.interruptedPlan) != nil { return .interruptedPlan }
        // Per album (KAUF-03). While the purchase is not read the card never shows; the run waits
        // for the read (`AppModel.run`, KAUF-02).
        if purchases.decide(facts.freeAlbums) == .unlock { return .unlock }
        return nil
    }

    /// Works out what the screen shows of the current plan, off the main thread.
    private func makeFacts() async {
        guard let plan else { return }
        let key = factsKey
        let inventory = model.inventory
        // The albums in the order of the suggestions the preview plans.
        let order = MainThreadWatch.shared.section("plan review: order") {
            selection.map { model.plannedProposals(in: $0).map(\.id) } ?? []
        }
        // Covers and the sorting show leave sensitive documents out (`PreviewRank`).
        let ranks = model.previewRanks
        let made = await Task.detached(priority: .userInitiated) {
            PlanReviewFacts(plan: plan, inventory: inventory, order: order, ranks: ranks)
        }.value
        guard !Task.isCancelled else { return }
        facts = made
        factsMadeFor = key
    }

    /// The covers of a plan's albums (`AppModel.previewCovers`), and the plan they were worked
    /// out for.
    private struct AlbumCovers {
        var plan: AlbumistID
        /// By the receipt's name of the album (`PlanCovers.key`); nil before the first facts.
        var covers: [String: PlanCovers.Cover]?
    }

    /// What the albums' covers are worked out from (`AppModel.changeCoverInputs`): nil while the
    /// plan runs, its sorting show included (review M4 of design wave 3). The list is not on
    /// screen then, and the facts the run brings would draw the screen again and work the covers
    /// out for nothing; the covers made before stay, and a plan made after the run works out its
    /// own. Read in this order, the body reads the facts' revision only while the plan can show.
    private var albumCoverInputs: ChangeCoverInputs? {
        guard show == nil, !model.execution.isRunning, let plan else { return nil }
        return model.changeCoverInputs([plan])
    }

    /// The covers of `plan`'s albums: nil while they are worked out, never another plan's.
    private func covers(of plan: ChangePlan) -> [String: PlanCovers.Cover]? {
        guard let albumCovers, albumCovers.plan == plan.id else { return nil }
        return albumCovers.covers
    }

    // MARK: Plan

    /// The plan, from what stops it (if anything) to the way out. The button that runs it is
    /// not part of it: it stands in the bar at the bottom (`applyBar`).
    @ViewBuilder
    private func planContent(_ plan: ChangePlan, _ facts: PlanReviewFacts, obstacle: Obstacle?) -> some View {
        let summary = facts.summary
        // What stops the plan is the first thing seen as the preview opens (review P3-05): it
        // stood at the end, where the button stood, below the fold.
        if let obstacle { obstacleCard(obstacle, facts) }
        Text("Das ändert sich in Fotos").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
        if plan.retries != nil {
            // "Fehlendes erneut versuchen" (I16): say that this is not the whole plan again; two
            // lines, the rest behind "Mehr erfahren" (decision 8A).
            LearnMore(short: Text("Nur was beim letzten Anlegen gefehlt hat."),
                      full: Text("Nur was beim letzten Anlegen gefehlt hat. Schon Erledigtes bleibt, wie es ist, und wird nicht doppelt angelegt."),
                      title: Text("Fehlendes erneut versuchen"))
        }
        Card {
            if summary.newFolders > 0 {
                row("folder.badge.plus", "Neue Ordner", summary.newFolders, detail: NewFolderLine.text(facts.newFolders))
            }
            row("rectangle.stack.badge.plus", "Neue Alben", summary.newAlbums)
            if summary.extendedAlbums > 0 { row("plus.rectangle.on.rectangle", "Ergänzte Alben", summary.extendedAlbums) }
            row("photo", "Betroffene Fotos und Videos", summary.distinctAssets)
            if summary.totalAssignments != summary.distinctAssets {
                row("square.on.square", "Album-Zuordnungen", summary.totalAssignments)
            }
            if summary.renamedCollections > 0 { row("pencil", "Umbenannt", summary.renamedCollections) }
            if summary.movedCollections > 0 { row("arrow.right.square", "Verschoben", summary.movedCollections) }
            if summary.removedMemberships > 0 { row("minus.rectangle", "Aus Alben genommen", summary.removedMemberships) }
            if summary.deletedContainers > 0 { row("rectangle.stack.badge.minus", "Entfernte Alben", summary.deletedContainers) }
        }

        if !facts.albums.isEmpty { PlanAlbumList(albums: facts.albums, covers: covers(of: plan)) }

        // The promises themselves stand in one line above the button (`promise`); what they
        // mean stays here, under the albums: two lines, the rest behind "Mehr erfahren"
        // (decision 8A).
        LearnMore(short: Text("Jede Änderung lässt sich rückgängig machen."),
                  full: Text("Fotos werden nur in Alben einsortiert. Die Originale bleiben, wo sie sind, und jede Änderung lässt sich rückgängig machen."),
                  title: Text("Was mit deinen Fotos passiert"))
            .padding(.horizontal, Theme.Spacing.l)

        if !facts.conflicts.isEmpty {
            Card {
                Label("Bitte prüfen", systemImage: "exclamationmark.triangle").font(.headline)
                ForEach(Array(facts.conflicts.enumerated()), id: \.offset) { _, conflict in
                    Text(ConflictText.text(conflict))
                        .font(.subheadline).foregroundStyle(.noteText)
                }
            }
        }

        // Where room is short the bar holds the button and what explains it (`compactBar`); the
        // promise and the free albums left stand here, at the end of the plan.
        if obstacle == nil && compactBar {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                promise(summary)
                freeAlbumNote(facts)
            }
            .padding(.horizontal, Theme.Spacing.l)
        }
    }

    /// What stops the plan, in the words it always had; it stands where the preview opens.
    @ViewBuilder
    private func obstacleCard(_ obstacle: Obstacle, _ facts: PlanReviewFacts) -> some View {
        switch obstacle {
        case .fullAccess:
            FullAccessCard()
        case .interruptedPlan:
            // One plan at a time (plugin review K2): the one that was cut off is settled first.
            Card {
                // Names what was cut off: creating albums or taking them back.
                let isUndo = model.interruptedPlan?.reverts != nil
                Label(isUndo ? LocalizedStringKey("Erst das unterbrochene Rückgängigmachen abschließen") : LocalizedStringKey("Erst das unterbrochene Anlegen abschließen"),
                      systemImage: "pause.circle").font(.headline)
                // Where to settle it in two lines, the rest behind "Mehr erfahren" (decision 8A).
                // The plan that was cut off is decided on the tab "Reisen".
                LearnMore(short: Text("Entscheide auf der Seite „Reisen“, wie es weitergeht."),
                          full: Text(isUndo
                                     ? LocalizedStringKey("Ein früheres Rückgängigmachen wurde unterbrochen. Entscheide auf der Seite „Reisen“, wie es weitergeht. Danach geht es hier weiter, und nichts wird doppelt rückgängig gemacht.")
                                     : LocalizedStringKey("Ein früheres Anlegen wurde unterbrochen. Entscheide auf der Seite „Reisen“, wie es weitergeht. Danach geht es hier weiter, und nichts wird doppelt angelegt.")),
                          title: Text(isUndo ? LocalizedStringKey("Rückgängigmachen wurde unterbrochen") : LocalizedStringKey("Anlegen wurde unterbrochen")))
            }
        case .unlock:
            UnlockCard(albumsInPlan: purchases.cost(of: facts.freeAlbums), onLimit: limitToFreeAlbums)
        }
    }

    /// The bar at the bottom of the preview, as in Apple's own confirmations: the promise in
    /// one line, the button, and what the button needs said. On the screen's background, so
    /// the plan that scrolls under it never shows through its words, and inside the safe area,
    /// so it ends above the tab bar.
    private func applyBar(_ plan: ChangePlan, _ facts: PlanReviewFacts, scrollToTop: @escaping () -> Void) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            if !compactBar { promise(facts.summary) }
            applyButton(plan, facts, scrollToTop: scrollToTop)
            // Why the button waits and that iOS asks next: beside it at every size (P3-07).
            applyNotes(facts)
            if !compactBar { freeAlbumNote(facts) }
        }
        .multilineTextAlignment(.center)
        // As the onboarding's button: clear of the tab bar, which takes taps a little above it.
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        // A container of its own: an identifier on a plain container is handed down to every
        // element inside (`EmptyLibraryCard`), and the button keeps "plan.apply". The
        // accessibility test counts rows passing under the bar as cut, as under the tab bar.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.bar")
        .pinnedBar()
    }

    /// Where room is short the bar holds the button and what explains it, nothing more: at the
    /// accessibility text sizes, and in landscape on an iPhone, where the whole bar could fill
    /// most of the room between the navigation bar and the tab bar (second review of P3-05).
    private var compactBar: Bool {
        typeSize.isAccessibilitySize || verticalSizeClass == .compact
    }

    /// Runs the plan, with the sorting show when photos go into albums.
    private func applyButton(_ plan: ChangePlan, _ facts: PlanReviewFacts, scrollToTop: @escaping () -> Void) -> some View {
        Button {
            // Once: a second tap while the show's albums are cast starts nothing.
            guard !starting else { return }
            starting = true
            // Its own run does not make the plan stale; one that did not take it leaves it as it was.
            freshness.handOver()
            let filled = facts.filledAlbums
            Task {
                // The capture dates and preview ranks the cards' covers, the result's stack and the
                // show read, made off the main thread where they are not kept (verification review
                // V13); then what the show and the stack know of the suggestions, taken once as the
                // plan starts (second review, K10: each walked the plan's suggestions on the tap).
                await model.makeDatesAndRanksOffMain()
                let sources = model.resultCoverSources(for: plan)
                beginMoment(plan, sources: sources)
                // The show's albums, cast off the main thread, before the run starts: the show is
                // always there before the result.
                let albums = SortingShow.albums(from: await model.sortingShowAlbums(filled, plan: plan, sources: sources))
                if !albums.isEmpty {
                    withAnimation(.smooth(duration: 0.4)) {
                        show = albums
                        scrollToTop()
                    }
                }
                // Once it ran, the preview never offers it again (the result shows, and a result
                // cleared later leaves "Nichts zu tun"), whatever runs on other tabs meanwhile.
                // A plan that did not start, or stopped with an error, has no result: the moment
                // ends, and with it the waiting success tap and the loading of covers.
                ownRun.begin(plan)
                if await model.execute(plan) { self.plan = nil } else {
                    freshness.notTaken()
                }
                ownRun.keep(model.execution.finished)
                if model.execution.finished?.id != plan.id { endMoment() }
                starting = false
            }
        } label: {
            applyTitle(plan, facts.summary)
        }
        .buttonStyle(PrimaryButtonStyle())
        // Not while a change in "Dein Zuhause" makes the suggestions again (the plan would
        // not start, after the fly animation).
        .disabled(facts.isBlocking || facts.hasNoSteps || model.homeChangeRunning)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("plan.apply")
    }

    /// The result's moment (draft E3) as the plan starts: the success tap waits for it, what
    /// the stack must know of the suggestions is taken now (`sources`: the analysis may make them
    /// anew before the result shows), and the covers load while the plan runs, side by side, kept
    /// here as they arrive, so they are there with the result (`ResultMomentLoader.prefetch`).
    private func beginMoment(_ plan: ChangePlan, sources: ResultCoverSources) {
        coverSources = sources
        momentPending = true
        let stack = model.resultCoverStack(for: plan, taken: sources, expected: true)
        let scale = displayScale
        let id = plan.id
        let covers = momentCovers
        prefetch?.cancel()
        covers.start(id)
        prefetch = Task { await ResultMomentLoader.prefetch(stack, plan: id, scale: scale, keepingIn: covers) }
    }

    /// The moment is over, or there is none: the success tap may come, and no cover loads any more.
    private func endMoment() {
        momentPending = false
        prefetch?.cancel()
        prefetch = nil
    }

    /// The result on screen: the run is over and the sorting show has ended (as `body` shows it).
    private var shownResult: AlbumistID? {
        guard show == nil, !model.execution.isRunning else { return nil }
        return result?.id
    }

    /// The result whose moment is still to come is on screen (after the show, once the run ended).
    private var momentDue: AlbumistID? {
        guard momentPending, show == nil, !model.execution.isRunning else { return nil }
        return result?.id
    }

    /// The result shows: the covers stop loading (its stack takes what is kept by now, it never
    /// waits for Photos), and the success tap comes after `ResultCoverFan.successDeadline` at the
    /// latest, whether or not the main cover lay down (review E of design wave 2, finding 1).
    private func holdMomentAtMost() async {
        guard momentDue != nil else { return }
        prefetch?.cancel()
        prefetch = nil
        try? await Task.sleep(for: .seconds(ResultCoverFan.successDeadline))
        guard !Task.isCancelled else { return }
        endMoment()
    }

    /// The result of the plan that ran, with its moment (draft E3): the success tap comes as
    /// the main cover lies down, or as the symbol shows.
    private func resultCard(_ result: ChangePlan) -> some View {
        ResultCard(plan: result, sources: coverSources, held: momentCovers, screenPadding: Self.contentPadding) {
            endMoment()
        }
    }

    /// What the button needs said beside it at every size: why it waits, and that iOS asks
    /// next (second review of P3-05: at the accessibility sizes both stood at the end of the
    /// plan, and a removal could be started without the iOS question announced).
    @ViewBuilder
    private func applyNotes(_ facts: PlanReviewFacts) -> some View {
        let summary = facts.summary
        if facts.isBlocking {
            Text("Erst die markierten Punkte klären. Das geht im Vorschlag oben rechts unter „…“ › „Anpassen“.")
                .font(.footnote).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
        }
        // A removal from "Alben von Albumist", or the retry of one, deletes albums: iOS asks
        // right after this button, and this screen is the confirmation before it (review
        // 18.11., P3-07).
        if summary.deletedContainers > 0 {
            DeleteQuestionNote.text(albums: summary.deletedContainers)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The free albums this plan leaves: under the button, or at the end of the plan where
    /// room is short (`compactBar`).
    @ViewBuilder
    private func freeAlbumNote(_ facts: PlanReviewFacts) -> some View {
        let albums = purchases.cost(of: facts.freeAlbums)
        if purchases.purchaseState == .locked && albums > 0 && purchases.allows(facts.freeAlbums) {
            // What it costs at the size and in the colour of what it explains, not as a grey footnote (A144, D-65).
            Text("Kostenlos. Danach hast du noch \(purchases.remainingFreeAlbums - albums) von \(Purchases.freeAlbumLimit) kostenlosen Alben.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The two promises in one line (review P3-05; design review W1: said as what does not
    /// happen, as "0 Originale gelöscht" left "Originale gelöscht" in the mind when skimming or
    /// listening). A number only if a plan ever were to do it.
    private func promise(_ summary: PlanSummary) -> some View {
        Group {
            if summary.originalsDeleted == 0 && summary.originalCopiesCreated == 0 {
                guarantee(Text("Kein Original wird gelöscht oder kopiert."))
            } else {
                if summary.originalsDeleted > 0 { warning(Text("\(summary.originalsDeleted) Originale werden gelöscht")) }
                if summary.originalCopiesCreated > 0 { warning(Text("\(summary.originalCopiesCreated) Kopien werden angelegt")) }
            }
        }
        // The promise in the text's own size and colour, not as a grey footnote (A144, D-65).
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "Die ersten N jetzt anlegen", only for a preview of picked suggestions.
    private var limitToFreeAlbums: (() -> Void)? {
        guard prebuilt == nil, let selection, purchases.remainingFreeAlbums > 0 else { return nil }
        let free = purchases.remainingFreeAlbums
        return {
            Task {
                let seen = changes
                plan = await model.keepFirst(free, in: selection)
                freshness.made(after: seen)
            }
        }
    }

    /// The button says what it does, one verb after "Jetzt" (design W1, Punkt 2; design review
    /// W2: "Jetzt umsetzen" was the fourth name for this step).
    private func applyTitle(_ plan: ChangePlan, _ summary: PlanSummary) -> Text {
        switch PreviewButtonWord(summary, kind: PlanReceipt.Kind(plan)) {
        case .create: Text("Jetzt anlegen")
        case .extend: Text("Jetzt ergänzen")
        case .remove: Text("Jetzt entfernen")
        case .change: Text("Jetzt ändern")
        }
    }

    private func guarantee(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "checkmark.shield.fill").foregroundStyle(Theme.accent) }
    }

    private func warning(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.tint(for: .documents)) }
    }

    /// One line of the summary. Icons share one width so the titles line up.
    /// `detail`: a second line under the title (the names of the new folders, draft A102).
    private func row(_ symbol: String, _ title: LocalizedStringKey, _ value: Int, detail: String? = nil) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.accent)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
                .hiddenAtAccessibilitySizes()
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(.noteText)
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            Text(value.formatted()).monospacedDigit().font(.body.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }

    private var runningCard: some View {
        Card {
            // An undo of the result runs here too: it says what really happens.
            Text(phase.title).font(.headline)
            ExecutionProgressBar(showsCount: true)
            Text("Du kannst die App dabei offen lassen. Bricht etwas ab, setzt Albumist beim nächsten Start sicher fort.")
                .font(.footnote).foregroundStyle(.noteText)
        }
    }
}

/// The progress bar of the running plan, with "N von M Schritten" when asked. A view of its
/// own: it is the only part of a screen drawn again after every step (`AppModel.ExecutionProgress`).
///
/// While a step has waited 10 s or more for Photos (`PhotosDeadline.slowFor`, app-speed
/// 18.11.2026), a line says so instead of the bar standing still without a word. Not while
/// iOS asks the user before albums are deleted: that wait is the user's.
struct ExecutionProgressBar: View {
    @Environment(AppModel.self) private var model
    var showsCount = false

    var body: some View {
        let progress = model.executionProgress
        ProgressView(value: Double(progress.completedSteps), total: Double(max(1, progress.totalSteps)))
            .tint(Theme.accent)
        if showsCount {
            Text("\(progress.completedSteps) von \(progress.totalSteps) Schritten")
                .font(.footnote).foregroundStyle(.noteText).monospacedDigit()
        }
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            if PhotoKitLibrary.deadline.slowFor() != nil {
                Label("Fotos antwortet gerade nicht. Albumist wartet noch.", systemImage: "hourglass")
                    .font(.footnote).foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("execution.photosSlow")
            }
        }
    }
}

/// Haptic feedback when the changes are done, or when something went wrong.
/// (A separate modifier keeps the screen's body quick to type-check.)
private struct ExecutionHaptics: ViewModifier {
    /// The result on screen and why its run stopped (`PlanReviewView.result`, `failure`).
    var finished: AlbumistID?, failure: String?
    /// While the sorting show plays, the success tap waits for its end; then for the result's
    /// moment (the main cover lies down on the stack, draft E3), at most
    /// `ResultCoverFan.successDeadline` (`PlanReviewView.holdMomentAtMost`).
    var holdSuccess: Bool

    func body(content: Content) -> some View {
        let finished: AlbumistID? = holdSuccess ? nil : self.finished
        return content
            .sensoryFeedback(.success, trigger: finished) { (old: AlbumistID?, new: AlbumistID?) in
                old == nil && new != nil
            }
            .sensoryFeedback(.error, trigger: failure) { (old: String?, new: String?) in
                old == nil && new != nil
            }
    }
}

/// VoiceOver hears how a run ended (senior review 4, V-03): the result's words as they come on
/// screen, after "Jetzt anlegen" as after "Rückgängig machen" (an undo shows its own result), and
/// "Nicht alles hat geklappt" with the reason when the run stopped. Before, only the start was
/// said ("Fotos werden einsortiert") and the end came as a vibration. With high priority, so a
/// focus that moves as the screen changes does not cut it off. Only said, nothing else changes.
///
/// Only while this preview is on screen (Fable round 1, M1): the run's state is the app's, and a
/// preview under another one ("Fehlendes erneut versuchen"), under the receipt or on another tab
/// spoke over the screen the user sees. A failure is said once, by whichever screen shows it
/// (`ErrorAnnouncer`, the start page's `ErrorNote`).
private struct ExecutionAnnouncements: ViewModifier {
    @Environment(AppModel.self) private var model
    /// The plan whose result is on screen (`PlanReviewView.shownResult`).
    var shown: AlbumistID?
    var result: ChangePlan?, failure: String?
    @State private var onScreen = false

    func body(content: Content) -> some View {
        content
            .onAppear { onScreen = true }
            .onDisappear { onScreen = false }
            .onChange(of: shown) { old, new in
                guard ResultAnnouncement.saysResult(old: old, new: new, onScreen: onScreen),
                      let plan = result, plan.id == new else { return }
                // Counted as the result card counts (`ResultCard`): the receipt's numbers.
                let receipt = PlanReceipt(plan: plan, inventory: model.inventory)
                let headline = ResultHeadline(receipt, plan: plan, albumistAlbums: model.albumistAlbums)
                var spoken = AttributedString(ResultText.spoken(headline, failed: receipt.failedSteps, kept: ResultText.kept(receipt)))
                spoken.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(spoken).post()
            }
            .onChange(of: model.executionFailures) { _, event in
                guard let failure else { return }
                ErrorAnnouncer.say(ResultAnnouncement.sentence([String(localized: "Nicht alles hat geklappt"), failure]),
                                   event: event, of: .execution, onScreen: onScreen)
            }
    }
}

/// Result of an executed plan (design 7.1, N-07, draft E3): what happened, counted as in its
/// receipt and named by what the plan did (`ResultHeadline`): the covers of the new albums
/// fanned above the count (`ResultCoverMoment`), big "10 neue Alben", small "mit 342 Fotos",
/// where the new albums are, a way to Photos, and "Rückgängig machen" with what it does. A
/// removal says "1 Album entfernt", never "0 Fotos einsortiert" or where new albums are.
///
/// On the screen's ground, as in the draft (no card around it). The stack gives way to everything
/// below it (the count, "Fotos-App öffnen", "Alle Änderungen ansehen", "Rückgängig machen"),
/// which stays on screen: it takes only the height they leave (`stackRoom`), down to its smallest
/// size; below that the screen scrolls.
struct ResultCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    var plan: ChangePlan
    /// What the stack knows of the suggestions the plan came from, taken as it started (nil:
    /// taken now, `AppModel.resultCoverStack`).
    var sources: ResultCoverSources?
    /// The covers the screen kept as they loaded while the plan ran (nil: none).
    var held: ResultMomentCovers?
    /// The padding the screen puts around the result (above and below it): kept free when the
    /// stack fits itself to the screen.
    var screenPadding: CGFloat = 0
    /// The moment is there: the main cover lay down on the stack, or the symbol shows. The
    /// screen's success tap waits for it (`ExecutionHaptics`).
    var onMoment: () -> Void = {}
    /// The undo deletes albums or folders: the line under its button says that iOS asks (P3-07).
    /// Worked out when the button shows, before any tap: Albumist does not ask itself (E30-118).
    @State private var undoDeletes = false
    /// From the tap until the undo ended: a spinner beside the button, and no second tap
    /// meanwhile (third review of P3-07, SHOULD-2).
    @State private var startingUndo = false
    @State private var photosDidNotOpen = false
    /// The height the screen shows of the scroll view the result stands in: between the
    /// navigation bar and the tab bar (`containerRelativeFrame`). Nil until measured.
    @State private var room: CGFloat?
    /// The height of everything below the stack: the count, the way to the new albums,
    /// "Fotos-App öffnen", "Alle Änderungen ansehen" and "Rückgängig machen" with its note
    /// (review E of design wave 2, finding 8). Nil until measured.
    @State private var belowHeight: CGFloat?
    @Environment(\.openURL) private var openURL

    private static let spacing = Theme.Spacing.l

    /// The height the stack may take: what the screen shows, less its padding above and below
    /// and everything below the stack. Nil until both are measured: the fan is laid out at its
    /// smallest meanwhile and can only grow (review E2 of design wave 2, N7).
    private var stackRoom: CGFloat? {
        guard let room, let belowHeight else { return nil }
        return room - 2 * screenPadding - belowHeight - Self.spacing
    }

    var body: some View {
        // What really happened, counted as in the receipt ("Zahlen wie im Beleg"; photos that
        // were no longer there are not counted), named by what the plan did.
        let receipt = PlanReceipt(plan: plan, inventory: model.inventory)
        let headline = ResultHeadline(receipt, plan: plan, albumistAlbums: model.albumistAlbums)
        // Where the new albums are, above the way to Photos (draft E3). Only after a run that
        // made new albums: a removal or an undo has none (N-07).
        let way = ResultText.whereNewAlbums(headline, folder: PlannedAlbumPreview.commonFolder(ofNew: plan.albumPreview(inventory: model.inventory)))
        // What "Rückgängig machen" does, below it; an undo is not taken back itself.
        let undoNote: String? = model.undonePlans.contains(plan.id) ? nil
            : headline.undoNote.map { ResultText.undoNote($0, folders: headline.newFolders.count) }
        VStack(spacing: Self.spacing) {
            moment(headline, failed: receipt.failedSteps)
            // The buttons close together below the way to Photos, as in the draft.
            VStack(spacing: Theme.Spacing.s) {
                essentials(receipt, headline, way: way)
                more(undoNote: undoNote)
            }
            .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("PlanReviewView.belowStack", $0.size.height) } action: {
                GeometryCycleWatch.note("PlanReviewView.belowStack", $0)
                belowHeight = $0
            }
        }
        .frame(maxWidth: .infinity)
        // How high the screen is: the scroll view's visible height, without its bars.
        .background { screenHeight }
        .onAppear { ReviewPrompt.shared.screenAppeared() }
        // The App Store rating question never covers the result: it may come only once the user
        // has left it (and its receipt), a moment later (`ReviewPrompt`, `ReviewPromptPolicy`).
        .onDisappear { ReviewPrompt.shared.screenDisappeared() }
        .task(id: plan.id) {
            // Seen: on screen for a moment, again for each plan the card shows (an undo).
            do { try await Task.sleep(for: ReviewPrompt.seenAfter) } catch { return }
            ReviewPrompt.shared.resultSeen(plan)
        }
    }

    // MARK: Parts

    /// The covers of the new albums lying down on their stack (draft E3), or the symbol as
    /// before: a check, the arrow of an undo, or the mark of steps that did not happen. The
    /// stack is worked out once per plan by the moment itself, never in this body.
    private func moment(_ headline: ResultHeadline, failed: Int) -> some View {
        let symbol = failed > 0 ? "exclamationmark.circle.fill"
            : headline.kind == .undone ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill"
        let tint = failed == 0 ? Theme.accent : Theme.tint(for: .documents)
        return ResultCoverMoment(plan: plan, sources: sources, held: held, symbol: symbol, tint: tint, room: stackRoom,
                                 onSettled: onMoment)
    }

    /// What stays in view below the stack: the count with its line, what did not happen, where
    /// the new albums are and the way to Photos.
    private func essentials(_ receipt: PlanReceipt, _ headline: ResultHeadline, way: String?) -> some View {
        let failed = receipt.failedSteps
        return VStack(spacing: Theme.Spacing.l) {
            ResultLead(headline: headline, partly: failed > 0)
            if failed > 0 {
                note(ResultText.failed(failed, kind: headline.kind))
            }
            // An album that stays for the user's photos, and the folders around it (Z208): named, not a failure.
            if let kept = ResultText.kept(receipt) {
                note(kept)
            }
            if receipt.unavailablePhotos > 0 && headline.kind == .created {
                note(String(localized: "\(receipt.unavailablePhotos) \(receipt.unavailablePhotos.formatted()) Fotos waren nicht mehr in deiner Mediathek und wurden nicht einsortiert."))
            }
            if let way {
                Text(way)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
            photosButton
        }
    }

    /// iOS lets apps open Fotos, but not a particular album (first device test 15.11.: "Ich
    /// springe nicht zu meinen Alben"). So the button says what it does, and the way to the
    /// albums is written above it. "photos-redirect://" is not documented by Apple (plugin
    /// review N8): should iOS one day not open it, the button says so instead of staying silent.
    @ViewBuilder
    private var photosButton: some View {
        if let photos = URL(string: "photos-redirect://") {
            VStack(spacing: Theme.Spacing.s) {
                Button("Fotos-App öffnen") {
                    openURL(photos) { accepted in photosDidNotOpen = !accepted }
                }
                .buttonStyle(PrimaryButtonStyle())
                if photosDidNotOpen {
                    note(String(localized: "Die Fotos-App ließ sich nicht öffnen. Öffne sie bitte selbst vom Home-Bildschirm."))
                }
            }
        }
    }

    /// Below the way to Photos: all changes, and "Rückgängig machen" with what it does.
    private func more(undoNote: String?) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            // Pushed by value (`AppScreen`): the receipt may push "Fehlendes erneut versuchen".
            Button {
                Navigator.push(.receipt(PlanToken(plan)), on: navigator)
            } label: {
                Text("Alle Änderungen ansehen")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("result.receipt")
            if let undoNote {
                undoButton
                // What the tap does and, when an album goes, that iOS asks: one paragraph before
                // the tap, larger than the other notes (E30-118).
                DeleteQuestionNote.after(undoNote, deletes: undoDeletes, albums: plan.albumsThatMayGo(in: model.inventory),
                                         olderFolders: plan.emptiesOlderFolder(in: model.inventory))
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A real button that says what it does (draft E3).
    private var undoButton: some View {
        Button {
            // At the tap, without a question of Albumist's own (Fuchs 22.12.2026, E30-118).
            guard !startingUndo else { return }
            startingUndo = true
            Task {
                await model.undo(plan)
                startingUndo = false
            }
        } label: {
            Label("Rückgängig machen", systemImage: "arrow.uturn.backward").checkingBeside(startingUndo)
        }
        .buttonStyle(SecondaryButtonStyle())
        .disabled(startingUndo)
        .task(id: plan.id) { undoDeletes = await model.undoDeletesCollections(plan) }
    }

    /// A small note in the note grey, centred.
    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote).foregroundStyle(.noteText)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    /// The scroll view's visible height (`stackRoom`): drawn behind the result, nothing to see.
    private var screenHeight: some View {
        Color.clear
            .containerRelativeFrame(.vertical)
            .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("PlanReviewView.screenRoom", $0.size.height) } action: {
                GeometryCycleWatch.note("PlanReviewView.screenRoom", $0)
                room = $0
            }
    }
}

/// The big line of the result (design 7.1): the count in the wide figures with what it counts
/// below it ("10" over "neue Alben"), read by VoiceOver as one heading ("10 neue Alben"), and
/// the line below in the note grey ("mit 342 Fotos"; no arrow). Without a count the heading is
/// a word as before ("Rückgängig gemacht", "Fertig"; the UI tests wait for it).
private struct ResultLead: View {
    let headline: ResultHeadline
    /// Steps did not happen: "Teilweise fertig" above the count.
    let partly: Bool
    /// Big like the draft's number; a long count shrinks to fit instead of being cut.
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 60

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            if let count = ResultText.count(headline.lead) {
                if partly {
                    Text("Teilweise fertig")
                        .font(.headline)
                }
                VStack(spacing: 0) {
                    Text(count, format: .number)
                        .font(.system(size: numberSize, weight: .heavy).width(.expanded).monospacedDigit())
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    Text(ResultText.noun(headline.lead))
                        .font(.title2.weight(.bold))
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            } else {
                Text(ResultText.heading(headline.lead, partly: partly))
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
            }
            if let detail = headline.detail {
                Text(ResultText.detail(detail))
                    .font(.body)
                    .foregroundStyle(.noteText)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}

/// The words of the result (`ResultHeadline`): what the count counts, the line below it, where
/// new albums are, and what "Rückgängig machen" does. The counts are the receipt's.
enum ResultText {
    /// The big count; nil when the headline has none ("Rückgängig gemacht", "Fertig").
    static func count(_ lead: ResultHeadline.Lead) -> Int? {
        lead.count
    }

    /// The result as VoiceOver says it when it shows (senior review 4, V-03): the same words as
    /// the screen (`ResultLead`, the note on steps that did not happen, the one on what was kept),
    /// in the same order.
    static func spoken(_ headline: ResultHeadline, failed: Int, kept: String? = nil) -> String {
        ResultAnnouncement.sentence(ResultAnnouncement.phrases(headline, failedSteps: failed).map(words) + [kept].compactMap { $0 })
    }

    /// What a run kept on purpose for the user's photos (Z208): each album and folder by name, then
    /// why, as the receipt says it. Nil when it kept nothing.
    static func kept(_ receipt: PlanReceipt) -> String? {
        let lines = ReceiptText.keptLines(receipt.keptCollections, reasons: receipt.keptReasons)
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// One phrase of `spoken`, in the result's own words.
    private static func words(_ phrase: ResultAnnouncement.Phrase) -> String {
        switch phrase {
        case .partlyDone: String(localized: "Teilweise fertig")
        case .count(let lead, let count): "\(count.formatted()) \(noun(lead))"
        case .heading(let lead, let partly): heading(lead, partly: partly)
        case .detail(let line): detail(line)
        case .failed(let count, let kind): failed(count, kind: kind)
        }
    }

    /// What the count counts, below the number (as the atlas's "1 Land", "2 Länder"). Photos
    /// added to albums of the user's: "12" over "Fotos", the albums in the line below (draft E3);
    /// to albums Albumist made: "1" over "Album ergänzt", the photos below.
    static func noun(_ lead: ResultHeadline.Lead) -> String {
        switch lead {
        case .newAlbums(let count): count == 1 ? String(localized: "neues Album") : String(localized: "neue Alben")
        case .addedPhotos(let count): count == 1 ? String(localized: "Foto") : String(localized: "Fotos")
        case .extendedAlbums(let count): count == 1 ? String(localized: "Album ergänzt") : String(localized: "Alben ergänzt")
        case .sortedPhotos(let count): count == 1 ? String(localized: "Foto einsortiert") : String(localized: "Fotos einsortiert")
        case .removedAlbums(let count): count == 1 ? String(localized: "Album entfernt") : String(localized: "Alben entfernt")
        case .takenOutPhotos(let count):
            count == 1 ? String(localized: "Foto herausgenommen") : String(localized: "Fotos herausgenommen")
        case .undone, .plain: heading(lead, partly: false)
        }
    }

    /// The heading of a result without a count.
    static func heading(_ lead: ResultHeadline.Lead, partly: Bool) -> String {
        if lead == .undone {
            return partly ? String(localized: "Teilweise rückgängig gemacht") : String(localized: "Rückgängig gemacht")
        }
        return partly ? String(localized: "Teilweise fertig") : String(localized: "Fertig")
    }

    /// The line below the count.
    static func detail(_ detail: ResultHeadline.Detail) -> String {
        switch detail {
        case .withPhotos(let count):
            String(localized: "mit \(count) \(count.formatted()) Fotos")
        case .inYourAlbums(let albums):
            // "in 3 deiner Alben ergänzt", "in einem deiner Alben ergänzt" (a plural in the catalog).
            String(localized: "in \(albums) deiner Alben ergänzt")
        case .extendedAndSorted(let albums, let photos):
            Counted.join([String(localized: "\(albums) Alben ergänzt"),
                          String(localized: "\(photos) \(photos.formatted()) Fotos einsortiert")])
        case .photosStay:
            String(localized: "Die Fotos bleiben in deiner Mediathek.")
        case .undoRemoved:
            String(localized: "Albumist hat seine Alben und Zuordnungen wieder entfernt. Deine Fotos sind unverändert.")
        case .undoRestored:
            String(localized: "Was Albumist entfernt hatte, ist wieder da. Deine Fotos sind unverändert.")
        }
    }

    /// Where the new albums are (draft E3: "Du findest sie in Fotos unter Sammlungen › Alben."),
    /// down to the folder they lie in (U-04, decision Fuchs 29.11.2026: "… › Reisen › 2024"; with
    /// several folders the topmost they share, `PlannedAlbumPreview.commonFolder`). In Photos of
    /// iOS 26 the albums are in the tab "Sammlungen". Nil unless the run made new albums.
    static func whereNewAlbums(_ headline: ResultHeadline, folder: [String]) -> String? {
        guard headline.showsWhereNewAlbumsAre, case .newAlbums(let count) = headline.lead else { return nil }
        let path = folder.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " › ")
        switch (count == 1, path.isEmpty) {
        case (true, true): return String(localized: "Du findest es in Fotos unter Sammlungen › Alben.")
        case (true, false): return String(localized: "Du findest es in Fotos unter Sammlungen › Alben › \(path).")
        case (false, true): return String(localized: "Du findest sie in Fotos unter Sammlungen › Alben.")
        case (false, false): return String(localized: "Du findest sie in Fotos unter Sammlungen › Alben › \(path).")
        }
    }

    /// What "Rückgängig machen" on the result does, below the button (draft E3). `folders`: the
    /// folders the change made (`ResultHeadline.newFolders`), which the undo takes away with the
    /// albums, so the note names them too (design panel A144, D-47: "Entfernt die 2 neuen Alben"
    /// while the receipt counted "Neue Ordner 1").
    static func undoNote(_ note: ResultHeadline.UndoNote, folders: Int = 0) -> String {
        switch note {
        case .removesNewAlbums(let count):
            switch folders {
            case 0: String(localized: "Entfernt die \(count) neuen Alben. Deine Fotos bleiben.")
            case 1: String(localized: "Entfernt die \(count) neuen Alben und den neuen Ordner. Deine Fotos bleiben.")
            default: String(localized: "Entfernt die \(count) neuen Alben und die neuen Ordner. Deine Fotos bleiben.")
            }
        case .takesOutAddedPhotos(let albums):
            String(localized: "Nimmt die hinzugefügten Fotos wieder aus deinen \(albums) Alben. Deine Fotos bleiben.")
        case .removesNewAlbumsAndAddedPhotos:
            folders == 0
                ? String(localized: "Entfernt die neuen Alben und nimmt die hinzugefügten Fotos wieder aus deinen Alben. Deine Fotos bleiben.")
                : String(localized: "Entfernt die neuen Alben und Ordner und nimmt die hinzugefügten Fotos wieder aus deinen Alben. Deine Fotos bleiben.")
        case .bringsBackAlbums(let count):
            String(localized: "Legt die \(count) Alben mit denselben Fotos wieder an.")
        case .putsBackPhotos:
            String(localized: "Legt die herausgenommenen Fotos wieder zurück.")
        case .general:
            folders == 0
                ? String(localized: "Entfernt nur die neuen Alben und Zuordnungen dieser Änderungen. Deine Fotos bleiben.")
                : String(localized: "Entfernt nur die neuen Alben, Ordner und Zuordnungen dieser Änderungen. Deine Fotos bleiben.")
        }
    }

    /// Steps that did not happen, with what that means for the kind of plan.
    static func failed(_ count: Int, kind: PlanReceipt.Kind) -> String {
        switch kind {
        case .created:
            String(localized: "\(count) Schritte konnten nicht ausgeführt werden. Die fehlenden Fotos schlägt Albumist bei der nächsten Analyse wieder vor.")
        case .removed:
            String(localized: "\(count) Schritte konnten nicht ausgeführt werden.")
        case .undone:
            String(localized: "\(count) Schritte konnten nicht ausgeführt werden. Was Albumist nicht rückgängig machen konnte, bleibt, wie es ist.")
        }
    }
}

extension PlanReviewPhase {
    /// The screen's title, and the heading of the card while a plan runs.
    var title: LocalizedStringKey {
        switch self {
        case .preview: LocalizedStringKey("Vorschau")
        case .creating: LocalizedStringKey("Alben werden angelegt")
        case .changing: LocalizedStringKey("Alben werden geändert")
        case .result: LocalizedStringKey("Ergebnis")
        }
    }
}

enum ConflictText {
    static func text(_ conflict: PlanConflict, inventory: CollectionInventory) -> String {
        text(ResolvedConflict(conflict, inventory: inventory))
    }

    /// The text of a conflict whose album name was looked up before (`PlanReviewFacts`).
    static func text(_ resolved: ResolvedConflict) -> String {
        func title(_ id: CollectionID) -> String { resolved.albumTitle ?? "?" }
        switch resolved.conflict {
        case .duplicatePlannedTitle(let title, _, _):
            return String(localized: "Zwei neue Alben heißen „\(title)“. Bitte benenne eines um.")
        case .titleExistsInFolder(let title, _):
            // Albumist makes it under the same name, next to the other one (review P2-02).
            return String(localized: "Es gibt schon ein anderes Album „\(title)“. Danach hast du zwei Alben mit diesem Namen.")
        case .albumMissing(let id):
            return String(localized: "Das Album „\(title(id))“ gibt es nicht mehr.")
        case .albumNotEditable(let id):
            return String(localized: "„\(title(id))“ kann nicht bearbeitet werden.")
        case .albumChangedSincePreview(let id):
            return String(localized: "„\(title(id))“ wurde inzwischen geändert. Bitte prüfe den Vorschlag erneut.")
        case .assetsUnavailable(let count):
            return String(localized: "\(count) \(count.formatted()) Fotos sind nicht mehr in der Mediathek.")
        case .writeAccessMissing:
            return String(localized: "Albumist hat keinen vollen Zugriff auf deine Fotos.")
        }
    }
}

/// Shown instead of "Jetzt umsetzen" when only selected photos are shared: Photos lets an
/// app create albums only with full access, so the plan would fail half way.
struct FullAccessCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Card {
            Label("Voller Zugriff nötig", systemImage: "photo.on.rectangle.angled").font(.headline)
            // Two lines (decision 8A); the title says that full access is missing.
            Text("Albumist kann Alben nur anlegen, wenn du alle Fotos freigibst.")
                .font(.subheadline).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
            Text("Einstellungen › Apps › Albumist › Fotos › Voller Zugriff")
                .font(.footnote).foregroundStyle(.noteText)
            if let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Einstellungen öffnen") { openURL(url) }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
    }
}

/// Shown when a plan needs more albums than are still free: how many, and "Freischalten · <price>"
/// ("Freischalten …" while the price loads), which opens the purchase sheet (design E6: the sheet "Anlegen" on a card opens too, with the
/// price, "Kauf wiederherstellen" and "Code einlösen"). Or the free albums first.
struct UnlockCard: View {
    @Environment(Purchases.self) private var purchases
    var albumsInPlan: Int
    /// Shrinks the plan to the albums that are still free ("Die ersten N jetzt kostenlos anlegen").
    var onLimit: (() -> Void)?
    @State private var buying = false

    var body: some View {
        Card {
            Label("Albumist freischalten", systemImage: "lock.open").font(.headline)
            // Two lines (decision 8A); what the purchase gives is said on the sheet.
            Text("Für diese Auswahl brauchst du \(albumsInPlan) Alben. Kostenlos sind noch \(purchases.remainingFreeAlbums).")
                .font(.subheadline).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
            // The purchase sheet opens first. The one filled button here: the bar with "Jetzt
            // anlegen" is not shown while the plan needs more albums than are free. With the App
            // Store's price once it is loaded ("Freischalten · <price>", A56, decision Fuchs
            // 29.11.2026), "Freischalten …" until then.
            Button {
                buying = true
            } label: {
                if let price = purchases.displayPrice {
                    Text("Freischalten · \(price)")
                } else {
                    Text("Freischalten …")
                }
            }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("unlock.open")
            if let onLimit {
                Button("Die ersten \(purchases.remainingFreeAlbums) jetzt kostenlos anlegen", action: onLimit)
                    .buttonStyle(SecondaryButtonStyle())
                Text("Die übrigen Vorschläge bleiben offen und laufen dir nicht weg.")
                    .font(.footnote).foregroundStyle(.noteText)
            } else {
                // Not "weniger auswählen" (A159 point 10): without the shortcut above no free album is left, or the plan is
                // one suggestion's own, so fewer picks would not help. What stays is what the user needs to know.
                Text("Die Vorschläge bleiben offen und laufen dir nicht weg.")
                    .font(.footnote).foregroundStyle(.noteText)
            }
        }
        .sheet(isPresented: $buying) {
            // Closes by itself once Albumist is unlocked; the preview then offers its button.
            UnlockSheet(reason: .preview(needed: albumsInPlan))
                .sheetSize(.fitted)
        }
        // The price comes from StoreKit: loaded before the sheet asks for it, and again with
        // growing pauses while there is none (offline when the card appeared), for the button.
        .task { await purchases.loadPriceUntilShown() }
    }
}

/// Every album of the plan with its folder and photo count, so it is clear what
/// Albumist will make before anything happens (Fuchs, 14.11.). Each with the cover its receipt
/// will show (design wave 3, DS-15 part 2).
struct PlanAlbumList: View {
    let albums: [PlannedAlbumPreview]
    /// The photos each album's cover tries, by the receipt's name of the album
    /// (`AppModel.previewCovers`); nil while they are worked out.
    let covers: [String: PlanCovers.Cover]?
    @State private var showAll = false
    private let collapsedCount = 6

    var body: some View {
        let visible = showAll ? albums : Array(albums.prefix(collapsedCount))
        Card {
            Group {
                if albums.allSatisfy(\.isNew) {
                    Text("Diese Alben werden angelegt")
                } else {
                    Text("Diese Alben werden angelegt oder ergänzt")
                }
            }
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            ForEach(visible) { album in
                PlanAlbumRow(album: album, cover: cover(album))
                if album.id != visible.last?.id { Divider() }
            }
            if albums.count > collapsedCount {
                Button {
                    withAnimation(.smooth(duration: 0.3)) { showAll.toggle() }
                } label: {
                    Group {
                        if showAll {
                            Text("Weniger anzeigen")
                        } else {
                            Text("Alle \(albums.count) Alben anzeigen")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
        }
    }

    /// The album's cover (`PlanCovers`, named as the receipt names it): nil while the covers are
    /// worked out; none to try for an album the plan adds no photo to.
    private func cover(_ album: PlannedAlbumPreview) -> PlanCovers.Cover? {
        covers.map { $0[PlanCovers.key(of: album.id)] ?? PlanCovers.Cover(ids: [], hidden: false) }
    }
}

/// One album of the preview, as its receipt will show it (design wave 3, DS-15 part 2): its cover
/// (the photos the plan sets out to add, as the tab "Alben" will show the album, 72 pt instead of
/// the 44 pt picture of its first photo), its name and folder, and what the plan does ("Neu" or
/// "Ergänzt" with "N Fotos") under the folder, so the larger cover leaves the name its width on
/// the smallest iPhone. One element for VoiceOver, the words in the order of before; the cover is
/// decoration.
private struct PlanAlbumRow: View {
    let album: PlannedAlbumPreview
    /// The photos its cover tries (`PlanCovers.albums`, `applied: false`); nil while they are
    /// worked out.
    let cover: PlanCovers.Cover?

    var body: some View {
        AdaptiveStack(spacing: Theme.Spacing.m) {
            coverView
            VStack(alignment: .leading, spacing: 2) {
                Text(album.title).font(.body.weight(.medium)).compactLineLimit(2)
                if !album.folderPath.isEmpty {
                    Text(album.folderPath.joined(separator: " › "))
                        .font(.footnote).foregroundStyle(.noteText).compactLineLimit(2)
                }
                // Side by side where they fit ("Neu" with "16 Fotos"), else one below the other,
                // as in the receipt.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                        badge
                        count
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        badge
                        count
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var coverView: some View {
        if album.addedCount > 0 {
            // The photos the plan adds; "Vorschau ausgeblendet" when every one is a sensitive
            // document, the symbol once it is clear there is no photo to try (only screenshots).
            AlbumRowCover(ids: cover?.ids ?? [], hidesPreview: cover?.hidden ?? false,
                          placeholderSymbol: cover == nil ? nil : "rectangle.stack")
        } else {
            // No photo added: the album's symbol, as in the receipt.
            AlbumRowCover(ids: [], placeholderSymbol: "rectangle.stack")
        }
    }

    private var count: some View {
        Text("\(album.addedCount) \(album.addedCount.formatted()) Fotos").font(.footnote).foregroundStyle(.noteText).monospacedDigit()
    }

    @ViewBuilder
    private var badge: some View {
        if album.isNew {
            Text("Neu").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
        } else {
            Text("Ergänzt").font(.caption.weight(.semibold)).foregroundStyle(.noteText)
        }
    }
}
