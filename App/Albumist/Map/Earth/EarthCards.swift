import SwiftUI
import AlbumistCore
import AlbumistMap

/// The trips as a row of cards, newest first: pulling the cards turns the earth from trip to trip.
struct EarthCards: View {
    var earth: EarthModel
    var cards: [PassportTrip]
    var width: CGFloat
    var travel: StartTravel
    var onOpen: (AlbumistID) -> Void
    var onPlay: (AlbumistID) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition(idType: AlbumistID.self)
    @State private var row = Row()
    /// The cards' corners, parallel to the screen's (A205).
    @State private var corner = Theme.Radius.largeCard

    /// The cards' distance from the screen's sides, and from its lower edge where the screen has round corners (`EarthFrame.foot`).
    static let margin: CGFloat = 28
    static let spacing: CGFloat = 10

    /// How the row moves; a plain reference, so a move draws nothing again.
    private final class Row {
        var phase = ScrollPhase.idle
        /// The earth sent the row to a card: the row does not turn the earth then.
        var isSent = false
    }

    private var cardWidth: CGFloat { max(120, width - 2 * Self.margin) }
    private var height: CGFloat {
        let isSmall = width < 390
        return typeSize.isAccessibilitySize ? (isSmall ? 172 : 214) : isSmall ? 128 : 176
    }

    var body: some View {
        let known = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ScrollView(.horizontal) {
            LazyHStack(spacing: Self.spacing) {
                ForEach(earth.trips) { trip in
                    EarthCard(trip: trip, card: known[trip.id], isCurrent: trip.id == earth.current, size: CGSize(width: cardWidth, height: height),
                              corner: corner, travel: travel,
                              onOpen: { trip.id == earth.current ? onOpen(trip.id) : earth.select(trip.id) }, onPlay: { onPlay(trip.id) })
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Self.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .frame(height: height)
        .background { cornerReader }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting || phase == .tracking { row.isSent = false }
            row.phase = phase
            guard phase == .idle else { return }
            if row.isSent { row.isSent = false } else { earth.cardsRested() }
        }
        .onScrollGeometryChange(for: Double.self) { scroll in
            // Not for `GeometryCycleWatch`: a finger pulls the row there and back.
            (scroll.contentOffset.x + scroll.contentInsets.leading) / (cardWidth + Self.spacing)
        } action: { _, place in
            if row.phase != .idle, !row.isSent { earth.cardsMoved(to: place) }
        }
        .onChange(of: earth.rowTarget) { _, target in
            guard let target else { return }
            row.isSent = true
            withAnimation(target.isAnimated && !reduceMotion ? .snappy(duration: 0.45) : nil) { position.scrollTo(id: target.trip, anchor: .center) }
        }
    }
}

extension EarthCards {
    /// The corners of the card in the middle run parallel to the screen's (A205, Fuchs 23.12.2026: „Kann man die abgerundeten Ecken genau
    /// an die iPhone Ecken anpassen?“). Read where the card rests, not on the cards: `ConcentricRectangle` on them would change its shape
    /// with every point the row is pulled. Before iOS 27 nothing tells the radius, and an iPhone SE has none: the corners stay as they are.
    private var cornerReader: some View {
        Color.clear
            .onGeometryChange(for: CGFloat.self) { proxy in
                GeometryCycleWatch.noteTransform("EarthCards.corner", Self.corner(of: proxy))
            } action: { radius in
                GeometryCycleWatch.note("EarthCards.corner", radius)
                corner = radius
            }
            .padding(.horizontal, Self.margin)
    }

    nonisolated private static func corner(of proxy: GeometryProxy) -> CGFloat {
        guard #available(iOS 27.0, *), let radii = proxy.concentricCornerRadii else { return Theme.Radius.largeCard }
        return max(Theme.Radius.largeCard, min(radii.bottomLeading, radii.bottomTrailing))
    }
}

/// One trip: its photo with its name, when it was, and „▶“ for its film. For VoiceOver one element: unfolding the card is its action,
/// the film a second one.
private struct EarthCard: View {
    var trip: EarthContent.Trip
    var card: PassportTrip?
    var isCurrent: Bool
    var size: CGSize
    var corner: CGFloat
    var travel: StartTravel
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    private var title: String { card?.title ?? trip.title }
    private var line: String { card?.line ?? String(trip.year) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous), plays = travel.plays(trip.id)
        Button(action: onOpen) {
            EarthTripCover(trip: trip, card: card, aspectRatio: size.width / size.height, isSmall: size.width < 330, trailing: plays ? 52 : 0)
        }
        .buttonStyle(.plain)
        .frame(width: size.width, height: size.height)
        .overlay(alignment: typeSize.isAccessibilitySize ? .topTrailing : .bottomTrailing) {
            if plays { TripPlayButton(title: title, free: travel.freeFilm(trip.id), action: onPlay).padding(Theme.Spacing.s) }
        }
        .clipShape(shape)
        .overlay {
            if contrast == .increased { shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1).allowsHitTesting(false) }
        }
        .shadow(color: .black.opacity(0.2), radius: 12, y: 7)
        .opacity(isCurrent ? 1 : 0.72)
        .animation(.easeInOut(duration: 0.25), value: isCurrent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(title), \(line)"))
        .accessibilityHint(Text("Zeigt Fotos und Orte der Reise"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
        .accessibilityActions { if plays { Button("Film abspielen", action: onPlay) } }
        .accessibilityIdentifier("world.trip")
    }
}

/// A trip's photo with its name and when it was: its card, and the head of the card once it is unfolded (`EarthTripSheet`).
struct EarthTripCover: View {
    var trip: EarthContent.Trip
    var card: PassportTrip?
    var aspectRatio: CGFloat
    /// A smaller name on a small card.
    var isSmall = false
    /// Room for a round button beside the words.
    var trailing: CGFloat = 0
    var showsWords = true
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var wordsHeight: CGFloat = 0

    /// Over two lines a dot ends the first and never begins the second.
    private var line: String { (card?.line ?? String(trip.year)).replacingOccurrences(of: " · ", with: "\u{00A0}· ") }
    /// „Oktober 2024“ of „Oktober 2024 · 6 Tage · 16 Fotos“.
    private var shortLine: String { line.components(separatedBy: "\u{00A0}· ").first ?? line }

    var body: some View {
        let photo = CoverPhoto(ids: card?.covers ?? [trip.cover].compactMap { $0 }, aspectRatio: aspectRatio, cornerRadius: 0,
                               hidesPreview: card?.hidesPreview ?? false, placeholderSymbol: OrganizationArea.trips.symbol)
        if showsWords {
            photo
                .overlay { TravelHeroVeil(wordsHeight: wordsHeight, padding: Theme.Spacing.m) }
                .overlay(alignment: .bottomLeading) { words.padding(.trailing, trailing) }
        } else {
            photo
        }
    }

    private var words: some View {
        // A copy for the transform, which runs off the main actor (`GeometryCycleWatch.noteTransform`); the card and its unfolded head are
        // two places, each with its own height.
        let id = "\(trip.id.rawValue)-\(aspectRatio)"
        return VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: card?.title ?? trip.title)
                .font(isSmall ? .title2.bold() : .title.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Group {
                if typeSize.isAccessibilitySize {
                    // Large there is room for its first part alone, never for a line that breaks off (first Mac pictures).
                    ViewThatFits(in: .horizontal) {
                        Text(verbatim: line).lineLimit(1)
                        Text(verbatim: shortLine).lineLimit(1).minimumScaleFactor(0.6)
                    }
                } else {
                    Text(verbatim: line).lineLimit(2).minimumScaleFactor(0.7)
                }
            }
            .font(.subheadline.weight(.medium))
        }
        // The card keeps its height: larger still, „Kyoto, Oktober 2024“ broke off (full run 51212782050). VoiceOver reads all of it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .foregroundStyle(.white)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 18)
        .padding(.vertical, Theme.Spacing.m)
        .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("EarthCard.words", of: id, $0.size.height) } action: { height in
            GeometryCycleWatch.note("EarthCard.words", of: id, height)
            wordsHeight = height
        }
    }
}

/// What a tap on the earth found, at one place above the cards, never over a photo; a visited country leads to its page of the passport.
struct EarthLandWords: View {
    var land: EarthContent.Land
    var onOpen: (String) -> Void

