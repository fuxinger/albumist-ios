import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// Apple's flat map as the screen shows it (`MapScreen`) and its pins grouped by their marks (`MapPins.onScreen`).
/// Fuchs' iPhone, 4.12.2026: the bar's "Deine Welt" covered a region's pin, and the pin "2 Weltgegenden" covered
/// another region's. The gap: the map's framing knew only the sheet, not the bar, and the pins were grouped by centres
/// 44 points apart, while a region's name is 120 to 180 points wide; no test looked at the marks themselves.
@Suite("Map on screen")
struct MapScreenTests {
    /// A group's mark where it stands on the screen.
    struct Mark {
        var id: String
        var x: Double
        var y: Double
        var width: Double
        var height: Double
    }

    typealias Places = MapFixture.Places

    /// The iPhone 18 Pro in points: the bar over the map ends at 112 (status bar and buttons), the sheet stands at 42 %.
    static let phone = MapScreen.Frame(width: 402, height: 874, top: 112, bottom: 874 * 0.42)
    /// The small iPhone SE, the sheet at 55 % as at the accessibility text sizes.
    static let small = MapScreen.Frame(width: 375, height: 667, top: 76, bottom: 667 * 0.55)
    /// Half a pin, as the app keeps them clear of the edges (`WorldMapCamera.pinMargin`).
    static let margin = (x: 70.0, y: 40.0)

    static let copenhagen = MapFixture.at(55.6761, 12.5683)
    static let paris = MapFixture.at(48.8566, 2.3522)
    static let budapest = MapFixture.at(47.4979, 19.0402)
    static let marrakesh = MapFixture.at(31.6295, -7.9811)
    static let cairo = MapFixture.at(30.0444, 31.2357)
    static let capeTown = MapFixture.at(-33.9249, 18.4241)
    static let bangkok = MapFixture.at(13.7563, 100.5018)
    static let newYork = MapFixture.at(40.7128, -74.0060)

    /// A name's mark as the map draws a region's or country's pin: photo 34, gaps, the name at about 8.6 points a letter
    /// (subheadline, semibold), 44 high; a group of regions says how many countries all of them have, "5 Länder".
    static func mark(_ pin: MapPin, _ members: Int, _ total: Int) -> (width: Double, height: Double) {
        let name = members > 1 ? "\(pin.level == .worldRegion ? total : members) Länder" : (pin.title ?? pin.id)
        return (5 + 34 + 8 + Double(name.count) * 8.6 + 12, 44)
    }

    /// A group's members' counts added up, as `MapPins.onScreen` gives them to the mark.
    static func total(of group: MapPinGroup, _ pins: [MapPin]) -> Int {
        pins.filter { group.memberIDs.contains($0.id) }.map(\.count).reduce(0, +)
    }

    static func region(_ name: String, _ coordinate: GeoCoordinate, count: Int) -> MapPin {
        MapPin(id: "region:\(name)", level: .worldRegion, coordinate: coordinate, title: name, count: count)
    }

    /// Every point inside the part of the screen between the bar and the sheet, `margin` clear of its edges.
    static func inside(_ coordinates: [GeoCoordinate], _ rect: MapScreen.Rect, _ frame: MapScreen.Frame,
                       margin: (x: Double, y: Double) = margin) -> [String] {
        coordinates.compactMap { c in
            let p = MapScreen.point(of: c, in: rect, frame: frame)
            let ok = p.x >= margin.x - 0.5 && p.x <= frame.width - margin.x + 0.5
                && p.y >= frame.top + margin.y - 0.5 && p.y <= frame.height - frame.bottom - margin.y + 0.5
            return ok ? nil : "\(c.latitude),\(c.longitude) at \(Int(p.x)),\(Int(p.y))"
        }
    }

