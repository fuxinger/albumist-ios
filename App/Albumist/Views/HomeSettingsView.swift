import SwiftUI
import AlbumistCore
import AlbumistEngine

/// "Dein Zuhause" in the settings: the home Albumist found (to confirm or correct), former homes
/// with their time, and other places of the user's where stays are not trips. Every change only
/// makes the suggestions again; albums and chosen suggestions stay as they are.

/// The settings row that leads to "Dein Zuhause".
struct HomeSettingsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationLink {
            HomeSettingsView()
        } label: {
            LabeledContent {
                // The detected home is named off the main thread when the settings ask, and only
                // when the row shows it (a fraction of a second): not "Noch nicht erkannt" meanwhile.
                let automatic = model.homeSettings.currentMode == .automatic
                if automatic && model.detectedHomeNaming {
                    ProgressView()
                        .accessibilityLabel(Text("Zuhause wird geladen"))
                } else {
                    Text(HomeText.summary(model.homeSettings, detected: automatic ? model.detectedHomePlace : nil))
                }
            } label: {
                Label("Dein Zuhause", systemImage: "house").symbolAboveRowWords()
            }
        }
        .accessibilityIdentifier("settings.home")
    }
}

/// Texts of "Dein Zuhause", in one place so they read the same everywhere.
enum HomeText {
    /// The surroundings that count as home (the trip detection's home radius).
    static let radiusMeters = TripDetector.Configuration().homeRadiusMeters
    /// The same in whole kilometres, as the texts name it: 30.
    static var radiusKilometers: Int { Int((radiusMeters / 1_000).rounded()) }

    /// "München": the home by its town alone, though the surroundings count with it (Fuchs 17.12.2026 on the home
    /// question: „Nur München obwohl es München und Umgebung ist“, before "München und Umgebung"); how far around, the
    /// footer of "Dein Zuhause" says (`radiusKilometers`). Offline, where only the region is known, "Gegend in Bayern".
    static func area(_ components: PlaceComponents?) -> String {
        let name = HomeName(components)
        if let town = name.town { return town }
        if let region = name.region ?? name.country { return String(localized: "Gegend in \(region)") }
        return String(localized: "Ort ohne Namen")
    }

    /// Beside the region, while its town is asked for (`AppModel.townComes`).
    static var townComes: Text { Text("Name der Stadt kommt gleich") }

    /// The town (or region) alone: "München".
    static func short(_ components: PlaceComponents?) -> String {
        let name = HomeName(components)
        return name.town ?? name.region ?? name.country ?? String(localized: "Ort ohne Namen")
    }

    /// The value of the settings row.
    static func summary(_ settings: HomeSettings, detected: HomePlace?) -> String {
        switch settings.currentMode {
        case .confirmed: short(settings.confirmed?.components)
        case .none: String(localized: "Keins")
        case .automatic: detected.map { short($0.components) } ?? String(localized: "Noch nicht erkannt")
        }
    }

    /// "Bis Dezember 2018: Hamburg" (the last day the user lived there; `until` is the day after).
    static func former(_ home: FormerHome) -> String {
        let until = home.until.addingTimeInterval(-1).formatted(.dateTime.month(.wide).year())
        return String(localized: "Bis \(until): \(short(home.place.components))")
    }

    static func kind(_ kind: PersonalPlaceKind?) -> String {
        switch kind {
        case .parents: String(localized: "Eltern")
        case .secondHome: String(localized: "Zweitwohnung")
        case .work: String(localized: "Arbeit")
        case .other, nil: String(localized: "Anderer Ort")
        }
    }

    static func symbol(_ kind: PersonalPlaceKind?) -> String {
        switch kind {
        case .parents: "person.2"
        case .secondHome: "building.2"
        case .work: "briefcase"
        case .other, nil: "mappin.and.ellipse"
        }
    }

    /// The user's name for a place of theirs: their own word, else what it is ("Eltern"), else
    /// for an answer to "Bist du hier öfter?" the place's name.
    static func title(_ answer: PlaceAnswer, placeName: String?) -> String {
        if let label = answer.label, !label.isEmpty { return label }
        if answer.kind != nil { return kind(answer.kind) }
        return placeName ?? answer.name ?? String(localized: "Unbenannter Ort")
    }
}

