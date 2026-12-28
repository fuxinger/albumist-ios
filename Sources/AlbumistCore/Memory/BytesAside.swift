import Foundation

/// Bytes that wait a long time to be read once, as the trip film's pictures of the ground: they lie on the iPhone's storage and not in its
/// memory, where the film of a trip with nine places held 185 MB of them (24.12.2026; iOS ends an app on an iPhone with 4 GB at 2,098 MB).
public enum BytesAside {
    /// The same bytes, read from a file that has no name any more: nothing is left of it once they are let go of, also if the app is ended
    /// meanwhile. nil where that fails, with a full storage for example.
    public static func put(_ bytes: Data, in folder: URL = FileManager.default.temporaryDirectory) -> Data? {
        guard !bytes.isEmpty else { return nil }
        let file = folder.appending(path: "aside-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            // Read again also while the iPhone is locked: bytes that cannot be read there would end the app.
            try bytes.write(to: file, options: .completeFileProtectionUntilFirstUserAuthentication)
            let aside = try Data(contentsOf: file, options: .alwaysMapped)
            return aside.count == bytes.count ? aside : nil
        } catch {
            return nil
        }
    }
}
