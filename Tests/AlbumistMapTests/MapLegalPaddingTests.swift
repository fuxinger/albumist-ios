import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// Z42 (R-08, Apple's licence for maps): the sheet under the map covered Apple's logo and the link "Rechtl. Informationen". The map
/// now keeps the low sheet's height free at its bottom, and MapKit sets logo and link above it; MapKit then frames a
/// camera's rect in the part above (`MapScreen.safeAreaRect`), and says what it shows either for that part or for the
/// whole screen (`MapScreen.screenRect(seen:)`). The pins must still land where they did on the whole screen.
@Suite("Map keeps Apple's logo and legal link free")
struct MapLegalPaddingTests {
    static let phone = MapScreenTests.phone
    static let small = MapScreenTests.small

    @Test("The rect handed to MapKit, shown above the padding, puts every place where the whole screen had it")
    func samePlacesOnScreen() throws {
        let places = [MapScreenTests.copenhagen, MapScreenTests.paris, MapScreenTests.budapest, MapScreenTests.cairo]
        for frame in [Self.phone, Self.small] {
            let padding = frame.bottom
            let rect = try #require(MapScreen.rect(showing: places, in: frame, margin: MapScreenTests.margin, minimumWidthMeters: 0))
            let handed = MapScreen.safeAreaRect(for: rect, frame: frame, padding: padding)
            // MapKit shows `handed` over the part above the padding, with the same points per world unit across.
            let above = MapScreen.Frame(width: frame.width, height: frame.height - padding, top: frame.top, bottom: 0)
            #expect(abs(handed.width / handed.height - above.width / above.height) < 1e-9, "Not the aspect MapKit frames")
            for place in places {
                let whole = MapScreen.point(of: place, in: rect, frame: frame)
                let shown = MapScreen.point(of: place, in: handed, frame: above)
                #expect(abs(whole.x - shown.x) < 1e-6 && abs(whole.y - shown.y) < 1e-6, "\(place) moved: \(whole) to \(shown)")
            }
            #expect(MapScreenTests.inside(places, rect, frame).isEmpty)
        }
    }

    @Test("What MapKit says it shows becomes the whole screen, whether it means the part above the padding or the screen")
    func seenRectBecomesTheScreen() {
        for frame in [Self.phone, Self.small] {
            let padding = frame.bottom
            let whole = MapScreen.Rect(x: 0.4, y: 0.2, width: 0.1, height: 0.1 * frame.height / frame.width)
            let above = MapScreen.safeAreaRect(for: whole, frame: frame, padding: padding)
            let fromAbove = MapScreen.screenRect(seen: above, frame: frame, padding: padding)
            let fromWhole = MapScreen.screenRect(seen: whole, frame: frame, padding: padding)
            for got in [fromAbove, fromWhole] {
                #expect(abs(got.x - whole.x) < 1e-12 && abs(got.y - whole.y) < 1e-12)
                #expect(abs(got.width - whole.width) < 1e-12 && abs(got.height - whole.height) < 1e-12)
            }
        }
    }

    @Test("No padding, no screen or a padding as high as the screen: the rect stays as it is")
    func edgeCases() {
        let rect = MapScreen.Rect(x: 0.1, y: 0.2, width: 0.3, height: 0.6)
        let frame = Self.phone
        let none = MapScreen.Frame(width: 0, height: 0, top: 0, bottom: 0)
        for padding in [0, -10, frame.height, frame.height + 1, .nan, .infinity] {
            #expect(MapScreen.safeAreaRect(for: rect, frame: frame, padding: padding) == rect)
            #expect(MapScreen.screenRect(seen: rect, frame: frame, padding: padding) == rect)
        }
        #expect(MapScreen.safeAreaRect(for: rect, frame: none, padding: 300) == rect)
        #expect(MapScreen.screenRect(seen: rect, frame: none, padding: 300) == rect)
        let empty = MapScreen.Rect(x: 0, y: 0, width: 0, height: 0)
        #expect(MapScreen.screenRect(seen: empty, frame: frame, padding: 300) == empty)
    }
}
