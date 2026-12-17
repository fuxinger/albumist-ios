import Foundation
import AlbumistCore

/// Apple's flat map as the screen shows it, in Web Mercator as MapKit draws `.standard` with flat elevation: the part of
/// the world a camera shows (`Rect`, MapKit's map points over a world 1 wide), where a coordinate lands on screen, and
/// the rect that shows coordinates between the bar over the map and the sheet under it (Fuchs' iPhone, 4.12.2026: the
/// bar's "Deine Welt" covered a region's pin). The pins grouped where their marks would cover each other are
/// `MapPins.onScreen`. Kept out of the app so it is tested on Linux; the app only turns the numbers into `MKMapRect`.
public enum MapScreen {
    /// A part of the world in Web Mercator, the world 1 wide and 1 high: x from 180° west eastwards (beyond 1 it goes
    /// on round the world), y from the map's north edge (about 85° north) southwards; `MKMapRect` over `MKMapSize.world`.
    public struct Rect: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// The screen the map fills, in points, and what covers it: the bar at the top (with the status bar above it) and
    /// the sheet at the bottom, each as far as it reaches into the screen.
    public struct Frame: Hashable, Sendable {
        public var width: Double
        public var height: Double
        public var top: Double
        public var bottom: Double

        public init(width: Double, height: Double, top: Double, bottom: Double) {
            self.width = width
            self.height = height
            self.top = top
            self.bottom = bottom
        }

        /// The size is a real screen.
        var isUsable: Bool { width.isFinite && height.isFinite && width > 0 && height > 0 }
    }

    /// MapKit's map ends at this latitude north and south, where its square world ends.
    static let maxLatitude = 85.051_128_78

    /// How far Apple's flat map zooms out, in points per world unit for each point of the map's height: never farther
    /// (measured on the Mac's simulators by the map's lines of latitude, A106 9.12.2026: the iPhone SE, 667 points high,
    /// showed 1,244 points per world, the iPhone 18 Pro, 874 high, 1,631: 1.865 and 1.866; proof run 48395560355, #102's
    /// full run 48236641464). Asked for more of the world, MapKit zooms in round the rect's middle, which it sets in the
    /// middle of its safe area: the pins land elsewhere than the rect put them. A little above the measure, so it never does.
    static let flatZoomLimit = 1.875

    /// A coordinate's point in world units (`Rect`).
    public static func worldPoint(_ coordinate: GeoCoordinate) -> (x: Double, y: Double) {
        let latitude = min(max(coordinate.latitude, -maxLatitude), maxLatitude) * .pi / 180
        let x = (MapHome.normalizedLongitude(coordinate.longitude) + 180) / 360
        let y = (1 - log(tan(.pi / 4 + latitude / 2)) / .pi) / 2
        return (x, y)
    }

    /// The latitude at world y (`Rect`).
    static func latitude(worldY y: Double) -> Double {
        (2 * atan(exp((1 - 2 * y) * .pi)) - .pi / 2) * 180 / .pi
    }

    /// How wide `rect` is on the ground through its middle, in metres (for the pins' level, `MapPins.level`).
    public static func widthMeters(of rect: Rect) -> Double {
        let latitude = Self.latitude(worldY: rect.y + rect.height / 2)
        let meters = rect.width * 360 * GeoMath.metersPerDegreeLatitude * cos(latitude * .pi / 180)
        return meters.isFinite ? max(meters, 0) : .nan
    }

    /// Where `coordinate` lands on the screen, in points from its top left, with `rect` over the whole `frame`. East and
    /// west the map repeats: the copy of the world nearest the rect's middle.
    public static func point(of coordinate: GeoCoordinate, in rect: Rect, frame: Frame) -> (x: Double, y: Double) {
        var world = worldPoint(coordinate)
        world.x += (rect.x + rect.width / 2 - world.x).rounded()
        return ((world.x - rect.x) / rect.width * frame.width, (world.y - rect.y) / rect.height * frame.height)
    }

