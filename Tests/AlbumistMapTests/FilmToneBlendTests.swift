import Foundation
import Testing
@testable import AlbumistMap

@Suite("Film tone: HSB hue blending")
struct FilmToneBlendTests {
    @Test("Blends along the shorter arc of the colour circle, wrapping cleanly across 0/1")
    func blendsAcrossRedWrap() {
        #expect(abs(FilmTone.blendHue(from: 0.1, to: 0.3, share: 0.5) - 0.2) < 1e-9)
        let across = FilmTone.blendHue(from: 0.95, to: 0.05, share: 0.5)
        #expect(min(across, 1 - across) < 1e-9)
        let reverse = FilmTone.blendHue(from: 0.05, to: 0.95, share: 0.5)
        #expect(min(reverse, 1 - reverse) < 1e-9)
        #expect(abs(FilmTone.blendHue(from: 0.1, to: 0.6, share: 0) - 0.1) < 1e-9)
        #expect(abs(FilmTone.blendHue(from: 0.1, to: 0.6, share: 1) - 0.6) < 1e-9)
    }
}
