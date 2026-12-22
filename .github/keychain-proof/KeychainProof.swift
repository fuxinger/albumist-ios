import Foundation
import Security

// The keychain proof (mac-proof.yml, mode keychain; A173, E30-108): the app's memory of its own albums lives in the keychain,
// because that is all of an app iOS keeps when the app is deleted. Apple never wrote that down (DTS, developer forum thread
// 36442), so this small app shows it on the iOS we build for: `fill`, delete the app, install it again, `read`. It also measures
// what many small items and one large item cost. No photos, no names: the items hold made-up bytes.

let service = "app.albumist.keychainproof.memory"
/// What the app deletion surely takes away: a file and a default beside the items. Still there means the app was not deleted.
let file = URL.applicationSupportDirectory.appending(path: "mark.txt")

func say(_ line: String) {
    FileHandle.standardOutput.write(Data("KEYCHAIN_PROOF \(line)\n".utf8))
}

func query(_ account: String? = nil) -> [String: Any] {
    var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    if let account { query[kSecAttrAccount as String] = account }
    return query
}

/// The bytes an item must hold, made from its name.
func content(_ account: String, _ bytes: Int) -> Data {
    var state = account.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    var data = Data(capacity: bytes)
    while data.count < bytes {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        data.append(UInt8(truncatingIfNeeded: state >> 33))
    }
    return data
}

func measured<T>(_ work: () -> T) -> (T, Int) {
    let start = ContinuousClock.now
    let result = work()
    return (result, Int((ContinuousClock.now - start) / .milliseconds(1)))
}

func add(_ account: String, _ data: Data) -> OSStatus {
    var item = query(account)
    item[kSecValueData as String] = data
    item[kSecAttrGeneric as String] = Data("\(data.count)".utf8)
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(item as CFDictionary, nil)
}

func fetch(_ query: [String: Any], _ wanted: [CFString], all: Bool) -> (OSStatus, [[String: Any]]) {
    var request = query
    for key in wanted { request[key as String] = true }
    request[kSecMatchLimit as String] = all ? kSecMatchLimitAll : kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &result)
    return (status, (result as? [[String: Any]]) ?? (result as? [String: Any]).map { [$0] } ?? [])
}

func isWhole(_ item: [String: Any]) -> Bool {
    guard let account = item[kSecAttrAccount as String] as? String, let data = item[kSecValueData as String] as? Data,
          let count = (item[kSecAttrGeneric as String] as? Data).flatMap({ Int(String(decoding: $0, as: UTF8.self)) })
    else { return false }
    return data == content(account, count)
}

func fill(items: Int, bytes: Int) {
    let contents = (0..<items).map { ("album-\($0)", content("album-\($0)", bytes)) }
    let (statuses, ms) = measured { contents.map { add($0.0, $0.1) } }
    let refused = Set(statuses.filter { $0 != errSecSuccess }).sorted()
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? Data("here".utf8).write(to: file)
    UserDefaults.standard.set(true, forKey: "mark")
    say("fill items=\(items) bytes=\(bytes) ok=\(statuses.count { $0 == errSecSuccess }) refused=\(refused) ms=\(ms)")
}

func read() {
    let (list, listMS) = measured { fetch(query(), [kSecReturnAttributes], all: true) }
    let (whole, wholeMS) = measured { fetch(query(), [kSecReturnAttributes, kSecReturnData], all: true) }
    let names = list.1.compactMap { $0[kSecAttrAccount as String] as? String }
    let (single, singleMS) = measured { names.flatMap { fetch(query($0), [kSecReturnAttributes, kSecReturnData], all: false).1 } }
    let kept = "file=\(FileManager.default.fileExists(atPath: file.path) ? 1 : 0) default=\(UserDefaults.standard.bool(forKey: "mark") ? 1 : 0)"
    say("read listed=\(list.1.count) list_status=\(list.0) list_ms=\(listMS) whole=\(whole.1.count { isWhole($0) }) whole_status=\(whole.0) "
        + "whole_ms=\(wholeMS) single=\(single.count { isWhole($0) }) single_ms=\(singleMS) \(kept)")
}

func big(bytes: Int) {
    let data = content("big", bytes)
    let (added, addMS) = measured { add("big", data) }
    let (found, readMS) = measured { fetch(query("big"), [kSecReturnAttributes, kSecReturnData], all: false) }
    let (gone, goneMS) = measured { SecItemDelete(query("big") as CFDictionary) }
    say("big bytes=\(bytes) add_status=\(added) add_ms=\(addMS) whole=\(found.1.first?[kSecValueData as String] as? Data == data) "
        + "read_ms=\(readMS) delete_status=\(gone) delete_ms=\(goneMS)")
}

@main
enum KeychainProof {
    /// One command per launch, then the app ends: it never shows a screen.
    static func main() {
        let arguments = CommandLine.arguments
        let numbers = arguments.compactMap { Int($0) }
        if arguments.contains("fill"), numbers.count == 2 {
            fill(items: numbers[0], bytes: numbers[1])
        } else if arguments.contains("read") {
            read()
        } else if arguments.contains("big"), numbers.count == 1 {
            big(bytes: numbers[0])
        } else if arguments.contains("clear") {
            say("clear status=\(SecItemDelete(query() as CFDictionary))")
        } else {
            say("unknown \(arguments.dropFirst())")
        }
        exit(0)
    }
}