    /// The rect to hand MapKit for `rect` over the whole `frame`, when the map keeps `padding` points at its bottom free
    /// for Apple's logo and its link "Rechtl. Informationen" (Z42: the sheet covered them; Apple's licence forbids that). MapKit
    /// frames a camera's rect in the map's safe area, which then ends `padding` above the screen's bottom (the rect's
    /// middle in the middle above the padding: the film's 3D camera, Karte 2.12.2026, and the flat map on the Mac, proof
    /// run 48395560355): the same rect cut to that height from its top, so the whole screen still shows `rect`, as long as
    /// MapKit zooms out that far (`flatZoomLimit`). Unchanged without padding or for a frame that is no screen.
    public static func safeAreaRect(for rect: Rect, frame: Frame, padding: Double) -> Rect {
        guard frame.isUsable, padding.isFinite, padding > 0, padding < frame.height else { return rect }
        return Rect(x: rect.x, y: rect.y, width: rect.width, height: rect.height * (frame.height - padding) / frame.height)
    }

    /// The part of the world over the whole `frame` for a rect MapKit says it shows (`onMapCameraChange`), when the map
    /// keeps `padding` points at its bottom free: a rect with the aspect of the part above the padding is that part, and
    /// grows to the screen's height from its top; a rect with the screen's own aspect is the screen already. MapKit's
    /// map points are as wide as they are high on the flat map, so the aspect tells the two apart: the padding is a
    /// third of the screen and more (the low sheet, 42 % or 55 %), where the two aspects lie far apart.
    public static func screenRect(seen rect: Rect, frame: Frame, padding: Double) -> Rect {
        guard frame.isUsable, padding.isFinite, padding > 0, padding < frame.height,
              rect.width > 0, rect.height > 0, rect.width.isFinite, rect.height.isFinite else { return rect }
        let seen = rect.height / rect.width
        let whole = frame.height / frame.width, above = (frame.height - padding) / frame.width
        guard abs(seen - above) < abs(seen - whole) else { return rect }
        return Rect(x: rect.x, y: rect.y, width: rect.width, height: rect.height * frame.height / (frame.height - padding))
    }

