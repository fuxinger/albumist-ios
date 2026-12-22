import SwiftUI
import AlbumistCore
import AlbumistMap

/// The world map of the passport (draft 3, E30-109): the visited countries in the ink of their stamps with the numbers of the
/// list, home with a house, a country where one only changed planes hatched. „Europa“ draws nearer on the same map.
struct PassportMapView: View {
    /// The countries shown, by number.
    var countries: [Passport.Country]
    /// Only changed planes there: hatched until a tap counts it.
    var transfers: [String] = []
    /// nil on a shared picture: home is never on it.
    var home: String?
    /// The Europe view is chosen; without a country in Europe the world stays.
    var showsEurope: Bool
    /// The country, the home or the change of planes under the finger. nil: only a picture.
    var onTap: ((Target) -> Void)?
    @State private var geography = PassportGeography.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Target: Equatable {
        case country(String), home, transfer(String)
    }

    var body: some View {
        if let world = geography.world {
            let europe = world.map.europe(visited: countries.map(\.code), home: home)
            let near = showsEurope && europe != nil
            // Two still drawings, moved and scaled together: nothing is drawn again while the map draws nearer.
            ZStack(alignment: .topLeading) {
                layer(world, frame: world.map.world, hides: europe != nil)
                    .modifier(MapFrame(drawn: world.map.world, from: world.map.world, to: europe ?? world.map.world, progress: near ? 1 : 0, appears: false))
                if let europe {
                    layer(world, frame: europe, hides: false)
                        .modifier(MapFrame(drawn: europe, from: world.map.world, to: europe, progress: near ? 1 : 0, appears: true))
                }
            }
            .frame(width: PassportGeography.box.width, height: PassportGeography.box.height, alignment: .topLeading)
            .mask { softEdge(near) }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.65), value: near)
            .contentShape(Rectangle().inset(by: -12))
            .onTapGesture(coordinateSpace: .local) { place in
                guard let onTap, let target = target(at: place, in: world, frame: near ? europe ?? world.map.world : world.map.world) else { return }
                onTap(target)
            }
            .allowsHitTesting(onTap != nil)
            .accessibilityHidden(true) // the list under the map is the accessible way in
        } else {
            Color.clear.frame(width: PassportGeography.box.width, height: PassportGeography.box.height)
        }
    }

    /// The near view ends softly in the paper instead of at a hard edge.
    private func softEdge(_ near: Bool) -> some View {
        ZStack {
            Rectangle().opacity(near ? 0 : 1)
            RoundedRectangle(cornerRadius: 6).padding(4).blur(radius: 3).opacity(near ? 1 : 0)
        }
    }

    /// `hides`: Europe has a view of its own, so the world leaves its small rings and numbers out there.
    private func layer(_ world: PassportGeography.World, frame: PassportMap.Frame, hides: Bool) -> some View {
        let shown = hides ? countries.filter { $0.continent != .europe } : countries
        let marks = world.map.marks(shown.map { ($0.code, $0.number) }, in: frame, size: 11.5)
        return MapCanvas(world: world, frame: frame, countries: countries, marks: marks, transfers: transfers, home: home)
    }

    /// The land under the finger, else the nearest marked one within 12 points (`AtlasShapes.tappedCode`).
    private func target(at place: CGPoint, in world: PassportGeography.World, frame: PassportMap.Frame) -> Target? {
        let zoom = Double(PassportGeography.box.width) / frame.width, projection = world.map.projection
        let point = NaturalEarthProjection.Point(x: frame.x + Double(place.x) / zoom, y: frame.y + Double(place.y) / zoom)
        guard let earth = projection.place(at: point) else { return nil }
        let codes = Set(countries.map(\.code)).union(transfers).union([home].compactMap { $0 })
        guard let code = AtlasShapes.tappedCode(at: earth, in: world.shapes, visited: codes, slackDegrees: 12 * projection.degreesPerPoint / zoom)
        else { return nil }
        if code == home { return .home }
        return transfers.contains(code) ? .transfer(code) : .country(code)
    }
}

/// Lays a drawing of one part of the map where that part lies while the view moves from `from` to `to`.
private struct MapFrame: ViewModifier, Animatable {
    var drawn: PassportMap.Frame
    var from: PassportMap.Frame
    var to: PassportMap.Frame
    var progress: Double
    /// Seen at `to`; the other one at `from`.
    var appears: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let width = from.width + (to.width - from.width) * progress
        let x = from.x + (to.x - from.x) * progress, y = from.y + (to.y - from.y) * progress
        let zoom = from.width / width
        content
            .scaleEffect(drawn.width / width, anchor: .topLeading)
            .offset(x: (drawn.x - x) * zoom, y: (drawn.y - y) * zoom)
            .opacity(appears ? progress : from == to ? 1 : 1 - progress)
    }
}

