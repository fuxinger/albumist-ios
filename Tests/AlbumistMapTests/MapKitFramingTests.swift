import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// Apple's flat map as the Mac showed it (A106, 9.12.2026; proof run 48395560355 and #102's full run 48236641464, read
/// off the map's lines of latitude and the home's pin): MapKit fits a camera's rect into the map's safe area, the part
/// above the legal padding, with the rect's middle in that part's middle; it zooms out no farther than 1.866 points per
/// world unit for each point of the map's height (iPhone SE 1,244 of 667, iPhone 18 Pro 1,631 of 874), and asked for
/// more it zooms in round the rect's middle; it shows nothing past the world's north or south edge. The gap: the tests
/// took MapKit to show the world once high, and none compared the rect with what MapKit then showed. On the Mac the
/// map of all trips slid down, at the largest text its pins went under the sheet ("pins clear map largest": none).
@Suite("Map shows what the rect asks")
struct MapKitFramingTests {
    typealias Places = MapFixture.Places

    /// The demo library's trips, as the UI tests' map shows them all ("Deine Welt"), and its home.
    static let trips = [
        MapFixture.at(48.8566, 2.3522), MapFixture.at(41.3874, 2.1686), MapScreenTests.newYork, MapFixture.at(48.2082, 16.3738),
        MapFixture.at(62.1008, 7.2059), MapFixture.at(43.5081, 16.4402), Places.lisbon, Places.florence, MapScreenTests.copenhagen,
        Places.reykjavik, Places.vik, Places.rome, MapFixture.at(35.0116, 135.7681),
    ]
    static let home = Places.munich

    /// The iPhone 18 Pro as the app frames the map on the Mac: below the bar, above the sheet as it stood, with the
    /// padding for Apple's logo (the low sheet's estimate and 8 points; the logo moved by it on the screenshots).
    struct Case: Sendable {
        var name: String
        var frame: MapScreen.Frame
        var padding: Double
    }

    static let cases = [
        Case(name: "low", frame: MapScreen.Frame(width: 402, height: 874, top: 113, bottom: 354), padding: 370.9),
        Case(name: "largest", frame: MapScreen.Frame(width: 402, height: 874, top: 123, bottom: 451), padding: 483.2),
        Case(name: "edge", frame: MapScreen.Frame(width: 402, height: 874, top: 113, bottom: 100), padding: 370.9),
        Case(name: "small", frame: MapScreen.Frame(width: 375, height: 667, top: 76, bottom: 667 * 0.55), padding: 667 * 0.55 + 8),
    ]

    /// What MapKit shows over the whole screen for the rect it was handed: the behaviour measured on the Mac (above).
    static func shown(_ handed: MapScreen.Rect, frame: MapScreen.Frame, padding: Double) -> MapScreen.Rect {
        let above = frame.height - padding
        let scale = max(min(frame.width / handed.width, above / handed.height), 1.866 * frame.height)
        let width = frame.width / scale, height = frame.height / scale
        let y = handed.y + handed.height / 2 - above / 2 / scale
        return MapScreen.Rect(x: handed.x + handed.width / 2 - width / 2, y: min(max(y, 0), max(1 - height, 0)),
                              width: width, height: height)
    }

    /// The model above against the Mac: the home's pin where the screenshots had it, in points from the top (#102 without
    /// padding 189, A106's first build 348 and 400 at the largest text), when the rect asked for the world once high.
    @Test("The model of MapKit puts the home where the Mac's screenshots had it")
    func modelMatchesTheMac() {
        let frame = MapScreen.Frame(width: 402, height: 874, top: 113, bottom: 354)
        let x = MapScreen.worldPoint(Self.home).x - frame.width / frame.height / 2
        let onceHigh = MapScreen.Rect(x: x, y: 0, width: frame.width / frame.height, height: 1)
        for (padding, measured) in [(0.0, 189.0), (370.9, 348.0), (483.2, 400.0)] {
            let handed = MapScreen.safeAreaRect(for: onceHigh, frame: frame, padding: padding)
            let y = MapScreen.point(of: Self.home, in: Self.shown(handed, frame: frame, padding: padding), frame: frame).y
            #expect(abs(y - measured) < 4, "padding \(padding): home at \(Int(y)), the Mac had \(Int(measured))")
        }
    }

    /// What MapKit shows is the rect the app worked out, on every stand of the sheet and both iPhones: then each pin lands
    /// where `MapPins.onScreen` placed it, and those across the screen stand between the bar and the sheet.
    @Test("MapKit shows the rect for all trips as the app worked it out", arguments: cases)
    func allTripsWhereTheRectPutsThem(_ item: Case) throws {
        let frame = item.frame
        let rect = try #require(MapScreen.rect(showing: Self.trips, in: frame, margin: MapScreenTests.margin, minimumWidthMeters: 720_000))
        let handed = MapScreen.safeAreaRect(for: rect, frame: frame, padding: item.padding)
        let seen = Self.shown(handed, frame: frame, padding: item.padding)
        let scale = frame.width / rect.width
        #expect(abs(seen.width / rect.width - 1) < 1e-9, "\(item.name): MapKit zoomed in, \(seen) for \(rect)")
        #expect(abs(seen.x - rect.x) * scale < 0.5 && abs(seen.y - rect.y) * scale < 0.5, "\(item.name): \(seen) for \(rect)")
        var across = 0
        for trip in Self.trips + [Self.home] {
            let p = MapScreen.point(of: trip, in: seen, frame: frame)
            guard p.x >= 0, p.x <= frame.width else { continue }
            across += 1
            #expect(p.y >= frame.top && p.y <= frame.height - frame.bottom, "\(item.name): \(trip) at \(Int(p.y)) not in the band")
        }
        #expect(across >= 3, "\(item.name): only \(across) places across the screen")
    }

    /// One trip, a country and the far north: closer than MapKit's limit, so MapKit shows the rect as it is.
    @Test("Closer rects show as they are, also at the world's north edge", arguments: cases)
    func closerRectsShowAsTheyAre(_ item: Case) throws {
        let frame = item.frame
        for coordinates in [[Places.rome], [Places.reykjavik, Places.vik, Places.gullfoss], [Places.longyearbyen, Places.reykjavik]] {
            let rect = try #require(MapScreen.rect(showing: coordinates, in: frame, margin: MapScreenTests.margin, minimumWidthMeters: 600_000))
            let seen = Self.shown(MapScreen.safeAreaRect(for: rect, frame: frame, padding: item.padding), frame: frame, padding: item.padding)
            let scale = frame.width / rect.width
            #expect(abs(seen.width / rect.width - 1) < 1e-9 && abs(seen.y - rect.y) * scale < 0.5, "\(item.name) \(coordinates): \(seen)")
        }
    }
}
