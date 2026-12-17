import SwiftUI
import AlbumistCore

/// The place of the question after the first analysis at the top of the start page "Reisen" (A154, `HomeQuestion`):
/// its own view, so the naming of the home it reads (`AppModel.homeQuestionStep`, which reads the facts) redraws only
/// this, not the whole page.
struct HomeQuestionSlot: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let step = model.homeQuestionStep {
            HomeQuestionCard(step: step)
        }
    }
}

/// The question after the first analysis (A154, Fuchs 16.12.2026, built without a draft on his word): whether the home
/// Albumist found is the user's home and since when, then the places the user keeps coming back to. At the top of the
/// start page until the home is answered („zwingen“), without blocking anything else; each card says where it can be
/// changed any time ("Dein Zuhause"). A place can be skipped.
struct HomeQuestionCard: View {
    var step: HomeQuestion.Step

    var body: some View {
        switch step {
        case .home:
            HomeQuestionHomeCard()
        case .place(let candidate):
            HomeQuestionPlaceCard(candidate: candidate)
                .id(candidate.id)
        }
    }

    /// Why "Stimmt" and "Ändern" wait (they plan the trips anew, like every change in "Dein Zuhause"); nil when they
    /// can be tapped. While an answer of the card itself is stored the card says that instead (`HomeQuestionWorking`).
    static func waitReason(_ model: AppModel) -> LocalizedStringKey? {
        if model.homeChangeRunning {
            return LocalizedStringKey("Gleich wieder möglich: Albumist passt gerade die Vorschläge an deine Änderung in „Dein Zuhause“ an.")
        }
        if model.analysisResetting { return LocalizedStringKey("Das geht, sobald die Analyse neu aufgebaut ist.") }
        if model.execution.isRunning { return LocalizedStringKey("Das geht, sobald das Anlegen fertig ist.") }
        if model.analysis.isRunning { return LocalizedStringKey("Das geht, sobald die Analyse fertig ist.") }
        return nil
    }
}

