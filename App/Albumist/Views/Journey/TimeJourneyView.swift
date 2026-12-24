import SwiftUI
import AlbumistCore
import AlbumistMap

/// „Deine Zeitreise“ (A195, E30-143; draft „Lichter“, Fuchs 23.12.2026): over the start page while the first analysis works, or from the
/// settings. While the library is read, lights circle around the number of photos; then they flow down and are the line of the years, and
/// the show flies through every year with a trip. From the last one its photo lands on the first card of the start page.
///
/// What is where when: `TimeJourneyShow`. Each part is a small view of its own that reads the show's moment, so a picture redraws no more
/// than what moves.
struct TimeJourneyView: View {
    let show: TimeJourneyShow
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var footHeight = 44.0

    var body: some View {
        // The reader keeps to the safe area, or it would not know it (Mac run 51534554865: the title stood under the camera); the show in it
        // covers the whole screen.
        GeometryReader { space in
            let safe = space.safeAreaInsets
            let screen = CGSize(width: space.size.width + safe.leading + safe.trailing, height: space.size.height + safe.top + safe.bottom)
            // Upright as drawn; turned to the side the same column stands in the middle (`JourneyLayout`).
            let layout = JourneyLayout(width: min(screen.width, 560), height: screen.height, top: safe.top, bottom: safe.bottom,
                                       foot: footHeight, isLargest: typeSize.isAccessibilitySize)
            ZStack {
                JourneyRoom(show: show)
                ZStack(alignment: .topLeading) {
                    JourneyPhotos(show: show, layout: layout)
                    JourneyFog(show: show, layout: layout)
                    JourneyLightsView(show: show, layout: layout)
                    JourneyWords(show: show, layout: layout)
                    JourneyLine(show: show, layout: layout)
                    JourneyFoot(show: show, isLargest: layout.isLargest)
                        .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { footHeight = $0 }
                        .padding(.leading, JourneyLayout.inset)
                        .padding(.trailing, layout.isLargest ? JourneyLayout.inset : 20)
                        .padding(.bottom, layout.footBottom)
                        .frame(width: layout.width, height: layout.height, alignment: .bottom)
                }
                .frame(width: layout.width, height: layout.height)
            }
            .frame(width: screen.width, height: screen.height)
            .ignoresSafeArea()
            .onChange(of: layout, initial: true) { _, layout in show.stands(in: layout) }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .leftToRight)
        .modifier(JourneyLeaving(show: show))
        .onChange(of: scenePhase) { _, phase in show.run(phase == .active) }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.reduceMotionStatusDidChangeNotification)) { _ in show.updateCalm() }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in show.updateCalm() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in show.updateCalm() }
        .onDisappear { show.run(false) }
        // The one of the first analysis comes only once: a tap on „Analyse fertig“ opens its page when the flight is over or left (Z483).
        .closesForArrival(show.occasion == .firstAnalysis ? .stays : .closes) { show.leave() }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { show.leave() }
        .accessibilityIdentifier("journey")
    }
}

/// The colours of the draft; the show looks the same in light and dark mode.
enum JourneyColor {
    static let room = Color(red: 13 / 255, green: 11 / 255, blue: 10 / 255)
    static let gold = Color(red: 243 / 255, green: 207 / 255, blue: 144 / 255)

    /// The room's colour over a height, as (opacity, where).
    static func shade(_ stops: [(opacity: Double, at: Double)]) -> [Gradient.Stop] {
        stops.map { Gradient.Stop(color: room.opacity($0.opacity), location: $0.at) }
    }
}

/// „Im Hintergrund“: the whole show goes softly.
private struct JourneyLeaving: ViewModifier {
    let show: TimeJourneyShow

    func body(content: Content) -> some View {
        content
            .opacity(1 - show.moment.leaving)
            // On its way out it is in nobody's way.
            .allowsHitTesting(show.moment.leaving == 0 && show.moment.clock?.isLanding != true)
    }
}

// MARK: The room