/// "Dein Zuhause".
struct HomeSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var removingPlace: PlaceAnswer?
    /// "Bearbeiten": taking a former home or a place out is not only a swipe, which no one finds („Früheres Zuhause lässt
    /// sich mit wischen löschen, muss man aber erstmal drauf kommen“, Fuchs 17.12.2026, A160 F3), as in Apple's own lists.
    @State private var editing: EditMode = .inactive

    /// Something here can be taken out: a former home or a place.
    private var hasRemovable: Bool { !model.homeSettings.former.isEmpty || !model.personalPlaces.isEmpty }

    var body: some View {
        Form {
            currentSection
            formerSection
            placesSection
            homeAlbumSection
        }
        .onPageGround()
        .navigationTitle("Dein Zuhause")
        .navigationBarTitleDisplayMode(.inline)
        // Only the region is known: its town is asked for now, not with some later run (Z508).
        .onChange(of: model.homesWithoutTown, initial: true) { _, places in model.askForTownsOfThePage(places) }
        .onChange(of: model.analysis.isRunning) { _, runs in
            if !runs { model.askForTownsOfThePage(model.homesWithoutTown) }
        }
        .toolbar {
            // Stays while editing, so editing can always end; never the only way out of a list with nothing left in it.
            if hasRemovable || editing.isEditing {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                        .disabled(!model.canChangeHome && !editing.isEditing)
                        .accessibilityIdentifier("home.edit")
                }
            }
        }
        .environment(\.editMode, $editing)
        .onChange(of: hasRemovable) { _, removable in
            if !removable { editing = .inactive }
        }
        .confirmationDialog("Wieder als Reisen zeigen?", isPresented: Binding(get: { removingPlace != nil }, set: { if !$0 { removingPlace = nil } }),
                            titleVisibility: .visible, presenting: removingPlace) { answer in
            Button("Als Reisen zeigen") { Task { _ = await model.withdrawRecurringPlace(answer) } }
        } message: { _ in
            Text("Aufenthalte an diesem Ort werden wieder als Reisen vorgeschlagen. Schon angelegte Alben bleiben, wie sie sind.")
        }
    }

    // MARK: Current home

    @ViewBuilder
    private var currentSection: some View {
        Section {
            if model.homeChangeRunning {
                HStack(spacing: Theme.Spacing.m) {
                    ProgressView()
                        .accessibilityHidden(true) // the text beside it says what runs
                    Text("Vorschläge werden angepasst …").foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            switch model.homeSettings.currentMode {
            case .confirmed:
                homeRow(title: HomeText.area(model.homeSettings.confirmed?.components),
                        detail: model.townComes(for: model.homeSettings.confirmed?.components) ? HomeText.townComes : Text("Von dir festgelegt"),
                        symbol: "house.fill")
                // The newest photos point somewhere else (moved since): said, never changed by itself.
                if let detected = model.detectedHomePlace, let chosen = model.homeSettings.confirmed,
                   GeoMath.distance(detected.center, chosen.center) > HomeText.radiusMeters {
                    Text("Deine neuesten Fotos sprechen für \(HomeText.area(detected.components)).")
                        .font(.subheadline)
                        .foregroundStyle(.noteText)
                }
                changeLink(Text("Ändern"))
            case .none:
                homeRow(title: String(localized: "Kein Zuhause festgelegt"),
                        detail: Text("Alle Fotos mit Ort zählen für Länder und Orte."), symbol: "house.slash")
                changeLink(Text("Ändern"))
            case .automatic:
                if let detected = model.detectedHomePlace {
                    homeRow(title: HomeText.area(detected.components),
                            detail: model.townComes(for: detected.components) ? HomeText.townComes : detectedDetail, symbol: "house")
                    if detected.components != nil {
                        Button {
                            Task { await model.confirmDetectedHome() }
                        } label: {
                            Label("Stimmt", systemImage: "checkmark")
                        }
                        .disabled(!model.canChangeHome)
                        .accessibilityIdentifier("home.confirm")
                        .accessibilityHint(Text("Albumist verwendet dieses Zuhause ab jetzt, auch wenn sich deine Fotos ändern."))
                    } else {
                        // No name yet: nothing to confirm that the user could recognise.
                        Text("Albumist kennt die Orte dort noch nicht. Sobald sie bekannt sind, kannst du dein Zuhause bestätigen.")
                            .font(.subheadline)
                            .foregroundStyle(.noteText)
                    }
                    changeLink(Text("Ändern"))
                } else if model.detectedHomeNaming {
                    // Named off the main thread when the screen opens (a fraction of a second):
                    // not "Noch kein Zuhause erkannt" or "Ort ohne Namen" meanwhile.
                    HStack(spacing: Theme.Spacing.m) {
                        ProgressView()
                            .accessibilityHidden(true) // the text beside it says what runs
                        Text("Zuhause wird geladen …").foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    changeLink(Text("Ändern"))
                } else {
                    // Empty state: nothing detected yet, and why.
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Label("Noch kein Zuhause erkannt", systemImage: "house")
                            .font(.headline)
                        Text("Albumist erkennt dein Zuhause an Fotos mit Ort, die über mehrere Wochen in derselben Gegend entstehen. Dafür reicht es noch nicht, oder die Analyse ist noch nicht so weit.")
                            .font(.subheadline)
                            .foregroundStyle(.noteText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, Theme.Spacing.xs)
                    .accessibilityElement(children: .combine)
                    changeLink(Text("Selbst wählen"))
                }
            }
        } header: {
            Text("Zuhause")
        } footer: {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Fotos im Umkreis von \(HomeText.radiusKilometers) km um dein Zuhause sind keine Reise und brauchen kein eigenes Orte-Album.")
                Text("Änderungen passen nur die Vorschläge an. Deine Alben in Fotos und Vorschläge, die du schon ausgewählt hast, bleiben, wie sie sind.")
                if !model.canChangeHome && !model.homeChangeRunning {
                    Text("Während die Analyse oder das Anlegen läuft, kannst du hier nichts ändern.")
                }
            }
        }
    }

    private var detectedDetail: Text {
        if let home = model.detectedHome, let since = home.movedIn ?? home.since {
            let month = since.formatted(.dateTime.month(.wide).year())
            return Text("Von Albumist erkannt, seit \(month)")
        }
        return Text("Von Albumist erkannt")
    }

    private func homeRow(title: String, detail: Text, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                detail.font(.subheadline).foregroundStyle(.noteText)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.accent)
        }
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.current")
    }

    private func changeLink(_ title: Text) -> some View {
        NavigationLink {
            HomePlacePicker(purpose: .current) { choice in
                Task {
                    switch choice {
                    case .home(let candidate, let since): await model.chooseHome(candidate, since: since)
                    case .place: break
                    case .noHome: await model.chooseNoHome()
                    case .automatic: await model.chooseAutomaticHome()
                    }
                }
            }
        } label: {
            title
        }
        .disabled(!model.canChangeHome)
        .accessibilityIdentifier("home.change")
    }

    // MARK: Former homes

    private var formerSection: some View {
        Section {
            ForEach(model.homeSettings.former) { home in
                Label(HomeText.former(home), systemImage: "clock.arrow.circlepath")
            }
            .onDelete { offsets in
                let ids = Set(offsets.map { model.homeSettings.former[$0].id })
                Task { await model.removeFormerHomes(ids) }
            }
            .deleteDisabled(!model.canChangeHome)
            NavigationLink {
                FormerHomeEditor()
            } label: {
                Label("Früheres Zuhause hinzufügen", systemImage: "plus")
            }
            .disabled(!model.canChangeHome)
            .accessibilityIdentifier("home.addFormer")
        } header: {
            Text("Früher")
        } footer: {
            Text("Wenn du umgezogen bist: Reisen von damals misst Albumist am Zuhause von damals.")
        }
    }

    // MARK: Other places

    private var placesSection: some View {
        Section {
            ForEach(model.personalPlaces) { answer in
                let placeName = model.recurringPlaceProposal(for: answer)?.title ?? answer.name
                // The place on a small map, not by its name only (A159 point 13): drawn from the offline map.
                HStack(spacing: Theme.Spacing.m) {
                    PlaceLocatorMap(center: answer.center)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HomeText.title(answer, placeName: placeName))
                        if answer.kind != nil || answer.label != nil, let placeName {
                            Text(placeName).font(.subheadline).foregroundStyle(.noteText)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .swipeActions {
                    Button("Entfernen", role: .destructive) { removingPlace = answer }
                        .disabled(!model.canChangeHome)
                }
                .accessibilityAction(named: Text("Entfernen")) { if model.canChangeHome { removingPlace = answer } }
            }
            // "Bearbeiten" offers the same as the swipe, with the same question first.
            .onDelete { offsets in
                if let index = offsets.first, model.personalPlaces.indices.contains(index) { removingPlace = model.personalPlaces[index] }
            }
            .deleteDisabled(!model.canChangeHome)
            ForEach(model.regularPlaces) { RegularPlaceRow(place: $0) }
            NavigationLink {
                PersonalPlaceEditor()
            } label: {
                Label("Ort hinzufügen", systemImage: "plus")
            }
            .disabled(!model.canChangeHome)
            .accessibilityIdentifier("home.addPlace")
        } header: {
            Text("Andere Orte")
        } footer: {
            Text("Zum Beispiel deine Eltern, eine Zweitwohnung oder die Arbeit. Aufenthalte dort zählen nicht als Reisen. Jeder Ort bekommt stattdessen ein eigenes Album.")
        }
    }

    // MARK: Album for the home

    /// "Album fürs Zuhause" (review P1-10, decision 7): off, the home is no suggestion of its
    /// own (`ProposalEngine.withoutHome`). Only where frequent places are suggested and there is
    /// a home, now or before ("Kein Zuhause" now with former homes: those are still left out).
    @ViewBuilder
    private var homeAlbumSection: some View {
        if model.settings.enabledAreas.contains(.frequentPlaces),
           model.homeSettings.currentMode != .none || !model.homeSettings.former.isEmpty {
            Section {
                Toggle(isOn: Binding(get: { model.settings.frequentPlaces.suggestHome },
                                     set: { model.settings.frequentPlaces.suggestHome = $0; model.saveSettings() })) {
                    Text("Album fürs Zuhause vorschlagen")
                }
                .accessibilityIdentifier("home.suggestHomeAlbum")
            } footer: {
                // A localized sentence is one key: it is not split (swiftlint line_length).
                // swiftlint:disable:next line_length
                Text("Fotos, die bei dir zu Hause entstehen, bekommen sonst kein eigenes Album. Orte in deiner Nähe, an denen du oft bist, werden weiter vorgeschlagen.")
            }
        }
    }
}

