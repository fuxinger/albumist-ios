import MapKit
import SwiftUI
import AlbumistCore
import AlbumistMap

/// "Reise abspielen" over the map (`TripFilm`): the camera travels with the film
/// (`TripFilmCamera`, moved by `WorldMapView`), the line grows from station to station, each
/// station's dot and name stay, and at each station its best photo fills a large card and slowly
/// zooms in (Fuchs 30.11.2026, draft variant B). Pause and close below; at the end "Nochmal" and
/// "Fertig".
///
/// The stations are placed on the screen with the map's own projection (`MapProxy.convert`) at
/// each frame and drawn in a `Canvas`: what has been drawn stays drawn wherever the camera is,
/// and a station the map cannot place for a moment leaves out only its own dot and legs (Fuchs'
/// iPhone 30.11.2026: the whole route went out of view when one station could not be placed).
///
/// Two layers share the film's clock: the route over the map (edge to edge, like the map) and
/// the title, card and buttons inside the safe area.
struct TripFilmOverlay: View {
    enum Layer { case route, controls }

    /// How much a station's photo grows while it shows (draft B: "langsamer Zoom").
    static let photoZoom = 0.08

    let layer: Layer
    let playing: WorldMapView.PlayingFilm
    let photos: TripPhotos
    var reader: MapProxy?
    var onClose: () -> Void = {}
    var onAgain: () -> Void = {}
    /// Round buttons grow with the text size (their size at the default text size).
    @ScaledMetric(relativeTo: .body) private var buttonSide: CGFloat = 56
    /// The station's large photo (draft B); taller with larger text, at most
    /// `TripFilmCamera.largestPhotoShare` of the screen, so the map keeps its part above.
    @ScaledMetric(relativeTo: .title2) private var photoHeight: CGFloat = 300
    @State private var screenHeight: CGFloat = 844
    @ScaledMetric(relativeTo: .body) private var smallPhotoSide: CGFloat = 56
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var film: TripFilm { playing.film }
    private var trip: MapTrip { playing.trip }

    private var clock: FilmClock { playing.clock }

