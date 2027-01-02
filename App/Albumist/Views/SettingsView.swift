import SwiftUI
import AlbumistCore
import AlbumistEngine

/// Settings (prompt §17): how far sorting and the analysis are (`LibraryStatusSection`, E30-134), the library, areas, naming,
/// privacy, about. "Verlauf und Rückgängig" and Albumist's albums are in the tab "Alben" (design 5C).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.settingsHead) private var head
    @State private var confirmReset = false
    @State private var redeeming = false
    @State private var rejectedCount = 0
    @State private var confirmTripReset = false
    /// The sheet of the first section's rows ("Sortiert", "Analyse").
    @State private var statusSheet: LibraryStatusSheet?
    /// "Was zählt, ändern" in the sheet "Sortiert" was tapped: once the sheet is gone, "Zählt als sortiert" comes on screen.
    @State private var goesToCounting = false
    /// Counts the requests to bring "Zählt als sortiert" on screen.
    @State private var countingRequests = 0

    var body: some View {
        ScrollViewReader { proxy in
            form
                .onChange(of: countingRequests) { showCounting(proxy) }
                .sheet(item: $statusSheet, onDismiss: {
                    guard goesToCounting else { return }
                    goesToCounting = false
                    countingRequests += 1
                }, content: { sheet in
                    switch sheet {
                    case .sorted: SortedSheet(model: model) { goesToCounting = true }.sheetSize(.short)
                    case .analysis: AnalysisSummarySheet().sheetSize(.short)
                    }
                })
        }
    }

    private var form: some View {
        @Bindable var model = model
        return Form {
            if let head { Section {} header: { head } }
            LibraryStatusSection(sheet: $statusSheet) { countingRequests += 1 }

            Section {
                Picker("Albumist arbeitet mit", selection: scopeYear) {
                    Text("Ganze Mediathek").tag(Int?.none)
                    ForEach(scopeYears, id: \.self) { year in
                        Text("Nur \(String(year))").tag(Int?.some(year))
                    }
                }
                .adaptivePickerStyle()
            } header: {
                Text("Mediathek")
            } footer: {
                Text("Mit einem Jahr geht es schneller: Albumist analysiert dann nur diese Fotos und macht nur dafür Vorschläge.")
            }

            JourneySettingsSection()

            // Where the user lives, former homes and other places that are not trips (also the
            // places answered with "Ja, hier bin ich öfter").
            Section {
                HomeSettingsRow()
            } footer: {
                Text("Wo du wohnst und welche Orte keine Reisen sind.")
            }

            Section {
                ForEach(OrganizationArea.available) { area in
                    Toggle(isOn: areaBinding(area, \.enabledAreas)) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(area.title)
                                if area == .trips {
                                    Text("Jede Reise wird ein Album im Ordner ihres Landes.")
                                        .font(.footnote)
                                        .foregroundStyle(.noteText)
                                }
                            }
                        } icon: {
                            Image(systemName: area.symbol).foregroundStyle(area.tint)
                        }
                        .symbolAboveRowWords()
                    }
                    if area == .places && model.settings.enabledAreas.contains(.places) {
                        PlaceAlbumSwitches()
                    }
                }
            } header: {
                Text("Bereiche")
            } footer: {
                Text("Nur eingeschaltete Bereiche bekommen Vorschläge.")
            }

            // Says what the second list of areas is for (W16: it read like the first one again).
            Section {
                ForEach(OrganizationArea.available.filter { model.settings.enabledAreas.contains($0) }) { area in
                    Toggle(isOn: areaBinding(area, \.primaryAreas)) { Text(area.title) }
                        .id(CountingRow(area: area))
                        .accessibilityIdentifier("settings.counts")
                }
            } header: {
                Text("Zählt als sortiert")
            } footer: {
                Text("Sortiert heißt: in allen Alben, in die das Foto gehört. Nur eingeschaltete Bereiche zählen.")
            }

            Section("Alben") {
                Picker("Sprache der Albumnamen", selection: $model.settings.pickedTitleLanguage) {
                    Text("Deutsch").tag(TitleLanguage.german)
                    Text("Englisch").tag(TitleLanguage.english)
                }
                .adaptivePickerStyle()
                LabeledContent {
                    TextField("Kein Ordner", text: $model.settings.rootFolderTitle)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                } label: {
                    // Wraps at the largest text sizes, whatever the row proposes: it was cut to
                    // one line there ("Ordner für ne…", UI run 44862187776).
                    Text("Ordner für neue Alben")
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("settings.rootFolder.label")
                }
                .labeledContentStyle(FieldRowStyle())
                Toggle("Foto in mehreren Alben erlauben", isOn: $model.settings.allowMultipleAssignments)
            }

            FilmSoundSection()

            TripReminderSection()

            Section {
                Toggle("Ausgeblendete Fotos einbeziehen", isOn: $model.settings.privacy.includeHiddenAssets)
                // What is missing without it, under the switch: the access page of the first start asks nothing about places
                // any more (E30-98), so this is the place that says it.
                Toggle(isOn: $model.settings.privacy.allowOnlineGeocoding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Orte online genauer bestimmen")
                        Text("Für Städte, Karte und Reise-Filme. Ausgeschaltet geht kein Ort an Apple, gefundene Städte bleiben.")
                            .font(.footnote)
                            .foregroundStyle(.noteText)
                    }
                }
                // What it loads, under the switch it belongs to (U-08: nine lines in the footer).
                Toggle(isOn: $model.settings.privacy.allowNetworkForAnalysis) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Screenshots aus iCloud laden")
                        Text("Nur Screenshots und Dokumente, nie Videos. Standardmäßig nur im WLAN.")
                            .font(.footnote)
                            .foregroundStyle(.noteText)
                    }
                }
                if model.settings.privacy.allowNetworkForAnalysis {
                    Toggle("Auch über Mobilfunk", isOn: $model.settings.privacy.allowCellularDownloads)
                }
            } header: {
                Text("Datenschutz")
            } footer: {
                // One line on every iPhone, the whole sentence behind "Mehr erfahren" (I-01, Fuchs'
                // iPhone 2.12.: "zu lange und unverständlich"; decision 8A).
                LearnMore(short: Text("Kein Foto wird hochgeladen."),
                          full: Text("Die Analyse läuft immer auf deinem Gerät. Für Ortsnamen und Reise-Filme schickt iOS Aufnahmeorte (nur Koordinaten und die Sprache der Ortsnamen) an Apples Kartendienst, nie ein Foto. Weltkugel, Karte und Reise-Filme laden Kartenbilder von Apple, nur für die Gegend, die du ansiehst oder gleich siehst."),
                          title: Text("Datenschutz"))
            }

            if rejectedCount > 0 {
                Section {
                    Button("Abgelehnte Vorschläge wieder zeigen") {
                        Task {
                            await model.restoreRejectedProposals()
                            rejectedCount = 0
                        }
                    }
                } footer: {
                    Text("\(rejectedCount) Vorschläge hast du mit „Nicht jetzt“ beiseitegelegt. Sie erscheinen nach der nächsten Analyse wieder.")
                }
            }

            // Reise-Werkstatt (I07): the user's own splits and merges, and the way back.
            if model.tripCorrections.changeCount > 0 {
                Section {
                    LabeledContent("Selbst geteilt oder zusammengelegt", value: model.tripCorrections.changeCount.formatted())
                    Button("Reisen wieder automatisch erkennen") { confirmTripReset = true }
                        // Grey while an analysis runs or albums are made; the footer says why.
                        .disabled(model.tripChangeWait != nil)
                        .tripChangeWaitHint(model.tripChangeWait)
                        .accessibilityIdentifier("settings.resetTrips")
                        .confirmationDialog("Reisen wieder automatisch erkennen?", isPresented: $confirmTripReset, titleVisibility: .visible) {
                            Button("Automatisch erkennen") { Task { await model.resetTripCorrections() } }
                        } message: {
                            // During a Pause the reset starts the analysis again (decision 18.11.2026).
                            if model.analysis.isPausedByUser {
                                Text("Albumist vergisst, welche Reisen du geteilt oder zusammengelegt hast. Schon angelegte Alben bleiben, wie sie sind. Die pausierte Analyse läuft dann weiter.")
                            } else {
                                Text("Albumist vergisst, welche Reisen du geteilt oder zusammengelegt hast. Schon angelegte Alben bleiben, wie sie sind.")
                            }
                        }
                } header: {
                    Text("Reisen")
                } footer: {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        TripChangeWaitNote(identifier: "settings.resetTripsBusyNote")
                        Text("Albumist hält sich an deine Änderungen, auch bei jeder neuen Analyse.")
                    }
                }
            }

            Section {
                Button("Analyse neu aufbauen", role: .destructive) { confirmReset = true }
            } footer: {
                Text("Löscht nur Albumists eigene Analyse. Deine Fotos und Alben bleiben, wie sie sind.")
            }

            purchaseSection

            SamplePhotosSection()

            #if targetEnvironment(simulator)
            Section {
                DemoLibraryCard().listRowInsets(EdgeInsets())
            }
            #endif

            Section {
                SelfCheckRow()
            } footer: {
                Text("Albumist prüft nach jeder vollständigen Analyse sein eigenes Ergebnis.")
            }

            Section {
                // Where the app speaks of itself: its own sign (the Glass Stack, as on the
                // welcome page and in the purchase sheet; DS-11), never on content.
                HStack(spacing: Theme.Spacing.m) { // Design W3 H13: app icon
                    AppIconImage(side: typeSize.isAccessibilitySize ? 64 : 48)
                    Text(verbatim: AppInfo.name)
                        .font(.headline)
                }
                .padding(.vertical, Theme.Spacing.xs)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("settings.about.app") // Design W3 H13: UI test 4 finds the row by it
                NavigationLink("Datenschutz") { PrivacyView() }
                LabeledContent("Version", value: AppInfo.version)
                    .modifier(HiddenSettingsHold()) // five taps or a hold show the hidden section below
                    .accessibilityIdentifier("settings.about.version")
                DiagnosticShareRow()
                Text("Karten: Natural Earth. Erde: NASA. Beides gemeinfrei. Ortsnamen online: Apple.")
                    .font(.footnote).foregroundStyle(.noteText)
                DepthModelLicenseRow()
                LandHeightsCreditsRow()
                FilmSoundCreditsRow()
            } header: {
                Text("Über")
            } footer: {
                Text("Die Diagnose enthält nur Zustände, Zahlen und erfundene Beispiele, keine Fotos, Albumnamen oder Orte. Du siehst den Text vor dem Senden.")
            }

            #if ALBUMIST_OWNER
            VoyageSection()
            #endif
            #if ALBUMIST_OWNER
            SunWidgetSection()
            #endif
            #if ALBUMIST_OWNER
            OwnerCheckSection()
            #endif
            #if ALBUMIST_OWNER
            OwnWorldSection()
            #endif
            // Hidden (E30-86): the test unlock of Fuchs' own builds; the film's switch went with E30-94, the drafts' with E30-100.
            TestUnlockSection()
        }
        .onPageGround()
        // The trip reset greys and its note comes and goes with the run, without a jump.
        .animation(reduceMotion ? nil : .smooth, value: model.tripChangeWait)
        .navigationTitle("Einstellungen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { done }
        .onChange(of: model.settings) { model.saveSettings() }
        .task { rejectedCount = await model.rejectedProposalCount() }
        .confirmationDialog("Analyse neu aufbauen?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Neu aufbauen", role: .destructive) {
                Task {
                    // Refused during a change in "Dein Zuhause": only the busy message, no run.
                    if await model.resetAnalysis() {
                        model.startAnalysis(cause: .tap)
                    }
                }
            }
        } message: {
            Text("Die Analyse läuft danach noch einmal über alle Fotos, mit denen Albumist arbeitet.")
        }
    }
}

