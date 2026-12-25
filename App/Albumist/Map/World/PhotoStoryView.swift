import SwiftUI
import AlbumistCore
import AlbumistMap

/// The photos of a short trip or of one place, shown one after another (a trip in one town has
/// no film: Fuchs, 26.11.2026; from two stations it plays, 30.11.2026).
struct WorldPhotoStory: Identifiable {
    let id = UUID()
    let pages: [Page]

    struct Page: Hashable {
        let photo: AssetID
        let title: String
        let subtitle: String
    }

    init(trip: MapTrip, photos: TripPhotos, places: [Int]) {
        var pages: [Page] = []
        let when = WorldMapText.when(trip.geometry)
        var placeOf: [AssetID: Int] = [:]
        for index in places where photos.byPlace.indices.contains(index) {
            for id in photos.byPlace[index] { placeOf[id] = index }
        }
        // All of the trip's photos for the whole trip, only the places' photos for a place.
        // In time order, without what the film leaves out (`TripPhotos.story`, A70, E30-117): the story moves on by itself
        // like the film.
        for id in photos.story(ofPlaces: Self.isWhole(trip, places) ? nil : places) {
            let title = placeOf[id].map { WorldMapText.placeName(trip, $0) } ?? trip.title
            pages.append(Page(photo: id, title: title, subtitle: when))
        }
        self.pages = pages
    }

    /// All the trip's places: then its story also shows the photos taken at none of them.
    static func isWhole(_ trip: MapTrip, _ places: [Int]) -> Bool { places.count == trip.geometry.places.count }
}

