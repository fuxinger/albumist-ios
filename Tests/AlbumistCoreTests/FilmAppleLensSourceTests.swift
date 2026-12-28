import Foundation
import Testing
import AlbumistTestSupport

/// The app lays the pictures of the ground on Apple's map by Apple's lens and for the film's own camera (`FilmAppleLensTests`
/// has the numbers), read in the app's source: until 22.12.2026 by the plan's lens, and moved by what the map aims beside its
/// ground, 14 to 45 points off.
@Suite("Trip film: the app lays its pictures by the lens of the map under them")
struct FilmAppleLensSourceTests {
    static func code(_ name: String) throws -> String {
        AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/" + name)).filter { !$0.isWhitespace }
    }

    @Test func thePicturesLieByTheMapsLens() throws {
        let frame = try Self.code("FilmPlayer+Frame.swift"), points = try Self.code("FilmMap+Points.swift")
        #expect(frame.contains("ground.show(at:playback.time,camera:frame.camera,lens:map.lens,drawn:map.isDrawn)"))
        // Another field only on a ground of its own, never on Apple's map (`OwnWorldSourceTests.appleKeepsItsLens`).
        #expect(points.contains("lens.below=Double(view.safeAreaInsets.top-view.safeAreaInsets.bottom)/2returnfield.map(lens.seeing)??lens.apple"))
        // Planned with the same middle, so they cover the screen there too.
        let view = try Self.code("TripFlightView.swift")
        #expect(view.contains("below=Self.mapMiddle") && view.contains("FilmLens(width:size.width,height:size.height,below:below)"))
        // And nothing else on the map is placed by the plan's lens.
        let light = try Self.code("FilmMap+Light.swift")
        #expect(light.contains("lens.project(spot.coordinate,height:spot.height,camera:camera).map{CGPoint(x:$0.x,y:$0.y)}"))
        #expect(!light.contains("flight.lens.project(spot") && !light.contains("flight.lens.project(first"))
    }
}
