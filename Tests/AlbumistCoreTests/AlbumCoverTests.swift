import Foundation
import Testing
@testable import AlbumistCore

/// Small findings of the design review (15.11.2026) whose logic lives in the core.
@Suite("Album covers")
struct AlbumCoverTests {
    /// N4: the album cover was the photo with the smallest id, a random photo.
    @Test func albumCoverIsTheNewestPhoto() {
        let day: TimeInterval = 86_400
        let dates: [AssetID: Date] = [
            "a-old": Date(timeIntervalSince1970: 1 * day),
            "z-new": Date(timeIntervalSince1970: 9 * day),
            "m-mid": Date(timeIntervalSince1970: 5 * day),
        ]
        #expect(PreviewPicker.newest(["a-old", "z-new", "m-mid", "undated"], dates: dates) == "z-new")
        // Same moment: the id decides, so the cover does not flip between launches.
        let tie: [AssetID: Date] = ["b": Date(timeIntervalSince1970: day), "a": Date(timeIntervalSince1970: day)]
        #expect(PreviewPicker.newest(["b", "a"], dates: tie) == PreviewPicker.newest(["a", "b"], dates: tie))
        // No dates at all still gives a cover; an empty album none.
        #expect(PreviewPicker.newest(["x", "y"], dates: [:]) != nil)
        #expect(PreviewPicker.newest([AssetID](), dates: dates) == nil)
    }
}