    /// The rect that shows every one of `coordinates` in the part of `frame` between the bar and the sheet, at least
    /// `margin` points clear of that part's edges (half a pin, so each pin shows whole and none lies under the bar or
    /// the sheet), and at least `minimumWidthMeters` wide on the ground (a single trip is no street). It has the frame's
    /// aspect, as MapKit shows a rect, and asks no more of the world than MapKit's flat map shows (`flatZoomLimit`) nor
    /// beyond its edges: trips farther apart than that (Iceland to Kyoto) do not all fit, the middle ones show.
    /// Coordinates the library cannot have (`GeoCoordinate.isPlausible`) are left out; around the date line they are
    /// taken from their middle (`GeoMath.centroid`). Nil without a coordinate, for a frame that is no screen, or when
    /// the bar and the sheet leave no room.
    public static func rect(showing coordinates: [GeoCoordinate], in frame: Frame, margin: (x: Double, y: Double),
                            minimumWidthMeters: Double) -> Rect? {
        let shown = coordinates.filter(\.isPlausible)
        guard frame.isUsable, let middle = GeoMath.centroid(shown) ?? shown.first else { return nil }
        let usableWidth = frame.width - 2 * max(margin.x, 0)
        let top = max(frame.top, 0), bottom = max(frame.bottom, 0)
        let usableHeight = frame.height - top - bottom - 2 * max(margin.y, 0)
        guard usableWidth > 1, usableHeight > 1 else { return nil }
        // Every point on the copy of the world nearest the middle.
        let reference = worldPoint(middle).x
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for coordinate in shown {
            var p = worldPoint(coordinate)
            p.x += (reference - p.x).rounded()
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        // Points per world unit: the coordinates fit both ways; no closer than the minimum width at their middle; no
        // farther than the whole world across.
        let tiny = 1e-9
        var scale = min(usableWidth / max(maxX - minX, tiny), usableHeight / max(maxY - minY, tiny))
        let latitude = Self.latitude(worldY: (minY + maxY) / 2)
        let groundPerWorld = 360 * GeoMath.metersPerDegreeLatitude * max(cos(latitude * .pi / 180), 1e-6)
        if minimumWidthMeters > 0 { scale = min(scale, frame.width * groundPerWorld / minimumWidthMeters) }
        // MapKit's flat map zooms out no farther than `flatZoomLimit` and never past the world's north or south edge
        // (K-MAP1, #98 full run 47416295807: a rect for Iceland to Kyoto 2.2 worlds high; A106: asked for the world once
        // high, MapKit zoomed in round the rect's middle, and the pins went under the sheet). So the rect asks no more;
        // what then does not fit between the bar and the sheet is left out by `MapPins.onScreen`.
        scale = max(scale, frame.width, flatZoomLimit * frame.height)
        // The coordinates' middle in the middle of the part between the bar and the sheet.
        let bandMiddle = top + (frame.height - top - bottom) / 2
        let width = frame.width / scale, height = frame.height / scale
        var x = (minX + maxX) / 2 - width / 2
        x -= x.rounded(.down)
        let y = min(max((minY + maxY) / 2 - bandMiddle / scale, 0), max(1 - height, 0))
        return Rect(x: x, y: y, width: width, height: height)
    }
}

extension MapPins {
    /// The size of a pin's mark on screen in points, for the pin shown, how many pins it stands for (1: itself) and their
    /// `count`s added up: a group of countries says "3 Länder", a group of world regions the countries of all of them,
    /// "5 Länder" (A159 point 9: "2 Weltgegenden" was a word nobody uses).
    public typealias MarkSize = (_ pin: MapPin, _ members: Int, _ total: Int) -> (width: Double, height: Double)