/// One still drawing of a part of the map.
private struct MapCanvas: View {
    var world: PassportGeography.World
    var frame: PassportMap.Frame
    var countries: [Passport.Country]
    var marks: [PassportMap.Mark]
    var transfers: [String]
    var home: String?

    var body: some View {
        let zoom = PassportGeography.box.width / frame.width
        Canvas { context, _ in
            var map = context
            map.scaleBy(x: zoom, y: zoom)
            map.translateBy(x: -frame.x, y: -frame.y)
            land(in: map, line: 0.35 / zoom)
            hatch(in: map, zoom: zoom)
            if let home, let place = world.map.lands[home]?.middle {
                let house = context.resolve(Image(systemName: "house.fill"))
                var spot = context
                spot.translateBy(x: (place.x - frame.x) * zoom, y: (place.y - frame.y) * zoom)
                let side = zoom > 1.5 ? 10.0 : 7
                var tinted = house
                tinted.shading = .color(PassportStyle.petrol)
                spot.draw(tinted, in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side * 0.9))
            }
            for mark in marks { draw(mark, in: context) }
        }
        .frame(width: PassportGeography.box.width, height: PassportGeography.box.height)
    }

    private func land(in map: GraphicsContext, line: CGFloat) {
        if frame.x == 0, frame.y == 0 {
            var graticule = Path()
            for run in world.map.projection.graticule { graticule.addLines(run.map { CGPoint(x: $0.x, y: $0.y) }) }
            map.stroke(graticule, with: .color(PassportStyle.ink.opacity(0.09)), lineWidth: 0.5)
        }
        let border = GraphicsContext.Shading.color(PassportStyle.paper), whole = FillStyle(eoFill: true)
        map.fill(world.land, with: .color(PassportStyle.ink.opacity(0.1)), style: whole)
        map.stroke(world.land, with: border, lineWidth: line)
        for country in countries {
            guard let land = world.visited[country.code] else { continue }
            map.fill(land, with: .color(PassportStyle.color(PassportStamp(country: country.code).ink).opacity(0.9)), style: whole)
            map.stroke(land, with: border, lineWidth: line)
        }
    }

    /// Fine slanted lines, and a dashed ring, which a small country is seen by.
    private func hatch(in map: GraphicsContext, zoom: CGFloat) {
        for code in transfers {
            guard let land = world.visited[code], let place = world.map.lands[code]?.middle else { continue }
            var clipped = map
            clipped.clip(to: land, style: FillStyle(eoFill: true))
            let box = land.boundingRect
            var lines = Path()
            for x in stride(from: box.minX - box.height, through: box.maxX, by: 2.2 / zoom) {
                lines.move(to: CGPoint(x: x, y: box.maxY))
                lines.addLine(to: CGPoint(x: x + box.height, y: box.minY))
            }
            clipped.stroke(lines, with: .color(PassportStyle.note), lineWidth: 1 / zoom)
            let radius = 4.6 / zoom
            map.stroke(Path(ellipseIn: CGRect(x: place.x - radius, y: place.y - radius, width: 2 * radius, height: 2 * radius)),
                       with: .color(PassportStyle.note), style: StrokeStyle(lineWidth: 1.1 / zoom, dash: [2 / zoom, 1.6 / zoom]))
        }
    }

    private func draw(_ mark: PassportMap.Mark, in context: GraphicsContext) {
        let ink = PassportStyle.color(PassportStamp(country: mark.code).ink)
        if let ring = mark.ring {
            let radius = PassportMap.Mark.ringRadius
            let circle = Path(ellipseIn: CGRect(x: ring.x - radius, y: ring.y - radius, width: 2 * radius, height: 2 * radius))
            context.stroke(circle, with: .color(ink), lineWidth: 1.3)
        }
        guard let place = mark.number, let number = countries.first(where: { $0.code == mark.code })?.number else { return }
        let text = Text(verbatim: String(number)).font(.system(size: 11.5, weight: .bold).monospacedDigit())
        // Paper around it, so it is read on land and sea.
        var ground = context.resolve(text)
        ground.shading = .color(PassportStyle.paper)
        for step in 0..<12 {
            let angle = Double(step) * .pi / 6
            context.draw(ground, at: CGPoint(x: place.x + 1.5 * cos(angle), y: place.y + 1.5 * sin(angle)))
        }
        var written = context.resolve(text)
        written.shading = .color(ink)
        context.draw(written, at: CGPoint(x: place.x, y: place.y))
    }
}