extension SettingsView {
    @ToolbarContentBuilder
    private var done: some ToolbarContent {
        if head == nil {
            ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() }.accessibilityIdentifier("settings.done") }
        }
    }
}

extension EnvironmentValues {
    /// A page of a stack that shows the settings gives them its own head, and has its own way back; nil: the sheet as it always was.
    @Entry var settingsHead: AnyView?
    /// A page that keeps its one colour for itself: its rows have their words alone, their values in grey, and their ring, check mark and
    /// links in the letters' colour (`rowAccent`). False: symbols and the app's accent, as everywhere.
    @Entry var quietRows = false
}

extension View {
    /// The colour of a settings row's check mark or link: the app's accent, on a quiet page (`quietRows`) the letters'.
    func rowAccent() -> some View { modifier(RowAccent()) }
}

private struct RowAccent: ViewModifier {
    @Environment(\.quietRows) private var isQuiet

    func body(content: Content) -> some View { content.foregroundStyle(isQuiet ? Color.primary : Theme.accent) }
}

// The settings' bindings, outside the view's body.
extension SettingsView {
    /// A switch of "Zählt als sortiert": the list of areas above it has the same areas.
    private struct CountingRow: Hashable {
        var area: OrganizationArea
    }

    /// Brings the switches of "Zählt als sortiert" on screen, or, with no area on at all, those of "Bereiche".
    private func showCounting(_ proxy: ScrollViewProxy) {
        let first = OrganizationArea.available.first { model.settings.enabledAreas.contains($0) }
        withAnimation(reduceMotion ? nil : .smooth) {
            if let first {
                proxy.scrollTo(CountingRow(area: first), anchor: .center)
            } else if let area = OrganizationArea.available.first {
                proxy.scrollTo(area.id, anchor: .center)
            }
        }
    }