/// A place Albumist found by itself (`RegularPlace`), with the tap that takes it back.
private struct RegularPlaceRow: View {
    @Environment(AppModel.self) private var model
    var place: RegularPlace

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.m) {
                PlaceLocatorMap(center: place.center)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name(of: place) ?? String(localized: "Unbenannter Ort"))
                    detail.font(.subheadline).foregroundStyle(.noteText)
                }
            }
            .accessibilityElement(children: .combine)
            Button { Task { await model.callTrips(place) } } label: { Text("Nein, das sind Reisen").minimumHitTarget() }
                .buttonStyle(.borderless)
                .disabled(!model.canChangeHome)
                .accessibilityIdentifier("home.regularPlace.trips")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.regularPlace")
    }

    private var detail: Text {
        func month(_ date: Date) -> String { date.formatted(.dateTime.month(.wide).year()) }
        guard let first = place.times.first?.start, let last = place.times.map(\.end).max() else { return Text("Von Albumist erkannt") }
        // The day after the last visit.
        return last == .distantFuture ? Text("Von Albumist erkannt, seit \(month(first))")
            : Text("Von Albumist erkannt, \(month(first)) bis \(month(last.addingTimeInterval(-1)))")
    }
}

/// Choose a place from the user's own photos: towns (offline, regions), searchable.
struct HomePlacePicker: View {
    enum Purpose { case current, former, place }
    /// `home`: the current home with the day the user moved there; `place`: a place for a form.
    enum Choice { case home(HomeCandidate, since: Date), place(HomeCandidate), noHome, automatic }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var purpose: Purpose
    var onPick: (Choice) -> Void
    @State private var query = ""
    /// The town picked as the current home, asking since when.
    /// The place picked as home and the proposed "Seit wann": worked out once when it is
    /// picked (it goes over every photo), not on every redraw, and off the main thread
    /// (`AppModel.homeStayStart`, review P4-09).
    @State private var askingSince: SinceQuestion?
    /// The place whose "Seit wann" is being worked out (a fraction of a second): its row shows a
    /// spinner, and the other choices are dimmed and take no tap meanwhile, so nothing is asked
    /// twice (second review of P4-09, NIT-3).
    @State private var proposing: String?

