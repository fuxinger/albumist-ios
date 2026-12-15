import Foundation
import Security
import UIKit
import AlbumistCore

/// A second copy of a count in the keychain (plugin review N4): the free albums (`LedgerKeychain`) and the free films
/// (`FilmKeychain`, E30-21). The user defaults go away when Albumist is deleted, so installing it again handed out new
/// free albums; keychain items of an app stay on the device after it is deleted. Every read and write runs on one
/// serial queue, in the order they were asked for, never on the main thread (UI run 45589509156: the read at launch held
/// the main thread for 2.3 s, the keychain answers through another process). Unit tests pass their own `read` and
/// `write`.
struct KeychainCopy<Value: Hashable & Sendable>: Sendable {
    let read: @Sendable () -> StoredCopy<Value>
    let write: @Sendable (Value) -> Void
    /// What the app counted put together with what the keychain holds: nothing counted is ever lost.
    let merge: @Sendable (Value, Value) -> Value
    let queue: DispatchQueue
    /// The app's copy asks iOS for time to finish a queued write (`save`).
    let asksForTime: Bool

    init(queue: DispatchQueue, asksForTime: Bool = false, read: @escaping @Sendable () -> StoredCopy<Value>,
         write: @escaping @Sendable (Value) -> Void, merge: @escaping @Sendable (Value, Value) -> Value) {
        self.queue = queue
        self.asksForTime = asksForTime
        self.read = read
        self.write = write
        self.merge = merge
    }

    /// Queues the read now, ahead of every write asked for after this call (a count made while the keychain answers
    /// must not be what the read sees, or the merge would drop the keychain's own count); the returned function waits
    /// for its answer.
    func beginLoad() -> @Sendable () async -> StoredCopy<Value> {
        let answer = KeychainAnswer<Value>()
        let done = DispatchGroup()
        queue.async(group: done) { [read] in answer.set(read()) }
        return {
            await withCheckedContinuation { finished in
                done.notify(queue: .global(qos: .userInitiated)) { finished.resume(returning: answer.get()) }
            }
        }
    }

    /// Queued after every read and write asked for before it; returns at once. The write merges with what the keychain
    /// holds then (second review of 10e2331: a write queued before `Purchases` merged the keychain's count in carried
    /// a count without it, and an app ended between that write and the merge lost the keychain-only count). The copy
    /// only ever grows. An item this version cannot read, damaged or written by a later version, is never written
    /// over (Fable B10, audit KAUF-04): the version that wrote it keeps what it knows. The app asks iOS for time until
    /// the write is done (a plan that finishes in the background is suspended right after).
    @MainActor
    func save(_ value: Value) {
        let done = asksForTime ? KeychainTime.ask() : {}
        queue.async { [read, write, merge] in
            let stored = read()
            if stored.mayBeWritten { write(stored.value.map { merge(value, $0) } ?? value) }
            done()
        }
    }
}

/// The free-album count's item. It stays on this device and in its encrypted backup, never in iCloud Keychain, and
/// holds counts per plan and per album (album ids of Photos, no names, no photos). `Purchases` puts both copies
/// together with `FreeAlbumLedger.merged(with:)`, so neither copy can lose a counted album.
enum LedgerKeychain {
    typealias Copy = KeychainCopy<FreeAlbumLedger>

    static let item = KeychainItem(service: "app.albumist.ios.freeAlbums", account: "ledger")

    static func loadNow() -> StoredCopy<FreeAlbumLedger> {
        switch item.load() {
        case .found(let data): FreeAlbumLedger.read(data)
        case .missing: StoredCopy<FreeAlbumLedger>.none
        case .failed: .inaccessible
        }
    }

    static func saveNow(_ ledger: FreeAlbumLedger) {
        guard let data = try? JSONEncoder().encode(ledger) else { return }
        item.save(data, accessible: kSecAttrAccessibleAfterFirstUnlock)
    }
}

extension KeychainCopy where Value == FreeAlbumLedger {
    /// A copy of the free-album count: the app's keychain item (`device`), or a stand-in of a unit test that answers
    /// with a count or nothing.
    init(queue: DispatchQueue = DispatchQueue(label: "app.albumist.ios.ledgerKeychain", qos: .userInitiated), asksForTime: Bool = false,
         read: @escaping @Sendable () -> FreeAlbumLedger?, write: @escaping @Sendable (FreeAlbumLedger) -> Void) {
        self.init(queue: queue, asksForTime: asksForTime, read: { read().map { StoredCopy.readable($0) } ?? StoredCopy<FreeAlbumLedger>.none },
                  write: write, merge: { $0.merged(with: $1) })
    }