    /// The pins Apple's map shows in `rect` on `frame`: those of the level its width calls for (`level(forWidth:)`),
    /// each where MapKit draws it (`MapScreen.point`), grouped where their marks would touch: no two marks cover each
    /// other, however long their names (Fuchs' iPhone, 4.12.2026: "2 Weltgegenden" covered a region's pin). The globe's
    /// `visible` groups by centres 44 points apart, which suits its round pins, not names 120 to 180 points wide, and
    /// it projects round the view's middle, not as Apple's flat map does.
    ///
    /// Greedy as `visible`: pins by `count`, highest first (ties: the smaller id); each joins the first group whose mark
    /// its own would touch (`gap` points apart at least), else starts one. A group's mark is its shown pin's with the
    /// group's number (`size`); when a growing mark then touches another group's, the two become one, until none
    /// touch. With more groups than `limit` the marks count half as large again and the pins are grouped anew. Pins
    /// more than half their mark off the screen across, or not whole between the bar and the sheet (`frame`), are left
    /// out, of a repeated id only the first. Groups come in the order they were made, each group's members in the order they joined, the shown one first.
    public static func onScreen(_ pins: [MapPin], in rect: MapScreen.Rect, frame: MapScreen.Frame, limit: Int = MapSummary.maxVisiblePins,
                                gap: Double = 4, size: MarkSize) -> [MapPinGroup] {
        guard limit > 0, frame.isUsable, rect.width > 0, rect.height > 0, rect.width.isFinite, rect.height.isFinite else { return [] }
        let level = level(forWidth: MapScreen.widthMeters(of: rect))
        var placed: [ScreenMark] = []
        var seen = Set<String>()
        for (index, pin) in pins.enumerated() where pin.level == level {
            let c = pin.coordinate
            guard c.latitude.isFinite, c.longitude.isFinite, abs(c.latitude) <= 90 else { continue }
            let point = MapScreen.point(of: c, in: rect, frame: frame)
            // Far off the screen it is not measured: a level can have tens of thousands of places.
            guard point.x >= -frame.width, point.x <= 2 * frame.width, point.y >= -frame.height, point.y <= 2 * frame.height else { continue }
            let mark = size(pin, 1, pin.count)
            // Across, half the mark may be off the screen; up and down the whole mark stands between the bar and the
            // sheet: a pin under the bar or the sheet cannot be seen or tapped (K-MAP1).
            guard point.x >= -mark.width / 2, point.x <= frame.width + mark.width / 2,
                  point.y - mark.height / 2 >= max(frame.top, 0),
                  point.y + mark.height / 2 <= frame.height - max(frame.bottom, 0) else { continue }
            placed.append(ScreenMark(index: index, x: point.x, y: point.y))
        }
        placed.sort { a, b in
            let p = pins[a.index], q = pins[b.index]
            if p.count != q.count { return p.count > q.count }
            if p.id != q.id { return p.id < q.id }
            return a.index < b.index
        }
        placed = placed.filter { seen.insert(pins[$0.index].id).inserted }
        guard !placed.isEmpty else { return [] }
        func grouped(_ grow: Double) -> [[Int]] {
            ScreenGrouping.group(placed, pins: pins, gap: gap, stopAbove: limit * 4) { pin, members, total in
                let mark = size(pin, members, total)
                return (mark.width * grow, mark.height * grow)
            }
        }
        var grow = 1.0
        var groups = grouped(grow)
        while groups.count > limit {
            grow *= 1.5
            groups = grouped(grow)
        }
        return groups.map { group in
            MapPinGroup(pin: pins[placed[group[0]].index], memberIDs: group.map { pins[placed[$0].index].id })
        }
    }
}

/// A pin where it lands on screen: which one (into the pins given) and its middle in points.
struct ScreenMark: Sendable {
    var index: Int
    var x: Double
    var y: Double
}

/// The work of `MapPins.onScreen`.
enum ScreenGrouping {
    /// Groups of `placed` (positions into it, the shown one first), no two marks (`size`) touching. More than
    /// `stopAbove` groups on the way: stops early, the caller groups again with larger marks.
    static func group(_ placed: [ScreenMark], pins: [MapPin], gap: Double, stopAbove: Int, size: MapPins.MarkSize) -> [[Int]] {
        var members: [[Int]] = []
        // Each group's members' counts added up, for its mark ("5 Länder").
        var totals: [Int] = []
        var marks: [(width: Double, height: Double)] = []
        func count(_ position: Int) -> Int { pins[placed[position].index].count }
        func mark(_ group: Int) -> (width: Double, height: Double) {
            size(pins[placed[members[group][0]].index], members[group].count, totals[group])
        }
        func touch(_ a: Int, _ b: Int, _ sizeA: (width: Double, height: Double), _ sizeB: (width: Double, height: Double)) -> Bool {
            abs(placed[a].x - placed[b].x) < (sizeA.width + sizeB.width) / 2 + gap
                && abs(placed[a].y - placed[b].y) < (sizeA.height + sizeB.height) / 2 + gap
        }
        for position in placed.indices {
            let own = size(pins[placed[position].index], 1, count(position))
            if let g = members.indices.first(where: { touch(members[$0][0], position, marks[$0], own) }) {
                members[g].append(position)
                totals[g] += count(position)
                marks[g] = mark(g)
            } else {
                members.append([position])
                totals.append(count(position))
                marks.append(own)
                if members.count > stopAbove { return members }
            }
        }
        // A mark that grew (a group's "12 Länder" is wider than its "Ost") may touch another group's now: one group.
        var merged = true
        while merged {
            merged = false
            search: for a in members.indices {
                for b in members.indices where b > a && touch(members[a][0], members[b][0], marks[a], marks[b]) {
                    members[a] += members[b]
                    totals[a] += totals[b]
                    members.remove(at: b)
                    totals.remove(at: b)
                    marks.remove(at: b)
                    marks[a] = mark(a)
                    merged = true
                    break search
                }
            }
        }
        return members
    }
}
