import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The globe on its tile (A197, E30-145): the drawn earth (`TileGlobeStore`) in the light of the table, and over it the way from home to the
/// newest trip, that trip's photo on a needle and golden points for the trips before (`TileGlobe`). It stands still, but for one turn to a
/// new trip once it is in sight. Until the earth is drawn there is only its sea: the drawn table's own globe is white by day and by night a
/// lamp so bright that the earth coming over it looked like a light going out.
struct StartGlobe: View {
    /// The one count's trips.
    var count: TravelCount
    var isWide: Bool
    /// Points on the screen for a unit of the table's picture.
    var scale: Double
    /// The photo a trip shows now; nil for one without a photo to show.
    var cover: (AlbumistID) -> AssetID?
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var displayScale
    @State private var store = TileGlobeStore.shared
    @State private var geography = PassportGeography.shared
    /// Most of the globe is on the screen, as far as the page is scrolled.
    @State private var isInSight = false

    /// More points than this would only hide one another.
    private static let mostTrips = 60

    /// What the earth is drawn for.
    private struct Wanted: Equatable {
        var mark: String
        /// The trips' places are known, or there will be none.
        var isSettled: Bool
        var map: ObjectIdentifier?
        var isDark: Bool
        var highContrast: Bool
        var scale: Double
        var displayScale: CGFloat
        /// Drawn once more when the app was left meanwhile (`TileGlobeStore.cameBack`).
        var tries: Int
    }

    var body: some View {
        let place = TileTable.globe(wide: isWide), isDark = scheme == .dark
        let middle = CGPoint(x: place.middle.x * scale, y: place.middle.y * scale), radius = place.radius * scale
        ZStack(alignment: .topLeading) {
            if isDark { Self.glow(radius: radius, scale: scale).position(middle) }
            TileEarth(image: nil, radius: radius, scale: scale).position(middle)
            if let turn = store.turning, let shown = store.shown, let next = store.next, next.order.isDark == isDark {
                TileTurning(turn: turn, before: shown, next: next, isWide: isWide, scale: scale, cover: cover)
            } else if let shown = store.shown, shown.order.isDark == isDark {
                TileEarth(image: shown.image, radius: radius, scale: scale)
                    .position(middle)
                    .id(ObjectIdentifier(shown.image))
                    .transition(.opacity)
                TileGlobeSigns(drawing: shown.globe.drawing(wide: isWide), photo: shown.trip.flatMap(cover), scale: scale)
            }
        }
        .task(id: wanted) { await draw(wanted) }
        .onChange(of: BackOnScreen.shared.times) { store.cameBack() }
        .onScrollVisibilityChange(threshold: 0.6) { isInSight = $0 }
        .task(id: opensSoon) {
            guard opensSoon, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
            // Not while the page only scrolls by.
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { EarthAhead.shared.prepare() }
        }
        .onChange(of: model.isOnScreen) { _, isOnScreen in if !isOnScreen { EarthAhead.shared.letGo() } }
        .task(id: turnsNow) {
            guard turnsNow else { return }
            // A moment to see where it stands.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            if reduceMotion { store.arrive() } else { await store.turn() }
        }
    }

    /// The tile is what one looks at: on the page in front, in the app in front.
    private var isSeen: Bool { isInSight && model.isOnScreen && (navigator.map { $0.showing && $0.path.isEmpty } ?? true) }

    /// A new trip's globe waits.
    private var turnsNow: Bool { store.next != nil && isSeen }

    /// A tap would open the globe out of the tile: what it is drawn with is made ready (`EarthAhead`).
    private var opensSoon: Bool { store.shown != nil && store.next == nil && isSeen && !reduceMotion }

    private var wanted: Wanted {
        let trips = count.trips.suffix(Self.mostTrips).map(\.id.rawValue)
        return Wanted(mark: (trips + [count.homeCountry ?? ""] + codes).joined(separator: "|"),
                      isSettled: model.travel.facts != nil || !model.analysedOnce, map: model.travel.map.map(ObjectIdentifier.init),
                      isDark: scheme == .dark, highContrast: contrast == .increased, scale: scale, displayScale: displayScale, tries: store.tries)
    }

    /// The countries in the passport: home is not one of them, so with trips at home alone no country has its colour.
    private var codes: [String] { count.countries.map(\.code).sorted() }

