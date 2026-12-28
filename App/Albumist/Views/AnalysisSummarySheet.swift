import SwiftUI
import AlbumistCore
import AlbumistEngine

/// "Analyse" (the analysis' line in the settings opens it, and "Analyse fertig" on the start page): how many photos are
/// analysed and when Albumist last looked, what a check found, what it does later, which photos it gave up (Z490), and
/// "Neu prüfen". All of it stood on the analysis card before design wave 1.
struct AnalysisSummarySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// A photo given up, opened large.
    @State private var viewing: PhotoViewer.Start?

    var body: some View {
        NavigationRoot {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    summary
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .navigationTitle("Analyse")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                        .accessibilityIdentifier("analysis.summary.done")
                }
            }
            .fullScreenCover(item: $viewing) { start in
                PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)
            }
        }
    }

    @ViewBuilder
    private var summary: some View {
        let counts = model.analysisCounts
        let stack = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout())
        stack {
            VStack(alignment: .leading, spacing: 2) {
                // Says what is done, so "aktuell" is not read as "stopped" (first device test 15.11.).
                Group {
                    if counts.photos == 0 {
                        Text("Analyse aktuell")
                    } else if counts.analyzed >= counts.photos {
                        Text("Alle \(counts.photos.formatted()) Fotos analysiert")
                    } else {
                        Text("\(counts.analyzed.formatted()) von \(counts.photos.formatted()) Fotos analysiert")
                    }
                }
                .font(.headline)
                // UI runs read how the image requests ended (all demo photos were unreadable there).
                .accessibilityValue(UITestSupport.isRunning ? "image loads: \(ImageLoadStats.summary)" : "")
                if let date = model.analysis.lastRun {
                    LastCheckLine(date: date)
                        .font(.subheadline).foregroundStyle(.noteText)
                } else {
                    Text("Neue Fotos erkennt Albumist von selbst.").font(.subheadline).foregroundStyle(.noteText)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer() }
            // The card shows the check at once: the sheet goes. A tap of the person, like the same
            // button in `EmptyLibraryCard`: a long check may ask iOS for background time (S-03 review).
            Button {
                model.startAnalysis(cause: .tap)
                dismiss()
            } label: { TapTarget("Neu prüfen") }
        }
        if let report = model.analysis.lastReport, model.analysis.lastRun != nil, model.analysis.kind == .check {
            // What "Neu prüfen" found, so a check that ends after a few seconds is clearly done.
            // Photos that only got their labels ("Themen" or "Dokumente" turned on) are no new
            // photos (review of the labels fix, M2); both in one line (second review, nit).
            Group {
                if report.newPhotosAnalyzed > 0 && report.labelsAdded > 0 {
                    Text("""
                        Beim Prüfen \(report.newPhotosAnalyzed) \(report.newPhotosAnalyzed.formatted()) neue Fotos analysiert \
                        und \(report.labelsAdded) \(report.labelsAdded.formatted()) weitere für die neuen Bereiche angesehen.
                        """)
                } else if report.newPhotosAnalyzed > 0 {
                    Text("Beim Prüfen \(report.newPhotosAnalyzed) \(report.newPhotosAnalyzed.formatted()) neue Fotos analysiert.")
                } else if report.labelsAdded > 0 {
                    Text("Beim Prüfen \(report.labelsAdded) \(report.labelsAdded.formatted()) Fotos für die neuen Bereiche angesehen.")
                } else if report.newOrChanged == 0 && report.removed == 0 {
                    Text("Beim Prüfen keine neuen Fotos gefunden.")
                }
            }
            .font(.footnote).foregroundStyle(.noteText)
        }
        if counts.labelsMissing > 0 {
            // Analysed before "Themen" or "Dokumente" was turned on and still without their image
            // labels (no run yet, or a read that failed waits for its retry): said apart, the
            // count above stays (second review of the labels fix, finding 6).
            Label("Für die neuen Bereiche fehlen noch \(counts.labelsMissing) \(counts.labelsMissing.formatted()) Fotos.", systemImage: "hourglass")
                .font(.footnote).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
        }
        // Those given up have their own part below (Z490).
        let trying = counts.unreadable - counts.givenUp.count
        if trying > 0 {
            Label("\(trying) \(trying.formatted()) Fotos konnten noch nicht gelesen werden. Albumist versucht es später noch einmal.",
                  systemImage: "exclamationmark.icloud")
                .font(.footnote).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("analysis.unread.trying")
        }
        if let pending = model.analysis.lastReport?.placesPendingOnline, pending > 0 {
            // Photos, not places, and only the town is missing: "3.347 Orte werden später genauer bestimmt" said neither (Z491).
            Label("Bei \(pending) \(pending.formatted()) Fotos fehlt noch der Name der Stadt.", systemImage: "mappin.and.ellipse")
                .font(.footnote).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let waiting = model.analysis.lastReport?.textWaitingForOriginal, waiting > 0 {
            Label("\(waiting) \(waiting.formatted()) Dokumente liegen nur in iCloud und werden später gelesen.", systemImage: "icloud")
                .font(.footnote).foregroundStyle(.noteText)
        }
        if !counts.givenUp.isEmpty {
            GivenUpPhotos(photos: counts.givenUp) { viewing = PhotoViewer.Start(id: $0, ids: counts.givenUp.map(\.id)) }
        }
    }
}

