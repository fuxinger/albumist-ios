import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// What a trip film needs from the map's data, worked out once when it starts (`WorldMapView.play`).
struct FilmRequest: Identifiable {
    let id = UUID()
    /// The trip it plays ("Nochmal" plays it again); nil in the Mac proof.
    let tripID: AlbumistID?
    let title: String
    let when: String
    /// The trip's numbers on the title card and under the closing titles, the same as everywhere in the app.
    let facts: FilmFacts
    let stops: [TripFlight.Stop]
    /// Home of the trip's time, rounded (`MapTrip.home`): the film starts and ends there when it is near enough.
    let home: GeoCoordinate?
    let captions: [FilmPlayer.Caption]
    /// Each stop's day of the trip („Tag 3“), for the line in a time jump's veil („Zwei Tage später“, `FilmTexts.jump`).
    let days: [Int?]
    /// Each stop's best photos, best first (`TripPhotos.best`): the next when Photos no longer has one on the iPhone.
    let photos: [[AssetID]]
    /// Photos given instead of the library's (the Mac proof).
    var given: [UIImage?]?
    /// How each photo comes out of its place (Fable's idea 4, `PhotoBloom`): Build 58's until Fuchs picks a version.
    var bloom: PhotoBloom = .build58
    /// The stops that show two photos (Fable's idea 5, `PhotoPair`), each one's second photo, and the second photos
    /// given instead of the library's (the Mac proof), by stop.
    var pairs: [Int: PhotoPair] = [:]
    var seconds: [Int: AssetID] = [:]
    var givenSeconds: [Int: UIImage] = [:]
    /// How the film begins (`FilmOpening`): the title card until Fuchs picks Fable's beginning A (idea 7).
    var opening: FilmOpening = .titleCard
    /// How it ends (`FilmEnding`): Build 58's closing titles until Fuchs picks Fable's idea 9.
    var ending: FilmEnding = .closingTitles
    /// Fable's version 2 „Reisemagazin“ beyond its beginning: a small line in each flight (idea 8, `TripFlight.legLine`),
    /// and the high point at the stop with the most photos (idea 56, `TripFlight.highlight`). Off until Fuchs picks
    /// version 2; the Mac proof sets the high point by hand.
    var legLines = false
    var highlight: Int?
    /// And the line's glow in the tone of the photo it goes to („die Linie nimmt den Farbton des nächsten Fotos an“), and
    /// at the end the photos in a row above the closing titles, the last one bright behind them.
    var lineTones = false
    var lineupPhotos = false
    /// And at the first stop the photo stands whole over its soft tone before it fills the screen („das Foto steht erst
    /// ganz auf seinem Farbton, dann füllt es das Bild“, `TripFlight.wholeFirst`).
    var wholeFirst: Int?
    /// Fuchs 4.12.2026, 12:43: beginning A draws slower and more brightly, and the camera rides a light from the trip's
    /// name down to the first stop („Quasi auf dem Lichtblitz hin zur ersten Station“, `TripFlight.ride`). Only the Mac
    /// proof sets it until Fuchs picks it.
    var ride = false
    /// Film review 4.12.2026, probe „Streiflicht“: the side places the camera passes without landing, each with a
    /// postcard beside the line (`TripFlight.passing`, the rule `TripFlight.sidePlaces`). Only the Mac proof sets
    /// them until Fuchs picks the idea.
    var passing: Set<Int> = []
    /// Film review 4.12.2026, probe „Gesamtfilm“: the reviewers' ideas in one film (`TripFlight.combined`): it opens on
    /// the first place's photo, the light rides round the route to it, the line's tone changes only under photos, the
    /// row at the end fades in in the trip's order. Only the Mac proof sets it.
    var combined = false
    /// The stop where the trip's longest day was (`FilmFacts.busiestDay`): the combined film says „Dein längster Tag“ in
    /// its caption, at the high point only (test data in the Mac proof).
    var busiestStop: Int?
    /// The combined film's beginning (`FilmBeginning`): the short beginnings Fuchs compares (decision 3).
    var beginning: FilmBeginning = .photoAndRide

    /// The line in each time jump's veil (`FilmTexts.jump`), in the order of `flight.jumps`.
    func jumpWords(_ flight: TripFlight) -> [String] {
        flight.jumps.map { FilmTexts.jump(days: gap(from: $0.from, to: $0.to), meters: $0.meters) }
    }

