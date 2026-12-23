import CoreGraphics
import SwiftUI
import UIKit
import AlbumistMap

/// The start page's large photo as the screen shows it, point for point: its part of the photo in the screen's own colours (Display P3). The very
/// same picture stands on the stage and on the album's cover (`TravelBookRequest.cover`), so nothing changes where one becomes the other (A204).
enum TravelBookCut {
    /// `columns`: the screen's width in pixels. `focus`: the photo's part that stays in the middle as far as it reaches (`CoverLoader`).
    @concurrent
    nonisolated static func made(_ photo: UIImage, columns: Int, focus: UnitPoint = .center) async -> CGImage? {
        let cut = TravelBookCover.Photo(columns: columns), area = CGSize(width: cut.columns, height: cut.rows)
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard photo.size.width > 0, photo.size.height > 0, let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: cut.columns, height: cut.rows, bitsPerComponent: 8, bytesPerRow: cut.columns * 4, space: space,
                                      bitmapInfo: info) else { return nil }
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: area.height)
        context.scaleBy(x: 1, y: -1)
        // It knows which way up the photo is.
        UIGraphicsPushContext(context)
        photo.draw(in: CoverLoader.placement(imageSize: photo.size, focus: focus, filling: area))
        UIGraphicsPopContext()
        return context.makeImage()
    }
}
