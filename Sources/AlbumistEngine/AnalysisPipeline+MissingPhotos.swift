import AlbumistCore
import Foundation

/// Photos that Albumist has analysed and that a whole read of the library lacks (BEFUNDE Z632).
///
/// A few are deleted ones. All of them or a large part at once can also mean that Photos named only some for a moment (while iOS updates
/// the library, say): it reports no error then. Deleted here with their results, they were all looked at again, for hours, and the
/// suggestions were gone until then. Now Photos is asked for some of them by name, and when it does not know those either they are only
/// set aside, with everything known about them, until another whole read lacks them a day later.
enum MissingPhotos {
    /// How long they are kept: iOS may take a night for an update of the library.
    static let keptFor: TimeInterval = 86_400
    /// So many of them are asked for by name.
    static let sample = 200

    /// So many that Albumist does not simply believe it: all, or a quarter and at least twenty.
    static func isDoubtful(_ missing: Int, of stored: Int) -> Bool {
        missing > 0 && (missing == stored || missing >= 20 && missing * 4 >= stored)
    }

    /// Evenly over all of them, the same each time.
    static func sample(of photos: Set<AssetID>) -> Set<AssetID> {
        let sorted = photos.sorted(), step = max(1, sorted.count / sample)
        return Set(stride(from: 0, to: sorted.count, by: step).prefix(sample).map { sorted[$0] })
    }
}

extension AnalysisPipeline {
    /// After a whole read with full access that returned `seen`: removes what is gone, or sets it aside. False: what it saw is not
    /// certain, so the next run reads the whole library again.
    ///
    /// `hidden`: since the last read the user said that Albumist does not see hidden photos. Those go at once.
    func removeMissing(from seen: Set<AssetID>, includeHidden: Bool, hidden: Bool, report: inout Report) async throws -> Bool {
        let stored = try await store.assetCount(includingOutOfView: true)
        let missing = try await store.storedAssets(notIn: seen)
        let since = try await store.value(Date.self, forKey: Key.photosMissingSince)
        if !hidden, MissingPhotos.isDoubtful(missing.count, of: stored) {
            let asked = try await reader.fetchAssets(MissingPhotos.sample(of: missing), includeHidden: includeHidden, knownDetails: [:]) { _, _ in true }
            // Photos knows them by name: its list was not whole. The run comes again by itself.
            guard asked.assets.isEmpty else { throw PhotosNotResponding(lane: .read, what: "wholeRead", notSent: false) }
            guard let since, abs(now().timeIntervalSince(since)) >= MissingPhotos.keptFor else {
                report.setAside += try await store.setAside(notIn: seen)
                if since == nil { try await store.setValue(now(), forKey: Key.photosMissingSince) }
                return false
            }
        }
        report.removed += try await store.removeAssets(missing)
        if since != nil { try await store.removeValue(forKey: Key.photosMissingSince) }
        return true
    }
}
