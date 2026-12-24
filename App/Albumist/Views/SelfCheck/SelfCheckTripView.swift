import SwiftUI
import AlbumistCore

/// Why Albumist asks about a trip (A157): each day with photos at home, those of the trip beside them. The trip's own page
/// holds only its photos, so the contradiction shows nowhere else. "Stimmt" takes the hint away, "Reise öffnen" leads to
/// everything a trip can be changed with.
struct SelfCheckTripView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(Navigator.self) private var navigator: Navigator?
    var ref: ProposalRef
    @State private var comparison: SelfCheckComparison?
    @State private var isMade = false

    var body: some View {
        let proposal = model.proposals.first { $0.id == ref.proposal.id } ?? ref.proposal
        List {
            if let comparison {
                Section {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text(SelfCheckText.reason(comparison)).font(.headline)
                        Text("Vielleicht hat jemand anderes fotografiert (geteilte Mediathek) oder eine Kamerauhr ging falsch.")
                            .font(.subheadline).foregroundStyle(.noteText)
                    }
                    .accessibilityElement(children: .combine)
                }
                .listRowBackground(Color.clear)
                ForEach(comparison.days) { day in
                    Section(day.title) {
                        if let trip = day.trip { SelfCheckSide(title: Text("Auf der Reise"), side: trip) }
                        SelfCheckSide(title: Text("Zu Hause"), side: day.home)
                    }
                }
                Section {} footer: {
                    Text("Gehört die Reise nicht dir, öffne sie und wähle dort „Nicht jetzt“.")
                }
            } else if isMade {
                Text("An dieser Reise ist nichts mehr auffällig.").foregroundStyle(.noteText)
            }
        }
        .onPageGround()
        .navigationTitle(model.userTitles[proposal.id] ?? proposal.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SelfCheckBar {
                Button("Reise öffnen") { Navigator.push(.proposal(ProposalRef(proposal)), on: navigator) }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityShowsLargeContentViewer()
                    .accessibilityIdentifier("selfCheck.openTrip")
            } confirm: {
                await model.confirmInSelfCheck(proposal)
                dismiss()
            }
        }
        .accessibilityIdentifier("selfCheck.tripPage")
        .task(id: model.factsVersion) {
            comparison = await model.selfCheckComparisons(of: [ref.proposal.id])[ref.proposal.id]
            isMade = true
        }
    }
}

/// The photos dated in the future: only the user can put their date right, in Photos.
struct SelfCheckPhotosView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let photos = model.selfCheckSummary.futurePhotos
        // No `List`: a camera with a wrong year leaves thousands of them, and a grid inside one row of a list makes all its
        // photos at once (second check of 22.12.2026).
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text("Das Datum kannst du in der Fotos-App ändern.").font(.subheadline).foregroundStyle(.noteText)
                SelfCheckPhotos(photos: photos.sorted(), limit: nil)
            }
            .padding(Theme.Spacing.l)
        }
        .background(Theme.background)
        .navigationTitle(SelfCheckText.futurePhotos)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SelfCheckBar {} confirm: {
                await model.confirmInSelfCheck(future: photos)
                dismiss()
            }
        }
        .accessibilityIdentifier("selfCheck.photosPage")
    }
}

/// One side of a day: "Auf der Reise", how many photos and from when to when, and the first of them.
private struct SelfCheckSide: View {
    var title: Text
    var side: SelfCheckComparison.Side

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                title.font(.body.weight(.medium))
                Text(verbatim: side.countText + ", " + times).font(.footnote).foregroundStyle(.noteText)
            }
            .accessibilityElement(children: .combine)
            SelfCheckPhotos(photos: side.photos, limit: 4)
        }
        .padding(.vertical, 2)
    }

    /// "10:12 bis 16:40", on the clock where they were taken; one time for one photo.
    private var times: String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened, timeZone: .gmt)
        let first = side.first.formatted(style), last = side.last.formatted(style)
        return first == last ? first : String(localized: "\(first) bis \(last)")
    }
}

/// Some of the photos; a tap opens one large, with all of them to swipe through.
private struct SelfCheckPhotos: View {
    @Environment(AppModel.self) private var model
    var photos: [AssetID]
    /// At most so many, none of them a sensitive document (`PreviewPicker.evenly`), however few there are (Z518). nil: every one,
    /// because the user has to see which photos it is about.
    var limit: Int?
    @State private var viewing: PhotoViewer.Start?
    @Namespace private var zoom

    var body: some View {
        let facts = model.factsByID
        let shown = limit.map { PreviewPicker.evenly(photos, count: $0, ranks: model.previewRanks) { $0 } } ?? photos
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 4), spacing: 3) {
            ForEach(shown, id: \.self) { id in
                Button { viewing = PhotoViewer.Start(id: id, ids: photos) } label: {
                    AssetThumbnail(id: id, side: 100, place: PhotoSpeech.place(of: facts[id])).aspectRatio(1, contentMode: .fill)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(AssetThumbnail.spokenDate(facts[id]?.asset.creationDate, facts: facts[id])))
                .matchedTransitionSource(id: id, in: zoom)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .fullScreenCover(item: $viewing) { start in
            PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)
                .navigationTransition(.zoom(sourceID: start.id, in: zoom))
        }
    }
}

/// The page's buttons where the thumb is: another way on the left, "Stimmt" as the main one.
private struct SelfCheckBar<Other: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder var other: Other
    var confirm: @MainActor () async -> Void
    @State private var busy = false

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s)) : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        layout {
            other
            Button("Stimmt") {
                busy = true
                Task {
                    await confirm()
                    busy = false
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier("selfCheck.confirm")
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .pinnedBar()
    }
}