    /// The line in each flight (`FilmTexts.leg`), by the stop the flight leaves; none without lines.
    func legWords(_ flight: TripFlight) -> [String] {
        guard flight.legLines else { return [] }
        return flight.stops.indices.dropLast().map { from in
            let day = days.indices.contains(from + 1) ? days[from + 1] : nil
            return FilmTexts.leg(days: gap(from: from, to: from + 1), day: day,
                                 meters: GeoMath.distance(flight.stops[from].coordinate, flight.stops[from + 1].coordinate))
        }
    }

    /// The words under each side place's postcard (`FilmTexts.postcard`), by stop: the place and its day.
    func postcardWords(_ flight: TripFlight) -> [String] {
        flight.stops.indices.map { stop in
            let place = captions.indices.contains(stop) ? captions[stop].place : ""
            return FilmTexts.postcard(place: place, day: days.indices.contains(stop) ? days[stop] : nil)
        }
    }

    /// The captions as the film shows them: at the high point the line „Hier hast du die meisten Fotos gemacht“ instead
    /// of the day (Fable's version 2, Ort 4).
    func shownCaptions(_ flight: TripFlight) -> [FilmPlayer.Caption] {
        guard let high = flight.highlight, captions.indices.contains(high) else { return captions }
        var shown = captions
        guard flight.combined else {
            shown[high].detail = FilmTexts.mostPhotos
            return shown
        }
        // The combined film (film review 4.12.2026): the line about the photos, and the longest day as a second line only
        // where it was („war hier der längste Tag: „Dein längster Tag: 87 Fotos“ als zweite Zeile“).
        shown[high].detail = ""
        shown[high].note = [FilmTexts.mostPhotos] + (busiestStop == high ? [FilmTexts.personal(facts)].compactMap { $0 } : [])
        return shown
    }

    /// The days from one stop to another (`days`), nil where a stop's day is not known.
    private func gap(from: Int, to: Int) -> Int? {
        guard days.indices.contains(from), days.indices.contains(to), let first = days[from], let last = days[to] else { return nil }
        return last - first
    }

    init(trip: MapTrip, film: TripFilm, photos: TripPhotos) {
        tripID = trip.id
        title = trip.title
        when = WorldMapText.when(trip.geometry)
        facts = FilmFacts(trip: trip, film: film)
        stops = TripFlight.stops(of: film, geometry: trip.geometry)
        home = trip.home?.coordinate
        captions = FilmTexts.captions(trip, film)
        days = film.stations.map { $0.dayNumber(in: trip.geometry) }
        self.photos = film.stations.map { photos.best(ofPlaces: $0.placeIndices, limit: FilmPictures.choices) }
        // Two photos at a stop (Fable's idea 5): only at the main stops, the best photo really different from the first.
        let best = self.photos
        let stations = photos.pairStations(places: film.stations.map(\.placeIndices), best: best)
        for (stop, second) in PhotoPair.choose(stations).enumerated() {
            guard let second, let first = stations[stop].looks.first ?? nil, let other = stations[stop].looks[second] else { continue }
            pairs[stop] = PhotoPair(first: first.aspect, second: other.aspect)
            seconds[stop] = best[stop][second]
        }
    }

    #if DEBUG
    /// The Mac proof's film and the screen images' cards (`ScreenImageTests`), with photos given; not in the release build.
    init(title: String, when: String, facts: FilmFacts, stops: [TripFlight.Stop], home: GeoCoordinate?, captions: [FilmPlayer.Caption],
         given: [UIImage?], days: [Int?] = []) {
        tripID = nil
        self.title = title
        self.when = when
        self.facts = facts
        self.stops = stops
        self.home = home
        self.captions = captions
        self.days = days
        photos = Array(repeating: [], count: stops.count)
        self.given = given
    }
    #endif
}

