import Foundation
import Security

/// The keychain items of Albumist's memory of its own albums (A173, E30-108), as plain calls: one generic-password item per
/// entry, with the fingerprint of its bytes beside them, so what changed is found without reading every entry. They stay on
/// this iPhone (`ThisDeviceOnly`): not in iCloud Keychain, and in a backup only for this same iPhone. Readable after the first
/// unlock, like the database. Nothing of the app's own modules is used here: the keychain proof (mac-proof.yml, mode keychain)
/// runs this very file in a signed app that is deleted and installed again.
struct AlbumMemoryItems: Sendable {
    let service: String

    private func query(_ account: String? = nil) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let account { query[kSecAttrAccount as String] = account }
        return query
    }

    /// The fingerprint of every item by its account; nil when the keychain does not say.
    func list() -> [String: String]? {
        var request = query()
        request[kSecReturnAttributes as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [:] }
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { return nil }
        var digests: [String: String] = [:]
        for item in items {
            guard let account = item[kSecAttrAccount as String] as? String else { continue }
            digests[account] = (item[kSecAttrGeneric as String] as? Data).flatMap { String(bytes: $0, encoding: .utf8) } ?? ""
        }
        return digests
    }

    /// The bytes of these items; one that is gone or cannot be read is missing.
    func read(_ accounts: [String]) -> [String: Data] {
        var found: [String: Data] = [:]
        for account in accounts {
            var request = query(account)
            request[kSecReturnData as String] = true
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            if SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data { found[account] = data }
        }
        return found
    }

    /// Replaces the item, or adds it. False when the keychain refused.
    func write(_ data: Data, digest: String, account: String) -> Bool {
        let values: [String: Any] = [kSecValueData as String: data, kSecAttrGeneric as String: Data(digest.utf8),
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(query(account) as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query(account).merging(values) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    func remove(_ account: String) -> Bool {
        let status = SecItemDelete(query(account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