    var body: some View {
        TimelineView(.animation(paused: !clock.isRunning)) { context in
            let frame = film.frame(at: clock.time(at: context.date))
            switch layer {
            case .route:
                route(frame)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            case .controls:
                VStack(spacing: Theme.Spacing.m) {
                    titleBar(frame)
                    Spacer(minLength: 0)
                    card(frame)
                    controls(frame)
                }
                .padding(.bottom, Theme.Spacing.l)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { screenHeight = $0 }
            }
        }
        .onChange(of: scenePhase) {
            if layer == .controls && scenePhase != .active { clock.pause() }
        }
        .task(id: playing.id) {
            // At the end the clock stops, so nothing is drawn again and again for nothing.
            guard layer == .controls else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                // After the camera's last move (the zoom out over the end card), not before it.
                if clock.time(at: .now) >= max(film.duration, playing.camera.end) {
                    clock.pause()
                    return
                }
            }
        }
    }

    // MARK: Drawing

    private func route(_ frame: TripFilmFrame) -> some View {
        Canvas { context, _ in
            if case .flyingIn = frame.phase { return }
            let reached = frame.reachedStations
            guard let reader else { return }
            let screen = film.stations.map { reader.convert($0.coordinate.clCoordinate, to: .local) }
            let line = GraphicsContext.Shading.color(.orange)
            // Full legs up to the last reached station, then the growing one; a leg whose ends
            // the map cannot place right now is left out, the others stay.
            for i in 1..<max(reached, 1) where i < screen.count {
                guard let a = screen[i - 1], let b = screen[i] else { continue }
                context.stroke(Self.curve(a, b, upTo: 1).path, with: line, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
            var dot: CGPoint? = reached > 0 ? screen[min(reached, screen.count) - 1] : nil
            if case let .travelling(to, progress) = frame.phase, to > 0, to < screen.count, let a = screen[to - 1], let b = screen[to] {
                let eased = progress * progress * (3 - 2 * progress)
                let grown = Self.curve(a, b, upTo: eased)
                context.stroke(grown.path, with: line, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                dot = grown.end
            }
            for i in 0..<min(reached, screen.count) {
                guard let p = screen[i] else { continue }
                context.fill(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)), with: .color(.white))
                context.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: line)
                let name = WorldMapText.placeName(trip, film.stations[i].mainPlaceIndex)
                let flip = p.x > context.clipBoundingRect.width - 130
                let text = Text(verbatim: name).font(.footnote.weight(.semibold)).foregroundStyle(.primary)
                context.draw(text, at: CGPoint(x: flip ? p.x - 13 : p.x + 13, y: p.y), anchor: flip ? .trailing : .leading)
            }
            if let dot {
                context.fill(Path(ellipseIn: CGRect(x: dot.x - 9, y: dot.y - 9, width: 18, height: 18)), with: .color(.white))
                context.stroke(Path(ellipseIn: CGRect(x: dot.x - 7, y: dot.y - 7, width: 14, height: 14)), with: line, lineWidth: 4)
            }
        }
    }

    /// A gentle curve from `a` to `b` (bent to the left of the way), drawn up to `share` of it.
    static func curve(_ a: CGPoint, _ b: CGPoint, upTo share: Double) -> (path: Path, end: CGPoint) {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(hypot(dx, dy), 0.001)
        let bend = min(60, length * 0.22)
        let control = CGPoint(x: (a.x + b.x) / 2 - dy / length * bend, y: (a.y + b.y) / 2 + dx / length * bend)
        func point(_ t: Double) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * control.x + t * t * b.x, y: u * u * a.y + 2 * u * t * control.y + t * t * b.y)
        }
        var path = Path()
        path.move(to: a)
        let steps = 24
        let end = min(max(share, 0), 1)
        for step in 1...steps { path.addLine(to: point(end * Double(step) / Double(steps))) }
        return (path, point(end))
    }

    // MARK: Card and buttons

    private func titleBar(_ frame: TripFilmFrame) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: trip.title).font(.headline)
            Text(verbatim: WorldMapText.when(trip.geometry)).font(.subheadline).foregroundStyle(.noteText)
            HStack(spacing: 5) {
                ForEach(film.stations.indices, id: \.self) { i in
                    Circle().fill(i < frame.reachedStations ? Color.orange : Color(uiColor: .tertiaryLabel)).frame(width: 7, height: 7)
                }
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.m)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .padding(.horizontal, Theme.Spacing.l)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func card(_ frame: TripFilmFrame) -> some View {
        switch frame.phase {
        case .atStation(let index, let progress):
            stationCard(index, progress: progress).id(index).transition(.move(edge: .bottom).combined(with: .opacity))
        case .finished:
            endCard
        case .flyingIn, .travelling:
            EmptyView()
        }
    }

    /// Draft B: the station's best photo large, slowly zooming in (not with Reduce Motion), its
    /// name and day on it, the next two best small in its corner.
    private func stationCard(_ index: Int, progress: Double) -> some View {
        let shown = playing.cards[index]
        let ids = shown.photos
        let zoom = reduceMotion ? 1 : 1 + Self.photoZoom * min(max(progress, 0), 1)
        return ZStack(alignment: .bottomLeading) {
            Group {
                if let hero = ids.first {
                    AssetThumbnail(id: hero, side: 900).environment(\.thumbnailShowsVideoLength, false)
                        .scaleEffect(zoom)
                } else {
                    Rectangle().fill(Color(uiColor: .tertiarySystemFill))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: min(photoHeight, screenHeight * TripFilmCamera.largestPhotoShare))
            .clipped()
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: shown.name).font(.title2.weight(.bold))
                Text(verbatim: shown.subtitle).font(.subheadline)
                if let others = shown.others { Text(verbatim: others).font(.footnote) }
            }
            .foregroundStyle(.white)
            .padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 0.62 black under white text: at least 4.5:1 over any photo (second review 30.11.2026).
            .background(Color.black.opacity(0.62))
        }
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 6) {
                ForEach(ids.dropFirst(), id: \.self) { id in
                    AssetThumbnail(id: id, side: 160).environment(\.thumbnailShowsVideoLength, false)
                        .frame(width: smallPhotoSide, height: smallPhotoSide)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).stroke(.white, lineWidth: 2))
                }
            }
            .padding(Theme.Spacing.s)
            .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
        .padding(.horizontal, Theme.Spacing.l)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("worldmap.film.station")
    }

    /// What a station's card shows, worked out once when the film starts (not at every frame).
    struct Card {
        var photos: [AssetID]
        var name: String
        var subtitle: String
        var others: String?

        static func cards(_ trip: MapTrip, _ film: TripFilm, _ photos: TripPhotos) -> [Card] {
            film.stations.map { station in
                Card(photos: photos.best(ofPlaces: station.placeIndices, limit: 3), name: WorldMapText.placeName(trip, station.mainPlaceIndex),
                     subtitle: TripFilmOverlay.subtitle(trip, station), others: TripFilmOverlay.others(trip, station))
            }
        }
    }

    /// "Tag 3 · 14. Oktober · 24 Fotos": the station's day of the trip and its date, and its photos.
    static func subtitle(_ trip: MapTrip, _ station: TripFilmStation) -> String {
        var parts: [String] = []
        if let number = station.dayNumber(in: trip.geometry) { parts.append(String(localized: "Tag \(number)")) }
        // The local day as it is (`LocalDay`), shown in UTC so no zone moves it to another day.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        if let day = station.firstDay, let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) {
            let style = Date.FormatStyle(date: .omitted, time: .omitted, calendar: calendar, timeZone: calendar.timeZone)
            parts.append(style.day().month(.wide).format(date))
        }
        parts.append(String(localized: "\(station.photoCount) \(station.photoCount.formatted()) Fotos"))
        return parts.joined(separator: " · ")
    }

    private var endCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Das war \(trip.title)").font(.title3.weight(.bold))
            HStack(spacing: Theme.Spacing.s) {
                Button("Nochmal", action: onAgain)
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("worldmap.film.again")
                Button("Fertig", action: onClose)
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("worldmap.film.done")
            }
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .padding(.horizontal, Theme.Spacing.l)
    }

    private func controls(_ frame: TripFilmFrame) -> some View {
        HStack(spacing: Theme.Spacing.l) {
            if frame.phase != .finished {
                Button {
                    if clock.isRunning { clock.pause() } else { clock.resume() }
                } label: {
                    Image(systemName: clock.isRunning ? "pause.fill" : "play.fill").font(.title3).frame(width: buttonSide, height: buttonSide)
                }
                .buttonStyle(.plain)
                .background(.regularMaterial, in: Circle())
                .accessibilityLabel(clock.isRunning ? Text("Anhalten") : Text("Weiter"))
                .accessibilityIdentifier("worldmap.film.pause")
            }
            Button(action: onClose) {
                Image(systemName: "xmark").font(.title3.weight(.semibold)).frame(width: buttonSide, height: buttonSide)
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.film.close")
        }
    }

    /// "mit Fiesole, Settignano": the station's other places, if it has any with a name.
    static func others(_ trip: MapTrip, _ station: TripFilmStation) -> String? {
        let main = WorldMapText.placeName(trip, station.mainPlaceIndex)
        var names: [String] = []
        for index in station.placeIndices where index != station.mainPlaceIndex {
            let name = WorldMapText.placeName(trip, index)
            if name != main && name != trip.title && !names.contains(name) { names.append(name) }
        }
        guard !names.isEmpty else { return nil }
        return String(localized: "mit \(names.formatted(.list(type: .and)))")
    }
}

/// The film's time: runs from the start, stops while paused or in the background. Used on the
/// main thread only (by the film's views).
@Observable
final class FilmClock {
    private var played = 0.0
    private var runningSince: Date? = .now

    var isRunning: Bool { runningSince != nil }

    func time(at date: Date) -> Double {
        played + (runningSince.map { date.timeIntervalSince($0) } ?? 0)
    }

    func pause() {
        guard let since = runningSince else { return }
        played += Date.now.timeIntervalSince(since)
        runningSince = nil
    }

    func resume() {
        if runningSince == nil { runningSince = .now }
    }
}