/// "Reise abspielen" as the film "Durch deine Augen" (Fuchs picked it on 1.12.2026, the second version "Viel besser"
/// on 2.12.2026, and then: "Am besten dann gleich in die App"): Apple's 3D satellite map flying from stop to stop of
/// the trip with the line growing behind the camera, each stop's best photo growing out of its place until it fills
/// the screen and going back into it.
///
/// After the first recording from the app (Fuchs 2.12.2026: "am Anfang ist noch nicht alles fertig geladen", "Da fehlt
/// ein richtig schönes Ende", "Evtl mit ein paar coolen Start Infos"): it opens at once on a title card with the trip's
/// name, time and numbers counting up while the hidden map loads the first flight under it, starts low over home, and
/// ends on the whole trip with the same numbers as closing titles, then "Nochmal" and "Fertig".
///
/// The film is worked out ahead (`TripFlight`, tested frame by frame on Linux) for this screen's size, and played
/// frame by frame (`FilmPlayer`). With Reduce Motion the camera stays on the whole trip, everything fades and the
/// numbers stand still (K7). Pause and close stay at the top right all the time; VoiceOver hears the title card, each
/// place as its photo comes, and the closing titles.
struct TripFlightView: View {
    let request: FilmRequest
    let onClose: () -> Void
    let onAgain: () -> Void
    #if DEBUG
    /// What the film notes while it plays (the Mac proof); nil in the app, not in its release build.
    var log: (@MainActor (String) -> Void)?
    /// The film's time after each frame it showed (the Mac proof's film clock); nil in the app.
    var onFrame: (@MainActor (Double) -> Void)?
    #endif
    @State private var player: FilmPlayer?
    /// Paused before the film was worked out: since when (the screen's clock), and how long such pauses took so far.
    @State private var pausedEarly: Double?
    @State private var pausedEarlyFor = 0.0
    @State private var screen: CGSize = .zero
    /// Where the screen begins, and where the closing titles' dark band begins on it (`.global` points): Fable's idea 9
    /// lays the whole trip above them (`TripFlight`, `titles`), measured on a hidden copy of them before the film is
    /// worked out (blind critique 3.12.2026, finding 1).
    @State private var screenTop: CGFloat = 0
    @State private var titlesTop: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            FilmStyle.cover.ignoresSafeArea()
            if let player {
                FilmStage(player: player, onClose: close, onAgain: again)
            }
            // From the tap on, before the film is worked out: the trip while the map loads under it. Beginning A's paper
            // instead (Fable's idea 7), or beginning B's (Fable's „Mitten hinein“), unless Reduce Motion or the film keeps
            // the title card (`TripFlight.opening`).
            if request.opening == .signature, !reduceMotion, (player?.flight.opening ?? .signature) == .signature {
                FilmOpeningCard(request: request, player: player)
            } else if request.opening == .midst, !reduceMotion, (player?.flight.opening ?? .midst) == .midst {
                FilmMidstCard(request: request, player: player)
                    .dynamicTypeSize(...FilmStyle.largestType)
            } else {
                FilmTitleCard(request: request, player: player)
            }
            // The combined film opens on its first photo, over the paper (film review 4.12.2026, `FilmColdOpen`).
            if request.combined, request.beginning != .tightRide, request.opening == .signature, !reduceMotion,
               player?.flight.opensOnPhoto ?? true {
                FilmColdOpenLayer(player: player)
            }
            FilmControls(player: player, pausedEarly: pausedEarly != nil, onEarlyPause: pauseEarly, onClose: close)
                // Around the buttons, not only in them: their side (`@ScaledMetric`) reads the size they are given (Mac run
                // 47196972110 at the largest text: about 125 points, over beginning A's top line; blind check of beginning A).
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            if request.ending == .lightRun, !reduceMotion, player == nil {
                FilmEndCard(title: request.title, when: request.when, facts: request.facts, buttons: 1, album: true, onClose: {},
                            onAgain: {}, onBand: { titlesTop = $0 })
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        screen = proxy.size
                        screenTop = proxy.frame(in: .global).minY
                    }
                    .onChange(of: proxy.size) {
                        screen = proxy.size
                        screenTop = proxy.frame(in: .global).minY
                    }
            }
            .ignoresSafeArea()
        }
        // The film is always on the dark satellite map: its buttons and cards are dark too. Like a film in Photos it
        // takes the whole screen: no status bar, and the home indicator fades after a moment.
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task(id: FilmScreen(size: screen, titles: titlesTop)) { await prepare() }
        .onChange(of: scenePhase) {
            if scenePhase != .active { player?.pause() }
            if scenePhase != .active, player == nil, pausedEarly == nil { pauseEarly() }
        }
        .onDisappear { player?.stop() }
    }

    private func prepare() async {
        guard player == nil, screen.width > 0, screen.height > 0 else { return }
        // The title card shows from here on (it stays at most `FilmTimeline.longestTitle`, building the film included).
        let titleSince = CACurrentMediaTime()
        // Fable's idea 9: the hidden closing titles are measured with the first layout; without them, Build 58's place.
        if request.ending == .lightRun, !reduceMotion, titlesTop == nil {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, player == nil else { return }
        }
        let titles = titlesTop.map { Double($0 - screenTop) }
        let size = screen, calm = reduceMotion, stops = request.stops, home = request.home, bloom = request.bloom, pairs = request.pairs
        let opening = request.opening, ending = request.ending, legLines = request.legLines, highlight = request.highlight
        let lineupPhotos = request.lineupPhotos, wholeFirst = request.wholeFirst, ride = request.ride, passing = request.passing
        // The combined film's captions stand a second longer at the accessibility sizes (film review 4.12.2026).
        let combined = request.combined, longerCaptions = request.combined && typeSize.isAccessibilitySize, beginning = request.beginning
        // A few milliseconds, but not on the main thread: up to 14 stops, each leg tried at several heights.
        // And where the markers along the light line stand (`TripFlight.lightSupports`): the whole film, every tenth of a second.
        let (flight, supports) = await Task.detached(priority: .userInitiated) {
            let flight = TripFlight(stops: stops, home: home, lens: FilmLens(width: size.width, height: size.height), calm: calm,
                                    bloom: bloom, pairs: pairs, opening: opening, ending: ending, titles: titles, legLines: legLines,
                                    highlight: highlight, lineupPhotos: lineupPhotos, wholeFirst: wholeFirst, ride: ride, passing: passing,
                                    combined: combined, longerCaptions: longerCaptions, beginning: beginning)
            return (flight, flight.lightSupports())
        }.value
        guard !Task.isCancelled, player == nil else { return }
        let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        let pictures = FilmPictures(ids: request.photos, pixels: pixels, given: request.given, pairs: flight.pairs, wholeFirst: flight.wholeFirst,
                                    secondIDs: request.seconds, givenSeconds: request.givenSeconds, passing: flight.passing)
        let made = FilmPlayer(title: request.title, when: request.when, facts: request.facts, flight: flight, supports: supports,
                              captions: request.shownCaptions(flight), jumpWords: request.jumpWords(flight), legWords: request.legWords(flight),
                              postcardWords: request.postcardWords(flight), pictures: pictures, size: size, titleSince: titleSince + pausedEarlyFor)
        #if DEBUG
        made.log = log
        made.onFrame = onFrame
        #endif
        made.map.tonesLine = request.lineTones
        player = made
        made.start()
        // Paused with the button before, or the app left meanwhile: it starts paused, the title card's time so far kept.
        if let pausedEarly {
            made.pause(at: pausedEarly)
        } else if scenePhase != .active {
            made.pause()
        }
    }

    /// The pause button before the film is worked out (Anhalten is there from the tap on).
    private func pauseEarly() {
        let now = CACurrentMediaTime()
        if let since = pausedEarly {
            pausedEarlyFor += max(now - since, 0)
            pausedEarly = nil
        } else {
            pausedEarly = now
        }
    }

    private func close() {
        player?.stop()
        onClose()
    }

    private func again() {
        player?.stop()
        onAgain()
    }
}