    struct SinceQuestion: Identifiable {
        var candidate: HomeCandidate
        var proposed: Date
        var id: String { candidate.id }
    }

    private var candidates: [HomeCandidate] { HomeCandidates.filter(model.homeCandidates ?? [], query: query) }
    private var regionsOnly: [GeoCoordinate] {
        (model.homeCandidates ?? []).lazy.filter { $0.name.town == nil }.prefix(10).map(\.center)
    }
    /// The places are made off the main thread when the screen opens (`AppModel.homeCandidates`):
    /// until then no "Noch keine Orte".
    private var placesMade: Bool { model.homeCandidates != nil }
    /// Picking the current home changes it at once: not while Albumist is busy. The other
    /// purposes only fill in a form.
    private var busy: Bool { purpose == .current && !model.canChangeHome }

    var body: some View {
        List {
            if busy {
                Text("Während die Analyse oder das Anlegen läuft, kannst du hier nichts ändern.")
                    .font(.subheadline)
                    .foregroundStyle(.noteText)
            }
            if purpose == .current && query.isEmpty {
                Section {
                    if model.homeSettings.currentMode != .automatic {
                        choiceButton(.automatic, title: Text("Automatisch erkennen"), detail: Text("Albumist erkennt dein Zuhause selbst."), symbol: "wand.and.stars")
                    }
                    if model.homeSettings.currentMode != .none {
                        choiceButton(.noHome, title: Text("Kein Zuhause festlegen"),
                                     detail: Text("Kein Ort gilt als Zuhause. Alle Fotos mit Ort zählen für Länder und Orte."), symbol: "house.slash")
                            .accessibilityIdentifier("home.noHome")
                    }
                }
            }
            Section {
                // Nothing while the places are made (a fraction of a second).
                if placesMade && candidates.isEmpty && !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else if placesMade && candidates.isEmpty {
                    ContentUnavailableView {
                        Label("Noch keine Orte", systemImage: "mappin.slash")
                    } description: {
                        Text("Sobald Albumist die Orte deiner Fotos kennt, kannst du hier einen wählen.")
                    }
                }
                ForEach(candidates) { candidate in
                    Button {
                        if purpose == .current {
                            askSince(candidate)
                        } else {
                            onPick(.place(candidate))
                            dismiss()
                        }
                    } label: {
                        HStack(spacing: Theme.Spacing.m) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(HomeText.short(candidate.components)).foregroundStyle(.primary)
                                (model.townComes(for: candidate.components) ? HomeText.townComes : Text(detail(candidate)))
                                    .font(.subheadline).foregroundStyle(.noteText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if proposing == candidate.id {
                                ProgressView()
                                    .accessibilityLabel(Text("Datum wird vorgeschlagen"))
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .disabled(busy || (proposing != nil && proposing != candidate.id))
                    .accessibilityIdentifier("home.candidate")
                }
            } header: {
                if !candidates.isEmpty { Text("Orte aus deinen Fotos") }
            }
        }
        .onPageGround()
        // The places with most days that are only regions yet: their busiest towns now, the others follow by themselves (Z508).
        .onChange(of: regionsOnly, initial: true) { _, places in model.askForTownsOfThePage(places) }
        .searchable(text: $query, prompt: Text("Ort suchen"))
        .navigationTitle(purpose == .current ? Text("Zuhause wählen") : Text("Ort wählen"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $askingSince) { question in
            HomeSinceSheet(candidate: question.candidate, proposed: question.proposed) { since in
                guard model.canChangeHome else { return }
                askingSince = nil
                onPick(.home(question.candidate, since: since))
                dismiss()
            }
        }
    }

    /// "Seit wann wohnst du dort?" with the first move there proposed (E30-77, `HomeCandidates.stayStart`).
    private func askSince(_ candidate: HomeCandidate) {
        guard proposing == nil else { return }
        proposing = candidate.id
        Task {
            let proposed = await model.homeStayStart(candidate)
            proposing = nil
            askingSince = SinceQuestion(candidate: candidate, proposed: proposed)
        }
    }

    private func choiceButton(_ choice: Choice, title: Text, detail: Text, symbol: String) -> some View {
        Button {
            onPick(choice)
            dismiss()
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    title.foregroundStyle(.primary)
                    detail.font(.subheadline).foregroundStyle(.noteText)
                }
            } icon: {
                Image(systemName: symbol).foregroundStyle(Theme.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .disabled(busy || proposing != nil)
    }

    /// "Bayern, Deutschland · 120 Tage".
    private func detail(_ candidate: HomeCandidate) -> String {
        let parts = [candidate.components.locality == nil ? nil : candidate.components.administrativeArea, candidate.components.country]
            .compactMap { $0 }
        let days = String(localized: "\(candidate.photoDays) Tage mit Fotos")
        let region = parts.joined(separator: ", ")
        return parts.isEmpty ? days : String(localized: "\(region) · \(days)")
    }
}

/// "Seit wann wohnst du dort?" after picking the current home under "Ändern": proposed from the
/// photos (the first move there, E30-77), changeable. Before that day nothing changes.
struct HomeSinceSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var candidate: HomeCandidate
    var onConfirm: (Date) -> Void
    @State private var since: Date

    init(candidate: HomeCandidate, proposed: Date, onConfirm: @escaping (Date) -> Void) {
        self.candidate = candidate
        self.onConfirm = onConfirm
        _since = State(initialValue: min(proposed, .now))
    }

    var body: some View {
        NavigationRoot {
            Form {
                Section {
                    LabeledContent("Ort", value: HomeText.short(candidate.components))
                    DatePicker("Seit wann wohnst du dort?", selection: $since, in: ...Date.now, displayedComponents: .date)
                        .accessibilityIdentifier("home.since")
                } footer: {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text("Vorgeschlagen nach deinen Fotos. Für Fotos von davor bleibt alles wie bisher.")
                        // An analysis began meanwhile: place and day stay, instead of a sheet that closes with nothing stored (Z836).
                        if !model.canChangeHome { Text("Während die Analyse oder das Anlegen läuft, kannst du hier nichts ändern.") }
                    }
                }
            }
            .onPageGround()
            .navigationTitle("Zuhause festlegen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Festlegen") { onConfirm(since) }
                        .disabled(!model.canChangeHome)
                        .accessibilityIdentifier("home.since.confirm")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "Früheres Zuhause hinzufügen": where, and until when.
struct FormerHomeEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var place: HomeCandidate?
    @State private var until = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .now
    /// A tap is being stored: a second one waits (double tap).
    @State private var adding = false

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    HomePlacePicker(purpose: .former) { choice in
                        if case .place(let candidate) = choice { place = candidate }
                    }
                } label: {
                    LabeledContent("Ort") {
                        Text(place.map { HomeText.short($0.components) } ?? String(localized: "Wählen"))
                    }
                }
                DatePicker("Gewohnt bis", selection: $until, in: ...Date.now, displayedComponents: .date)
            } footer: {
                Text("Fotos bis zu diesem Tag misst Albumist an diesem Zuhause. Gab es davor noch ein Zuhause, füge es ebenso hinzu.")
            }
        }
        .onPageGround()
        .navigationTitle("Früheres Zuhause")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Hinzufügen") {
                    guard let place, !adding else { return }
                    adding = true
                    Task {
                        // Not stored (Albumist was busy): the form stays, the user was told.
                        if await model.addFormerHome(place, until: until) { dismiss() }
                        adding = false
                    }
                }
                .disabled(place == nil || adding || !model.canChangeHome)
                .accessibilityIdentifier("home.former.add")
            }
        }
    }
}

