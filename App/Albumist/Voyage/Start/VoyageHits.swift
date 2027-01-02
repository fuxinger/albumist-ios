#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// A trip in which a search found something.
struct VoyageHit: Identifiable, Equatable {
    var trip: AlbumProposal
    /// The photo that stands for it; nil: what was found there is never shown as a preview.
    var photo: AssetID?
    var id: AlbumistID { trip.id }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.photo == b.photo }
}

/// What the thread's own search said (`AppModel.voyageSearch`): the photos, how the word goes on that is none yet, and the trips they are from.
struct VoyageAnswer {
    var found = SearchResult()
    var ask: VoyageAsk?
    var hits: [VoyageHit] = []
    /// Other photos, another number: then a light runs along the thread. nil: nothing was found.
    var mark: Int?

    init() {}

    init(found: SearchResult, ask: VoyageAsk?, hits: [VoyageHit]) {
        (self.found, self.ask, self.hits) = (found, ask, hits)
        mark = found.ids.isEmpty ? nil : found.ids.hashValue
    }
}

/// What a search found, trip by trip, under the thread one writes on (A299), as the draft has it: a photo, the name, and when it was. After a tap the
/// search closes, and the thread fetches the trip (`VoyageStart`).
struct VoyageHits: View {
    var found: SearchResult
    /// The trips those photos are from (`AppModel.voyageSearch`).
    var hits: [VoyageHit]
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .title3) private var letters: CGFloat = 19
    @ScaledMetric(relativeTo: .title3) private var side: CGFloat = 58
    @ScaledMetric(relativeTo: .subheadline) private var small: CGFloat = 15
    @State private var showsAll = false
    /// So many at first.
    private static let first = 5

    var body: some View {
        // „Noch eine Reise“ would take the place of that trip.
        let shown = showsAll || hits.count <= Self.first + 1 ? hits : Array(hits.prefix(Self.first))
        VStack(alignment: .leading, spacing: 16) {
            VoyageHeard(found: found)
            ForEach(shown) { row($0).transition(.opacity) }
            if shown.count < hits.count { more(hits.count - shown.count) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, hits.isEmpty ? 0 : 14)
        .animation(.smooth(duration: 0.35), value: hits)
        .animation(.smooth(duration: 0.35), value: showsAll)
        .onChange(of: hits.map(\.id)) { showsAll = false }
    }

    private func row(_ hit: VoyageHit) -> some View {
        let words = model.tripWords(for: hit.trip, card: model.proposalCard(for: hit.trip)), when = words.when.isEmpty ? words.days : words.when
        return Button {
            backdrop?.wanted = hit.id
            navigator?.path = []
        } label: {
            HStack(spacing: 16) {
                VoyageTile(photo: hit.photo, side: min(side, 96))
                VStack(alignment: .leading, spacing: 1) {
                    VoyageWholeWords(text: words.name, size: min(letters, 38), weight: .medium).foregroundStyle(VoyageLook.words)
                    if !when.isEmpty { VoyageWholeWords(text: when, size: min(small, 30)).foregroundStyle(quiet) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(VoyagePress())
        // The button itself stays what VoiceOver taps.
        .accessibilityLabel(Text(verbatim: Counted.join([words.name, when].filter { !$0.isEmpty }, separator: ", ")))
        .accessibilityHint(Text(verbatim: "Holt die Reise her"))
        .accessibilityIdentifier("voyage.search.trip")
    }

    private func more(_ count: Int) -> some View {
        Button { showsAll = true } label: {
            Text(verbatim: "Noch \(count) Reisen")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(VoyageLook.words)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(VoyagePress())
        .accessibilityIdentifier("voyage.search.more")
    }

    private var quiet: Color { VoyageLook.words.opacity(contrast == .increased ? 0.9 : 0.68) }
}

/// A trip's small photo, from where the start page has its large ones.
private struct VoyageTile: View {
    var photo: AssetID?
    var side: Double
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.displayScale) private var displayScale
    @State private var shown: Shown?

    private struct Shown {
        var id: AssetID
        var picture: UIImage
        var focus: UnitPoint
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VoyageLook.breath.opacity(0.1)
            if photo == nil {
                Image(systemName: "eye.slash").foregroundStyle(VoyageLook.words.opacity(0.6)).frame(width: side, height: side)
            } else if let shown, shown.id == photo {
                let place = CoverLoader.placement(imageSize: shown.picture.size, focus: shown.focus, filling: CGSize(width: side, height: side))
                Image(uiImage: shown.picture)
                    .resizable()
                    .accessibilityIgnoresInvertColors()
                    .frame(width: place.width, height: place.height)
                    .offset(x: place.minX, y: place.minY)
                    .transition(.opacity)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.24, style: .continuous))
        .accessibilityHidden(true)
        .task(id: photo) {
            guard let photo else { return }
            let pixels = CGSize(width: side * displayScale, height: side * displayScale)
            let loaded = await CoverLoader.load(CoverLoader.Request(ids: [photo], pixels: pixels), from: backdrop?.photos ?? ThumbnailCache.shared)
            guard !Task.isCancelled, case .photo(let picture, let focus) = loaded.shown else { return }
            withAnimation(.easeOut(duration: 0.2)) { shown = Shown(id: photo, picture: picture, focus: focus) }
        }
    }
}

/// How the search read what was typed, where it does not stand there itself: a word spelled otherwise, a time, a word nobody knows.
private struct VoyageHeard: View {
    var found: SearchResult
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let words = found.tokens.compactMap { token -> String? in
            if token.kind == .ignored { return "„\(token.label)“ kennt die Suche nicht" }
            if let typed = token.typed { return "„\(typed)“ gelesen als \(token.label)" }
            return token.detail.map { "\(token.label): \($0)" }
        }
        if !words.isEmpty {
            Text(verbatim: words.joined(separator: "\n"))
                .font(.subheadline)
                .foregroundStyle(VoyageLook.words.opacity(contrast == .increased ? 0.9 : 0.68))
                .accessibilityIdentifier("voyage.search.heard")
        }
    }
}

/// Nothing was found, said as calmly as everything on this page. After the first letter there is nothing to say yet.
struct VoyageNothing: View {
    var state: SearchEmptyState?
    var text: String
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .title3) private var letters: CGFloat = 19

    private var words: (String, String)? {
        let typed = text.trimmingCharacters(in: .whitespaces)
        guard typed.count > 1 else { return nil }
        return switch state {
        case .notRecognized: ("„\(typed)“ kennt die Suche nicht", "Versuch es mit einem Ort, einem Jahr, einem Thema oder Text auf einem Screenshot.")
        case .noPhotos(let missing): ("Keine Fotos", "Zu „\(missing.label)“ gibt es keine Fotos in deiner Mediathek.")
        case .noMatch: ("Keine Fotos", "Kein Foto passt zu allem, was hier steht.")
        case nil: nil
        }
    }

    var body: some View {
        if let words {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: words.0).font(.system(size: min(letters, 38), weight: .medium)).foregroundStyle(VoyageLook.words)
                Text(verbatim: words.1).font(.subheadline).foregroundStyle(VoyageLook.words.opacity(contrast == .increased ? 0.9 : 0.68))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("voyage.search.nothing")
        }
    }
}
#endif
