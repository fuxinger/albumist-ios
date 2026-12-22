import SwiftUI
import AlbumistCore
import AlbumistMap
import AlbumistWorldMap

/// The passport's map and country outlines, made once from the offline map, off the main thread. Albumist's own land, no
/// picture of Apple's map: it may be shared (docs/PRIVACY.md).
@MainActor
@Observable
final class PassportGeography {
    static let shared = PassportGeography()

    /// The world as the map's page draws it, in points of that page.
    struct World: Sendable {
        var map: PassportMap
        var shapes: [AtlasShape]
        /// All land, for the countries nobody visited.
        var land: Path
        /// What a visit fills, by code, without disputed areas (Fuchs 18.11.2026) and without land far away (French Guiana).
        var visited: [String: Path]
    }

    /// A globe, around its middle: on the overview, and larger on the start page's tile.
    struct Globe: Sendable {
        var land: Path
        var visited: Path
        var graticule: Path
        /// The middles of the visited lands in front, by code, and of the home country: never the home itself.
        var places: [String: CGPoint]
        var home: CGPoint?
        /// From home to those lands.
        var ways: Path
    }

    /// What one loading made.
    private struct Loaded: Sendable {
        var source: OfflineWorldMap
        var world: World?
        var outlines: [String: Path]
    }

    /// Where the map stands on its page, and how large.
    nonisolated static let box = CGRect(x: 20, y: 40, width: 305, height: 168)

    private(set) var world: World?
    /// By code, in a square of 1 by 1.
    private(set) var outlines: [String: Path] = [:]
    /// The overview's globe, turned to the countries of the passport or of one year (`globeKey`).
    private(set) var globes: [String: Globe] = [:]
    @ObservationIgnored private var source: OfflineWorldMap?
    @ObservationIgnored private let loading = OneLoading()

    /// The map, and the outlines of these countries. A second call waits for the first.
    func load(from given: OfflineWorldMap?, countries: [String]) async {
        await loading.load {
            let missing = countries.filter { outlines[$0] == nil }
            guard world == nil || !missing.isEmpty else { return nil }
            return { await self.load(missing, from: given) }
        }
    }

    private func load(_ missing: [String], from given: OfflineWorldMap?) async {
        let known = source ?? given, drawn = world?.shapes, needsWorld = world == nil
        let made = await Task.detached(priority: .userInitiated) { () -> Loaded? in
            guard let map = known ?? (try? WorldMapResource.load()) else { return nil }
            let new = needsWorld ? Self.world(of: map) : nil, shapes = new?.shapes ?? drawn ?? []
            let outlines = Dictionary(missing.map { code -> (String, Path) in
                // What the map has but the app names nobody's country keeps no outline.
                let without = map.country(code: code) == nil ? Self.tinyIsland : Path()
                return (code, Self.outline(of: code, in: map, shapes: shapes).map(Self.path) ?? without)
            }, uniquingKeysWith: { first, _ in first })
            return Loaded(source: map, world: new, outlines: outlines)
        }.value
        guard let made else { return }
        source = made.source
        if let world = made.world { self.world = world }
        outlines.merge(made.outlines) { _, new in new }
    }

    /// An island too small for the offline map (Tokelau): a dot in a ring, as maps mark one.
    nonisolated private static let tinyIsland: Path = {
        var path = Path()
        for radius in [0.23, 0.205, 0.07] { path.addEllipse(in: CGRect(x: 0.5 - radius, y: 0.5 - radius, width: 2 * radius, height: 2 * radius)) }
        return path
    }()

    static func globeKey(_ countries: [String], home: String?, radius: Double = PassportGlobeView.radius) -> String {
        countries.joined(separator: ",") + "|\(home ?? "")|\(radius)"
    }

    /// Kept, so a picture to share has it at once; nothing before the map is there.
    func makeGlobe(over countries: [String], home: String?, radius: Double = PassportGlobeView.radius) async {
        let key = Self.globeKey(countries, home: home, radius: radius)
        guard globes[key] == nil, let world else { return }
        globes[key] = await Task.detached(priority: .userInitiated) { Self.globe(world, countries: countries, home: home, radius: radius) }.value
    }