    /// The app's keychain item.
    static var device: Self {
        Self(queue: DispatchQueue(label: "app.albumist.ios.ledgerKeychain", qos: .userInitiated), asksForTime: true,
             read: { LedgerKeychain.loadNow() }, write: { LedgerKeychain.saveNow($0) }, merge: { $0.merged(with: $1) })
    }
}

/// The free films' count (E30-21) in an item of its own, never inside the album count (Fable B10): per trip played, a
/// hash of its id, up to eight hashes of photo ids and the mark of the iPhone it was played on; nothing of what is in
/// a trip. Like the album count it stays on this device and in its encrypted backup, never in iCloud Keychain, and
/// survives deleting Albumist.
enum FilmKeychain {
    typealias Copy = KeychainCopy<FreeFilmLedger>

    static let item = KeychainItem(service: "app.albumist.ios.freeFilms", account: "ledger")

    static func loadNow() -> StoredCopy<FreeFilmLedger> {
        switch item.load() {
        case .found(let data): FreeFilmLedger.read(data)
        case .missing: StoredCopy<FreeFilmLedger>.none
        case .failed: .inaccessible
        }
    }

    static func saveNow(_ ledger: FreeFilmLedger) {
        guard let data = try? ledger.stored() else { return }
        item.save(data, accessible: kSecAttrAccessibleAfterFirstUnlock)
    }
}

extension KeychainCopy where Value == FreeFilmLedger {
    /// The app's keychain item of the free films.
    static var films: Self {
        Self(queue: DispatchQueue(label: "app.albumist.ios.filmKeychain", qos: .userInitiated), asksForTime: true,
             read: { FilmKeychain.loadNow() }, write: { FilmKeychain.saveNow($0) }, merge: { $0.merged(with: $1) })
    }
}

/// This iPhone's mark for the free films (Fable B4, E30-28 (3): a new iPhone gets three free films of its own). A random
/// id, nothing about the iPhone or its owner, in an item that never leaves this device: not in iCloud Keychain, not in a
/// backup restored on another iPhone (`ThisDeviceOnly`). A new mark is made only when surely none is there; after a
/// read error there is none for this launch, and every slot counts (`FreeFilmLedger.used(on:)`), never three new films.
enum DeviceMark {
    static let item = KeychainItem(service: "app.albumist.ios.device", account: "mark")

    static func loadOrMake() -> String? {
        switch item.load() {
        case .found(let data):
            guard let mark = String(bytes: data, encoding: .utf8), !mark.isEmpty else { return nil }
            return mark
        case .failed:
            return nil
        case .missing:
            let mark = UUID().uuidString
            return item.add(Data(mark.utf8), accessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) ? mark : nil
        }
    }
}

/// One generic-password item of the app's keychain.
struct KeychainItem: Sendable {
    let service: String
    let account: String

    enum Loaded {
        case found(Data)
        /// Surely not there (`errSecItemNotFound`).
        case missing
        /// Any other answer: locked before the first unlock, damaged, an error of the keychain.
        case failed
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func load() -> Loaded {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = result as? Data else { return .failed }
        return .found(data)
    }

    /// Replaces the value, or adds the item when there is none. Readable after the first unlock, so a plan that
    /// finishes in the background can count.
    func save(_ data: Data, accessible: CFString) {
        let attributes: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: accessible]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound { _ = add(data, accessible: accessible) }
    }

    /// Adds the item; false when it could not (one is there meanwhile, or the keychain refused).
    func add(_ data: Data, accessible: CFString) -> Bool {
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = accessible
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

/// Background time for one keychain write.
enum KeychainTime {
    /// The returned function ends it (on the main queue).
    @MainActor
    static func ask() -> @Sendable () -> Void {
        let task = UIApplication.shared.beginBackgroundTask(withName: "Gratis-Zählung speichern")
        guard task != .invalid else { return {} }
        return {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { UIApplication.shared.endBackgroundTask(task) }
            }
        }
    }
}

/// The value a queued keychain read found, handed from the queue to the waiting task.
private final class KeychainAnswer<Value: Hashable & Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value = StoredCopy<Value>.none
    func set(_ new: StoredCopy<Value>) { lock.withLock { value = new } }
    func get() -> StoredCopy<Value> { lock.withLock { value } }
}
