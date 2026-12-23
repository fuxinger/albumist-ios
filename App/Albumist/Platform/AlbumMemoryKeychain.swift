import Foundation
import AlbumistCore
import AlbumistEngine

/// Albumist's memory of its own albums in this iPhone's keychain (A173, E30-108), the one place that outlives the app when it
/// is deleted. Every call runs on a queue of its own, never on the main thread: the keychain answers through another process
/// (UI run 45589509156: the read at launch held the main thread for 2.3 s).
struct AlbumMemoryKeychain: AlbumMemoryStoring {
    static let items = AlbumMemoryItems(service: "app.albumist.ios.albumMemory")

    private let queue = DispatchQueue(label: "app.albumist.ios.albumMemory", qos: .userInitiated)

    /// What the app uses: with a limit for each answer, so a keychain that hangs never holds up a change (`PatientAlbumMemory`).
    static var device: any AlbumMemoryStoring { PatientAlbumMemory(AlbumMemoryKeychain()) }

    func list() async -> [String: String]? { await onQueue { Self.items.list() } }
    func read(_ accounts: [String]) async -> [String: Data] { await onQueue { Self.items.read(accounts) } }
    func write(_ data: Data, digest: String, account: String) async -> Bool {
        await onQueue { Self.items.write(data, digest: digest, account: account) }
    }
    func remove(_ account: String) async -> Bool { await onQueue { Self.items.remove(account) } }

    private func onQueue<Answer: Sendable>(_ work: @escaping @Sendable () -> Answer) async -> Answer {
        await withCheckedContinuation { answered in queue.async { answered.resume(returning: work()) } }
    }
}