/// What the film is worked out for: the screen's size, and where the closing titles' band begins (Fable's idea 9).
private struct FilmScreen: Equatable {
    var size: CGSize
    var titles: CGFloat?
}

/// The map and the layers over it: the map hidden under a photo by a soft wash of the photo's colours, the photo, the
/// cover, then (inside the safe area) the photo's words and the closing titles with their buttons.
private struct FilmStage: View {
    let player: FilmPlayer
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        ZStack {
            FilmMapView(map: player.map)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            FilmLightLayer(map: player.map)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            FilmVeil(player: player)
            FilmBackdrop(image: player.photo.flatMap { player.pictures.soft[$0.stop] })
                .opacity(player.mapDim)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            FilmFinalPhotoLayer(player: player)
            FilmNameScrim(player: player)
                .ignoresSafeArea()
            FilmPhotoLayer(player: player)
                .ignoresSafeArea()
            FilmSecondLayer(player: player)
                .ignoresSafeArea()
            FilmPostcardLayer(player: player)
                .ignoresSafeArea()
            FilmLineupLayer(player: player)
            FilmStyle.cover.opacity(player.cover)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            FilmCaption(player: player)
            FilmLegLineView(player: player)
            FilmApproachLayer(player: player)
            FilmClosingTitles(player: player, onClose: onClose, onAgain: onAgain)
        }
    }
}

private struct FilmMapView: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> MKMapView { map.view }

    func updateUIView(_ view: MKMapView, context: Context) {}
}

/// The light line over the map (`FilmLightView`, Fable's idea 1), under the photo and the titles.
private struct FilmLightLayer: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> FilmLightView { map.light }

    func updateUIView(_ view: FilmLightView, context: Context) {}
}

/// What hides the map while a photo fills the screen, faded in before the photo reaches Apple's logo and out after it
/// left it (`FilmFrame.mapDim`, blind check 6, M5): the photo's own colours, soft (`FilmPictures.soft`), so the photo
/// seems to flow out over the map; black only while its photo has not come. The fifth recording (M3): black, the map
/// went dark around the growing photo like a flash, five times a film.
private struct FilmBackdrop: View {
    let image: UIImage?