/// The dark room, and in it the light of the year's photo.
private struct JourneyRoom: View {
    let show: TimeJourneyShow
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let moment = show.moment
        ZStack {
            JourneyColor.room
            if let journey = show.journey, moment.clock != nil {
                ForEach(Array(journey.stops.enumerated()), id: \.element.id) { index, stop in
                    let light = moment.opening * JourneyFlight.backdrop(index, at: moment.position)
                    if light > 0, let room = show.pictures.rooms[stop.year] {
                        Image(uiImage: room)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .accessibilityIgnoresInvertColors()
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                            .clipped()
                            .opacity(light)
                    }
                }
                LinearGradient(stops: contrast == .increased ? Self.strongVeil : Self.veil, startPoint: .top, endPoint: .bottom)
            }
        }
        .opacity(moment.landing.room)
        .accessibilityHidden(true)
    }

    private static let veil = JourneyColor.shade([(0.45, 0), (0.30, 0.30), (0.55, 0.58), (0.95, 0.78)])
    private static let strongVeil = JourneyColor.shade([(0.65, 0), (0.50, 0.30), (0.85, 0.58), (1, 0.78)])
}

/// The dark that rises from below, so the words stand on it and not on a photo.
private struct JourneyFog: View {
    let show: TimeJourneyShow
    let layout: JourneyLayout

