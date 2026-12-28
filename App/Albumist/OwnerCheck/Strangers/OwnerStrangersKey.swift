#if ALBUMIST_OWNER
import CryptoKit
import Foundation
import AlbumistCore

/// The key that seals the answers about the strangers' pictures for the time they lie on the iPhone (`OwnerStrangersSeal`): made here, kept in the
/// keychain of this iPhone alone, readable after the first unlock so that a night can go on, and gone with the answers.
enum OwnerStrangersKey {
    struct NoKeychain: Error {}

    private static let items = AlbumMemoryItems(service: "app.albumist.owner.strangers"), account = "answers"

    static func inKeychain() -> OwnerStrangersSeal {
        seal(load: {
            if let known = items.read([account])[account] { return SymmetricKey(data: known) }
            // Not there for sure: a keychain that only does not answer now would make a second key, and what is sealed with the first be lost.
            guard items.list() == [:] else { throw NoKeychain() }
            let new = SymmetricKey(size: .bits256)
            guard items.write(new.withUnsafeBytes { Data($0) }, digest: "", account: account) else { throw NoKeychain() }
            return new
        }, forget: { _ = items.remove(account) })
    }

    static func seal(load: @escaping @Sendable () throws -> SymmetricKey, forget: @escaping @Sendable () -> Void) -> OwnerStrangersSeal {
        let held = LockedBox<SymmetricKey?>(nil)
        let key: @Sendable () throws -> SymmetricKey = {
            if let key = held.value { return key }
            let key = try load()
            held.value = key
            return key
        }
        return .init(seal: { open in
            guard let sealed = try AES.GCM.seal(open, using: key()).combined else { throw NoKeychain() }
            return sealed
        }, open: { sealed in
            guard let box = try? AES.GCM.SealedBox(combined: sealed), let key = try? key() else { return nil }
            return try? AES.GCM.open(box, using: key)
        }, forget: {
            held.value = nil
            forget()
        })
    }
}
#endif