    @Test func aCoordinateLandsWhereMapKitDrawsIt() {
        // The world's middle (0°, 0°) in the middle of world units; 85.05° north at the top edge.
        let middle = MapScreen.worldPoint(MapFixture.at(0, 0))
        #expect(abs(middle.x - 0.5) < 1e-12 && abs(middle.y - 0.5) < 1e-12)
        #expect(abs(MapScreen.worldPoint(MapFixture.at(85.051_128_78, -180)).y) < 1e-6)
        #expect(abs(MapScreen.worldPoint(MapFixture.at(89, 0)).y) < 1e-6, "beyond the map's edge: at its edge")
        for latitude in [-60.0, -12.5, 0, 33.3, 64.1466, 78.2] {
            let y = MapScreen.worldPoint(MapFixture.at(latitude, 10)).y
            #expect(abs(MapScreen.latitude(worldY: y) - latitude) < 1e-9)
        }
        // The rect's corners are the screen's corners.
        let rect = MapScreen.Rect(x: 0.5, y: 0.25, width: 0.1, height: 0.2)
        let corner = MapScreen.point(of: MapFixture.at(MapScreen.latitude(worldY: 0.25), 0), in: rect, frame: Self.phone)
        #expect(abs(corner.x) < 1e-9 && abs(corner.y) < 1e-9)
        // East of the date line on a rect beyond it: the copy of the world nearest the rect.
        let pacific = MapScreen.Rect(x: 0.95, y: 0.4, width: 0.1, height: 0.2)
        let apia = MapScreen.point(of: Places.apia, in: pacific, frame: Self.phone)
        #expect(apia.x > 0 && apia.x < Self.phone.width, "\(apia)")
    }