    var body: some View {
        let moment = show.moment
        LinearGradient(stops: JourneyColor.shade(layout.fog), startPoint: .top, endPoint: .bottom)
            .frame(width: layout.width, height: layout.height)
            .opacity(moment.opening * moment.landing.words)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: The photos

/// The photos of the years on their way past, the one in front in the middle; a finger holds the show, a swipe goes a year on or back.
private struct JourneyPhotos: View {
    let show: TimeJourneyShow
    let layout: JourneyLayout
    /// The swipe of this touch is done.
    @State private var swiped = false
    /// Falls back by itself, also when iOS takes the touch away (a call, the control centre).
    @GestureState private var isTouched = false

    var body: some View {
        let moment = show.moment, landing = moment.clock?.isLanding == true
        ZStack {
            Color.clear
            ForEach(cards(moment)) { card in
                JourneyCard(card: card, tilt: show.tilt) { show.shone(card.stop) }
                    .position(x: layout.width / 2 + card.x, y: layout.middleY + card.y)
                    .zIndex(card.depth)
            }
            if landing, let card = landingCard(moment) {
                JourneyCard(card: card, tilt: show.tilt)
                    .position(x: card.x, y: card.y)
                    .zIndex(1_000)
            }
        }
        .frame(width: layout.width, height: layout.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($isTouched) { _, touched, _ in touched = true }
            .onChanged { touch in
                guard !swiped else { return }
                if abs(touch.translation.width) >= 36 {
                    swiped = true
                    show.swipe(touch.translation.width < 0 ? 1 : -1)
                } else {
                    show.hold(true)
                }
            })
        .onChange(of: isTouched) { _, touched in
            guard !touched else { return }
            swiped = false
            show.hold(false)
        }
        .accessibilityHidden(true)
    }

    /// One photo as it is drawn now.
    struct Card: Identifiable {
        var id: String
        var image: UIImage
        /// The photo of the year in front; nil: one passing by, or on its way to the start page. Only that one has its own light (HDR),
        /// and only while it stands (`isBright`).
        var front: AssetID?
        var stop = 0
        var isBright = false
        /// So much of the photo lies outside at each side, for the front one to answer a tilt.
        var air = 0.0
        var width: Double
        var height: Double
        var x = 0.0
        var y = 0.0
        var scale = 1.0
        var degrees = 0.0
        var opacity = 1.0
        var shade = 0.0
        var depth = 0.0
        /// The corners above and below: on the start page's card only the upper ones are round.
        var corner = JourneyLayout.corner
        var lowerCorner = JourneyLayout.corner
        var hasShadow = false
    }

    private func cards(_ moment: TimeJourneyShow.Moment) -> [Card] {
        guard let journey = show.journey, let clock = moment.clock else { return [] }
        let landing = clock.isLanding, words = moment.opening * (landing ? moment.landing.words : 1)
        var out: [Card] = []
        for (index, stop) in journey.stops.enumerated() where abs(Double(index) - moment.position) < 2.4 {
            for (number, photo) in stop.photos.prefix(show.isStill ? 1 : TimeJourney.photosPerStop).enumerated() {
                guard let image = show.pictures.images[photo.id] else { continue }
                // The last photo is on its way to the start page.
                if landing, number == 0, index == journey.stops.count - 1, !show.isStill { continue }
                let frame = layout.frame(number, isWide: photo.isWide)
                var card = Card(id: "\(stop.year)-\(number)", image: image, front: number == 0 ? photo.id : nil, stop: index,
                                isBright: index == show.shining, width: frame.width, height: frame.height)
                (card.hasShadow, card.air) = (number == 0, number == 0 ? FilmSwing.air : 0)
                if show.isStill {
                    card.opacity = JourneyFlight.still(index, at: moment.position) * words
                    card.depth = -abs(Double(index) - moment.position)
                } else if let place = JourneyFlight.place(number, of: index, at: moment.position, size: (layout.width, layout.height)) {
                    (card.x, card.y, card.scale, card.degrees) = (place.x, place.y, place.scale, place.degrees)
                    (card.opacity, card.shade, card.depth) = (place.opacity * words, 1 - place.brightness, place.depth)
                } else {
                    continue
                }
                if card.opacity > 0.004 { out.append(card) }
            }
        }
        return out
    }

    /// The front photo of the last year on its way onto the first card, or going with the room when there is none.
    private func landingCard(_ moment: TimeJourneyShow.Moment) -> Card? {
        let screen = (width: layout.width, height: layout.height)
        guard !show.isStill, let stops = show.journey?.stops, let photo = stops.last?.photos.first, let image = show.pictures.images[photo.id],
              let from = JourneyFlight.place(0, of: stops.count - 1, at: moment.position, size: screen) else { return nil }
        let frame = layout.frame(0, isWide: photo.isWide), landing = moment.landing
        var card = Card(id: "landing", image: image, width: frame.width * from.scale, height: frame.height * from.scale)
        (card.x, card.y, card.hasShadow, card.air) = (layout.width / 2, layout.middleY, landing.way < 0.7, FilmSwing.air)
        guard let target = show.landsOn else {
            card.opacity = landing.room
            return card
        }
        func way(_ a: Double, _ b: Double) -> Double { JourneyFlight.mix(a, b, landing.way) }
        (card.width, card.height) = (way(card.width, target.width), way(card.height, target.height))
        (card.x, card.y) = (way(card.x, target.midX), way(card.y, target.midY))
        card.lowerCorner = way(JourneyLayout.corner, 0)
        card.air = way(FilmSwing.air, 0)
        // The card has a photo of its own trip: over the last bit of the way one becomes the other.
        card.opacity = 1 - JourneyFlight.step(0.82, 1, moment.clock?.landing ?? 0)
        return card
    }
}

private struct JourneyCard: View {
    let card: JourneyPhotos.Card
    let tilt: JourneyTilt
    /// The photo's own light is there.
    var onLight: () -> Void = {}

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: card.corner, bottomLeadingRadius: card.lowerCorner,
                                           bottomTrailingRadius: card.lowerCorner, topTrailingRadius: card.corner, style: .continuous)
        photo(card.image)
            .overlay { light }
            .overlay { tilted }
            .overlay { Color.black.opacity(card.shade) }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.75) }
            .background { if card.hasShadow { shape.fill(.black).shadow(color: .black.opacity(0.45), radius: 25, y: 18) } }
            .accessibilityIgnoresInvertColors()
            .scaleEffect(card.scale)
            .rotationEffect(.degrees(card.degrees))
            .opacity(card.opacity)
    }

    /// The front photo in its own light over its ordinary picture (`BrightCopy`): asked for at the size of its frame, which stays the same
    /// while the photo comes nearer.
    @ViewBuilder private var light: some View {
        if let id = card.front {
            BrightCopy(id: id, ordinary: card.image, size: CGSize(width: card.width, height: card.height), density: closer,
                       place: .journey, isWanted: card.isBright) { picture in
                photo(picture)
                    .accessibilityIgnoresInvertColors()
                    .onAppear(perform: onLight)
                    // A tilt draws the photo anew, as bright as this.
                    .onChange(of: ObjectIdentifier(picture), initial: true) { tilt.shines(picture, of: id) }
                    .onDisappear { tilt.shines(nil, of: id) }
            }
        }
    }

    private var closer: CGFloat { 1 / (1 - 2 * card.air) }

    private func photo(_ picture: UIImage) -> some View {
        Image(uiImage: picture)
            .resizable()
            .scaledToFill()
            .frame(width: card.width * closer, height: card.height * closer)
            .frame(width: card.width, height: card.height)
    }

    /// The front photo while it answers a tilt of the iPhone.
    @ViewBuilder private var tilted: some View {
        if let id = card.front, let photo = tilt.photo(id) {
            PhotoTiltPicture(photo: photo, reader: tilt.reader, strength: tilt.lean.share(of: card.stop), size: CGSize(width: card.width, height: card.height))
        }
    }
}
