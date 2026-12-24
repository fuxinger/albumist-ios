import UIKit
import XCTest
@testable import Albumist
@testable import AlbumistMap

/// The photo of a stop is on its card from the card's first frame on (Z569): recording 51585861495 showed the one of Siena as an empty
/// dark card for 15 seconds, because it still waited to be worked out.
@MainActor
final class FilmEmptyCardAppTests: XCTestCase {
    private func photo(_ color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 600, height: 800), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
        }
    }

    func testAPhotoStillInTheLineShowsAsItCame() async throws {
        let given = photo(.systemTeal)
        let pictures = FilmPictures(ids: [], pixels: CGSize(width: 300, height: 650), given: [given, nil])
        pictures.keep([0, 1])
        let deadline = ContinuousClock.now + .seconds(20)
        while pictures.asItCame[0] == nil, pictures.large[0] == nil, ContinuousClock.now < deadline { await Task.yield() }
        let shown = pictures.opens(0)
        let onTheCard = try XCTUnwrap(pictures.large[0], "the card opened empty")
        if shown == .asItCame { XCTAssertTrue(onTheCard === given) }
        // Worked out later, it does not take the photo's place; its round photo comes all the same.
        while pictures.round[0] == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(pictures.round[0])
        XCTAssertTrue(pictures.large[0] === onTheCard, "the photo changed on its card")
        XCTAssertEqual(pictures.opens(1), .nothing)
        XCTAssertNil(pictures.large[1])
        XCTAssertEqual(pictures.fanPhotoCount(for: 1), 0)
        print("FILM_EMPTY_CARD shows=\(shown) cards=\(pictures.arrivals.measured.cards)")
        pictures.stopAll()
    }
}