    /// The trips of the screenshot's kind, the whole world, the far north and the date line: all of them between the
    /// bar and the sheet, half a pin clear, never under "Deine Welt".
    @Test(arguments: [phone, small])
    func everythingShowsBetweenTheBarAndTheSheet(_ frame: MapScreen.Frame) throws {
        let worlds: [[GeoCoordinate]] = [
            [Self.copenhagen, Self.paris, Places.rome, Self.budapest, Self.marrakesh, Places.lisbon],
            [Self.copenhagen, Places.rome, Self.capeTown, Self.bangkok, Self.newYork, Places.tokyo],
            [Places.reykjavik, Places.longyearbyen, Places.rome],
            [Places.suva, Places.apia, Places.auckland],
            [Places.rome],
        ]
        for coordinates in worlds {
            let rect = try #require(MapScreen.rect(showing: coordinates, in: frame, margin: Self.margin, minimumWidthMeters: 600_000))
            let outside = Self.inside(coordinates, rect, frame)
            // All of them show, unless MapKit's limit holds the rect (`MapScreen.rect`): as far out as it zooms, or the edge.
            let held = rect.height > 1 / MapScreen.flatZoomLimit - 1e-9 || rect.y < 1e-9 || rect.y > 1 - rect.height - 1e-9
            #expect(outside.isEmpty || held, "\(outside) of \(coordinates.count) for \(rect)")
            #expect(abs(rect.width / rect.height - frame.width / frame.height) < 1e-9, "the frame's aspect")
            #expect(rect.x >= 0 && rect.x < 1)
            #expect(rect.height <= 1 / MapScreen.flatZoomLimit + 1e-9 && rect.y >= 0 && rect.y <= 1 - rect.height + 1e-9,
                    "as MapKit can show it: \(rect)")
        }
        // Europe and the Pacific fit on both iPhones.
        for coordinates in [worlds[0], worlds[3], worlds[4]] {
            let rect = try #require(MapScreen.rect(showing: coordinates, in: frame, margin: Self.margin, minimumWidthMeters: 600_000))
            #expect(Self.inside(coordinates, rect, frame).isEmpty, "\(coordinates) for \(rect)")
        }
    }

    /// K-MAP1 (#98 full run 47416295807) and A106: the flat map zooms out only so far (`MapScreen.flatZoomLimit`), so the
    /// trips of Iceland and Kyoto do not all fit. The rect stays as MapKit can show it, and no pin is put under the bar or
    /// the sheet: those that would land there are left out until the map is moved.
    @Test(arguments: [phone, small])
    func farApartTripsKeepToWhatMapKitShows(_ frame: MapScreen.Frame) throws {
        let pins = [
            Self.region("Nordeuropa", Places.reykjavik, count: 2), Self.region("Südeuropa", Places.rome, count: 4),
            Self.region("Ostasien", Places.tokyo, count: 1), Self.region("Nordamerika", Self.newYork, count: 1),
            Self.region("Südliches Afrika", Self.capeTown, count: 1),
        ]
        let rect = try #require(MapScreen.rect(showing: pins.map(\.coordinate), in: frame, margin: Self.margin, minimumWidthMeters: 600_000))
        #expect(rect.height <= 1 / MapScreen.flatZoomLimit + 1e-9 && rect.y >= 0 && rect.y <= 1 - rect.height + 1e-9, "\(rect)")
        let groups = MapPins.onScreen(pins, in: rect, frame: frame, size: Self.mark)
        #expect(!groups.isEmpty)
        for group in groups {
            let p = MapScreen.point(of: group.pin.coordinate, in: rect, frame: frame)
            let height = Self.mark(group.pin, group.memberIDs.count, Self.total(of: group, pins)).height
            #expect(p.y - height / 2 >= frame.top && p.y + height / 2 <= frame.height - frame.bottom, "\(group.id) at \(Int(p.y))")
        }
    }

    @Test func aSingleTripIsNoStreet() throws {
        let rect = try #require(MapScreen.rect(showing: [Places.rome], in: Self.phone, margin: Self.margin, minimumWidthMeters: 600_000))
        #expect(MapScreen.widthMeters(of: rect) >= 600_000 * 0.999)
        #expect(Self.inside([Places.rome], rect, Self.phone).isEmpty)
    }

    @Test func noRectWithoutRoomOrCoordinates() {
        #expect(MapScreen.rect(showing: [], in: Self.phone, margin: Self.margin, minimumWidthMeters: 600_000) == nil)
        #expect(MapScreen.rect(showing: [MapFixture.at(.nan, 0)], in: Self.phone, margin: Self.margin, minimumWidthMeters: 1) == nil)
        let covered = MapScreen.Frame(width: 402, height: 874, top: 500, bottom: 400)
        #expect(MapScreen.rect(showing: [Places.rome], in: covered, margin: Self.margin, minimumWidthMeters: 1) == nil)
        let noScreen = MapScreen.Frame(width: 0, height: 874, top: 0, bottom: 0)
        #expect(MapScreen.rect(showing: [Places.rome], in: noScreen, margin: Self.margin, minimumWidthMeters: 1) == nil)
    }

    /// The screenshot's case: names of regions side by side on a map of Europe and Africa. After framing and grouping no
    /// two marks touch, and none reaches under the bar or the sheet.
    @Test(arguments: [phone, small])
    func noMarkCoversAnotherOrTheBar(_ frame: MapScreen.Frame) throws {
        let pins = [
            Self.region("Nordeuropa", Self.copenhagen, count: 3), Self.region("Westeuropa", Self.paris, count: 2),
            Self.region("Südeuropa", Places.rome, count: 4), Self.region("Osteuropa", Self.budapest, count: 1),
            Self.region("Nordafrika", Self.marrakesh, count: 2), Self.region("Westasien", Self.cairo, count: 1),
            Self.region("Südliches Afrika", Self.capeTown, count: 1),
        ]
        let rect = try #require(MapScreen.rect(showing: pins.map(\.coordinate), in: frame, margin: Self.margin, minimumWidthMeters: 600_000))
        let groups = MapPins.onScreen(pins, in: rect, frame: frame, size: Self.mark)
        #expect(!groups.isEmpty)
        // Every pin in one group, but those MapKit cannot show between the bar and the sheet (K-MAP1).
        let grouped = Set(groups.flatMap(\.memberIDs))
        for pin in pins where !grouped.contains(pin.id) {
            let p = MapScreen.point(of: pin.coordinate, in: rect, frame: frame)
            #expect(p.y - 22 < frame.top || p.y + 22 > frame.height - frame.bottom, "\(pin.id) left out at \(Int(p.y))")
        }
        #expect(grouped.count == groups.flatMap(\.memberIDs).count)
        let marks = groups.map { group in
            let p = MapScreen.point(of: group.pin.coordinate, in: rect, frame: frame)
            let size = Self.mark(group.pin, group.memberIDs.count, Self.total(of: group, pins))
            return Mark(id: group.id, x: p.x, y: p.y, width: size.width, height: size.height)
        }
        for (i, a) in marks.enumerated() {
            #expect(a.y - a.height / 2 >= frame.top, "\(a.id) under the bar at \(Int(a.y))")
            #expect(a.y + a.height / 2 <= frame.height - frame.bottom, "\(a.id) under the sheet at \(Int(a.y))")
            for b in marks.dropFirst(i + 1) {
                let apart = abs(a.x - b.x) >= (a.width + b.width) / 2 || abs(a.y - b.y) >= (a.height + b.height) / 2
                #expect(apart, "\(a.id) at \(Int(a.x)),\(Int(a.y)) covers \(b.id) at \(Int(b.x)),\(Int(b.y))")
            }
        }
    }

    /// Two names 60 points apart side by side are one group now (by centres 44 points apart they were two, and covered
    /// each other); names above each other with room between stay two.
    @Test func marksThatWouldTouchAreOneGroup() {
        // A view of regions (about 10,000 km across), the frame's aspect.
        let frame = MapScreen.Frame(width: 400, height: 800, top: 0, bottom: 0)
        let rect = MapScreen.Rect(x: 0.4, y: 0.3, width: 0.3, height: 0.6)
        #expect(MapPins.level(forWidth: MapScreen.widthMeters(of: rect)) == .worldRegion)
        func at(_ x: Double, _ y: Double) -> GeoCoordinate {
            MapFixture.at(MapScreen.latitude(worldY: rect.y + y / frame.height * rect.height), (rect.x + x / frame.width * rect.width) * 360 - 180)
        }
        let side = [Self.region("Westeuropa", at(170, 400), count: 2), Self.region("Südeuropa", at(230, 400), count: 1)]
        #expect(MapPins.onScreen(side, in: rect, frame: frame, size: Self.mark).count == 1)
        #expect(MapPins.visible(side, in: MapViewport(center: at(200, 400), widthMeters: MapScreen.widthMeters(of: rect),
                                                      widthPoints: 400, heightPoints: 800)).count == 2, "the globe's grouping kept two")
        let stacked = [Self.region("Westeuropa", at(200, 300), count: 2), Self.region("Südeuropa", at(200, 400), count: 1)]
        #expect(MapPins.onScreen(stacked, in: rect, frame: frame, size: Self.mark).count == 2)
    }

    /// A group's mark grows with its number ("6 Länder" is wider than "Nord"): when it then touches another group, the two
    /// become one, and the one with the most is shown.
    @Test func aGrowingMarkTakesInTheGroupItNowTouches() {
        let frame = MapScreen.Frame(width: 600, height: 800, top: 0, bottom: 0)
        let rect = MapScreen.Rect(x: 0.4, y: 0.3, width: 0.3, height: 0.4)
        #expect(MapPins.level(forWidth: MapScreen.widthMeters(of: rect)) == .worldRegion)
        func at(_ x: Double, _ y: Double) -> GeoCoordinate {
            MapFixture.at(MapScreen.latitude(worldY: rect.y + y / frame.height * rect.height), (rect.x + x / frame.width * rect.width) * 360 - 180)
        }
        // "Nord" is 93 wide alone, 128 as "6 Länder"; "Ost" (85 wide, more than "Mitte", so grouped before it) 100 points
        // to the right is clear of the first, not of the second, which "Mitte" just below "Nord" makes.
        let pins = [Self.region("Nord", at(200, 400), count: 5), Self.region("Ost", at(300, 400), count: 3),
                    Self.region("Mitte", at(200, 430), count: 1)]
        let groups = MapPins.onScreen(pins, in: rect, frame: frame, gap: 0, size: Self.mark)
        #expect(groups.count == 1, "\(groups.map(\.memberIDs))")
        #expect(groups.first?.pin.id == "region:Nord")
    }

    /// A159 point 9: a group's mark is told its members' counts added up, so a group of world regions says how many
    /// countries all of them have ("3 Länder" for "Westeuropa" with 2 and "Südeuropa" with 1), not "2 Weltgegenden".
    @Test func aGroupsMarkGetsItsMembersCountsAddedUp() {
        let frame = MapScreen.Frame(width: 400, height: 800, top: 0, bottom: 0)
        let rect = MapScreen.Rect(x: 0.4, y: 0.3, width: 0.3, height: 0.6)
        func at(_ x: Double, _ y: Double) -> GeoCoordinate {
            MapFixture.at(MapScreen.latitude(worldY: rect.y + y / frame.height * rect.height), (rect.x + x / frame.width * rect.width) * 360 - 180)
        }
        let side = [Self.region("Westeuropa", at(170, 400), count: 2), Self.region("Südeuropa", at(230, 400), count: 1),
                    Self.region("Nordafrika", at(200, 700), count: 4)]
        var told: [String: Int] = [:]
        let groups = MapPins.onScreen(side, in: rect, frame: frame) { pin, members, total in
            if members > 1 { told[pin.id] = total }
            return Self.mark(pin, members, total)
        }
        #expect(groups.map(\.memberIDs) == [["region:Nordafrika"], ["region:Westeuropa", "region:Südeuropa"]])
        #expect(told == ["region:Westeuropa": 3], "\(told)")
        #expect(groups.map { Self.total(of: $0, side) } == [4, 3])
    }

    @Test func neverMoreThanTheLimit() {
        // No bar and no sheet: every pin can show.
        let frame = MapScreen.Frame(width: 402, height: 874, top: 0, bottom: 0)
        let rect = MapScreen.Rect(x: 0.4, y: 0.2, width: 0.3, height: 0.3 * 874 / 402)
        #expect(MapPins.level(forWidth: MapScreen.widthMeters(of: rect)) == .worldRegion)
        var pins: [MapPin] = []
        for i in 0..<400 {
            let x = Double(i % 20) * 20 + 10, y = Double(i / 20) * 40 + 30
            let c = MapFixture.at(MapScreen.latitude(worldY: rect.y + y / frame.height * rect.height), (rect.x + x / frame.width * rect.width) * 360 - 180)
            pins.append(Self.region("R\(i)", c, count: i % 7))
        }
        let groups = MapPins.onScreen(pins, in: rect, frame: frame, limit: 12, size: Self.mark)
        #expect(!groups.isEmpty && groups.count <= 12, "\(groups.count)")
        #expect(groups.flatMap(\.memberIDs).count == 400, "every pin is on screen and in a group")
        #expect(Set(groups.flatMap(\.memberIDs)).count == groups.flatMap(\.memberIDs).count, "each pin once")
    }

    /// The level follows the rect's width, as on the globe; pins of other levels and off the screen stay away.
    @Test func onlyTheLevelOfTheWidthAndOnlyOnScreen() {
        let frame = Self.phone
        let rect = MapScreen.Rect(x: 0.4, y: 0.2, width: 0.3, height: 0.65)
        #expect(MapPins.level(forWidth: MapScreen.widthMeters(of: rect)) == .worldRegion)
        let pins = [Self.region("Südeuropa", Places.rome, count: 1),
                    MapPin(id: "country:IT", level: .country, coordinate: Places.rome, count: 1),
                    Self.region("Ozeanien", Places.auckland, count: 1)]
        let groups = MapPins.onScreen(pins, in: rect, frame: frame, size: Self.mark)
        #expect(groups.map(\.id) == ["region:Südeuropa"])
    }
}
