#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// Where the findings in the start page's photos wait for the next opening (`VoyageKept`): in the app's folder for what can be made anew, protected like the
/// database. iOS may empty it, no backup holds it, and nothing of it ever leaves the iPhone. „Analyse neu aufbauen“ and the page's switch delete it.
enum VoyageKeptStore {
    /// So many photos at most: the newest trip with its neighbours, and where one looked last.
    static let most = 12
    /// So many days after it was seen for the last time it goes, as a deleted photo does in Photos.
    static let days = 30.0
    private static var folder: URL { URL.cachesDirectory.appending(path: "VoyageCuts", directoryHint: .isDirectory) }

    private static func file(_ id: AssetID, _ place: VoyageCut.Place) -> URL {
        let name = VoyageHash.of("\(id.rawValue)|\(place.width)|\(place.height)|\(place.scale)|\(place.spare)")
        return folder.appending(path: String(name, radix: 36) + ".plist")
    }

    /// nil: nothing is known of it, or only for another page.
    static func read(_ id: AssetID, _ place: VoyageCut.Place) -> VoyageKept? {
        let file = file(id, place)
        guard let data = try? Data(contentsOf: file), let kept = try? PropertyListDecoder().decode(VoyageKept.self, from: data),
              kept.holds(stage: place.stageShape) else { return nil }
        // What is looked at stays longest.
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
        return kept
    }

    static func keep(_ kept: VoyageKept, _ id: AssetID, _ place: VoyageCut.Place) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(kept) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(id, place), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        tidies()
    }

    static func tidies(now: Date = .now) {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func seen(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let last = all.map { (file: $0, seen: seen($0)) }.sorted { $0.seen > $1.seen }
        for (place, old) in last.enumerated() where place >= most || now.timeIntervalSince(old.seen) > days * 86_400 {
            try? FileManager.default.removeItem(at: old.file)
        }
    }

    static func forget() { try? FileManager.default.removeItem(at: folder) }

    #if DEBUG
    static var count: Int { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).count }
    #endif
}
#endif