    /// Over the middles of the visited lands, without one over home.
    nonisolated private static func globe(_ world: World, countries: [String], home: String?, radius: Double) -> Globe {
        func middle(_ code: String) -> GeoCoordinate? { (world.map.lands[code]?.middle).flatMap { world.map.projection.place(at: $0) } }
        let globe = PassportGlobe(over: (countries.isEmpty ? [home].compactMap { $0 } : countries).compactMap(middle), radius: radius)
        let lands = world.shapes.filter { !$0.isNeutral }, known = Set(countries)
        // A disputed area is nobody's country (Fuchs 18.11.2026): cut out of what the visit fills, as on the map.
        var visited = path(lands.filter { known.contains($0.code) }.flatMap { globe.rings(CountryOutline.filled($0.rings)) })
        for area in world.shapes where !area.neutralOver.isDisjoint(with: known) {
            let hole = path(globe.rings(area.rings))
            if !hole.isEmpty { visited = visited.subtracting(hole) }
        }
        var graticule = Path()
        for line in globe.graticule { graticule.addLines(line.map { CGPoint(x: $0.x, y: $0.y) }) }
        let start = home.flatMap(middle)
        var places: [String: CGPoint] = [:], ways = Path()
        for code in countries {
            guard let place = middle(code) else { continue }
            let (point, isInFront) = globe.point(place)
            if isInFront { places[code] = CGPoint(x: point.x, y: point.y) }
            if let start { ways.addLines(globe.arc(from: start, to: place).map { CGPoint(x: $0.x, y: $0.y) }) }
        }
        let homePoint = start.map(globe.point).flatMap { $0.isInFront ? CGPoint(x: $0.point.x, y: $0.point.y) : nil }
        return Globe(land: path(lands.flatMap { globe.rings($0.rings) }), visited: visited, graticule: graticule, places: places, home: homePoint,
                     ways: ways)
    }

    nonisolated private static func world(of map: OfflineWorldMap) -> World {
        // A step of 0.12 degrees: a third of a point here, still fine at three times the size (the Europe view).
        let shapes = AtlasShapes.make(from: map, minimumStepDegrees: 0.12)
        let drawn = PassportMap(shapes: shapes, territories: CountryOutline.territories(in: map), width: Double(box.width),
                                height: Double(box.height))
        var land = Path(), areas: [String: Path] = [:]
        for shape in shapes {
            let path = path(drawn.projection.rings(shape.rings))
            guard shape.isNeutral else { land.addPath(path); continue }
            for code in shape.neutralOver { areas[code] = areas[code].map { $0.union(path, eoFill: true) } ?? path }
        }
        let visited = drawn.lands.map { code, land in
            let whole = path(land.rings)
            return (code, areas[code].map { whole.subtracting($0, eoFill: true) } ?? whole)
        }
        return World(map: drawn, shapes: shapes, land: land, visited: Dictionary(uniqueKeysWithValues: visited))
    }

    /// The outline of a country for the square with the side 1, without the disputed areas over it (Fuchs 18.11.2026): Morocco without
    /// Western Sahara. What is left of it fills the square; slivers along the border go.
    nonisolated static func outline(of code: String, in map: OfflineWorldMap, shapes: [AtlasShape]) -> [[NaturalEarthProjection.Point]]? {
        CountryOutline.squared(land(of: code, in: map, shapes: shapes))
    }

    nonisolated static func land(of code: String, in map: OfflineWorldMap, shapes: [AtlasShape]) -> [[NaturalEarthProjection.Point]] {
        let land = CountryOutline.flat(of: code, in: map), areas = CountryOutline.disputed(over: code, in: shapes)
        guard !areas.isEmpty else { return land }
        let whole = path(land), least = whole.boundingRect.width * whole.boundingRect.height * 0.002
        let left = rings(of: areas.reduce(whole) { $0.subtracting(path($1)) }).filter { ring in
            let xs = ring.map(\.x), ys = ring.map(\.y)
            return ((xs.max() ?? 0) - (xs.min() ?? 0)) * ((ys.max() ?? 0) - (ys.min() ?? 0)) > least
        }
        return left.isEmpty ? land : left
    }

    nonisolated private static func rings(of path: Path) -> [[NaturalEarthProjection.Point]] {
        var rings: [[NaturalEarthProjection.Point]] = []
        path.forEach { element in
            switch element {
            case .move(let to): rings.append([.init(x: to.x, y: to.y)])
            case .line(let to), .quadCurve(let to, _), .curve(let to, _, _):
                guard !rings.isEmpty else { return }
                rings[rings.count - 1].append(.init(x: to.x, y: to.y))
            case .closeSubpath: break
            }
        }
        return rings
    }

    nonisolated private static func path(_ rings: [[NaturalEarthProjection.Point]]) -> Path {
        var path = Path()
        for ring in rings {
            path.addLines(ring.map { CGPoint(x: $0.x, y: $0.y) })
            path.closeSubpath()
        }
        return path
    }
}
