#if ALBUMIST_OWNER
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// „Am nächsten Morgen: Sofort ist Rom da.“ (A299): what was found in a page's photo is known the next time, and only in that very photo.
@Suite(.serialized)
@MainActor
struct VoyageKeptStoreTests {
    private static let place = VoyageCut.Place(width: 402, height: 874, scale: 2, spare: 32)
    private static let id = AssetID("voyage-kept-proof/L0/001")

    private func made(_ photo: UIImage, as id: AssetID = VoyageKeptStoreTests.id, for place: VoyageCut.Place = VoyageKeptStoreTests.place,
                      isKept: Bool = true) async throws -> (cut: VoyageCut, seconds: Double) {
        let began = ContinuousClock.now
        let cut = await VoyageCut.made(VoyageCut.Order(id: id, image: photo, focus: .center, place: place, isKept: isKept), front: nil)
        return (try #require(cut), (ContinuousClock.now - began) / .seconds(1))
    }

    @Test func theNextMorningItIsKnown() async throws {
        VoyageKeptStore.forget()
        defer { VoyageKeptStore.forget() }
        let photo = try #require(FilmProofTests.photo(named: "start-rom"))
        // What only hurries past in the first opening is not kept.
        let passing = try await made(photo, isKept: false)
        #expect(!passing.cut.isKnown && VoyageKeptStore.count == 0)
        let evening = try await made(photo), morning = try await made(photo)
        print("VOYAGE_FACT found in \(String(format: "%.2f", evening.seconds)) s, known in \(String(format: "%.2f", morning.seconds)) s")
        #expect(!evening.cut.isKnown && morning.cut.isKnown && VoyageKeptStore.count == 1)
        #expect(morning.cut.window == evening.cut.window && morning.cut.found.faces == evening.cut.found.faces && morning.cut.glance == evening.cut.glance)
        #expect(morning.cut.found.front?.columns == evening.cut.found.front?.columns && morning.cut.print != nil)
        // Edited since, or cut for another page: it is looked at anew, and that is known then.
        let edited = UIGraphicsImageRenderer(size: photo.size).image { context in
            photo.draw(at: .zero)
            UIColor.orange.setFill()
            context.fill(CGRect(x: photo.size.width * 0.4, y: photo.size.height * 0.4, width: photo.size.width * 0.2, height: photo.size.height * 0.2))
        }
        #expect(try await !made(edited).cut.isKnown)
        #expect(try await made(edited).cut.isKnown)
        var small = Self.place
        (small.width, small.height) = (375, 667)
        #expect(try await !made(photo, for: small).cut.isKnown)
        #expect(VoyageKeptStore.count == 2)
    }

    /// Never more than a handful, the last seen ones; „Analyse neu aufbauen“ and the page's switch leave nothing.
    @Test func itKeepsOnlyTheLastOnes() {
        VoyageKeptStore.forget()
        defer { VoyageKeptStore.forget() }
        let seen = VoyageSeen(found: VoyageFound(), window: SIMD4(0, 0, 1, 1)), kept = VoyageKept(seen, stage: nil, look: [])
        let first = AssetID("voyage-kept-0")
        for number in 0...VoyageKeptStore.most {
            VoyageKeptStore.keep(kept, AssetID("voyage-kept-\(number)"), Self.place)
            // It is looked at again and again.
            #expect(VoyageKeptStore.read(first, Self.place) == kept)
        }
        #expect(VoyageKeptStore.count == VoyageKeptStore.most && VoyageKeptStore.read(AssetID("voyage-kept-1"), Self.place) == nil)
        VoyageKeptStore.tidies(now: .now + (VoyageKeptStore.days - 1) * 86_400)
        #expect(VoyageKeptStore.count == VoyageKeptStore.most)
        VoyageKeptStore.tidies(now: .now + (VoyageKeptStore.days + 1) * 86_400)
        #expect(VoyageKeptStore.count == 0)
        VoyageKeptStore.keep(kept, first, Self.place)
        VoyageKeptStore.forget()
        #expect(VoyageKeptStore.count == 0 && VoyageKeptStore.read(first, Self.place) == nil)
    }
}
#endif
