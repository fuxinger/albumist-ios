import SwiftUI
import AlbumistCore

/// The change receipt of one executed plan (I01): what Albumist really changed, album by
/// album, read from the execution journal, and what it did not touch. Opened from "Verlauf"
/// (tab "Alben") and from the result after "Jetzt anlegen".
struct PlanReceiptView: View {
    @Environment(AppModel.self) private var model
    var plan: ChangePlan
    @State private var receipt: PlanReceipt?
    /// Undos of this plan, newest first (more than one when the first was only partial).
    @State private var undos: [PlanReceipt] = []
    /// The text of "Liste teilen", made with the receipt (it was made again at every redraw).
    @State private var shareText: String?
    /// Each album's cover (design wave 3, DS-15, `PlanCovers.albums`): the photos the plan added
    /// to it, as the tab "Alben" shows the album. Nil until worked out.
    @State private var covers: [String: PlanCovers.Cover]?
    private var undo: PlanReceipt? { undos.first }
    /// Taken back only in part: the rest can be taken back again (audit 2, 1.6). Not when the
    /// undo only kept an album for the user's photos and the folders around it (Z208): nothing is
    /// open then, and a retry would keep them again.
    private var partlyUndone: Bool { (undo.map { !$0.isSettled } ?? false) && !model.undonePlans.contains(plan.id) }
    /// What the undos kept on purpose for the user's photos (Z204, Z208), named in the header and
    /// in "Rückgängig gemacht".
    private var keptByUndos: [UndoRemainder.Collection] { PlanReceipt.kept(by: undos) }
    @State private var showAllAlbums = false
    @State private var confirmUndo = false
    /// The undo deletes albums or folders: the confirmation says that iOS asks next (P3-07).
    @State private var undoDeletes = false
    /// Albumist reads the albums to see whether the undo deletes any: a spinner beside the
    /// button, and no second tap meanwhile (third review of P3-07, SHOULD-2).
    @State private var askingUndo = false
    /// "Erneut versuchen": the plan with what is missing, opened in the normal review.
    @Environment(Navigator.self) private var navigator: Navigator?
    /// "Fehlendes erneut versuchen" is building its plan: the button waits (a second tap
    /// pushed a second preview), and so does "Rückgängig machen" (the plan would be made from a
    /// library that is being taken back).
    @State private var retrying = false
    /// A plan of "Fehlendes erneut versuchen" that was ready while another tab was chosen:
    /// offered again when this tab shows (`showWaiting()`).
    @State private var waiting: WaitingRetry?

    private struct WaitingRetry {
        let plan: ChangePlan
        let request: PlanRequest
    }
    @State private var nothingToRetry = false
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28
    private let collapsedCount = 12

