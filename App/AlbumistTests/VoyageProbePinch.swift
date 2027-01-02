#if ALBUMIST_OWNER
import Testing
import UIKit
@testable import Albumist

/// The walk through the new start page (`VoyageProbe.Walk`), its part with two fingers.
extension VoyageProbe.Walk {
    /// Two fingers on the photo, as `VoyagePinchRecognizer` hears of them: it is as large as they are apart, comes back after a small pinch and lands on the
    /// earth after a large one.
    func twoFingers(_ page: UIScrollView) async throws {
        let all = ScreenTree.views(in: window, of: UIView.self).flatMap { $0.gestureRecognizers ?? [] }
        let pinch = try #require(all.compactMap { $0 as? VoyagePinchRecognizer }.first, "nobody waits for two fingers"), height = Double(window.bounds.height)
        #expect(VoyagePinchRecognizer.page(around: pinch.view) === page, "the fingers find another page")
        #expect(pinch.gestureRecognizerShouldBegin(pinch), "two fingers on the photo are not heard")
        // While a finger moves the photos sideways, they go on with that.
        let strip = try strip, rests = strip.contentOffset.x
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
    }
}
#endif
