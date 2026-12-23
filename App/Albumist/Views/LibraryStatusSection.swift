import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The first section of the settings (E30-134, Fuchs 23.12.2026: "Ich finde das kann auch in die Einstellungen ganz oben.
/// Nimmt nur Platz"): how much is sorted and how far the analysis is, the two rows that stood at the end of the start page
/// (overview draft B of 19.11.), with the same sheets behind them. What shows is decided in `StatusRows` (tested on Linux);
/// the start page has the analysis only while it works or needs the user (`AnalysisPlace`).
///
/// Its own view: the analysis' many changes redraw these rows, not the whole form.
struct LibraryStatusSection: View {
    @Environment(AppModel.self) private var model
    @Binding var sheet: LibraryStatusSheet?
    /// Brings "Zählt als sortiert" on screen, further down in the settings.
    var showCounting: () -> Void

    var body: some View {
        if let rows = model.statusRows {
            Section {
                if let count = rows.count {
                    countRow(count).listRowInsets(EdgeInsets())
                }
                if let analysis = rows.analysis {
                    analysisRow(analysis).listRowInsets(EdgeInsets())
                }
            }
        }
    }

    // MARK: The analysis

    /// While the start page shows the analysis, this line only says so, without a count of its own.
    @ViewBuilder
    private func analysisRow(_ analysis: StatusRows.Analysis) -> some View {
        switch analysis {
        case .working:
            RingCardRow(title: Text("Analyse läuft")) {
                ProgressView()
                    .accessibilityHidden(true) // the words beside it say what runs
            } detail: {
                Text("Wie weit sie ist, siehst du auf der Startseite.")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.analysis.running")
        case .checking:
            RingCardRow(title: Text("Sucht neue Fotos")) {
                ProgressView()
                    .accessibilityHidden(true) // the words beside it say what runs
            } detail: {
                EmptyView()
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.analysis.running")
        case .stopped:
            RingCardRow(title: Text("Analyse pausiert")) {
                Image(systemName: "pause.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.noteText)
                    .accessibilityHidden(true)
            } detail: {
                Text("Auf der Startseite geht es weiter.")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.analysis.paused")
        case .done(let line):
            doneRow(line)
        }
    }

    /// Nothing runs: the analysis in one line (draft B), its numbers in the sheet "Analyse". The check mark only when
    /// it is done; a line that stopped part way has the count card's hourglass (D-19).
    private func doneRow(_ line: AnalysisDoneLine) -> some View {
        Button { sheet = .analysis } label: {
            RingCardRow(title: Self.title(line), chevron: true) {
                Image(systemName: line.isDone ? "checkmark.circle.fill" : "hourglass")
                    .font(.title2)
                    .foregroundStyle(line.isDone ? Theme.accent : Color.noteText)
                    .accessibilityHidden(true)
            } detail: {
                if line.restFollows {
                    Text("Den Rest holt Albumist später nach")
                } else if let date = model.analysis.lastRun {
                    LastCheckLine(date: date)
                } else {
                    Text("Neue Fotos erkennt Albumist von selbst.")
                }
            }
        }
        .buttonStyle(RingCardRowButtonStyle())
        // UI runs read how the image requests ended (all demo photos were unreadable there).
        .accessibilityValue(UITestSupport.isRunning ? "image loads: \(ImageLoadStats.summary)" : "")
        .accessibilityIdentifier("analysis.summary")
    }

    /// The line's words, also for the UI runs' marker on the start page (`AnalysisAtRestMarker`).
    static func title(_ line: AnalysisDoneLine) -> Text {
        switch line {
        case .all(let photos): Text("Alle \(photos.formatted()) Fotos analysiert")
        // Cut off part way: how far it got, never "Analyse fertig" (second review).
        case .partly(let analyzed, let photos): Text("\(analyzed.formatted()) von \(photos.formatted()) Fotos analysiert")
        // Only photos given up are open (Z490): done, and said which way.
        case .unreadable(let photos): Text("Fertig, \(photos) \(photos.formatted()) Fotos ließen sich nicht lesen")
        case .restLater: Text("Analyse fertig")
        }
    }

    // MARK: The sorted count

    /// The ring's row (draft B): the ring, "495 von 3.114" and what it counts; the other states
    /// in the same place, each with its words. Every number agrees with "Alle 246 Fotos
    /// analysiert" in the sheet "Analyse": the ring's total and what it leaves out add up to
    /// those photos (P3-03).
    @ViewBuilder
    private func countRow(_ count: SortedCountCard) -> some View {
        switch count {
        case .counting:
            // No suggestion yet, so no photo can count as sorted: no "0 von 0" or "0 von 246"
            // (first start, after the decisions came back from the backup). The empty ring
            // turns while the analysis works.
            RingCardRow(title: Text("Noch nichts sortiert"), titleFont: Self.ringTitleFont) {
                SortedRing(fraction: nil) {
                    ProgressView()
                        .accessibilityHidden(true) // "Noch nichts sortiert" beside it says it
                }
            } detail: {
                Text("Albumist sieht sich deine Fotos an")
            }
        case .notCountedYet:
            // The same before the first suggestions, while the analysis does not run (paused,
            // waiting for the device or for Photos, ended early): nothing turns, the analysis
            // below says why (second review of P3-03).
            RingCardRow(title: Text("Noch nicht gezählt"), titleFont: Self.ringTitleFont) {
                Image(systemName: "hourglass")
                    .font(.title2)
                    .foregroundStyle(.noteText)
                    .accessibilityHidden(true) // "Noch nicht gezählt" beside it says it
            } detail: {
                Text("Die Zahl kommt, sobald die Analyse weiterläuft.")
            }
        case .recounting(let recount):
            // Rebuilding: no false 0 %, the last count marked as being recounted.
            RingCardRow(title: Text("Wird neu gezählt"), titleFont: Self.ringTitleFont) {
                SortedRing(fraction: nil) {
                    ProgressView()
                        .accessibilityHidden(true) // "Wird neu gezählt" beside it says it
                }
            } detail: {
                if recount.isForLabels {
                    // Photos analysed before "Themen" or "Dokumente" became a main area get
                    // their labels: the count would fall photo by photo meanwhile
                    // (`RecountState`).
                    Text("Zuletzt \(recount.fully.formatted()) von \(recount.total.formatted()) sortiert. Die neue Zahl kommt, sobald die Fotos für die neuen Bereiche angesehen sind.")
                } else {
                    Text("Zuletzt \(recount.fully.formatted()) von \(recount.total.formatted()) sortiert. Die neue Zahl kommt mit den ersten Vorschlägen.")
                }
            }
        case .recountWaiting(let recount):
            // The same held count while the analysis does not work (paused, waiting for the
            // device or for Photos, ended early): it stands still, nothing turns, the analysis
            // below says why (third look at P3-03).
            RingCardRow(title: Text("Zuletzt \(recount.fully.formatted()) von \(recount.total.formatted()) sortiert"),
                        titleFont: Self.ringTitleFont) {
                Image(systemName: "hourglass")
                    .font(.title2)
                    .foregroundStyle(.noteText)
                    .accessibilityHidden(true) // the held count beside it says it
            } detail: {
                Text("Wird weitergezählt, sobald die Analyse weiterläuft.")
            }
        case .noMainAreaChosen:
            // No main area counts (none chosen, or the chosen ones turned off): the ring
            // stayed at "0 von 300 sortiert" for good. The row leads to the switches further down.
            Button(action: showCounting) {
                RingCardRow(title: Text("Kein Bereich zählt als sortiert"), titleFont: Self.ringTitleFont, chevron: true) {
                    Image(systemName: "circle.dashed")
                        .font(.title2)
                        .foregroundStyle(.noteText)
                        .accessibilityHidden(true)
                } detail: {
                    Text("Wähle unter „Zählt als sortiert“, welche Bereiche zählen.")
                }
            }
            .buttonStyle(RingCardRowButtonStyle())
            .accessibilityIdentifier("settings.chooseCounting")
        case .nothingToSort(let notCounted):
            // Counted, and every photo is left out (all of them ignored, for example):
            // said in words, not as "0 von 0 sortiert" (question to Fuchs, 18.11.).
            RingCardRow(title: Text("Nichts zu sortieren"), titleFont: Self.ringTitleFont) {
                Image(systemName: "checkmark.circle")
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            } detail: {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(SortedWords(model: model).areas)
                    if let text = SortedWords(model: model).notCounted(notCounted, besidesRing: false) {
                        Text(text)
                    }
                }
                .monospacedDigit()
            }
        case .nothingSortedYet:
            // Nothing the ring counts is sorted yet (U-01, decision Fuchs 29.11.2026, changes the earlier ring decision):
            // no "0 %" beside "Alle 247 Fotos analysiert". The ring comes with the first sorted photo (`StatusRows`).
            EmptyView()
        case .ring(let ring):
            let words = SortedWords(model: model)
            SortedRingRow(ring: ring, subject: words.subject, explanation: words.meaning,
                          recounted: model.recountNote != nil) {
                sheet = .sorted
            }
        }
    }

    /// The ring row's first line: the draft's 19 pt semibold.
    private static var ringTitleFont: Font { .title3.weight(.semibold) }
}

/// What the rows of `LibraryStatusSection` open. Presented by the settings, not from a row: the row goes when an analysis
/// starts, and would take its sheet with it.
enum LibraryStatusSheet: String, Identifiable {
    case sorted, analysis
    var id: String { rawValue }
}

/// The sheets "Sortiert" and "Analyse" over the settings, with the numbers as they stand (nil ring: counted again just now).
struct LibraryStatusSheetContent: View {
    @Environment(AppModel.self) private var model
    var sheet: LibraryStatusSheet
    /// "Was zählt, ändern" in the sheet "Sortiert".
    var showCounting: () -> Void

    var body: some View {
        switch sheet {
        case .sorted:
            let ring: SortedCountCard.Ring? = if case .ring(let ring) = model.sortedCount { ring } else { nil }
            let words = SortedWords(model: model)
            SortedSheet(ring: ring, subject: words.subject, explanation: words.meaning, areas: words.areas,
                        notCounted: ring.flatMap { words.notCounted($0.notCounted, besidesRing: true) }, onChange: showCounting)
        case .analysis:
            AnalysisSummarySheet()
        }
    }
}

/// The ring's row (draft B): the ring with its percent and a small "i" that says what
/// "sortiert" means (`LearnMore`), then "495 von 3.114" with what it counts and a chevron to the
/// sheet "Sortiert". Two buttons side by side, never one inside the other; at the accessibility
/// text sizes the ring sits above the words.
private struct SortedRingRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var column: CGFloat = 54
    @ScaledMetric(relativeTo: .caption) private var infoSide: CGFloat = 17
    @State private var showsWhat = false
    var ring: SortedCountCard.Ring
    var subject: Text
    var explanation: WhatSorted
    /// The count was made anew lower than before (`RecountState.LowerNote`): the sheet says why.
    var recounted: Bool
    var onOpen: () -> Void

    var body: some View {
        let side = min(column, 108)
        let shown = OrganizationStatusResolver.Progress.shownShare(ring.fraction)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 0))
        layout {
            Button { showsWhat = true } label: {
                SortedRing(fraction: ring.fraction)
                    .frame(width: side, height: side)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: min(infoSide, 28), weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .background(Circle().fill(Theme.card))
                            .offset(x: 3, y: 3)
                    }
                    .padding(.leading, Theme.Spacing.l)
                    .padding(.trailing, 14)
                    .padding(.vertical, Theme.Spacing.m)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Was heißt sortiert?"))
            .accessibilityValue(Text(shown, format: .percent.precision(.fractionLength(0))))
            .accessibilityIdentifier("settings.sortedInfo")
            .popover(isPresented: $showsWhat) {
                // At the largest text sizes on a small iPhone the two lines and "Mehr erfahren"
                // can be taller than the room beside the ring: they scroll then (review A of
                // design wave 1).
                ViewThatFits(in: .vertical) {
                    whatSorted
                    ScrollView { whatSorted }
                }
                .frame(idealWidth: 320)
                .presentationCompactAdaptation(.popover)
            }
            Button(action: onOpen) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ring.fully.formatted()) von \(ring.total.formatted())")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .monospacedDigit()
                        subject
                            .font(.subheadline)
                            .foregroundStyle(.noteText)
                        if recounted {
                            Text("Neu gezählt · Mehr dazu")
                                .font(.subheadline)
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.leading, typeSize.isAccessibilitySize ? Theme.Spacing.l : 0)
                .padding(.trailing, 14)
                .padding(.vertical, Theme.Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(RingCardRowButtonStyle())
            .accessibilityIdentifier("settings.sorted")
        }
    }

    /// What "sortiert" means: two lines and "Mehr erfahren" (decision 8A).
    private var whatSorted: some View {
        LearnMore(short: explanation.short, full: explanation.full, title: Text("Was heißt sortiert?"))
            .padding(Theme.Spacing.l)
    }
}

/// In UI runs only: what the settings' line says, readable on the start page once nothing runs. The tests ask it after every
/// step ("nothing runs", "all 246 photos analysed"); through the settings each of these looks would take three taps.
struct AnalysisAtRestMarker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if UITestSupport.isRunning, model.analysisCard == nil, !model.analysisEnded, let line = model.doneLine {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(LibraryStatusSection.title(line))
                .accessibilityValue("image loads: \(ImageLoadStats.summary)")
                .accessibilityIdentifier("analysis.atRest")
        }
    }
}