    /// The full version: bought, not read from the App Store yet, or what is still free and the ways to buy it.
    private var purchaseSection: some View {
        Section("Vollversion") {
            if purchases.isUnlocked {
                Label("Freigeschaltet", systemImage: "checkmark.seal.fill").rowAccent()
            } else if !purchases.hasReadEntitlements {
                // Not read yet (KAUF-02): no counts and no purchase, so a buyer never reads "noch 0 von 3".
                Text("Albumist fragt den App Store noch, ob du die Vollversion hast.")
                    .foregroundStyle(.noteText)
                    .accessibilityIdentifier("settings.purchaseNotRead")
                Button("Kauf wiederherstellen") { Task { await purchases.restore() } }
                    .disabled(purchases.isPurchasing)
            } else {
                // What is still free without the purchase (E30-21): the films on this iPhone, and the albums.
                LabeledContent {
                    Text("noch \(purchases.remainingFreeFilms) von \(FreeFilmLedger.limit) kostenlos")
                } label: {
                    Text("Reisen als Film")
                }
                .accessibilityIdentifier("settings.freeFilms")
                LabeledContent {
                    Text("noch \(purchases.remainingFreeAlbums) von \(Purchases.freeAlbumLimit) kostenlos")
                } label: {
                    Text("Alben")
                }
                .accessibilityIdentifier("settings.freeAlbums")
                UnlockButton() // without a price: "Preis wird geladen …", not tappable (W7)
                    // The line under it began at the words beside the spinner and stayed there once the price had come (A229).
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                Button("Kauf wiederherstellen") { Task { await purchases.restore() } }
                    .disabled(purchases.isPurchasing)
                Button("Code einlösen") { redeeming = true }
                if let error = purchases.lastError {
                    ErrorNote(text: error, event: purchases.errorEvents, source: .purchases)
                }
            }
        }
        // The price comes from StoreKit; a start without network is made up for here.
        .task { await purchases.loadProductIfNeeded() }
        .offerCodeRedemption(isPresented: $redeeming) { _ in
            Task { await purchases.refreshEntitlements(mayLock: false) }
        }
    }

