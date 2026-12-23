import AVFoundation
import Foundation
import Photos
import AlbumistCore

/// A photo's own motion for the trip film's album (A185): a video, or what a Live Photo recorded around its moment, only from what is on the
/// iPhone (the network stays off, as in `VideoLoader` and `PhotoShare`). Photos hands out a Live Photo's film only as a copy of the file: it
/// lies in the app's temporary folder while the album shows it and goes right after (`done`), at the latest with the next launch.
enum PhotoMotion {
    /// `AVAsset` comes from Photos and is read by one reader at a time.
    struct Found: @unchecked Sendable {
        let film: AVAsset
        let isLivePhoto: Bool
        fileprivate(set) var folder: URL?

        init(film: AVAsset, isLivePhoto: Bool) { (self.film, self.isLivePhoto) = (film, isLivePhoto) }
    }

    private static let root = FileManager.default.temporaryDirectory.appending(path: "PhotoMotion", directoryHint: .isDirectory)

    /// nil: it has none, or it is only in iCloud.
    @MainActor
    static func load(_ id: AssetID) async -> Found? {
        guard case .found(let asset) = await ThumbnailCache.shared.assetLookup(for: id) else { return nil }
        if asset.value.mediaType == .video { return await video(asset) }
        return asset.value.mediaSubtypes.contains(.photoLive) ? await livePhoto(asset) : nil
    }

    private static func video(_ asset: ThumbnailRequest.Asset) async -> Found? {
        let answer = PhotoKitAnswer.image(fallback: Found?.none)
        answer.limit(.seconds(6))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard answer.begin(continuation) else { return }
                let options = PHVideoRequestOptions()
                options.isNetworkAccessAllowed = false
                options.version = .current
                options.deliveryMode = .automatic
                answer.started(PHImageManager.default().requestAVAsset(forVideo: asset.value, options: options) { film, _, _ in
                    answer.finish(film.map { Found(film: $0, isLivePhoto: false) })
                })
            }
        } onCancel: {
            answer.cancel()
        }
    }

    private static func livePhoto(_ asset: ThumbnailRequest.Asset) async -> Found? {
        guard let files = await PhotoShare.listedResources(of: asset),
              let motion = files.first(where: { $0.type == .fullSizePairedVideo }) ?? files.first(where: { $0.type == .pairedVideo }) else { return nil }
        let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory), file = folder.appending(path: "motion.mov")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
        } catch {
            return nil
        }
        guard await PhotoShare.copy(motion, to: file), !Task.isCancelled else {
            remove(folder)
            return nil
        }
        var found = Found(film: AVURLAsset(url: file), isLivePhoto: true)
        found.folder = folder
        return found
    }

    /// The album needs it no more.
    static func done(_ found: Found) {
        if let folder = found.folder { remove(folder) }
    }

    private static func remove(_ folder: URL) {
        guard folder.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Copies of a run that ended while the album played.
    static func removeLeftovers() { try? FileManager.default.removeItem(at: root) }
}