/// "Ort hinzufügen": a place of the user's where stays are not trips ("Eltern", "Arbeit" …).
struct PersonalPlaceEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var kind: PersonalPlaceKind = .parents
    @State private var label = ""
    @State private var place: HomeCandidate?
    @State private var adding = false

    private var canAdd: Bool {
        place != nil && !adding && model.canChangeHome && (kind != .other || !label.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        Form {
            Section {
                Picker("Was ist das für ein Ort?", selection: $kind) {
                    ForEach(PersonalPlaceKind.allCases, id: \.self) { kind in
                        Label(HomeText.kind(kind), systemImage: HomeText.symbol(kind)).tag(kind)
                    }
                }
                .adaptivePickerStyle()
                TextField(kind == .other ? LocalizedStringKey("Name, zum Beispiel Oma") : LocalizedStringKey("Eigener Name (optional)"), text: $label)
                    .textInputAutocapitalization(.words)
            }
            Section {
                NavigationLink {
                    HomePlacePicker(purpose: .place) { choice in
                        if case .place(let candidate) = choice { place = candidate }
                    }
                } label: {
                    LabeledContent("Ort") {
                        Text(place.map { HomeText.short($0.components) } ?? String(localized: "Wählen"))
                    }
                }
            } footer: {
                Text("Aufenthalte dort zählen nicht als Reisen. Der Name ist nur für dich, das Album heißt wie der Ort.")
            }
        }
        .onPageGround()
        .navigationTitle("Ort hinzufügen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Hinzufügen") {
                    guard let place, !adding else { return }
                    adding = true
                    Task {
                        if await model.addPersonalPlace(place, kind: kind, label: label) { dismiss() }
                        adding = false
                    }
                }
                .disabled(!canAdd)
                .accessibilityIdentifier("home.place.add")
            }
        }
    }
}