    var body: some View {
        Color.black
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                }
            }
            .clipped()
    }
}

/// A time jump's veil over the map (Fable's idea 3: „ein weicher, heller Schleier im Ton der Reise …, darin die Zeile
/// „Zwei Tage später · 900 km““): warm paper with the next stop's photo showing through as a soft wash of its colours
/// (`FilmPictures.soft`, the tone the film already covers the map with under a photo), and the line in the middle.
/// VoiceOver hears the line as an announcement (`FilmPlayer.announceJump`).
private struct FilmVeil: View {
    let player: FilmPlayer
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if let line = player.jumpLine, player.veil > 0, player.flight.jumps.indices.contains(line.jump) {
            let increased = contrast == .increased
            let soft = player.pictures.soft[player.flight.jumps[line.jump].to]
            ZStack {
                FilmStyle.paper
                if let soft {
                    Image(uiImage: soft)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .opacity(increased ? FilmStyle.veilToneIncreased : FilmStyle.veilTone)
                }
                if player.jumpWords.indices.contains(line.jump) {
                    Text(verbatim: player.jumpWords[line.jump])
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, Theme.Spacing.xl)
                        // The line's share of the veil: the whole veil fades with `veil` below.
                        .opacity(min(line.opacity / player.veil, 1))
                        .dynamicTypeSize(...FilmStyle.largestType)
                }
            }
            .clipped()
            .opacity(player.veil)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The stop's photo, from its round marker on the map to the whole screen and back (`FilmPhoto.growth`). Stacked with
/// a second photo (Fable's idea 5), it goes from the whole screen to a print above the second and shows whole there.
private struct FilmPhotoLayer: View {
    let player: FilmPlayer