/// The photos given up after three tries (Z490, Fuchs 23.12.2026: one photo stayed open for five weeks, and nothing said which
/// one): each with its picture as far as Photos has one, when it was taken and why it could not be read; a tap opens it.
private struct GivenUpPhotos: View {
    @Environment(AppModel.self) private var model
    var photos: [UnreadPhoto]
    var open: (AssetID) -> Void
    @State private var showsAll = false
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 56

    /// A few at first: a library with its originals in iCloud and no network may have many.
    private static let shownFirst = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(photos.count) \(photos.count.formatted()) Fotos ließen sich nicht lesen")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("analysis.unread.title")
            // What is only in iCloud is tried every day (`ContentAnalysis.inCloudRetrySpacing`), a file that cannot be read once a week.
            (photos.contains { $0.onlyInCloud == true }
                ? Text("Albumist versucht es jeden Tag noch einmal.") : Text("Albumist versucht es jede Woche noch einmal."))
                .font(.footnote)
                .foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Theme.Spacing.s)
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(showsAll ? photos : Array(photos.prefix(Self.shownFirst))) { photo in
                    row(photo)
                }
            }
            if !showsAll, photos.count > Self.shownFirst {
                Button { showsAll = true } label: { TapTarget("Alle anzeigen") }
                    .accessibilityIdentifier("analysis.unread.all")
            }
        }
        .padding(.top, Theme.Spacing.s)
    }

    private func row(_ photo: UnreadPhoto) -> some View {
        Button { open(photo.id) } label: {
            HStack(spacing: Theme.Spacing.m) {
                AssetThumbnail(id: photo.id, side: min(side, 96)).environment(\.thumbnailShowsVideoLength, false)
                    .frame(width: min(side, 96), height: min(side, 96))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                    .accessibilityHidden(true) // the words beside it name it
                VStack(alignment: .leading, spacing: 2) {
                    Text(taken(photo))
                        .foregroundStyle(Color.primary)
                    if let reason = Self.reason(photo) {
                        reason
                            .font(.footnote)
                            .foregroundStyle(.noteText)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Theme.Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("analysis.unread.photo")
    }

    /// On the photo's own clock, as its details say it.
    private func taken(_ photo: UnreadPhoto) -> String {
        guard let date = photo.date else { return String(localized: "Ohne Datum") }
        return PhotoTitle.takenAt(date, zone: model.factsByID[photo.id]?.timeZone, currentZone: .current,
                                  words: model.proposalWords, clock: AppModel.deviceClock())
    }

    /// Why it could not be read; nil until the next try for one given up before the reason was kept.
    private static func reason(_ photo: UnreadPhoto) -> Text? {
        switch photo.onlyInCloud {
        case true?: Text("Liegt nur in iCloud, nicht auf dem iPhone.")
        case false?: Text("Die Datei lässt sich nicht öffnen.")
        case nil: nil
        }
    }
}

/// „Gerade eben geprüft“ in the first minute, not „Zuletzt geprüft jetzt“ (P3-18). Drawn again a
/// minute after the check and every minute from there, so neither stays after its minute has
/// passed (a timeline by the clock's minute kept „Gerade eben“ up to two minutes).
struct LastCheckLine: View {
    var date: Date

    var body: some View {
        TimelineView(.periodic(from: date, by: LastCheck.justNowSpan)) { context in
            switch LastCheck(date, now: context.date) {
            case .justNow: Text("Gerade eben geprüft")
            case .earlier(let checked): Text("Zuletzt geprüft \(checked.formatted(.relative(presentation: .named)))")
            }
        }
    }
}