    private func draw(_ wanted: Wanted) async {
        if !wanted.isSettled {
            // The map with the trips' places is still made: what was drawn for the same trips is right until then. Without one the middles
            // of the countries stand in when it takes long.
            await store.showKept(for: wanted.mark, isDark: wanted.isDark)
            if store.isThere(wanted.mark, isDark: wanted.isDark) { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
        }
        await geography.load(from: model.worldMap, countries: [])
        guard !Task.isCancelled else { return }
        let summary = model.travel.map?.summary
        let trips = count.trips.suffix(Self.mostTrips).reversed().compactMap { trip -> (id: AlbumistID, place: GeoCoordinate)? in
            if let place = summary?.trip(trip.id)?.geometry.destination, place.isPlausible { return (trip.id, place) }
            return trip.mainCountry.flatMap { geography.middle(of: $0) }.map { (trip.id, $0) }
        }
        let globe = TileGlobe(home: count.homeCountry.flatMap { geography.middle(of: $0) }, trips: trips.map(\.place))
        // Hundredths: the same size on every pass.
        let radius = (TileTable.globe(wide: isWide).radius * scale * 100).rounded() / 100
        let order = EarthStill.Order(middle: globe.middle, countries: codes, isDark: wanted.isDark, highContrast: wanted.highContrast,
                                     radius: radius, scale: Double(displayScale))
        // The first analysis finds one trip after the other: nothing turns before it is through.
        await store.show(globe, of: trips.first?.id, for: wanted.mark, order,
                         turns: !reduceMotion && model.analysedOnce && TravelStageDay.isCalm)
    }

    /// In the evening the globe is a lamp: its light lies on the table around it.
    private static func glow(radius: Double, scale: Double) -> some View {
        let warm = Color(red: 1, green: 0.75, blue: 0.42), reach = radius + 60 * scale
        // The light of two soft circles, 22 and 60 units wide, 0.30 and 0.15 strong.
        let stops = [(0.0, 0.28), (11, 0.145), (22, 0.065), (40, 0.024), (60, 0)].map { away, strength in
            Gradient.Stop(color: warm.opacity(strength), location: (radius + away * scale) / reach)
        }
        return Circle().fill(RadialGradient(stops: stops, center: .center, startRadius: 0, endRadius: reach))
            .frame(width: reach * 2, height: reach * 2)
    }
}

/// The globe on its way to the new trip (`TileGlobeStore.turn`): only this follows each picture.
private struct TileTurning: View {
    var turn: TileGlobeStore.Turn
    var before: TileGlobeStore.Shown
    var next: TileGlobeStore.Shown
    var isWide: Bool
    var scale: Double
    var cover: (AlbumistID) -> AssetID?

    var body: some View {
        let place = TileTable.globe(wide: isWide), trip = TileGlobe.isBefore(turn.part) ? before.trip : next.trip
        TileEarth(image: turn.image, radius: place.radius * scale, scale: scale)
            .position(CGPoint(x: place.middle.x * scale, y: place.middle.y * scale))
        TileGlobeSigns(drawing: next.globe.drawing(turning: turn.part, from: before.globe, wide: isWide), photo: trip.flatMap(cover), scale: scale)
    }
}

/// The drawn earth, by day under the light of the drawn table (the shadows of the leaves), by night with a warm gleam.
private struct TileEarth: View {
    /// nil: only the sea.
    var image: UIImage?
    var radius: Double
    var scale: Double
    @Environment(\.colorScheme) private var scheme

    /// As the sea in the drawn earth.
    private static let sea = PassportStyle.adaptive(0xB9D3E8, 0x2D486C)

