import AlbumistCore
import Foundation

/// Photos that Albumist has analysed and that a whole read of the library lacks (BEFUNDE Z632).
///
/// A few are deleted ones. All of them or a large part at once can also mean that Photos named only some for a moment (while iOS updates
/// the library, say): it reports no error then. Deleted here with their results, they were all looked at again, for hours, and the
/// suggestions were gone until then. Now Photos is asked for some of them by name, and when it does not know those either they are only
/// set aside, with everything known about them, until another whole read lacks them a day later. A list that fills again bit by bit
/// takes none of them away before, and one that loses more of them begins the day anew.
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
        let sorted = photos.sorted(), asked = min(sample, sorted.count)
        return Set((0..<asked).map { sorted[$0 * sorted.count / asked] })
    }
}

extension AnalysisPipeline {
    /// After a whole read with full access that returned `seen`: removes what is gone, or sets it aside. False: what it saw is not
    /// certain, so the next run reads the whole library again.
    ///
    /// `hidden`: since the last read the user said that Albumist does not see hidden photos. Those go at once.
    func removeMissing(from seen: Set<AssetID>, includeHidden: Bool, hidden: Bool, report: inout Report) async throws -> Bool {
        let missing = try await store.storedAssets(notIn: seen)
        let since = try await store.value(Date.self, forKey: Key.photosMissingSince)
        // Set aside by a read before this one, and still not there. Without a time they were only outside a selection.
        let aside = since == nil ? [] : missing.intersection(try await store.outOfViewAssetIDs())
        let new = missing.subtracting(aside), others = try await store.assetCount(includingOutOfView: true) - aside.count
        var kept = aside, keptSince = aside.isEmpty ? nil : since
        if !hidden, MissingPhotos.isDoubtful(new.count, of: others) {
            // Photos knows them by name: its list was not whole. The run comes again by itself.
            guard try await !isKnownToPhotos(new, includeHidden: includeHidden) else {
                throw PhotosNotResponding(lane: .read, what: "wholeRead", notSent: false)
            }
            (kept, keptSince) = (missing, now())
        } else if let since = keptSince, abs(now().timeIntervalSince(since)) >= MissingPhotos.keptFor {
            // What Photos still knows by name is never removed.
            if try await isKnownToPhotos(aside, includeHidden: includeHidden) { keptSince = now() } else { (kept, keptSince) = ([], nil) }
        }
        report.removed += try await store.removeAssets(missing.subtracting(kept))
        // The time first: cut off after it, the next read finds the new ones still in view and looks at them anew. The other way round
        // they would be gone at once, with the time of others.
        if let keptSince, keptSince != since { try await store.setValue(keptSince, forKey: Key.photosMissingSince) }
        if !kept.isEmpty { report.setAside += try await store.setAside(notIn: seen) }
        if keptSince == nil, since != nil { try await store.removeValue(forKey: Key.photosMissingSince) }
        return kept.isEmpty
    }

    private func isKnownToPhotos(_ photos: Set<AssetID>, includeHidden: Bool) async throws -> Bool {
        let asked = try await reader.fetchAssets(MissingPhotos.sample(of: photos), includeHidden: includeHidden, knownDetails: [:]) { _, _ in true }
        return !asked.assets.isEmpty
    }

    /// A read of "Ausgewählte Fotos": what is not in it is out of view only for that, however long.
    func setAsideOutsideTheSelection(_ seen: Set<AssetID>, report: inout Report) async throws {
        // Without a time first: cut off after it, none of these counts as missing since then.
        if try await store.value(Date.self, forKey: Key.photosMissingSince) != nil { try await store.removeValue(forKey: Key.photosMissingSince) }
        report.setAside += try await store.setAside(notIn: seen)
    }
}
