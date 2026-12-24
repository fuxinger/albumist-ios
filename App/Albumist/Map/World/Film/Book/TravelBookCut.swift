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
        return drawn(photo, area: area, in: CoverLoader.placement(imageSize: photo.size, focus: focus, filling: area))
    }

    /// Exactly this part of the photo, in shares of its width and height (`TravelStageCrop`). `rows`: nil for a cover's.
    @concurrent
    nonisolated static func made(_ photo: UIImage, columns: Int, rows: Int? = nil, window: CGRect) async -> CGImage? {
        guard window.width > 0, window.height > 0, columns > 0 else { return nil }
        let area = CGSize(width: columns, height: rows ?? TravelBookCover.Photo(columns: columns).rows)
        let whole = CGSize(width: area.width / window.width, height: area.height / window.height)
        return drawn(photo, area: area, in: CGRect(x: -window.minX * whole.width, y: -window.minY * whole.height, width: whole.width, height: whole.height))
    }

    nonisolated private static func drawn(_ photo: UIImage, area: CGSize, in place: CGRect) -> CGImage? {
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard photo.size.width > 0, photo.size.height > 0, let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: Int(area.width) * 4,
                                      space: space, bitmapInfo: info) else { return nil }
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: area.height)
        context.scaleBy(x: 1, y: -1)
        // It knows which way up the photo is.
        UIGraphicsPushContext(context)
        photo.draw(in: place)
        UIGraphicsPopContext()
        return context.makeImage()
    }
}