    var body: some View {
        List {
            if let receipt {
                header(receipt)
                // What stays and why right below "1 Album bleibt", which read as a failure without
                // it (design panel A144, D-47).
                if !receipt.keptCollections.isEmpty { kept(receipt) }
                if ReceiptText.showsChanges(receipt) { changes(receipt) }
                originals(receipt)
                if !receipt.isSettled { problems(receipt) }
                if !receipt.albums.isEmpty { albums(receipt) }
                // Stays at the end, where "Rückgängig machen" was tapped; the header says it too.
                undoSection(receipt)
            }
        }
        .navigationTitle("Änderungen")
        .navigationBarTitleDisplayMode(.inline)
        // Opened from the result, the receipt belongs to it: the App Store rating question
        // waits until the user has left both (`ReviewPrompt`).
        .onAppear {
            ReviewPrompt.shared.screenAppeared()
            showWaiting()
        }
        .onDisappear {
            ReviewPrompt.shared.screenDisappeared()
        }
        // The tab shows again (`Navigator.appearances`): a result that waited is offered now.
        .onChange(of: navigator?.appearances) { showWaiting() }
        .toolbar {
            if receipt != nil, let shareText {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: shareText) {
                        Label("Liste teilen", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        // Reloaded after an undo, also after one that was only partial.
        .task(id: "\(model.undonePlans.contains(plan.id))-\(model.execution.finished?.id.rawValue ?? "")") {
            let loaded = await model.receipt(for: plan)
            // A newer load (after an undo) has started: this older one writes nothing.
            guard !Task.isCancelled else { return }
            receipt = loaded.plan
            undos = loaded.undos
            let inventory = model.inventory
            let kind = kind
            let text = await Task.detached(priority: .userInitiated) {
                ReceiptText.text(loaded.plan, undos: loaded.undos, inventory: inventory, kind: kind)
            }.value
            // A newer load (after an undo) or a closed screen keeps its own text.
            guard !Task.isCancelled else { return }
            shareText = text
        }
        // The albums' covers, worked out off the main thread, again when the facts change (the
        // photos' dates and ranks with them): a photo the analysis finds to be a sensitive
        // document leaves its cover at once.
        .task(id: model.changeCoverInputs([plan])) {
            let made = await model.receiptCovers(for: plan)
            guard !Task.isCancelled else { return }
            covers = made
        }
        .alert("Nichts mehr zu tun", isPresented: $nothingToRetry) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Was gefehlt hat, ist inzwischen erledigt oder das Album gibt es nicht mehr.")
        }
    }

    // MARK: Sections

    /// What the plan did names its receipt: "angelegt", "entfernt" for a removal from "Alben von
    /// Albumist" (or its retry), "rückgängig gemacht" for an undo (review P3-09: "umgesetzt" was
    /// a third word; second review: an undo said "Vollständig angelegt").
    private var kind: PlanReceipt.Kind { PlanReceipt.Kind(plan) }

    /// The state now comes first: a plan that was taken back says so at the top instead of
    /// "Vollständig angelegt" (Fuchs 15.11.: "Finde die Nachricht oben etwas komisch").
    private func header(_ receipt: PlanReceipt) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Group {
                    if undo != nil, !receipt.isUndo {
                        if partlyUndone {
                            Label("Teilweise rückgängig gemacht", systemImage: "arrow.uturn.backward.circle.fill")
                                .foregroundStyle(Theme.tint(for: .documents))
                        } else {
                            // Never "vollständig" when an album stays for the user's photos (Z208).
                            Label(ReceiptText.undone(keptAlbums: keptByUndos.count { !$0.isFolder }),
                                  systemImage: "arrow.uturn.backward.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    } else if receipt.isSettled {
                        Label(ReceiptText.state(kind, of: receipt), systemImage: ReceiptText.settledSymbol(receipt.ending))
                            .foregroundStyle(Theme.accent)
                    } else {
                        Label(ReceiptText.state(kind, of: receipt), systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(Theme.tint(for: .documents))
                    }
                }
                .font(.headline)
                if let undo, !receipt.isUndo {
                    let started = receipt.startedAt.formatted(date: .abbreviated, time: .shortened)
                    Text(ReceiptText.done(kind, on: started))
                        .font(.subheadline).foregroundStyle(.noteText)
                    Text("Rückgängig gemacht am \(undo.startedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.subheadline).foregroundStyle(.noteText)
                } else {
                    Text(receipt.startedAt.formatted(date: .long, time: .shortened))
                        .font(.subheadline).foregroundStyle(.noteText)
                }
                Text("Alle Zahlen hat Albumist danach in deiner Mediathek nachgeprüft.")
                    .font(.footnote).foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Theme.Spacing.xs)
            .accessibilityElement(children: .combine)
        }
    }

    private func changes(_ receipt: PlanReceipt) -> some View {
        Section {
            if receipt.albumsCreated > 0 { row("rectangle.stack.badge.plus", "Neue Alben", receipt.albumsCreated) }
            if receipt.albumsExtended > 0 { row("plus.rectangle.on.rectangle", "Ergänzte Alben", receipt.albumsExtended) }
            if !receipt.createdFolders.isEmpty {
                row("folder.badge.plus", "Neue Ordner", receipt.createdFolders.count, detail: NewFolderLine.text(receipt.newFolders))
            }
            // No row of nothing: "Fotos einsortiert 0" led the receipt of an undo (D-47).
            if receipt.photosAdded > 0 { row("photo", "Fotos einsortiert", receipt.photosAdded) }
            if receipt.assignmentsAdded != receipt.photosAdded { row("square.on.square", "Album-Zuordnungen", receipt.assignmentsAdded) }
            if receipt.renamed > 0 { row("pencil", "Umbenannt", receipt.renamed) }
            if receipt.moved > 0 { row("arrow.right.square", "Verschoben", receipt.moved) }
            if receipt.membershipsRemoved > 0 { row("minus.rectangle", "Aus Alben genommen", receipt.membershipsRemoved) }
            if receipt.containersDeleted > 0 { row("rectangle.stack.badge.minus", "Entfernte Alben und Ordner", receipt.containersDeleted) }
        } header: {
            Text("Das hat Albumist geändert")
        }
    }

    private func originals(_ receipt: PlanReceipt) -> some View {
        Section {
            // What did not happen, in words (design review W1); a number only if it ever did.
            if receipt.originalsDeleted == 0 {
                guarantee(Text("Kein Original gelöscht"))
            } else {
                Text("\(receipt.originalsDeleted) Originale gelöscht")
            }
            if receipt.originalsEdited == 0 {
                guarantee(Text("Kein Original bearbeitet"))
            } else {
                Text("\(receipt.originalsEdited) Originale bearbeitet")
            }
            if receipt.originalCopiesCreated == 0 {
                guarantee(Text("Keine Kopie angelegt"))
            } else {
                Text("\(receipt.originalCopiesCreated) Kopien angelegt")
            }
        } header: {
            Text("Deine Originale")
        } footer: {
            // Two lines (decision 8A): the rows above say that nothing was deleted, edited or copied.
            Text("Albumist ordnet Fotos nur Alben zu. Ein Album verweist nur auf deine Fotos.")
        }
    }

    /// Guided repair (I16): what is missing and why, in plain words, and the ways out:
    /// try the missing part again, take everything back (below), or leave it as it is.
    private func problems(_ receipt: PlanReceipt) -> some View {
        Section {
            if receipt.failedSteps > 0 {
                Text("\(receipt.failedSteps) Schritte konnten nicht ausgeführt werden.")
            }
            if receipt.leftSteps > 0 {
                Text("\(receipt.leftSteps) Schritte hast du nach der Unterbrechung so gelassen.")
            }
            // Not a failure, but not sorted in either: the plan is not complete (audit 2, 7.1).
            if receipt.unavailablePhotos > 0 {
                Text("\(receipt.unavailablePhotos) \(receipt.unavailablePhotos.formatted()) Fotos waren beim Anlegen nicht mehr in deiner Mediathek und wurden nicht einsortiert.")
            }
            ForEach(StepProblemText.texts(receipt.problems), id: \.self) { text in
                Label(text, systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(.noteText)
            }
            if receipt.unconfirmedSteps > 0 {
                Text("\(receipt.unconfirmedSteps) Schritte konnte Albumist in der Mediathek nicht nachprüfen. Sie zählen hier nicht mit.")
                    .font(.subheadline).foregroundStyle(.noteText)
            }
            if canRepair(receipt) {
                Button {
                    retry()
                } label: {
                    Label("Fehlendes erneut versuchen", systemImage: "arrow.clockwise")
                }
                .disabled(model.execution.isRunning || retrying)
                .accessibilityIdentifier("receipt.retry")
            }
            DiagnosticShareRow()
        } header: {
            Text("Nicht erledigt")
        } footer: {
            if canRepair(receipt) {
                // Two lines, the rest behind "Mehr erfahren" (decision 8A).
                LearnMore(short: Text("Erneut versuchen legt nur an, was fehlt."),
                          full: Text("Erneut versuchen legt nur an, was fehlt; nichts wird doppelt angelegt, und du siehst vorher, was passiert. Du kannst es auch so lassen: Das Erledigte bleibt, und die fehlenden Fotos schlägt Albumist bei der nächsten Analyse wieder vor."),
                          title: Text("Fehlendes erneut versuchen"))
            }
        }
    }

    /// What was kept on purpose to protect the user's photos (Z208): each album and folder by
    /// name, then why. Not under "Nicht erledigt": nothing is left to do or to try again.
    private func kept(_ receipt: PlanReceipt) -> some View {
        Section {
            ReceiptKeptLines(kept: receipt.keptCollections, reasons: receipt.keptReasons)
        } header: {
            Text("Zum Schutz deiner Fotos behalten")
        }
    }

    /// Makes the plan of what is missing; the button waits meanwhile.
    private func retry(attempt: Int = 1) {
        waiting = nil
        retrying = true
        let request = PlanRequest(model: model, navigator: navigator)
        Task {
            let said = model.message
            let missing = await model.retryPlan(for: plan)
            retrying = false
            guard let missing else {
                // Not "Nichts mehr zu tun" when the app said why (an album that may still land).
                if model.message == said, navigator?.isShowing(request.mark) == true { nothingToRetry = true }
                return
            }
            offer(WaitingRetry(plan: missing, request: request), attempt: attempt)
        }
    }

    /// A plan of "Fehlendes erneut versuchen" that is ready, or that waited for this tab, with
    /// the same checks both times (`PlanRequest`): pushed onto the stack's path (`AppScreen`) if
    /// it is still current; kept while another tab is chosen; made again once when the album
    /// list changed meanwhile and the plan can still be completed (a second change says Albumist
    /// is busy); dropped when the user went elsewhere on this stack. Never pushed twice:
    /// `waiting` holds it only while it is not shown.
    private func offer(_ ready: WaitingRetry, attempt: Int) {
        switch ready.request.verdict(model: model, navigator: navigator) {
        case .show:
            Navigator.push(.prebuiltPlan(PlanToken(ready.plan)), on: navigator, ifStill: ready.request.mark)
        case .wait:
            waiting = ready
        case .gone:
            break
        case .busy:
            model.message = .busy
        case .stale:
            if attempt > 1 {
                model.message = .busy
            } else if let receipt, canRepair(receipt) {
                retry(attempt: attempt + 1)
            }
            // Otherwise the plan was taken back meanwhile: the receipt says so.
        }
    }

    /// The tab shows again: a plan that was ready meanwhile is offered now.
    private func showWaiting() {
        guard let ready = waiting, navigator?.showing == true else { return }
        waiting = nil
        offer(ready, attempt: 1)
    }

    /// Only plans that changed the library and were not taken back can be completed.
    private func canRepair(_ receipt: PlanReceipt) -> Bool {
        !receipt.isUndo && receipt.failedSteps + receipt.leftSteps > 0 && !model.undonePlans.contains(plan.id)
            && plan.steps.contains { $0.state.canBeRetried }
    }

    private func albums(_ receipt: PlanReceipt) -> some View {
        let visible = showAllAlbums ? receipt.albums : Array(receipt.albums.prefix(collapsedCount))
        return Section {
            ForEach(visible) { album in
                ReceiptAlbumRow(album: album, title: title(album), kind: kind, cover: cover(album))
            }
            if receipt.albums.count > collapsedCount {
                Button {
                    withAnimation(.smooth(duration: 0.3)) { showAllAlbums.toggle() }
                } label: {
                    if showAllAlbums {
                        Text("Weniger anzeigen")
                    } else {
                        Text("Alle \(receipt.albums.count) Alben anzeigen")
                    }
                }
            }
        } header: {
            Text("Alben")
        } footer: {
            if undo != nil {
                Text("So sah es beim Anlegen aus. Was davon rückgängig gemacht wurde, steht unten unter „Rückgängig gemacht“.")
            } else {
                Text("Namen wie beim Anlegen. Was du danach in Fotos geändert hast, respektiert Albumist.")
            }
        }
    }

    @ViewBuilder
    private func undoSection(_ receipt: PlanReceipt) -> some View {
        if let undo {
            let deleted = undos.reduce(0) { $0 + $1.containersDeleted }
            let removed = undos.reduce(0) { $0 + $1.membershipsRemoved }
            Section {
                Text(undo.startedAt.formatted(date: .long, time: .shortened))
                if deleted > 0 { row("rectangle.stack.badge.minus", "Entfernte Alben und Ordner", deleted) }
                if removed > 0 { row("minus.rectangle", "Aus Alben genommen", removed) }
                if partlyUndone {
                    Text("Nicht alles ließ sich rückgängig machen. Du kannst es noch einmal versuchen oder es so lassen.")
                        .font(.subheadline).foregroundStyle(.noteText)
                    // Why, in words the user can act on (first iPhone test, 15.11.).
                    ForEach(StepProblemText.texts(undo.problems), id: \.self) { text in
                        Label(text, systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(.noteText)
                    }
                    ReceiptKeptLines(kept: keptByUndos, reasons: undos.flatMap(\.keptReasons))
                    askingFirst(Button(role: .destructive) { askUndo() } label: {
                        Text("Rest rückgängig machen").checkingBeside(askingUndo)
                    }
                        .disabled(model.execution.isRunning || retrying || askingUndo)
                        .accessibilityIdentifier("receipt.undoRest"))
                } else {
                    if !undo.isSettled {
                        Text("Was Albumist nicht rückgängig machen konnte, bleibt, wie es ist.")
                            .font(.footnote).foregroundStyle(.noteText)
                    }
                    // What the undo kept for the user's photos, by name and why (Z208): before, only the sentence above.
                    ReceiptKeptLines(kept: keptByUndos, reasons: undos.flatMap(\.keptReasons))
                }
            } header: {
                Text("Rückgängig gemacht")
            } footer: {
                if partlyUndone {
                    Text("Macht nur rückgängig, was noch von Albumist ist. Was du inzwischen selbst geändert hast, bleibt.")
                }
            }
        } else if PlanReceipt.offersUndo(plan, undone: model.undonePlans.contains(plan.id)) {
            Section {
                askingFirst(Button(role: .destructive) { askUndo() } label: {
                    Text("Rückgängig machen").checkingBeside(askingUndo)
                }
                    .disabled(model.execution.isRunning || retrying || askingUndo)
                    .accessibilityIdentifier("receipt.undo"))
            } footer: {
                Text("Entfernt nur die neuen Alben und Zuordnungen dieser Änderungen. Deine Fotos bleiben.")
            }
        }
    }

    /// The question before an undo, on the button that asks it, where its tip points (Z338); the page shows one of the two.
    private func askingFirst(_ button: some View) -> some View {
        button.confirmationDialog(UndoQuestion.title(rest: partlyUndone), isPresented: $confirmUndo, titleVisibility: .visible) {
            Button(role: .destructive) {
                Task {
                    await model.undo(plan)
                    await model.refreshDerived()
                }
            } label: {
                UndoQuestion.button(rest: partlyUndone)
            }
        } message: {
            DeleteQuestionNote.message(UndoQuestion.note(rest: partlyUndone), deletes: undoDeletes)
        }
    }

    /// "Rückgängig machen" and "Rest rückgängig machen" ask first, and say whether iOS asks too
    /// (from the albums read fresh from Photos, a moment after the tap).
    private func askUndo() {
        guard !askingUndo else { return }
        askingUndo = true
        Task {
            // Full access first: not "not possible" after the dialog was confirmed.
            guard await model.changesHaveFullAccess() else { askingUndo = false; return }
            undoDeletes = await model.undoDeletesCollections(plan)
            askingUndo = false
            confirmUndo = true
        }
    }

    // MARK: Parts

    /// An album that is no longer in the library keeps the name it had when the plan ran.
    private func title(_ album: PlanReceipt.Album) -> String {
        if !album.title.isEmpty { return album.title }
        return String(localized: "Album")
    }

    /// The album's cover (`PlanCovers`): nil while the covers are worked out; none to try for an
    /// album the plan added no photos to.
    private func cover(_ album: PlanReceipt.Album) -> PlanCovers.Cover? {
        covers.map { $0[album.id] ?? PlanCovers.Cover(ids: [], hidden: false) }
    }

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

    private func guarantee(_ text: Text) -> some View {
        Label {
            text
        } icon: {
            Image(systemName: "checkmark.shield.fill").foregroundStyle(Theme.accent)
        }
    }
}

/// One album of the receipt: its cover (design wave 3, DS-15: the photos the plan added to it, as
/// the tab "Alben" shows the album, larger than the 44 pt picture of before), its name and folder,
/// and what the plan did to it ("Neu" with "16 Fotos", "Ergänzt" with "+16 Fotos", "−3 Fotos").
/// What the plan did stands under the name, so the larger cover leaves the name its width on the
/// smallest iPhone. One element for VoiceOver; the cover is decoration.
private struct ReceiptAlbumRow: View {
    let album: PlanReceipt.Album
    let title: String
    /// What the plan did (`PlanReceipt.Kind`): "Nicht vollständig entfernt" after a removal,
    /// "Nicht vollständig rückgängig gemacht" after an undo.
    let kind: PlanReceipt.Kind
    /// The photos its cover tries (`PlanCovers.albums`); nil while they are worked out.
    let cover: PlanCovers.Cover?

    var body: some View {
        AdaptiveStack(spacing: Theme.Spacing.m) {
            coverView
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).compactLineLimit(2)
                if !album.folderPath.isEmpty {
                    Text(album.folderPath.joined(separator: " › "))
                        .font(.footnote).foregroundStyle(.noteText).compactLineLimit(2)
                }
                // Side by side where they fit ("Neu" with "16 Fotos"), else one below the other.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                        badge
                        counts
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        badge
                        counts
                    }
                }
                if album.failed {
                    Text(ReceiptText.albumNotComplete(kind)).font(.footnote).foregroundStyle(Theme.tint(for: .documents))
                } else if album.unconfirmed {
                    Text("Nicht nachgeprüft").font(.footnote).foregroundStyle(.noteText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var coverView: some View {
        if album.added > 0 {
            // The photos the plan added; "Vorschau ausgeblendet" when every one is a sensitive
            // document, the symbol once it is clear there is no photo to try (only screenshots).
            AlbumRowCover(ids: cover?.ids ?? [], hidesPreview: cover?.hidden ?? false,
                          placeholderSymbol: cover == nil ? nil : "rectangle.stack")
        } else {
            // Nothing added (photos taken out, the album removed): its symbol, as before.
            AlbumRowCover(ids: [], placeholderSymbol: album.change == .deleted && !album.kept ? "rectangle.stack.badge.minus" : "rectangle.stack")
        }
    }

    /// The photos the plan added to the album and took out of it.
    @ViewBuilder
    private var counts: some View {
        if album.added > 0 {
            // A new album holds its photos: "16 Fotos" beside "Neu", as the preview says it;
            // "+16" is for photos added to an album that was there.
            if album.change == .created {
                Text("\(album.added) \(album.added.formatted()) Fotos").font(.footnote).foregroundStyle(.noteText).monospacedDigit()
            } else {
                Text("+\(album.added) \(album.added.formatted()) Fotos").font(.footnote).foregroundStyle(.noteText).monospacedDigit()
            }
        }
        if album.removed > 0 {
            Text("−\(album.removed) \(album.removed.formatted()) Fotos").font(.footnote).foregroundStyle(.noteText).monospacedDigit()
        }
    }

    @ViewBuilder
    private var badge: some View {
        if album.kept {
            // Was to go and stays for the user's photos (Z208): not "Entfernt".
            Text("Behalten").font(.caption.weight(.semibold)).foregroundStyle(.noteText)
        } else {
            changeBadge
        }
    }

    @ViewBuilder
    private var changeBadge: some View {
        switch album.change {
        case .created:
            Text("Neu").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
        case .adopted:
            Text("Übernommen").font(.caption.weight(.semibold)).foregroundStyle(.noteText)
        case .extended:
            Text("Ergänzt").font(.caption.weight(.semibold)).foregroundStyle(.noteText)
        case .reduced:
            Text("Fotos herausgenommen").font(.caption.weight(.semibold)).foregroundStyle(.noteText)
        case .deleted:
            Text("Entfernt").font(.caption.weight(.semibold)).foregroundStyle(.noteText)
        }
    }
}

/// What stays on purpose for the user's photos (Z208), as the app's message after an undo says it:
/// each album and folder by name, then why (`StepProblemText`). Nothing when nothing was kept.
struct ReceiptKeptLines: View {
    var kept: [UndoRemainder.Collection]
    var reasons: [String]

    var body: some View {
        if !kept.isEmpty {
            ForEach(kept, id: \.id) { collection in
                Label(ReceiptText.stays(collection), systemImage: collection.isFolder ? "folder" : "rectangle.stack")
                    .font(.subheadline)
            }
            ForEach(StepProblemText.texts(reasons), id: \.self) { text in
                Text(text).font(.footnote).foregroundStyle(.noteText)
            }
        }
    }
}

/// The receipt as plain text for "Beleg teilen": numbers and album names, no photos.
enum ReceiptText {
    /// The state at the top of the receipt and of its shared text: everything done, something
    /// open, or done except what stays for the user's photos (Z208, never "vollständig").
    static func state(_ kind: PlanReceipt.Kind, of receipt: PlanReceipt) -> String {
        switch (kind, receipt.ending) {
        case (.created, .complete): String(localized: "Vollständig angelegt")
        case (.removed, .complete): String(localized: "Vollständig entfernt")
        case (.undone, .complete): String(localized: "Vollständig rückgängig gemacht")
        // A change that only creates albums never keeps one on purpose.
        case (.created, .partly), (.created, .keptOnPurpose): String(localized: "Teilweise angelegt")
        case (.removed, .partly): String(localized: "Teilweise entfernt")
        case (.undone, .partly): String(localized: "Teilweise rückgängig gemacht")
        case (.removed, .keptOnPurpose): removed(keptAlbums: receipt.keptAlbums)
        case (.undone, .keptOnPurpose): undone(keptAlbums: receipt.keptAlbums)
        }
    }

    /// The header's symbol of a settled change: the seal only for a complete one; one that kept an
    /// album on purpose to protect the user's photos (Z208) has the shield, not the seal of
    /// "Vollständig angelegt" (design panel A144, D-47: "Rückgängig gemacht, 1 Album bleibt" under
    /// the seal read as a success, and as something gone wrong without the reason).
    static func settledSymbol(_ ending: PlanReceipt.Ending) -> String {
        ending == .keptOnPurpose ? "checkmark.shield.fill" : "checkmark.seal.fill"
    }

    /// Whether "Das hat Albumist geändert" has a row: never a section of nothing, nor a row of 0.
    static func showsChanges(_ receipt: PlanReceipt) -> Bool {
        receipt.albumsCreated > 0 || receipt.albumsExtended > 0 || !receipt.createdFolders.isEmpty || receipt.photosAdded > 0
            || receipt.assignmentsAdded != receipt.photosAdded || receipt.renamed > 0 || receipt.moved > 0
            || receipt.membershipsRemoved > 0 || receipt.containersDeleted > 0
    }

    /// A removal that kept albums for the user's photos (Z208): "Entfernt, 1 Album bleibt".
    static func removed(keptAlbums: Int) -> String {
        keptAlbums > 0 ? String(localized: "Entfernt, \(keptAlbums) \(keptAlbums.formatted()) Alben bleiben") : String(localized: "Entfernt")
    }

    /// An undo, not in part: "Rückgängig gemacht", and the albums that stay for the user's photos
    /// (Z208): "Rückgängig gemacht, 1 Album bleibt".
    static func undone(keptAlbums: Int) -> String {
        keptAlbums > 0 ? String(localized: "Rückgängig gemacht, \(keptAlbums) \(keptAlbums.formatted()) Alben bleiben")
            : String(localized: "Rückgängig gemacht")
    }

    /// One album or folder that stays in Photos, by its path: the app's message after an undo
    /// (`AppModel.remainderMessage`) and the receipt name it alike.
    static func stays(_ collection: UndoRemainder.Collection) -> String {
        let name = (collection.folderPath + [collection.title]).joined(separator: " › ")
        return collection.isFolder ? String(localized: "Der Ordner „\(name)“ bleibt in Fotos.")
            : String(localized: "Das Album „\(name)“ bleibt in Fotos.")
    }

    /// What stays on purpose for the user's photos (Z208), as lines: each album and folder, then why.
    static func keptLines(_ kept: [UndoRemainder.Collection], reasons: [String]) -> [String] {
        kept.isEmpty ? [] : kept.map(stays) + StepProblemText.texts(reasons)
    }

    /// When the plan did its work, above "Rückgängig gemacht am …" of a later undo.
    static func done(_ kind: PlanReceipt.Kind, on date: String) -> String {
        switch kind {
        case .created: String(localized: "Angelegt am \(date)")
        case .removed: String(localized: "Entfernt am \(date)")
        case .undone: String(localized: "Rückgängig gemacht am \(date)")
        }
    }

    /// An album row whose step failed.
    static func albumNotComplete(_ kind: PlanReceipt.Kind) -> String {
        switch kind {
        case .created: String(localized: "Nicht vollständig angelegt")
        case .removed: String(localized: "Nicht vollständig entfernt")
        case .undone: String(localized: "Nicht vollständig rückgängig gemacht")
        }
    }

    /// `undos`: the undos of the plan, newest first.
    static func text(_ receipt: PlanReceipt, undos: [PlanReceipt], inventory: CollectionInventory, kind: PlanReceipt.Kind = .created) -> String {
        var lines: [String] = []
        lines.append(String(localized: "Albumist – Änderungen"))
        lines.append(receipt.startedAt.formatted(date: .long, time: .shortened))
        lines.append(state(kind, of: receipt))
        lines.append("")
        func add(_ label: String.LocalizationValue, _ value: Int, always: Bool = false) {
            if always || value > 0 { lines.append("\(String(localized: label)): \(value.formatted())") }
        }
        add("Neue Alben", receipt.albumsCreated)
        add("Ergänzte Alben", receipt.albumsExtended)
        add("Neue Ordner", receipt.createdFolders.count)
        add("Fotos einsortiert", receipt.photosAdded, always: true)
        add("Nicht mehr in der Mediathek", receipt.unavailablePhotos)
        add("Aus Alben genommen", receipt.membershipsRemoved)
        add("Entfernte Alben und Ordner", receipt.containersDeleted)
        // As on screen: what did not happen in words, a number only if it did (W1).
        lines.append(receipt.originalsDeleted == 0 ? String(localized: "Kein Original gelöscht")
                     : "\(String(localized: "Originale gelöscht")): \(receipt.originalsDeleted.formatted())")
        lines.append(receipt.originalsEdited == 0 ? String(localized: "Kein Original bearbeitet")
                     : "\(String(localized: "Originale bearbeitet")): \(receipt.originalsEdited.formatted())")
        lines.append(receipt.originalCopiesCreated == 0 ? String(localized: "Keine Kopie angelegt")
                     : "\(String(localized: "Kopien angelegt")): \(receipt.originalCopiesCreated.formatted())")
        if !receipt.albums.isEmpty {
            lines.append("")
            lines.append(String(localized: "Alben"))
            for album in receipt.albums {
                let path = (album.folderPath + [album.title.isEmpty ? String(localized: "Album") : album.title]).joined(separator: " › ")
                var detail: [String] = []
                if album.added > 0 { detail.append("+" + album.added.formatted()) }
                if album.removed > 0 { detail.append("−" + album.removed.formatted()) }
                lines.append("• \(path)" + (detail.isEmpty ? "" : " (\(detail.joined(separator: ", ")))"))
            }
        }
        // As on screen: what stays for the user's photos, by name and why (Z208).
        let kept = keptLines(receipt.keptCollections, reasons: receipt.keptReasons)
        if !kept.isEmpty { lines += [""] + kept }
        if let undo = undos.first {
            lines.append("")
            lines.append(String(localized: "Rückgängig gemacht: \(undo.startedAt.formatted(date: .long, time: .shortened))"))
            lines += keptLines(PlanReceipt.kept(by: undos), reasons: undos.flatMap(\.keptReasons))
        }
        return lines.joined(separator: "\n")
    }
}

/// The question before an undo, the same on the receipt and on a history row (second check of
/// U-12). `rest`: the plan was taken back in part before, so the rest is taken back.
enum UndoQuestion {
    static func title(rest: Bool) -> Text {
        rest ? Text("Den Rest rückgängig machen?") : Text("Diese Änderungen rückgängig machen?")
    }

    static func button(rest: Bool) -> Text {
        rest ? Text("Rest rückgängig machen") : Text("Rückgängig machen")
    }

    static func note(rest: Bool) -> Text {
        // Empty folders of Albumist go too, also those of an earlier change (E30-23, draft A102).
        rest ? Text("Macht nur rückgängig, was noch von Albumist ist. Was du inzwischen selbst geändert hast, bleibt.")
            : Text("Alben, Zuordnungen und leere Ordner von Albumist werden entfernt.")
    }
}

/// The second line of "Neue Ordner" in the preview and on the receipt (draft A102, 2.12.2026):
/// „„Reisen“ und darin „Thailand““. More than three names in one place say how many more:
/// „„Reisen“ und darin „Thailand“, „Italien“ und 12 weitere“.
enum NewFolderLine {
    static func text(_ groups: [NewFolderGroup]) -> String? {
        guard !groups.isEmpty else { return nil }
        return list(groups.map { group -> String in
            let title = String(localized: "„\(group.title)“")
            guard !group.inside.isEmpty else { return title }
            let inside = list(group.inside.map { String(localized: "„\($0)“") })
            return String(localized: "\(title) und darin \(inside)")
        })
    }

    private static func list(_ names: [String]) -> String {
        guard names.count > 3 else { return names.formatted(.list(type: .and)) }
        let shown = Array(names.prefix(2)) + [String(localized: "\(names.count - 2) weitere")]
        return shown.formatted(.list(type: .and))
    }
}
