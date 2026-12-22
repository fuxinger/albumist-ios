import Foundation
import AlbumistCore

/// "App deleted and installed again" for a UI test (A173, `AlbumistFlowUITests` test1c). XCTest cannot delete the app it tests,
/// and the unsigned build of the UI runs has no keychain at all (-34018). So the memory of the albums is a file here, and a
/// launch with `-AlbumistUITestReinstalled` first takes away what iOS takes away with the app: database, copy of the decisions
/// and defaults. Photos keeps its albums. That the real keychain outlives the app is shown by mac-proof.yml, mode keychain.
extension UITestSupport {
    /// Where the memory of the albums lives: the keychain; in a UI run nowhere, or in a file with `-AlbumistUITestAlbumMemory`.
    static var albumMemory: (any AlbumMemoryStoring)? {
        guard isRunning else { return AlbumMemoryKeychain.device }
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-AlbumistUITestAlbumMemory") ? FileAlbumMemory() : nil
        #else
        return nil
        #endif
    }

    /// `-AlbumistUITestReinstalled`: this launch is the first after a new installation.
    static let isReinstalled = isRunning && ProcessInfo.processInfo.arguments.contains("-AlbumistUITestReinstalled")

    /// First thing at launch, before anything reads the defaults or opens the database. The demo library stays "made": its
    /// photos are still in Photos, like a user's own.
    static func takeAwayWhatADeletedAppLoses() {
        #if DEBUG
        guard isReinstalled, let bundle = Bundle.main.bundleIdentifier else { return }
        for folder in [AppInfo.supportFolderName, "\(AppInfo.supportFolderName) Backup"] {
            try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(path: folder))
        }
        let seeded = UserDefaults.standard.bool(forKey: "demo.seeded")
        UserDefaults.standard.removePersistentDomain(forName: bundle)
        UserDefaults.standard.set(seeded, forKey: "demo.seeded")
        NSLog("UITEST_REINSTALLED database, copy and defaults are gone")
        #endif
    }
}

#if DEBUG
/// The memory of the albums as a file beside the app's folder, for UI runs only.
actor FileAlbumMemory: AlbumMemoryStoring {
    private struct Item: Codable { var data: Data, digest: String }

    private let url = URL.applicationSupportDirectory.appending(path: "uitest-album-memory.json")
    private var items: [String: Item] {
        get { (try? JSONDecoder().decode([String: Item].self, from: Data(contentsOf: url))) ?? [:] }
        set { try? JSONEncoder().encode(newValue).write(to: url, options: .atomic) }
    }

    func list() async -> [String: String]? { items.mapValues(\.digest) }
    func read(_ accounts: [String]) async -> [String: Data] { items.filter { accounts.contains($0.key) }.mapValues(\.data) }
    func write(_ data: Data, digest: String, account: String) async -> Bool {
        items[account] = Item(data: data, digest: digest)
        return true
    }
    func remove(_ account: String) async -> Bool {
        items[account] = nil
        return true
    }
}
#endif