    var body: some View {
        let words = EarthWords.land(land)
        if let country = words.country {
            Button { onOpen(country) } label: {
                HStack(spacing: Theme.Spacing.m) {
                    text(words)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                }
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .accessibilityHint(Text("Öffnet die Seite im Reisepass"))
            .accessibilityIdentifier("world.land")
        } else {
            text(words)
                .padding(.horizontal, 20)
                .padding(.vertical, Theme.Spacing.s)
                .glassEffect(.regular, in: .capsule)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("world.land")
        }
    }

    private func text(_ words: EarthWords.Land) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: words.name).font(.headline).foregroundStyle(Color.primary)
            if !words.line.isEmpty { Text(verbatim: words.line).font(.subheadline).foregroundStyle(.noteText) }
        }
        .multilineTextAlignment(.leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// Why the earth does not come nearer (critique 24.12.2026, M9): Apple's map is still on its way, or cannot come.
struct EarthLimitWords: View {
    /// „Orte online genauer bestimmen“ is on.
    var allowsMap: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if !allowsMap {
                Text("Näher geht es mit „Orte online genauer bestimmen“ in den Einstellungen.")
            } else if NetworkStatus.shared.isOnline {
                ProgressView().accessibilityHidden(true)
                Text("Karte lädt …")
            } else {
                Text("Näher geht es mit Internet.")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.primary)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 44)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, EarthCards.margin)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("world.limit")
    }
}

/// The large year while „2011 bis heute“ runs, and the way out of it. VoiceOver hears each step as it comes (`EarthModel.tell`).
struct EarthStoryWords: View {
    var telling: EarthModel.Telling
    var onSkip: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var large: CGFloat = 76

    var body: some View {
        let words = EarthWords.story(telling)
        VStack(spacing: Theme.Spacing.s) {
            Spacer()
            VStack(spacing: Theme.Spacing.s) {
                Text(verbatim: words.large)
                    .font(.system(size: min(large, 104), weight: .bold)).monospacedDigit()
                    .tracking(-2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .contentTransition(.numericText())
                    .foregroundStyle(Color.primary)
                Text(verbatim: words.small)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .multilineTextAlignment(.center)
            }
            .animation(.easeOut(duration: 0.22), value: telling)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            Button(action: onSkip) {
                Text("Überspringen")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .minimumHitTarget()
            }
            .accessibilityIdentifier("world.skip")
        }
        .padding(.horizontal, Theme.Spacing.l)
    }
}