    /// The trial year (kept for every run) or the whole library.
    private var scopeYear: Binding<Int?> {
        Binding(
            get: { if case .year(let year) = model.analysisScope { year } else { nil } },
            set: { model.changeScope($0.map { .year($0) } ?? .all) }
        )
    }

    private var scopeYears: [Int] {
        let current = Calendar.current.component(.year, from: Date())
        var years = (0..<6).map { current - $0 }
        if case .year(let chosen) = model.analysisScope, !years.contains(chosen) { years.append(chosen) }
        return years
    }

    private func areaBinding(_ area: OrganizationArea, _ keyPath: WritableKeyPath<OrganizationSettings, Set<OrganizationArea>>) -> Binding<Bool> {
        Binding(
            get: { model.settings[keyPath: keyPath].contains(area) },
            set: { on in
                if on { model.settings[keyPath: keyPath].insert(area) } else { model.settings[keyPath: keyPath].remove(area) }
                if keyPath == \OrganizationSettings.enabledAreas && !on { model.settings.primaryAreas.remove(area) }
            }
        )
    }
}

/// The two kinds of place albums, under "Länder und Orte" (E30-23, draft A102 of 2.12.2026):
/// towns of several visits are on from the start, a country's album only on request. Each lines
/// up with the area's name above it (the icon's room stays empty). A town's name comes from
/// Apple: without "Orte online genauer bestimmen" the iPhone knows countries and regions only,
/// so the switch shows off, greyed, and says why; the choice stays stored for when it is on.
private struct PlaceAlbumSwitches: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var model = model
        let online = model.settings.privacy.allowOnlineGeocoding
        Toggle(isOn: online ? $model.settings.places.includesCities : .constant(false)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Städte als eigene Alben")
                    Group {
                        if online {
                            Text("Alle Fotos einer Stadt, in der du öfter warst, zusätzlich in einem Album. Nicht für deinen Wohnort.")
                        } else {
                            Text("Braucht „Orte online genauer bestimmen“ unter Datenschutz.")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.noteText)
                }
            } icon: {
                spacer
            }
            .symbolAboveRowWords()
        }
        .disabled(!online)
        Toggle(isOn: $model.settings.places.includesCountries) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Länder als eigene Alben")
                    Text("Alle Fotos eines Landes in einem Album, zusätzlich zu den Reisen.")
                        .font(.footnote)
                        .foregroundStyle(.noteText)
                }
            } icon: {
                spacer
            }
            .symbolAboveRowWords()
        }
    }

    /// The room of the area's icon, empty, so the switches read as part of "Länder und Orte". Not where the icon stands above the words
    /// (`onPageGround`): there it would be an empty line.
    @ViewBuilder private var spacer: some View {
        if !typeSize.isAccessibilitySize { Image(systemName: OrganizationArea.places.symbol).hidden() }
    }
}

