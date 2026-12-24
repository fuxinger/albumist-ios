import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// What the diagnostic report says about a photo that answers a tilt (`PhotoTiltMeasurement`, A220).
@Suite("A photo that answers a tilt: the diagnostic report")
struct PhotoTiltMeasurementTests {
    @Test("Times, counts and why a photo stays flat, and nothing else")
    func line() throws {
        var seen = PhotoTiltMeasurement()
        #expect(seen.line("start page") == "photo tilt, start page: depth for 0 (at most 0.0 s), flat 0, own light no; on 0 s, moved 0.0 s with 0 pictures a "
            + "second, 0 of 0 late, longest 0 ms; stopped flat 0, swaying 0")
        seen.found(.ready(seconds: 0.84))
        seen.found(.ready(seconds: 1.31))
        for why in ["faces", "does not carry", "faces"] { seen.found(.flat(why: why)) }
        seen.found(.none)
        seen.shines = true
        for picture in 0..<300 { seen.step(1 / 30.0, isDrawn: false, pause: picture == 7 ? .flat : picture == 90 ? .swaying : nil) }
        // The first picture after a rest is not late, however long the rest was.
        for picture in 0..<121 { seen.step(picture == 60 ? 0.05 : 1 / 60.0, isDrawn: true, pause: nil) }
        seen.step(.nan, isDrawn: true, pause: .flat)
        #expect(seen.line("time journey") == "photo tilt, time journey: depth for 2 (at most 1.3 s), flat 1 does not carry, 2 faces, own light yes; on 12 s, "
            + "moved 2.0 s with 59 pictures a second, 1 of 120 late, longest 50 ms; stopped flat 1, swaying 1")
        #expect(try JSONDecoder().decode(PhotoTiltMeasurement.self, from: JSONEncoder().encode(seen)) == seen)
    }
}
