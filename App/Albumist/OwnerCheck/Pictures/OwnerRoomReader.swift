#if ALBUMIST_OWNER
import CoreGraphics
import Foundation
import Vision
import AlbumistCore
import AlbumistMap

/// Apple's prints of a photo for the comparison of rooms (`OwnerRooms`): of the whole picture, its four corners and its middle. From the small
/// preview Photos keeps on the iPhone, never from iCloud; the prints live as long as the pass.
enum OwnerRoomReader {
    /// Each part is 60 % of the width and the height, as measured on a Mac (A274).
    static let parts = [CGRect(x: 0, y: 0, width: 1, height: 1), CGRect(x: 0, y: 0, width: 0.6, height: 0.6), CGRect(x: 0.4, y: 0, width: 0.6, height: 0.6),
                        CGRect(x: 0, y: 0.4, width: 0.6, height: 0.6), CGRect(x: 0.4, y: 0.4, width: 0.6, height: 0.6),
                        CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)]

    /// Empty where the whole picture has none.
    static func prints(_ photo: AssetID) async throws -> [PhotoPrint] {
        try await OwnerMemoryWatch.shared.measures("rooms") {
            guard let image = try await ImageLoader.image(for: photo, quality: .localPreview, allowNetwork: false) else { return [] }
            let picture = image.cgImage, width = Double(picture.width), height = Double(picture.height)
            var prints: [PhotoPrint] = []
            for part in parts {
                try Task.checkCancellation()
                let box = CGRect(x: part.minX * width, y: part.minY * height, width: part.width * width, height: part.height * height).integral
                guard let cut = part.width == 1 ? picture : picture.cropping(to: box),
                      let made = try? await AlikePhotosFinder.request.perform(on: cut, orientation: image.orientation),
                      let print = PhotoPrint(made.data)
                else {
                    if prints.isEmpty { return [] }
                    continue
                }
                prints.append(print)
            }
            return prints
        }
    }
}
#endif
