#if ALBUMIST_OWNER
import Foundation
import Photos
import AlbumistCore

/// When each photo came into the library, as Photos has it (`PHAsset.addedDate`, iOS 26): only read, for the counts of `OwnerArrivals`.
enum OwnerArrivalDates {
    /// Throws when Photos does not answer in time, or once its task was stopped.
    static func read(_ photos: [AssetID]) async throws -> [AssetID: Date] {
        try await PhotoKitLibrary.read("ownerCheck.addedDates") { beat in
            let options = PHFetchOptions()
            options.includeHiddenAssets = true
            var dates: [AssetID: Date] = [:]
            for start in stride(from: 0, to: photos.count, by: 1_000) {
                guard !beat.isCancelled else { throw CancellationError() }
                autoreleasepool {
                    PHAsset.fetchAssets(withLocalIdentifiers: photos[start..<min(start + 1_000, photos.count)].map(\.rawValue), options: options)
                        .enumerateObjects { photo, _, _ in dates[AssetID(photo.localIdentifier)] = photo.addedDate }
                }
                beat.beat()
            }
            return dates
        }
    }
}
#endif
