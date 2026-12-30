import SwiftUI
import AlbumistCore

/// „Foto wählen“ (A68): all photos of the trip its picture may take, by day (`MapShare.photosToTake`: no papers, no screenshots, nothing near home).
/// A photo that is only in iCloud wears a cloud and cannot be taken: Albumist loads nothing.
struct TripSharePhotosView: View {
    var share: TripShare
    /// The photo being read after a tap.
    @State private var reading: AssetID?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let gap: CGFloat = 2

    var body: some View {
        GeometryReader { space in
            let side = max(1, (space.size.width - 2 * Self.gap) / 3)
            ScrollViewReader { scroll in
                ScrollView {
                    // Large words go along with the photos, they would hide them all at the bottom.
                    if !share.inCloud.isEmpty, typeSize.isAccessibilitySize { cloudNote }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: Self.gap), count: 3), alignment: .leading, spacing: Self.gap) {
                        ForEach(share.days) { day in
                            Section {
                                ForEach(day.ids, id: \.self) { id in cell(id, side: side).id(id) }
                            } header: {
                                Text(verbatim: day.title)
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, Theme.Spacing.l)
                                    .padding(.top, Theme.Spacing.l)
                                    .padding(.bottom, Theme.Spacing.s)
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                }
                // One in the first row is seen without it, and the note over the photos too.
                .onAppear { if let chosen, share.days.first?.ids.prefix(3).contains(chosen) != true { scroll.scrollTo(chosen, anchor: .center) } }
            }
        }
        .background(Theme.background)
        .safeAreaInset(edge: .bottom, spacing: 0) { if !share.inCloud.isEmpty, !typeSize.isAccessibilitySize { cloudNote } }
        .navigationTitle("Foto wählen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var chosen: AssetID? {
        if case .photo(let id) = share.choice { return id }
        return nil
    }

    private var cloudNote: some View {
        Label("Fotos mit Wolke liegen nur in iCloud. Öffne sie einmal in Fotos, dann kannst du sie hier nehmen.", systemImage: "icloud")
            .font(.footnote).foregroundStyle(.noteText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.l)
            .background(Theme.background)
            .accessibilityIdentifier("tripShare.cloudNote")
    }

    private func cell(_ id: AssetID, side: CGFloat) -> some View {
        let isChosen = chosen == id, isAway = share.inCloud.contains(id), facts = model.factsByID[id]
        return Button { take(id) } label: {
            AssetThumbnail(id: id, side: side, place: PhotoSpeech.place(of: facts))
                .environment(\.thumbnailShowsVideoLength, false)
                .frame(width: side, height: side)
                .clipped()
                .environment(\.photoPlace, .covered)
                .overlay(alignment: .bottomTrailing) {
                    Group {
                        if reading == id {
                            ProgressView().tint(.white).accessibilityHidden(true) // the photo's own label says it
                        } else if isAway {
                            Image(systemName: "icloud.fill").foregroundStyle(.white)
                        } else if isChosen {
                            Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(Theme.onAccent, Theme.accent)
                        }
                    }
                    .font(.title3)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .shadow(color: .black.opacity(isChosen ? 0 : 0.5), radius: 3)
                    .padding(6)
                    .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isAway || reading != nil)
        .accessibilityLabel(Text(verbatim: spokenDate(facts)))
        .accessibilityHint(isAway ? Text("Nur in iCloud") : Text(verbatim: ""))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("tripShare.pick")
        // Asked once a photo rests on the screen, not for every one that flies by.
        .task(id: id) {
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            await share.findOut(id)
        }
    }

    private func take(_ id: AssetID) {
        guard reading == nil else { return }
        reading = id
        Task {
            let isTaken = await share.take(id)
            reading = nil
            if isTaken { dismiss() }
        }
    }

    /// As in the app's other grids: the date and time on the clock where it was taken.
    private func spokenDate(_ facts: AssetFacts?) -> String {
        guard let wall = facts?.wallClock(or: .current) else { return String(localized: "Foto") }
        return wall.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: .gmt))
    }
}