    var body: some View {
        GeometryReader { proxy in
            if let photo = player.photo {
                Group {
                    if photo.pair > 0, let pair = player.flight.visits[photo.stop].pair, let whole = player.pictures.whole[photo.stop] {
                        stacked(photo, pair: pair, whole: whole, screen: proxy.size)
                    } else if photo.whole > 0, let whole = player.pictures.whole[photo.stop] {
                        wholeFirst(photo, whole: whole, screen: proxy.size)
                    } else {
                        single(photo, screen: proxy.size)
                    }
                }
                .opacity(photo.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Foto"))
                .accessibilityValue(Text(verbatim: caption(photo.stop)))
                .accessibilityIdentifier("worldmap.film.station")
            }
        }
        .allowsHitTesting(false)
    }

    private func single(_ photo: FilmPhoto, screen: CGSize) -> some View {
        let rect = Self.rect(photo, origin: player.photoOrigin, screen: screen)
        let shape = RoundedRectangle(cornerRadius: FilmPictures.roundSide / 2 * (1 - photo.growth), style: .continuous)
        return FilmPhotoContent(image: player.pictures.large[photo.stop], size: rect.size, scale: photo.scale, scrim: photo.caption,
                                anchor: player.pictures.focus[photo.stop] ?? .center)
            .clipShape(shape)
            .overlay(shape.stroke(FilmStyle.warmWhite.opacity(1 - photo.growth), lineWidth: 2))
            // Lifted above its place (two beats), the small card casts a softer shadow farther down.
            .shadow(color: .black.opacity(0.4 * (1 - photo.growth)), radius: 4 + 6 * photo.lift, y: 1 + 4 * photo.lift)
            .position(x: rect.midX, y: rect.midY)
    }

    /// The first of two landscape photos: its whole photo (`FilmPictures.whole`), at first exactly the screen's cut
    /// (`large`, its window `cutWindow`) and as near as it came, then more of it as its frame takes its own shape.
    private func stacked(_ photo: FilmPhoto, pair: PhotoPair, whole: UIImage, screen: CGSize) -> some View {
        let middle = (x: Double(screen.width) / 2, y: Double(screen.height) / 2)
        let origin = player.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
        let side = Double(FilmPictures.roundSide)
        let rect = pair.firstFrame(share: photo.pair, growth: photo.growth, origin: origin, side: side, width: Double(screen.width),
                                   height: Double(screen.height))
        let cut = player.pictures.cutWindow[photo.stop] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let focus = player.pictures.focus[photo.stop] ?? .center
        let window = PhotoPair.window(aspect: Double(whole.size.width / max(whole.size.height, 1)), frameAspect: rect.width / max(rect.height, 1),
                                      from: (x: Double(cut.midX), y: Double(cut.midY)), share: photo.pair,
                                      scale: 1 + (photo.scale - 1) * (1 - photo.pair),
                                      focus: (x: Double(cut.minX + focus.x * cut.width), y: Double(cut.minY + focus.y * cut.height)))
        let printed = photo.pair * photo.growth
        let shape = RoundedRectangle(cornerRadius: PhotoPair.corner * photo.pair + (side / 2 - PhotoPair.corner * photo.pair) * (1 - photo.growth),
                                     style: .continuous)
        return FilmPrintContent(image: whole, window: window, size: CGSize(width: rect.width, height: rect.height))
            .overlay {
                // Where the whole screen showed it, the name's dark wash; as a print the name stands under it (`FilmNameScrim`).
                FilmScrim().opacity(photo.caption * (1 - photo.pair))
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(FilmStyle.warmWhite.opacity(max(printed, 1 - photo.growth)), lineWidth: 2 + 2 * printed))
            .shadow(color: .black.opacity(0.32 * printed + 0.4 * (1 - photo.growth)), radius: 4 + 10 * printed, y: 1 + 7 * printed)
            .position(x: rect.midX, y: rect.midY)
    }

    /// Fable's version 2, Ort 1 (T1d): the whole photo (`FilmPictures.whole`) grows out of its place into the middle of
    /// the screen and stands there uncut over its soft tone (`FilmBackdrop`), then pushes on to the screen's cut (`large`,
    /// its window `cutWindow`). Filling the screen, it is every other photo again (`single`), as sharp as they are.
    private func wholeFirst(_ photo: FilmPhoto, whole: UIImage, screen: CGSize) -> some View {
        let middle = (x: Double(screen.width) / 2, y: Double(screen.height) / 2)
        let origin = player.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
        let side = Double(FilmPictures.roundSide)
        let aspect = Double(whole.size.width / max(whole.size.height, 1))
        let rect = FilmPhoto.frame(growth: photo.growth, lift: photo.lift, whole: photo.whole, aspect: aspect, origin: origin, side: side,
                                   width: Double(screen.width), height: Double(screen.height))
        let cut = player.pictures.cutWindow[photo.stop] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let focus = player.pictures.focus[photo.stop] ?? .center
        let window = PhotoPair.window(aspect: aspect, frameAspect: rect.width / max(rect.height, 1), from: (x: Double(cut.midX), y: Double(cut.midY)),
                                      share: photo.whole, scale: 1 + (photo.scale - 1) * (1 - photo.whole),
                                      focus: (x: Double(cut.minX + focus.x * cut.width), y: Double(cut.minY + focus.y * cut.height)))
        // Standing whole, it has a print's corners and a soft shadow on its tone; filling the screen, neither.
        let standing = photo.whole * photo.growth
        let shape = RoundedRectangle(cornerRadius: PhotoPair.corner * standing + side / 2 * (1 - photo.growth), style: .continuous)
        return FilmPrintContent(image: whole, window: window, size: CGSize(width: rect.width, height: rect.height))
            .overlay { FilmScrim().opacity(photo.caption) }
            .clipShape(shape)
            .overlay(shape.stroke(FilmStyle.warmWhite.opacity(1 - photo.growth), lineWidth: 2))
            .shadow(color: .black.opacity(0.32 * standing + 0.4 * (1 - photo.growth)), radius: 4 + 6 * photo.lift + 10 * standing,
                    y: 1 + 4 * photo.lift + 7 * standing)
            .position(x: rect.midX, y: rect.midY)
    }

    private func caption(_ stop: Int) -> String {
        player.captions.indices.contains(stop) ? player.captions[stop].spoken : ""
    }

    /// The photo's frame (`FilmPhoto.frame`): the round marker's square at `origin` at growth 0, the whole screen at 1,
    /// lifted above its place as two beats' small card.
    static func rect(_ photo: FilmPhoto, origin: CGPoint?, screen: CGSize) -> CGRect {
        let point = origin ?? CGPoint(x: screen.width / 2, y: screen.height / 2)
        let frame = FilmPhoto.frame(growth: photo.growth, lift: photo.lift, origin: (x: Double(point.x), y: Double(point.y)),
                                    side: Double(FilmPictures.roundSide), width: Double(screen.width), height: Double(screen.height))
        return CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
    }
}

/// The second photo of a stop with two (Fable's idea 5): a slightly smaller print with a fine light border and a soft
/// shadow, gliding in over the first and going back into the stop's point before it (`FilmSecondPhoto`). The place's
/// element (`FilmPhotoLayer`) speaks for both.
private struct FilmSecondLayer: View {
    let player: FilmPlayer

