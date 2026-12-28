import SwiftUI
import AlbumistCore

/// "Selbsttest" in the settings (A157, E30-99): a row of its own with the state as its value, no badge and no message
/// anywhere else. Quiet on purpose: it is there for whoever wants to know.
struct SelfCheckRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PushLink(.selfCheck) {
            LabeledContent {
                if model.selfCheck.isLoaded { Text(SelfCheckText.value(model.selfCheckSummary)) }
            } label: {
                Label("Selbsttest", systemImage: "checklist").symbolAboveRowWords()
            }
        }
        .accessibilityIdentifier("settings.selfCheck")
        .task { await model.loadSelfCheck() }
    }
}

/// What Albumist checked in its own result: the state, the trips worth a look, and the five things it checks, each with a
/// tick only where it really looked. It only reads; nothing here changes a photo or an album.
struct SelfCheckView: View {
    @Environment(AppModel.self) private var model
    /// The photos behind the hints, for the number of days in their reasons (`AppModel.selfCheckComparisons`).
    @State private var comparisons: [AlbumistID: SelfCheckComparison] = [:]
    /// "Alles andere ist in Ordnung" (or "bisher") was opened.
    @State private var showsTopics = false

    var body: some View {
        let summary = model.selfCheckSummary
        List {
            SelfCheckHead(summary: summary)
            if !summary.trips.isEmpty { trips(summary) }
            if !summary.futurePhotos.isEmpty { photos(summary) }
            if case .hints = summary.state {
                Section {
                    DisclosureGroup(isExpanded: $showsTopics) {
                        SelfCheckTopics(summary: summary)
                    } label: {
                        // One tick for all of them only where each has its own.
                        Label { Text(SelfCheckText.rest(summary)) } icon: { SelfCheckSign(mark: summary.everyLineHasItsTick ? .fine : .open(atNight: true)) }
                            .symbolAboveRowWords()
                    }
                    .accessibilityIdentifier("selfCheck.topics")
                } footer: {
                    if let checked = SelfCheckText.checked(summary) { Text(checked) }
                }
            } else {
                Section {
                    SelfCheckTopics(summary: summary)
                } header: {
                    Text("Das prüft Albumist")
                } footer: {
                    if summary.state != .fault {
                        Text("Läuft von allein, nachts beim Laden besonders gründlich. An deinen Fotos und Alben ändert er nichts.")
                    }
                }
            }
            if summary.state == .fault {
                Section {
                    DiagnosticShareRow()
                } footer: {
                    Text("Mit der Diagnose lässt sich der Fehler finden. Von allein wird nichts gesendet.")
                }
            }
        }
        .onPageGround()
        .navigationTitle("Selbsttest")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("selfCheck.page")
        .task(id: summary.trips) { comparisons = await model.selfCheckComparisons(of: summary.trips.map(\.id)) }
    }

    private func trips(_ summary: SelfCheckSummary) -> some View {
        Section("Reisen") {
            ForEach(summary.trips) { hint in
                if let proposal = model.proposals.first(where: { $0.id == hint.id }) {
                    PushLink(.selfCheckTrip(ProposalRef(proposal))) {
                        SelfCheckTripRow(proposal: proposal, reason: comparisons[hint.id].map(SelfCheckText.reason) ?? SelfCheckText.reason(hint.reason))
                    }
                    .accessibilityIdentifier("selfCheck.trip")
                }
            }
        }
    }

    private func photos(_ summary: SelfCheckSummary) -> some View {
        Section("Fotos") {
            PushLink(.selfCheckPhotos) {
                LabeledContent(SelfCheckText.futurePhotos, value: summary.futurePhotos.count.formatted())
            }
            .accessibilityIdentifier("selfCheck.photos")
        }
    }
}

/// The state in one look: a sign, its words, one line below.
private struct SelfCheckHead: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var summary: SelfCheckSummary

    var body: some View {
        Section {
            VStack(spacing: Theme.Spacing.s) {
                Image(systemName: symbol)
                    .font(.system(size: typeSize.isAccessibilitySize ? 56 : 44))
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(SelfCheckText.headline(summary))
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if let detail = SelfCheckText.detail(summary) {
                    Text(detail).font(.subheadline).foregroundStyle(.noteText)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("selfCheck.state")
        }
        .listRowBackground(Color.clear)
    }

    private var symbol: String {
        switch summary.state {
        case .notChecked: "clock"
        case .fine, .fineSoFar: "checkmark.circle.fill"
        case .hints: "eye"
        case .fault: "exclamationmark.triangle.fill"
        }
    }

    private var color: Color {
        switch summary.state {
        case .notChecked: Theme.noteText
        case .fine, .fineSoFar, .hints: Theme.accent
        case .fault: Theme.tint(for: .documents)
        }
    }
}

/// The five lines. Before the first pass none has a sign.
private struct SelfCheckTopics: View {
    var summary: SelfCheckSummary

    var body: some View {
        ForEach(SelfCheckSummary.Topic.allCases, id: \.self) { topic in
            let mark = summary.marks[topic] ?? .open(atNight: false)
            let note = summary.state == .notChecked ? nil : SelfCheckText.note(topic, mark)
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SelfCheckText.title(topic))
                    if let note { Text(note).font(.footnote).foregroundStyle(.noteText) }
                }
            } icon: {
                SelfCheckSign(mark: mark)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [SelfCheckText.title(topic), SelfCheckText.spoken(mark), note].compactMap(\.self).joined(separator: ", ")))
            .accessibilityIdentifier("selfCheck.topic.\(topic.rawValue)")
        }
    }
}

/// The sign of a line: a tick where Albumist looked and found nothing, a warning at a fault, else nothing in its place (and no empty line
/// where it stands above the words, `onPageGround`). For the eye only: a list leaves the icon of a `Label` out of what VoiceOver says of
/// the row, so the row says it (`SelfCheckText.spoken`).
private struct SelfCheckSign: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var mark: SelfCheckSummary.Mark

    var body: some View {
        Group {
            switch mark {
            case .fine: Image(systemName: "checkmark").foregroundStyle(Theme.accent)
            case .fault: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.tint(for: .documents))
            case .open, .doesNotApply: if !typeSize.isAccessibilitySize { Image(systemName: "checkmark").hidden() }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A trip worth a look: its cover, name and days, and why.
private struct SelfCheckTripRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var proposal: AlbumProposal
    var reason: String

    var body: some View {
        let card = model.proposalCard(for: proposal)
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            if !typeSize.isAccessibilitySize {
                CoverThumbnail(id: model.proposalRowCover(for: proposal), side: 56)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: card.title).font(.body.weight(.medium))
                card.styledSubtitle.font(.footnote).foregroundStyle(.noteText)
                Text(reason).font(.subheadline)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