    var body: some View {
        let isDark = scheme == .dark, warm = Color(red: 1, green: isDark ? 0.89 : 0.96, blue: isDark ? 0.72 : 0.88)
        ZStack {
            if let image {
                Image(uiImage: image).resizable().accessibilityIgnoresInvertColors().frame(width: image.size.width, height: image.size.width)
            } else {
                Self.sea.accessibilityIgnoresInvertColors()
            }
            if !isDark { Image("TableGlobeLight").resizable().frame(width: radius * 2, height: radius * 2).blendMode(.multiply) }
            RadialGradient(colors: [warm.opacity(isDark ? 0.18 : 0.25), warm.opacity(0)], center: UnitPoint(x: 0.34, y: isDark ? 0.24 : 0.22),
                           startRadius: 0, endRadius: radius * (isDark ? 0.886 : 0.776))
        }
        .frame(width: radius * 2, height: radius * 2)
        .compositingGroup()
        .clipShape(Circle())
    }
}

/// What stands over the earth: the way, the points and the needle with its photo, or a ring where the trip has no photo to show.
private struct TileGlobeSigns: View {
    var drawing: TileGlobe.Drawing
    var photo: AssetID?
    var scale: Double

    private static let ink = PassportStyle.adaptive(0xB4720F, 0xFFD58F, contrastLight: 0x7A4700, contrastDark: 0xFFE7BD)
    private static let edge = PassportStyle.adaptive(0xFFFDF6, 0x2B1C08)
    private static let paper = PassportStyle.adaptive(0xFFFDF8, 0xFFE9C2)
    private static let needle = Gradient(colors: [Color(red: 0.94, green: 0.81, blue: 0.55), PassportStyle.adaptive(0x8A5A17, 0xB98435)])

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in draw(in: context) }
            if let photo, let head = drawing.head {
                let side = TileGlobe.photo * 2 * scale, rim = 1.9 * scale
                AssetThumbnail(id: photo, side: side - rim * 2).environment(\.thumbnailShowsVideoLength, false)
                    .frame(width: side - rim * 2, height: side - rim * 2)
                    .clipShape(Circle())
                    .padding(rim)
                    .background(Self.paper, in: Circle())
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.42), radius: 2.5, x: 1.6, y: 2.4)
                    // Never nothing at all: such a picture could not be laid out.
                    .scaleEffect(max(0.01, drawing.grown))
                    .position(point(head))
            }
        }
        .opacity(drawing.opacity)
    }

    private func point(_ point: EarthView.Point) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }

    private func draw(in context: GraphicsContext) {
        for place in drawing.earlier { dot(at: place, radius: 1, in: context) }
        let way = Path { path in path.addLines(drawing.way.map { point($0) }) }
        stroke(way, in: context)
        if let home = drawing.home { dot(at: home, radius: 2.1, in: context) }
        guard drawing.grown > 0, let foot = drawing.foot, let head = drawing.head else { return }
        guard photo != nil else {
            return stroke(Path(ellipseIn: circle(at: foot, radius: 5 * drawing.grown)), in: context)
        }
        let line = StrokeStyle(lineWidth: 1.6 * scale, lineCap: .round), from = point(foot), to = point(head)
        var shadow = Path(), needle = Path()
        shadow.move(to: from)
        shadow.addLine(to: CGPoint(x: Double(to.x) + 3 * scale, y: Double(to.y) + 3 * scale))
        context.stroke(shadow, with: .color(.black.opacity(0.24)), style: line)
        needle.move(to: from)
        needle.addLine(to: to)
        context.stroke(needle, with: .linearGradient(Self.needle, startPoint: CGPoint(x: Double(from.x) - 0.8 * scale, y: 0),
                                                     endPoint: CGPoint(x: Double(from.x) + 1.6 * scale, y: 0)),
                       style: StrokeStyle(lineWidth: 1.3 * scale, lineCap: .round))
        dot(at: foot, radius: 1.1, in: context)
    }

    /// Golden, with an edge that keeps it apart from land and sea.
    private func stroke(_ path: Path, in context: GraphicsContext) {
        for (color, width) in [(Self.edge.opacity(0.85), 3.2), (Self.ink, 1.7)] {
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round))
        }
    }

    private func dot(at place: EarthView.Point, radius: Double, in context: GraphicsContext) {
        context.fill(Path(ellipseIn: circle(at: place, radius: radius + 0.9)), with: .color(Self.edge.opacity(0.85)))
        context.fill(Path(ellipseIn: circle(at: place, radius: radius)), with: .color(Self.ink))
    }

    private func circle(at place: EarthView.Point, radius: Double) -> CGRect {
        CGRect(x: (place.x - radius) * scale, y: (place.y - radius) * scale, width: radius * 2 * scale, height: radius * 2 * scale)
    }
}