    var body: some View {
        GeometryReader { proxy in
            if let second = player.second, let image = player.pictures.second[second.stop] {
                let middle = (x: Double(proxy.size.width) / 2, y: Double(proxy.size.height) / 2)
                let origin = player.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
                let side = Double(FilmPictures.roundSide)
                let rect = second.pair.secondFrame(slide: second.slide, growth: second.growth, origin: origin, side: side,
                                                   width: Double(proxy.size.width), height: Double(proxy.size.height))
                let shape = RoundedRectangle(cornerRadius: PhotoPair.corner + (side / 2 - PhotoPair.corner) * (1 - second.growth),
                                             style: .continuous)
                let window = PhotoPair.window(aspect: Double(image.size.width / max(image.size.height, 1)),
                                              frameAspect: rect.width / max(rect.height, 1), from: (x: 0.5, y: 0.5), share: 1)
                FilmPrintContent(image: image, window: window, size: CGSize(width: rect.width, height: rect.height))
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(FilmStyle.warmWhite, lineWidth: 2 + (PhotoPair.border - 2) * second.growth))
                    .shadow(color: .black.opacity(0.32 * second.growth), radius: 14, y: 8)
                    .position(x: rect.midX, y: rect.midY)
                    .opacity(second.opacity)
                    .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The name's dark wash at the bottom of the screen under two stacked photos: the name stays as readable as on a photo
/// filling the screen. It lies under the photos, so it darkens only the soft wash around them, and it is there at once:
/// the first photo hides it until it moves up (its own wash goes as it moves, `FilmPhotoLayer.stacked`).
private struct FilmNameScrim: View {
    let player: FilmPlayer

    var body: some View {
        if let photo = player.photo, photo.caption > 0, player.flight.visits[photo.stop].pair?.form == .stacked {
            FilmScrim()
                .opacity(photo.caption)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A photo showing `window` of itself (shares of its width and height, the frame's own shape: `PhotoPair.window`) in a
/// frame of `size`.
private struct FilmPrintContent: View {
    let image: UIImage
    let window: PhotoPair.Rect
    let size: CGSize

    var body: some View {
        let width = size.width / CGFloat(max(window.width, 1e-6))
        let height = size.height / CGFloat(max(window.height, 1e-6))
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: width, height: height)
            .offset(x: -CGFloat(window.x) * width, y: -CGFloat(window.y) * height)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
    }
}

/// The dark wash under the place's name (`FilmPhotoContent`). Over a white photo the name keeps at least 3:1 where it
/// starts (large text) and the day under it 7:1; with Increase Contrast the name 5:1 (second check 2.12.2026, K10). At
/// the accessibility sizes the name takes up to three lines and starts near the middle (the largest size on a small
/// iPhone: from about 42 % of the height), so the wash starts higher and is darker: at least 4.5:1 over a white photo
/// from 40 % of the height down (contrast audit 4.12.2026: "Reykjavík" at 64 % of the height had 0.49 of the wash over
/// bright leaves and failed twice; the same values as main's fix in PR #95, Z114).
private struct FilmScrim: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let increased = contrast == .increased
        let stops = typeSize.isAccessibilitySize
            ? [Gradient.Stop(color: .clear, location: 0.1),
               Gradient.Stop(color: .black.opacity(increased ? 0.7 : 0.55), location: 0.35),
               Gradient.Stop(color: .black.opacity(increased ? 0.85 : 0.75), location: 0.6)]
            : [Gradient.Stop(color: .clear, location: 0.35),
               Gradient.Stop(color: .black.opacity(increased ? 0.6 : 0.45), location: 0.6),
               Gradient.Stop(color: .black.opacity(increased ? 0.8 : 0.7), location: 0.85)]
        LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

private struct FilmPhotoContent: View {
    let image: UIImage?
    let size: CGSize
    let scale: Double
    /// How much of the dark wash under the place's name shows (0 ... 1). Over a white photo the name keeps at least 3:1
    /// where it starts (large text) and the day under it 7:1; with Increase Contrast the name 5:1 (second check
    /// 2.12.2026, K10).
    let scrim: Double
    /// Where the photo comes closer to: where the eye goes first in it (`FilmPictures.focus`).
    var anchor: UnitPoint = .center

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(scale, anchor: anchor)
            } else {
                Rectangle().fill(Color(white: 0.16))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .overlay { FilmScrim().opacity(scrim) }
    }
}

/// The place and its day on the photo, bottom left; large text wraps and shrinks a little, never cut (S-39). At a stop
/// with two photos (Fable's idea 5, risk „bei größter Schrift nur ein Bildtext“) it keeps under the lower one: it grows
/// only as far as the film's other words (`FilmStyle.largestType`), and from the larger accessibility sizes on it is the
/// place alone (blind check 3.12.2026: at the largest size the place and its day ran over the lower photo).
private struct FilmCaption: View {
    let player: FilmPlayer
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let photo = player.photo, photo.caption > 0, player.captions.indices.contains(photo.stop) {
            let caption = player.captions[photo.stop]
            let paired = player.flight.visits.indices.contains(photo.stop) && player.flight.visits[photo.stop].pair != nil
            let combined = player.flight.combined
            VStack(alignment: .leading, spacing: 4) {
                if combined {
                    FilmCaptionPlace(place: caption.place, width: CGFloat(player.flight.lens.width) - 2 * Theme.Spacing.xl)
                } else {
                    Text(verbatim: caption.place)
                        .font(.largeTitle.weight(.semibold))
                        .lineLimit(3)
                        .minimumScaleFactor(0.6)
                }
                if !caption.detail.isEmpty, combined || !(paired && typeSize.isAccessibilitySize) {
                    // The combined film: the date on one line (film review 4.12.2026, „Datum einzeilig“).
                    Text(verbatim: caption.detail)
                        .font(.body)
                        .lineLimit(combined ? 1 : 2)
                        .minimumScaleFactor(combined ? 0.5 : 0.7)
                }
                ForEach(caption.note, id: \.self) { line in
                    Text(verbatim: line)
                        .font(.body)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                }
            }
            // The combined film grows with the text at every size, two photos too (film review 4.12.2026: „kein Deckel bei
            // AX1“, Apple's larger text sizes).
            .dynamicTypeSize(...(paired && !combined ? FilmStyle.largestType : DynamicTypeSize.accessibility5))
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.bottom, 40)
            .opacity(photo.caption)
            // The photo's element says it (`FilmPhotoLayer`).
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}

/// The combined film's place on the photo (film review 4.12.2026, „Ortsname nie mitten im Wort trennen (eigene Zeile, dort
/// höchstens leicht verkleinern)“): as large as the caption's place, smaller only as far as its longest word needs to fit
/// on one line of `width` points, so a long name wraps between its words, never inside one.
private struct FilmCaptionPlace: View {
    let place: String
    let width: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34

    var body: some View {
        Text(verbatim: place)
            .font(.system(size: Self.fitted(place, size: size, width: width), weight: .semibold))
            .lineLimit(3)
            // More than three lines even so: all of it a little smaller, still never inside a word.
            .minimumScaleFactor(0.6)
    }

    /// `size`, or smaller so the longest word of `place` takes at most `width` points (a little room kept).
    static func fitted(_ place: String, size: CGFloat, width: CGFloat) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        let longest = place.split(whereSeparator: \.isWhitespace)
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        let room = width * 0.97
        return longest > room && longest > 0 ? max(size * room / longest, 1) : size
    }
}

/// Pause and close, top right all the time, from the tap on (blind check 6: the buttons must not move). Like the
/// map's bar, they grow with the text up to the largest normal size, and a long press shows them in the large content
/// viewer. The whole round button answers a tap, not only its symbol (I-05).
private struct FilmControls: View {
    let player: FilmPlayer?
    /// Before the film is worked out (`player` nil): whether the pause button was pressed.
    let pausedEarly: Bool
    let onEarlyPause: () -> Void
    let onClose: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if let player {
                // Gone once „Nochmal“ and „Fertig“ show (review 4.12.2026, P36): pausing there stopped nothing one could see.
                if !player.isFinished && player.endButtons < 0.5 {
                    pause(running: player.isRunning) { if player.isRunning { player.pause() } else { player.resume() } }
                }
            } else {
                pause(running: !pausedEarly, action: onEarlyPause)
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: side, height: side)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.film.close")
            .accessibilityShowsLargeContentViewer { Label("Schließen", systemImage: "xmark") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// "Anhalten" while the film runs, "Fortsetzen" while it stands (English "Resume", not the "Continue" of a step,
    /// second check 2.12.2026, K3).
    private func pause(running: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: running ? "pause.fill" : "play.fill")
                .font(.body.weight(.semibold))
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel(running ? Text("Anhalten") : Text("Fortsetzen"))
        .accessibilityIdentifier("worldmap.film.pause")
        .accessibilityShowsLargeContentViewer {
            if running { Label("Anhalten", systemImage: "pause.fill") } else { Label("Fortsetzen", systemImage: "play.fill") }
        }
    }
}
