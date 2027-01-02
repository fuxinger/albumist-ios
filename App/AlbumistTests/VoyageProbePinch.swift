#if ALBUMIST_OWNER
import Testing
import UIKit
@testable import Albumist

/// The walk through the new start page (`VoyageProbe.Walk`), its part with two fingers.
extension VoyageProbe.Walk {
    /// Two fingers on the photo, as `VoyagePinchRecognizer` hears of them: it is as large as they are apart, comes back after a small pinch and lands on the
    /// earth after a large one.
    func twoFingers(_ page: UIScrollView) async throws {
        let strip = try strip, height = Double(window.bounds.height)
        // The fingers themselves are the part of `VoyageUITests`; here they are put where the page's own recogniser has them.
        let pinch = try #require((page.gestureRecognizers ?? []).compactMap { $0 as? VoyagePinchRecognizer }.first, "the page does not hear two fingers")
        #expect(pinch.place?.pan.view === page, "the thread does not hear a finger")
        #expect(abs(Double(pinch.place?.bounds.height ?? 0) - height) < 1, "the fingers are heard in \(String(describing: pinch.place?.bounds))")
        #expect(abs(pinch.step - step) < 0.01, "from photo to photo it is \(step), not \(pinch.step)")
        #expect(pinch.gestureRecognizerShouldBegin(pinch), "two fingers on the photo are not heard")
        // While a finger moves the photos sideways, they go on with that.
        let rests = strip.contentOffset.x
        strip.contentOffset.x = rests - step * 0.3
        #expect(!pinch.gestureRecognizerShouldBegin(pinch), "two fingers stop a swipe")
        strip.contentOffset.x = rests
        for (scale, lands) in [(0.9, 0.0), (0.45, height)] {
            pinch.begins()
            for part in 1...12 {
                pinch.follows(1 + (scale - 1) * Double(part) / 12)
                try await wait(1.0 / 60)
            }
            let shown = VoyageSink.scale(Double(page.contentOffset.y) / height)
            #expect(abs(shown - scale) < 0.01, "the photo is \(shown) as large, the fingers are \(scale) apart")
            if lands > 0 {
                try await wait(0.3)
                try await picture("pinched")
            }
            pinch.letsGo(at: scale, speed: 0)
            let isThere = await VoyageProbe.until(5) { abs(Double(page.contentOffset.y) - lands) < 0.5 }
            print("VOYAGE_FACT \(look) two fingers, \(scale): the page lies at \(page.contentOffset.y)")
            #expect(isThere, "let go at \(scale) it lies at \(page.contentOffset.y)")
        }
        page.contentOffset.y = 0
        try await wait(0.6)
        // While it still goes on by itself somebody sends the page elsewhere, as the button with the globe does: it stays there.
        pinch.begins()
        pinch.follows(0.45)
        pinch.letsGo(at: 0.45, speed: 0)
        try await wait(0.05)
        page.contentOffset.y = 0
        try await wait(0.6)
        #expect(abs(page.contentOffset.y) < 0.5, "what the fingers began goes on after somebody else moved the page: \(page.contentOffset.y)")
    }
}
#endif