/// A label with a text field after it whose label is never cut: the label takes the width it
/// needs, the field the rest. With the system style the two shared the row half and half and
/// the label ended in "…" already at the default text size ("Ordner für neue Al…", review
/// P3-17 / G3-08). At the accessibility text sizes the field goes under the label, where both
/// have the whole width.
private struct FieldRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        FieldRow(label: configuration.label, field: configuration.content)
    }

    private struct FieldRow<RowLabel: View, Field: View>: View {
        var label: RowLabel
        var field: Field
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    label
                    field
                }
            } else {
                HStack {
                    label.layoutPriority(1)
                    field
                }
            }
        }
    }
}

/// Every change Albumist made, newest first, each with its way back (design review W16). Opened
/// from the row "Verlauf und Rückgängig" in the tab "Alben" (design 5C). Each change shows the
/// covers of the albums of that run (design wave 3, DS-15).
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    /// The cover of each change listed (`PlanCovers.mosaic`), worked out off the main thread;
    /// empty until then (the rows show the calm ground meanwhile).
    @State private var covers: [AlbumistID: PlanCovers.Mosaic] = [:]
    /// A row's "Rückgängig machen" (U-12): the list keeps the one undo that runs, so a second row
    /// starts none beside it.
    @State private var rowUndo = RowUndoState()

    var body: some View {
        List {
            Section {
                if let interrupted = model.interruptedPlan {
                    InterruptedHistoryRow(plan: interrupted, cover: covers[interrupted.id])
                }
                if model.history.isEmpty && model.interruptedPlan == nil {
                    Text("Noch keine Änderungen").foregroundStyle(.secondary)
                }
                ForEach(model.history) { plan in
                    HistoryRow(plan: plan, cover: covers[plan.id], rowUndo: $rowUndo)
                }
                if model.historyHasMore {
                    Button("Ältere anzeigen") { Task { await model.loadMoreHistory() } }
                }
            } header: {
                // Said above the rows: the swipe's button has no room for it, and nothing asks after
                // the tap any more (E30-118; photo protection: no silent change).
                if model.history.contains(where: { PlanReceipt.offersUndo($0, undone: model.undonePlans.contains($0.id)) }) {
                    Text("Hier machst du nur rückgängig, was Albumist geändert hat. Deine Fotos bleiben.")
                        .font(.subheadline)
                        .foregroundStyle(.noteText)
                        .textCase(nil)
                }
            } footer: {
                // The analysis can be rebuilt, the decisions cannot: they are copied into the
                // device backup (I12), so a new iPhone or a rebuilt database gets them back.
                if let saved = model.lastSafetyBackup {
                    Text("Deine Entscheidungen, Alben und der Verlauf liegen als kleine Kopie im Backup deines Geräts. Zuletzt gesichert: \(saved.formatted(date: .abbreviated, time: .shortened)).")
                }
            }
        }
        .onPageGround()
        .navigationTitle("Verlauf und Rückgängig")
        .navigationBarTitleDisplayMode(.inline)
        // The covers of the changes listed, again when the facts change (the photos' dates and
        // ranks with them): a photo the analysis finds to be a sensitive document leaves its
        // cover at once.
        .task(id: model.changeCoverInputs(model.history, interrupted: model.interruptedPlan)) {
            let made = await model.historyCovers(model.history, interrupted: model.interruptedPlan)
            guard !Task.isCancelled else { return }
            covers = made
        }
    }
}

