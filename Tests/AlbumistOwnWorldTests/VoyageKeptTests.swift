import Foundation
import Testing
@testable import AlbumistVoyage

/// What was found in a photo is kept on the iPhone until the next opening (A299): only for the very same photo, and nothing broken is ever used.
struct VoyageKeptTests {
    private static let wide = VoyageGlance.columns
    /// A sky over a dark shore, with a light in it.
    private static let look = (0..<VoyageGlance.rows * wide * 4).map { index in
        let row = index / 4 / wide, column = index / 4 % wide
        return UInt8(row < 60 ? 180 - row + index % 4 * 9 : 50 + (row * 7 + column * 3) % 31 + ((12..<16).contains(column) ? 90 : 0))
    }
    private static let seen = VoyageSeen(found: VoyageFound(picture: SIMD4(0.1, 0, 0.8, 1), faces: [VoyageScenes.face], people: [SIMD4(0.2, 0.3, 0.1, 0.5)],
                                                            front: VoyageScenes.front(.portrait)),
                                         window: SIMD4(0.2, 0, 0.55, 1), onStage: SIMD4(0.1, 0.2, 0.8, 0.5))

    private func read(_ kept: VoyageKept) throws -> VoyageKept {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(kept)
        #expect(data.count < 120_000, "\(data.count) bytes for one photo")
        return try PropertyListDecoder().decode(VoyageKept.self, from: data)
    }

    @Test func itIsTheSameTheNextMorning() throws {
        let kept = VoyageKept(Self.seen, stage: 0.8, look: Self.look), read = try read(kept)
        #expect(read == kept && read.seen.found.front == VoyageScenes.front(.portrait) && read.isOf(Self.look))
        let none = VoyageKept(VoyageSeen(found: VoyageFound(), window: SIMD4(0, 0, 1, 1)), stage: nil, look: Self.look)
        #expect(try self.read(none) == none)
        // Its soft edge stays soft; nearly all and nearly nothing are all and nothing.
        let soft = VoyageFront.Full(columns: 4, rows: 2, part: [0, 3, 90, 200, 252, 255, 255, 128], isGround: true)
        let back = try PropertyListDecoder().decode(VoyageFront.Full.self, from: PropertyListEncoder().encode(soft))
        #expect(back.part == [0, 0, 90, 200, 255, 255, 255, 128] && back.isGround && back.columns == 4)
        // A stretch longer than two bytes can say.
        let large = VoyageFront.Full(columns: 1_000, rows: 200, part: Array(repeating: 255, count: 200_000))
        #expect(try PropertyListDecoder().decode(VoyageFront.Full.self, from: PropertyListEncoder().encode(large)) == large)
    }

    /// Edited, or another photo: then it is looked at anew.
    @Test func anEditedPhotoIsAnotherOne() {
        let kept = VoyageKept(Self.seen, stage: nil, look: Self.look)
        // The same photo, prepared anew by Photos: a point may be off by one.
        #expect(kept.isOf(Self.look.enumerated().map { $0.offset % 9 == 0 && $0.element < 255 ? $0.element + 1 : $0.element }))
        var retouched = Self.look
        // Someone small was taken out of it: a few points are quite different.
        for row in 82..<90 { for column in 30..<33 { retouched[(row * Self.wide + column) * 4] += 60 } }
        #expect(!kept.isOf(retouched))
        #expect(!kept.isOf(Self.look.map { UInt8(min(Int($0) + 6, 255)) }), "made a little brighter")
        #expect(!kept.isOf([]) && !kept.isOf(Array(Self.look.dropLast(4))))
    }

    /// The first opening needs a second part of the photo; what was found for the page alone does not have it.
    @Test func itHoldsOnlyForWhatItWasFoundFor() {
        let page = VoyageKept(Self.seen, stage: nil, look: Self.look), both = VoyageKept(Self.seen, stage: 0.8, look: Self.look)
        #expect(page.holds(stage: nil) && !page.holds(stage: 0.8))
        #expect(both.holds(stage: nil) && both.holds(stage: 0.8) && !both.holds(stage: 0.9))
    }

    @Test func aBrokenFileIsNone() throws {
        let data = try PropertyListEncoder().encode(VoyageKept(Self.seen, stage: nil, look: Self.look))
        #expect(throws: (any Error).self) { try PropertyListDecoder().decode(VoyageKept.self, from: data.prefix(data.count / 2)) }
        struct Wrong: Encodable {
            var columns = 40, rows = 40, isGround = false
            var runs = Data([255, 10, 0])
        }
        for wrong in [Wrong(), Wrong(columns: 0), Wrong(columns: 3, rows: 2, runs: Data([255, 10, 0])), Wrong(runs: Data([255, 10]))] {
            let data = try PropertyListEncoder().encode(wrong)
            #expect(throws: (any Error).self) { try PropertyListDecoder().decode(VoyageFront.Full.self, from: data) }
        }
    }
}