/// Full screen, one photo at a time: bars at the top show where the story is, a tap on the right
/// goes on, on the left back; each photo stays `secondsPerPhoto` and the story closes after the
/// last. With Reduce Motion the photos do not move on by themselves.
///
/// With VoiceOver (senior review 4, V-01) nothing moves on or closes by itself (`PhotoStoryStep`):
/// the photo is one adjustable image that says its place, date and position ("Lissabon, Mai 2024,
/// Foto 3 von 12"; a swipe up or down moves on or back), and escape closes the story.
struct PhotoStoryView: View {
    static let secondsPerPhoto = 3.5
    let story: WorldPhotoStory
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var index = 0
    /// Round buttons grow with the text size (their size at the default text size).
    @ScaledMetric(relativeTo: .body) private var buttonSide: CGFloat = 44
    @State private var shownSince = Date.now

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if story.pages.indices.contains(index) {
                let page = story.pages[index]
                AssetThumbnail(id: page.photo, side: 600).environment(\.thumbnailShowsVideoLength, false)
                    .environment(\.photoPlace, .underWords)
                    .ignoresSafeArea()
                    .id(page.photo)
                    .transition(.opacity)
                taps(page)
                VStack(alignment: .leading) {
                    bars
                    Spacer()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: page.title).font(.title.weight(.bold))
                        Text(verbatim: page.subtitle).font(.body)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.bottom, Theme.Spacing.xl)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { PhotoStoryVeil() }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            } else {
                ContentUnavailableView("Keine Fotos gefunden", systemImage: "photo")
                    .foregroundStyle(.white)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(.white).frame(width: buttonSide, height: buttonSide)
                    .background(Theme.OnPhoto.circle, in: Circle())
            }
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.story.close")
            .padding(.top, Theme.Spacing.xl)
            .padding(.trailing, Theme.Spacing.l)
        }
        .statusBarHidden()
        .accessibilityAction(.escape) { dismiss() }
        .closesForArrival()
        .task(id: StoryClock(index: index, voiceOver: voiceOver)) {
            shownSince = .now
            guard PhotoStoryStep.movesOnByItself(reduceMotion: reduceMotion, voiceOver: voiceOver, pages: story.pages.count) else { return }
            try? await Task.sleep(for: .seconds(Self.secondsPerPhoto))
            guard !Task.isCancelled else { return }
            go(PhotoStoryStep.forward(from: index, count: story.pages.count, closesAtEnd: true))
        }
    }

    /// The photo's clock starts again for another photo, and stops when VoiceOver comes on.
    private struct StoryClock: Hashable {
        var index: Int
        var voiceOver: Bool
    }

    /// A tap on the left goes back, on the right on. For VoiceOver the photo is one adjustable
    /// image with its place, date and position as its value (read again after each swipe), and
    /// "Nächstes Foto" and "Vorheriges Foto" as actions; its next never closes the story.
    ///
    /// Place and date stand in the value, not the label: after a swipe on an adjustable element
    /// VoiceOver reads only the value again, and the next photo may be at another place (Fable
    /// round 1, K5). Voice Control taps it with "Nächstes Foto" (K4).
    private func taps(_ page: WorldPhotoStory.Page) -> some View {
        let position = String(localized: "Foto \(index + 1) von \(story.pages.count)")
        return HStack(spacing: 0) {
            Color.clear.contentShape(Rectangle()).frame(maxWidth: .infinity)
                .onTapGesture { go(PhotoStoryStep.back(from: index, count: story.pages.count)) }
            Color.clear.contentShape(Rectangle()).frame(maxWidth: .infinity).layoutPriority(1)
                .onTapGesture { go(PhotoStoryStep.forward(from: index, count: story.pages.count, closesAtEnd: true)) }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Foto"))
        .accessibilityValue(Text(verbatim: "\(page.title), \(page.subtitle), \(position)"))
        .accessibilityInputLabels([Text("Nächstes Foto"), Text("Foto")])
        .accessibilityAddTraits(.isImage)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: go(PhotoStoryStep.forward(from: index, count: story.pages.count, closesAtEnd: false))
            case .decrement: go(PhotoStoryStep.back(from: index, count: story.pages.count))
            @unknown default: break
            }
        }
        // A double tap moves on too, but never closes (without it VoiceOver taps the middle).
        .accessibilityAction { go(PhotoStoryStep.forward(from: index, count: story.pages.count, closesAtEnd: false)) }
        .accessibilityAction(named: Text("Nächstes Foto")) {
            go(PhotoStoryStep.forward(from: index, count: story.pages.count, closesAtEnd: false))
        }
        .accessibilityAction(named: Text("Vorheriges Foto")) { go(PhotoStoryStep.back(from: index, count: story.pages.count)) }
        .accessibilityIdentifier("worldmap.story.photo")
    }

    private var bars: some View {
        TimelineView(.animation(paused: !moving)) { context in
            let share = min(max(context.date.timeIntervalSince(shownSince) / Self.secondsPerPhoto, 0), 1)
            HStack(spacing: 3) {
                // Many photos: one bar for the story so far instead of a bar each.
                if story.pages.count > 20 {
                    bar(Double(index) + (moving ? share : 0), of: Double(story.pages.count))
                } else {
                    ForEach(story.pages.indices, id: \.self) { i in
                        bar(i < index ? 1 : i == index ? (moving ? share : 0) : 0, of: 1)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.top, Theme.Spacing.s)
        }
        // The photo says its position (`taps`).
        .accessibilityHidden(true)
    }

    /// The bars fill while the photo's time runs: not when the story waits for a tap.
    private var moving: Bool {
        PhotoStoryStep.movesOnByItself(reduceMotion: reduceMotion, voiceOver: voiceOver, pages: story.pages.count)
    }

    private func bar(_ value: Double, of total: Double) -> some View {
        GeometryReader { proxy in
            Capsule().fill(Color.white.opacity(0.35))
                .overlay(alignment: .leading) {
                    Capsule().fill(Color.white).frame(width: proxy.size.width * min(max(value / total, 0), 1))
                }
        }
        .frame(height: 3)
    }

    private func go(_ step: PhotoStoryStep) {
        switch step {
        case .show(let next): withAnimation { index = next }
        case .close: dismiss()
        case .stay: break
        }
    }
}

/// The dark veil behind a story's place and date, so white words keep 4.5 : 1 on any photo (Apple's audit, Mac run 51212782050; the
/// shadow alone read 3 : 1 on pale grass). At full strength from their first line to the edge of the screen, gone a little above them:
/// the rest of the photo stays as bright as it is.
private struct PhotoStoryVeil: View {
    static let rise: CGFloat = 110
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let words = contrast == .increased ? 0.8 : 0.64, edge = contrast == .increased ? 0.9 : 0.74
        // Darker by as much as the photo may be brighter than white (A194).
        let light = PhotoLightNow.shared.light(at: .underWords, contrast: contrast)
        let dark = light.veil(words), darkest = light.veil(edge)
        VStack(spacing: 0) {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(dark * 0.3), location: 0.4),
                                   .init(color: .black.opacity(dark), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.rise)
            LinearGradient(colors: [.black.opacity(dark), .black.opacity(darkest)], startPoint: .top, endPoint: .bottom)
        }
        .padding(.top, -Self.rise)
        .ignoresSafeArea(edges: .bottom)
    }
}