/// "Dein Zuhause?" (Fuchs 17.12.2026: „Es reicht aber: Dein Zuhause? Mit einem schöneren Haus Icon. Nur München obwohl es
/// München und Umgebung ist / Seit September 2023 aber man kann die Jahre direkt dort scrollen / Das reicht : Fotos von
/// deinem Zuhause werden nicht als Reise abgelegt.“): the home Albumist found by its town, since when (the first move
/// there, E30-77, proposed from the photos, `AppModel.homeStayStart`) with the year turnable on the card, "Stimmt",
/// "Ändern".
private struct HomeQuestionHomeCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// One year of the wheel: as tall as the words beside it need, growing with them.
    @ScaledMetric(relativeTo: .title3) private var yearRow: CGFloat = 36
    /// The proposed day the user moved there, for the home it was worked out for (once per home, off the main thread).
    @State private var proposed: Proposed?
    /// The year turned to on the wheel, for the home it was turned for; until then the proposed year.
    @State private var turned: Turned?
    @State private var changing = false
    /// The home last shown: while the found home is named anew (new photos, or the suggestions made anew after an
    /// answer), the card keeps it instead of going blank and closing its sheet.
    @State private var shown: HomeCandidate?

    struct Proposed: Equatable {
        var center: GeoCoordinate
        var day: Date
    }

    struct Turned: Equatable {
        var center: GeoCoordinate
        var year: Int
    }

    private var answering: Bool { HomeQuestionStore.shared.answering != nil }
    private var canAnswer: Bool { model.canChangeHome && !answering }

    var body: some View {
        if let candidate = model.detectedHomeCandidate ?? shown {
            let proposedDay = proposedDay(for: candidate)
            let since = proposedDay.map { HomeQuestion.sinceDay(proposed: $0, year: turnedYear(for: candidate), calendar: .current) }
            Card {
                Label {
                    Text("Dein Zuhause?")
                } icon: {
                    IconTile(systemName: "house.fill", tint: Theme.accent)
                }
                .font(.headline)
                .labelStyle(WholeWordsLabelStyle(alignment: .leading))
                .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    // The town alone, though the home is the town and around it („Nur München obwohl es München und
                    // Umgebung ist“): how far around, the footer of "Dein Zuhause" says (30 km).
                    Text(HomeText.area(candidate.components))
                        .font(.title2.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("homeQuestion.place")
                    sinceRow(proposedDay, of: candidate)
                }
                Text("Fotos von deinem Zuhause werden nicht als Reise abgelegt.")
                    .font(.subheadline)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                if answering {
                    HomeQuestionWorking()
                } else {
                    answers(candidate, since: since)
                }
                HomeQuestionSettingsHint()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("homeQuestion.home")
            // Worked out once per home: it goes over every photo (`AppModel.homeStayStart`).
            .task(id: candidate.center) {
                shown = candidate
                let day = await model.homeStayStart(candidate)
                proposed = Proposed(center: candidate.center, day: day)
            }
            .sheet(isPresented: $changing) {
                NavigationRoot {
                    HomePlacePicker(purpose: .current) { choice in
                        Task {
                            switch choice {
                            case .home(let place, let day): await model.answerHomeQuestion(place, since: day)
                            case .noHome: await model.answerHomeQuestionWithoutHome()
                            // Not offered while nothing is set in "Dein Zuhause" (purpose `.current`, mode automatic).
                            case .automatic, .place: break
                            }
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Abbrechen") { changing = false }
                        }
                    }
                }
                .sheetSize(.page)
            }
        }
    }

    /// The day proposed for `candidate`, never after today; nil while it is worked out.
    private func proposedDay(for candidate: HomeCandidate) -> Date? {
        guard let proposed, proposed.center == candidate.center else { return nil }
        return min(proposed.day, .now)
    }

    /// The year turned to for `candidate`; nil while the wheel stands on the proposed year.
    private func turnedYear(for candidate: HomeCandidate) -> Int? {
        guard let turned, turned.center == candidate.center else { return nil }
        return turned.year
    }

    /// "Seit September 2023": the month proposed from the photos, the year on a wheel beside it, turned right there
    /// (`HomeQuestion.sinceYears`, no month ahead). Another month comes through "Ändern", like another place.
    @ViewBuilder
    private func sinceRow(_ proposedDay: Date?, of candidate: HomeCandidate) -> some View {
        if let proposedDay {
            let month = proposedDay.formatted(.dateTime.month(.wide))
            let year = turnedYear(for: candidate) ?? Calendar.current.component(.year, from: proposedDay)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.s))
            layout {
                Text("Seit \(month)")
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true) // the wheel says it before its year
                YearWheel(year: Binding(get: { year }, set: { turned = Turned(center: candidate.center, year: $0) }),
                          years: HomeQuestion.sinceYears(proposed: proposedDay, now: .now, calendar: .current),
                          rowHeight: yearRow, label: String(localized: "Seit \(month)"), identifier: "homeQuestion.since")
                    .disabled(!canAnswer)
            }
        } else {
            // A fraction of a second: the day is worked out from the photos. As tall as the wheel, so nothing under it
            // moves when the wheel comes.
            HStack(spacing: Theme.Spacing.s) {
                ProgressView()
                    .accessibilityHidden(true) // the text beside it says what runs
                Text("Datum wird vorgeschlagen").foregroundStyle(.secondary)
            }
            .frame(minHeight: max(44, yearRow * 3), alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    /// "Stimmt" and "Ändern" side by side, one above the other at the accessibility sizes; why they wait under them.
    private func answers(_ candidate: HomeCandidate, since: Date?) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            layout {
                Button("Stimmt") {
                    guard let since else { return }
                    Task { await model.answerHomeQuestion(candidate, since: since) }
                }
                .disabled(!canAnswer || since == nil)
                .accessibilityHint(Text("Bestätigt Zuhause und Datum."))
                .accessibilityIdentifier("homeQuestion.confirm")
                Button("Ändern") { changing = true }
                    .disabled(!canAnswer)
                    .accessibilityIdentifier("homeQuestion.change")
            }
            .buttonStyle(CardActionButtonStyle())
            .environment(\.cardActionFillsWidth, true)
            if let reason = HomeQuestionCard.waitReason(model) {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// "Bist du öfter in Augsburg?": a place the user keeps coming back to (an open question "Bist du hier öfter?" of
/// the analysis), by its name (`AppModel.homeQuestionPlaceName`, known before the card shows), with the answers of
/// its trip card.
private struct HomeQuestionPlaceCard: View {
    @Environment(AppModel.self) private var model
    var candidate: RecurringPlaceCandidate

    private var answering: Bool { HomeQuestionStore.shared.answering != nil }

    var body: some View {
        let name = model.homeQuestionPlaceName(candidate) ?? ""
        Card {
            Label {
                Text("Bist du öfter in \(name)?")
            } icon: {
                IconTile(systemName: "mappin.and.ellipse", tint: Theme.accent)
            }
            .font(.headline)
            .labelStyle(WholeWordsLabelStyle(alignment: .leading))
            .accessibilityAddTraits(.isHeader)
            Text("Du warst \(candidate.stayCount)-mal dort, zuletzt im \(candidate.lastVisit.formatted(.dateTime.month(.wide).year())).")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Text("Etwa bei deinen Eltern, in einer Zweitwohnung oder bei der Arbeit? Dann sind das keine Reisen.")
                .font(.subheadline)
                .foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
            if answering {
                HomeQuestionWorking()
            } else {
                answers(name)
                // Skipped: asked on its trips, with their photos, as before; the next place comes.
                Button {
                    model.skipPlaceQuestion(candidate)
                } label: {
                    Text("Überspringen")
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("homeQuestion.skip")
            }
            HomeQuestionSettingsHint()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("homeQuestion.placeQuestion")
    }

    /// The two answers under each other, each as wide as the card, as on the trip card: side by side neither fits on one
    /// line, not even at the standard text size (Fuchs 17.12.2026 on his iPhone: „Beim rechten Button ist der Text
    /// abgeschnitten“, it read „Nein, das sind Reis…“).
    private func answers(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            VStack(spacing: Theme.Spacing.s) {
                Button("Ja, da bin ich öfter") {
                    Task { await model.answerPlaceQuestion(true, about: candidate, name: name) }
                }
                .disabled(!model.canChangeHome)
                .accessibilityIdentifier("homeQuestion.oftenHere.yes")
                // "Nein" changes no trip: only while a change in "Dein Zuhause" is applied it waits, as on the trip card.
                Button("Nein, das sind Reisen") {
                    Task { await model.answerPlaceQuestion(false, about: candidate, name: name) }
                }
                .disabled(model.homeChangeRunning)
                .accessibilityIdentifier("homeQuestion.oftenHere.no")
            }
            .buttonStyle(CardActionButtonStyle())
            .environment(\.cardActionFillsWidth, true)
            // The same reasons as the question on a trip (its "Ja" waits for the same things).
            if let reason = ProposalDetailView.oftenHereWaitReason(model, askedOnTheCard: true) {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// While an answer of the card is stored and the suggestions are made anew (a moment): the card stays and says so.
private struct HomeQuestionWorking: View {
    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            ProgressView()
                .accessibilityHidden(true) // the text beside it says what runs
            Text("Vorschläge werden angepasst …").foregroundStyle(.secondary)
        }
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("homeQuestion.working")
    }
}

/// Where every answer can be given or changed any time: "Dein Zuhause" in the settings (Fuchs: „Mit dem Hinweis das es
/// in den Einstellungen eingetragen werden kann.“).
private struct HomeQuestionSettingsHint: View {
    var body: some View {
        Text("Du kannst es jederzeit in den Einstellungen unter „Dein Zuhause“ ändern.")
            .font(.footnote)
            .foregroundStyle(.noteText)
            .fixedSize(horizontal: false, vertical: true)
    }
}
