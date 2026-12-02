import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// The photo a long press lifts, drawn on the small and the largest iPhone (I-04).
///
/// Fuchs' iPhone 2.12.2026: "sollte etwas größer sein". Drawn as SwiftUI draws it for the
/// system's menu: as large as `PhotoMenu.liftSize` says on the small iPhone (375 × 667 pt) and
/// the largest (440 × 956 pt), the photo whole. Test gap: no test looked at the size of the lift
/// (the size rule itself: `PhotoMenuTests` on Linux). The pictures go to the CI log
/// (`PREVIEW_JPEG lift-…`), for the owner to look at once; the long press with its menu on a real
/// screen is `FrameUITests` ("longpress-photo").
@Suite("Long press: the lifted photo (I-04)")
@MainActor
struct PhotoPreviewImageTests {
    /// The side a grid's cell asks its thumbnail for at three in a row, in points.
    static let side: CGFloat = 124

    /// A stand-in photo of `width` × `height` pixels: the atlas' holiday picture, filled.
    static func photo(_ width: CGFloat, _ height: CGFloat) -> UIImage {
        let cover = AtlasRenderingTests.sampleCover()
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            let scale = max(width / cover.size.width, height / cover.size.height)
            let size = CGSize(width: cover.size.width * scale, height: cover.size.height * scale)
            cover.draw(in: CGRect(x: (width - size.width) / 2, y: (height - size.height) / 2, width: size.width, height: size.height))
        }
    }

    /// A photo taken upright and one taken across, from the grid's thumbnails in memory (372 px
    /// on their short side, three in a row on a 3x iPhone), lifted on the small and the largest
    /// iPhone: as large as the rule says, within a point.
    @Test func theLiftedPhotoIsAsLargeAsTheScreenLeavesRoomFor() throws {
        let screens = [(name: "375", size: CGSize(width: 375, height: 667)), (name: "440", size: CGSize(width: 440, height: 956))]
        let photos = [(name: "upright", image: Self.photo(372, 496)), (name: "across", image: Self.photo(496, 372))]
        for screen in screens {
            for photo in photos {
                let id = AssetID("lift-\(photo.name)")
                ThumbnailCache.shared.keepThumbnail(photo.image, for: id, side: Self.side)
                let expected = PhotoMenu.liftSize(imageWidth: Double(photo.image.size.width), imageHeight: Double(photo.image.size.height),
                                                  screenWidth: Double(screen.size.width), screenHeight: Double(screen.size.height),
                                                  cellSide: Double(Self.side))
                let renderer = ImageRenderer(content: PhotoPreview(id: id, side: Self.side, gridWidth: nil, screen: screen.size))
                renderer.scale = 1
                let drawn = try #require(renderer.uiImage, "\(photo.name) on \(screen.name): nothing drawn")
                let name = "\(photo.name) on \(screen.name)"
                #expect(abs(Double(drawn.size.width) - expected.width) <= 1, "\(name): \(drawn.size), expected \(expected)")
                #expect(abs(Double(drawn.size.height) - expected.height) <= 1, "\(name): \(drawn.size), expected \(expected)")
                AtlasRenderingTests.emit("lift-\(photo.name)-\(screen.name)", drawn.jpegData(compressionQuality: 0.6))
            }
        }
    }
}