/// The undo a history row started (U-12): one row at a time.
struct RowUndoState {
    /// The change being taken back, from the tap until it ended.
    var running: AlbumistID?
    /// It deletes albums or folders: the row says that iOS asks (P3-07).
    var deletes = false

    var isBusy: Bool { running != nil }
}

/// One executed plan; opens its change receipt (with "Rückgängig machen" there). Its cover shows
/// the albums of that run (DS-15, `ChangeCover`), the words beside it when and what. For VoiceOver
/// one element, the button: date, what it did and whether it was taken back.
struct HistoryRow: View {
    @Environment(AppModel.self) private var model
    var plan: ChangePlan
    /// The change's cover (`PlanCovers.mosaic`); nil while the history works it out.
    var cover: PlanCovers.Mosaic?
    /// The list's one undo from a row (`HistoryView`), shown on the row it is about.
    @Binding var rowUndo: RowUndoState

    var body: some View {
        PushLink(.receipt(PlanToken(plan))) {
            AdaptiveStack(spacing: Theme.Spacing.m) {
                ChangeCover(mosaic: cover, symbol: PlanReceipt.Kind(plan).coverSymbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text((plan.confirmedAt ?? plan.createdAt).formatted(date: .abbreviated, time: .shortened))
                    Text(Counted.historyLine(plan))
                        .font(.footnote).foregroundStyle(.noteText)
                    // Below the words, no longer beside them: the cover takes that room.
                    if model.undonePlans.contains(plan.id) {
                        Label("Rückgängig gemacht", systemImage: "arrow.uturn.backward")
                            .font(.footnote).foregroundStyle(.noteText)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Theme.Spacing.xs)
        }
        .accessibilityIdentifier("history.row")
        .modifier(HistoryRowUndo(plan: plan, undo: $rowUndo))
    }
}

/// "Rückgängig machen" on a history row itself (usability review U-12: four steps to it, its
/// button at the end of the receipt): a swipe from the trailing edge and the row's long press,
/// as Apple's lists offer their frequent action. Taken back at the tap, without a question of
/// Albumist's own (Fuchs 22.12.2026, E30-118): the swipe needs its own tap (no full swipe), and
/// the menu's line says what it does. When an album goes, the row says so before iOS asks. Only
/// where the receipt offers it (`PlanReceipt.offersUndo`).
struct HistoryRowUndo: ViewModifier {
    @Environment(AppModel.self) private var model
    var plan: ChangePlan
    /// The list's one undo from a row (`HistoryView`).
    @Binding var undo: RowUndoState

    private var offered: Bool {
        PlanReceipt.offersUndo(plan, undone: model.undonePlans.contains(plan.id)) && !model.execution.isRunning
    }

    func body(content: Content) -> some View {
        // The swipe's button and the menu go at the tap: the row itself shows that it runs.
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            content
                .checkingBeside(undo.running == plan.id)
            if undo.running == plan.id && undo.deletes {
                DeleteQuestionNote.text(albums: plan.albumsThatMayGo(in: model.inventory))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if offered {
                // No destructive role: with it iOS takes the row away at the tap (smoke run
                // 46547347846; second check of U-12, M2), and the change stays in the history.
                Button { start() } label: {
                    Label("Rückgängig machen", systemImage: "arrow.uturn.backward")
                }
                .tint(.red)
                .accessibilityIdentifier("history.row.undo")
            }
        }
        .contextMenu {
            if offered {
                Button(role: .destructive) { start() } label: {
                    Label("Rückgängig machen", systemImage: "arrow.uturn.backward")
                    // A second Text in the label is the item's second line, as on an album.
                    if PlanReceipt.Kind(plan) == .removed {
                        Text("Bringt zurück, was hier entfernt wurde. Deine Fotos bleiben.")
                    } else {
                        Text("Entfernt nur, was Albumist angelegt oder hinzugefügt hat, auch leere Ordner. Deine Fotos bleiben.")
                    }
                }
            }
        }
    }

    /// One row at a time: a tap while another row's undo runs does nothing. Full access first,
    /// then whether iOS will ask, then the undo, if it is still offered (taken back meanwhile, a
    /// run started).
    private func start() {
        guard !undo.isBusy else { return }
        undo = RowUndoState(running: plan.id)
        Task {
            defer { undo = RowUndoState() }
            guard await model.changesHaveFullAccess() else { return }
            undo.deletes = await model.undoDeletesCollections(plan)
            guard offered else { return }
            await model.undo(plan)
            await model.refreshDerived()
        }
    }
}

/// An apply that was cut off (app closed). It can be finished or taken back here as well
/// as on the overview. Its cover shows what it sets out to do (DS-15).
struct InterruptedHistoryRow: View {
    @Environment(AppModel.self) private var model
    var plan: ChangePlan
    /// The cover of the albums it sets out to make or fill (`PlanCovers.mosaic`); nil while the
    /// history works it out.
    var cover: PlanCovers.Mosaic?
    @State private var confirmUndo = false
    /// "Alles rückgängig machen" deletes albums or folders: the confirmation says that iOS asks
    /// next (P3-07). Worked out once on the tap, not while the dialog is drawn.
    @State private var undoDeletes = false
    /// Albumist reads the albums to see whether the undo deletes any: a spinner beside the
    /// button, and no second tap meanwhile (third review of P3-07, SHOULD-2).
    @State private var askingUndo = false

    var body: some View {
        let done = plan.steps.filter { if case .succeeded = $0.state { true } else { false } }.count
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            AdaptiveStack(spacing: Theme.Spacing.m) {
                ChangeCover(mosaic: cover, symbol: PlanReceipt.Kind(plan).coverSymbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text((plan.confirmedAt ?? plan.createdAt).formatted(date: .abbreviated, time: .shortened))
                    Text("Unterbrochen: \(done) von \(plan.steps.count) Schritten erledigt")
                        .font(.footnote).foregroundStyle(.noteText)
                }
                .fixedSize(horizontal: false, vertical: true)
                // When and how far, read as one; the buttons below are its ways on.
                .accessibilityElement(children: .combine)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.l) { buttons }
                VStack(alignment: .leading, spacing: Theme.Spacing.s) { buttons }
            }
            .buttonStyle(.borderless) // several buttons in one list row, each tappable on its own
            .font(.subheadline)
            .disabled(model.execution.isRunning)
            // Going on deletes albums (an undo, or a removal from "Alben von Albumist"): iOS
            // asks right after the button (P3-07).
            if plan.deletesCollections {
                DeleteQuestionNote.text(albums: plan.albumsThatMayGo(in: model.inventory))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            } else if plan.keepingLeavesAnEmptyAlbum {
                DeleteQuestionNote.emptyAlbum
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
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

    /// The same words as on the overview card (design review W17).
    @ViewBuilder
    private var buttons: some View {
        let isUndo = plan.reverts != nil
        // A removal from "Alben von Albumist" is called one, as on the overview card (NIT-5).
        let isRemoval = !isUndo && !plan.removalSources.isEmpty
        // Borderless buttons in one row: each label gets the 44 pt tap area itself (W9).
        Button {
            Task {
                await model.resumeInterruptedPlan()
                await model.refreshDerived()
            }
        } label: {
            Text(isUndo ? LocalizedStringKey("Rest rückgängig machen") : isRemoval ? LocalizedStringKey("Rest entfernen") : LocalizedStringKey("Rest anlegen")).minimumHitTarget()
        }
        // An interrupted undo cannot itself be taken back; it goes on or stays as it is.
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
            } label: { Text("Alles rückgängig machen").checkingBeside(askingUndo).minimumHitTarget() }
            .disabled(askingUndo)
        }
        Button { Task { await model.keepInterruptedPlanAsIs() } } label: {
            Text(isUndo ? LocalizedStringKey("So lassen") : LocalizedStringKey("Nur Erledigtes behalten")).minimumHitTarget()
        }
    }
}

/// The privacy policy in plain words, readable without a network connection.
struct PrivacyView: View {
    var body: some View {
        List {
            Section {
                Text("Albumist lädt keine Fotos hoch und hat keinen Server, kein Konto, keine Werbung und kein Tracking.")
            }
            Section("Was Albumist speichert") {
                Text("Eine kleine Datenbank auf deinem Gerät: Datum, Ort und Analyseergebnisse deiner Fotos sowie deine Entscheidungen. Keine Bildkopien. Sie ist verschlüsselt und nicht im Backup.")
                Text("Eine kleine Kopie deiner Entscheidungen gehört zum Backup deines Geräts, damit sie einen Gerätewechsel übersteht: Regeln, Ausnahmen, Einstellungen, eigene Namen, dein Zuhause mit Zeitzone und eigene Orte, welche Fotos zu welcher Reise gehören, die Regionen deiner Fotos, ausgewählte Vorschläge und der Verlauf mit den Albumnamen. Die Fotos selbst und erkannter Text gehören nicht dazu. Geschützt ist sie wie dein Backup.")
                // The reminders of trips (A158): what iOS shows of them, and that they are planned here.
                Text("Erinnerungen an Reisen plant Albumist auf deinem Gerät, und nur, wenn du sie einschaltest. Die Mitteilung nennt keinen Ort, keinen Namen und kein Foto.")
                Text("Ausweise und medizinische Dokumente, die Albumist erkennt, werden nicht als Text gespeichert. IBANs und Kartennummern werden unkenntlich gemacht.")
            }
            Section("Was dein Gerät verlässt") {
                Text("Für Ortsnamen und Reise-Filme schickt iOS Aufnahmeorte (nur Koordinaten und die Sprache der Ortsnamen) an Apples Kartendienst. Das schaltest du unter „Orte online genauer bestimmen“ aus. Albumist lädt keine Fotos hoch.")
                // The map images from Apple (R-04, Z47), as PRIVACY.md says it: „oder gleich siehst“, because the trip film loads the
                // next flight's areas a little earlier (second check of the film 2.12.2026, K7), and the globe the ground it goes down to
                // (E30-133; critique 24.12.2026, M12).
                Text("""
                    Weltkugel, Karte und Reise-Filme laden Kartenbilder von Apple, nur für die Gegend, die du ansiehst oder gleich siehst. \
                    Apple sieht dabei die Gegend und die IP-Adresse deines Geräts, nie ein Foto, einen Namen oder eine \
                    Stecknadel. Auch das schaltest du unter „Orte online genauer bestimmen“ aus.
                    """)
                Text("Käufe laufen über Apple. Albumist sieht keine Zahlungsdaten.")
                Text("Die Diagnose nur, wenn du sie selbst teilst: Zustände, Zahlen und erfundene Beispiele, keine Fotos, Namen oder Orte.")
            }
            Section("Löschen") {
                Text("""
                    „Analyse neu aufbauen“ löscht alle Analysedaten, deine Entscheidungen bleiben. Wenn du die App löschst, sind ihre \
                    Daten weg, auch die Kopie. Im Schlüsselbund dieses iPhones bleibt nur, was du gratis genutzt hast und welche Alben \
                    Albumist gemacht oder gefüllt hat, als Kennungen ohne Namen und Orte. So findet Albumist sie nach einer \
                    Neuinstallation wieder. Deine Alben in Fotos bleiben.
                    """)
            }
            Section {
                Link("Vollständige Datenschutzerklärung", destination: AppInfo.privacyPolicyURL)
            }
        }
        .onPageGround()
        .navigationTitle("Datenschutz")
        .navigationBarTitleDisplayMode(.inline)
    }
}