/// On the overview after a change in "Dein Zuhause": that the suggestions follow it, until OK.
/// One short sentence, at most two lines, no counts and no names (I-10, Fuchs' iPhone 2.12.2026:
/// "Zuhause geändert" is no German, the text under it "unverständlich und zu lang"); like the
/// card after re-checked suggestions: nothing in Photos changed (`HomeChangeNotice.line`).
struct HomeChangeCard: View {
    @Environment(AppModel.self) private var model
    var notice: HomeChangeNotice

    var body: some View {
        Card {
            if found.isEmpty {
                Label("Dein Zuhause wurde geändert", systemImage: "house").font(.headline)
                    .accessibilityAddTraits(.isHeader)
            } else {
                Label("Hier bist du regelmäßig", systemImage: "mappin.and.ellipse").font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            line
                .font(.subheadline).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("overview.homeChange.text")
            if !found.isEmpty {
                NavigationLink { HomeSettingsView() } label: { Text("Ansehen").minimumHitTarget() }
                    .accessibilityIdentifier("overview.homeChange.show")
            }
            Button("OK") { model.dismissHomeChangeNotice() }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("overview.homeChange.ok")
        }
    }

    private var line: Text {
        if !found.isEmpty {
            let names = found.compactMap(model.name(of:))
            return names.count < found.count ? Text("Besuche dort sind keine Reisen mehr. Deine Alben bleiben, wie sie sind.")
                : Text("Besuche in \(names.formatted(.list(type: .and))) sind keine Reisen mehr. Deine Alben bleiben, wie sie sind.")
        }
        return switch notice.line {
        case .adjusted: Text("Die Vorschläge wurden angepasst. Deine Alben bleiben, wie sie sind.")
        case .adjustedKeepingTheChoice: Text("Die Vorschläge wurden angepasst. Deine Auswahl und deine Alben bleiben.")
        case .choiceKept: Text("Deine Auswahl und deine Alben bleiben, wie sie sind.")
        }
    }

    /// The places Albumist found by itself (`HomeChangeNotice.foundPlaces`): the user changed nothing, so the card says which they are.
    private var found: [RegularPlace] {
        let new = notice.foundPlaces ?? []
        return new.isEmpty ? [] : model.regularPlaces.filter { new.contains($0.id) }
    }
}
