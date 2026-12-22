import Foundation

// The keychain proof (mac-proof.yml, mode keychain; A173, E30-108): the app's memory of its own albums lives in the keychain,
// because that is all of an app iOS keeps when the app is deleted. Apple never wrote that down (DTS, developer forum thread
// 36442), so this small app shows it on the iOS we build for: `fill`, delete the app, install it again, `read`. It runs the
// app's own keychain calls (App/Albumist/Platform/AlbumMemoryItems.swift, compiled in here) and measures what they cost. No
// photos, no names: the items hold made-up bytes.

let items = AlbumMemoryItems(service: "app.albumist.keychainproof.memory")
/// What the app deletion surely takes away: a file and a default beside the items. Still there means the app was not deleted.
let file = URL.applicationSupportDirectory.appending(path: "mark.txt")

func say(_ line: String) {
    FileHandle.standardOutput.write(Data("KEYCHAIN_PROOF \(line)\n".utf8))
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

func write(_ account: String, _ data: Data) -> Bool { items.write(data, digest: "\(data.count)", account: account) }

/// Fills the memory as the app does: every entry new, then some written over and one removed.
func fill(count: Int, bytes: Int) {
    let contents = (0..<count).map { ("album-\($0)", content("album-\($0)", bytes)) }
    let (added, ms) = measured { contents.count { write($0.0, $0.1) } }
    let (again, againMS) = measured { contents.prefix(50).count { write($0.0, content("old", 10)) && write($0.0, $0.1) } }
    let removed = write("gone", content("gone", 10)) && items.remove("gone") && items.remove("never there")
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? Data("here".utf8).write(to: file)
    UserDefaults.standard.set(true, forKey: "mark")
    say("fill items=\(count) bytes=\(bytes) ok=\(added) ms=\(ms) over=\(again) over_ms=\(againMS) removed=\(removed ? 1 : 0)")
}

func read() {
    let (list, listMS) = measured { items.list() }
    let digests = list ?? [:]
    let (found, readMS) = measured { items.read(digests.keys.sorted()) }
    // Whole: the bytes that belong to the name, and the fingerprint beside them.
    let whole = found.count { account, data in digests[account] == "\(data.count)" && data == content(account, data.count) }
    let kept = "file=\(FileManager.default.fileExists(atPath: file.path) ? 1 : 0) default=\(UserDefaults.standard.bool(forKey: "mark") ? 1 : 0)"
    say("read answered=\(list == nil ? 0 : 1) listed=\(digests.count) whole=\(whole) list_ms=\(listMS) read_ms=\(readMS) \(kept)")
}

func big(bytes: Int) {
    let data = content("big", bytes)
    let (added, addMS) = measured { write("big", data) }
    let (found, readMS) = measured { items.read(["big"])["big"] }
    say("big bytes=\(bytes) ok=\(added ? 1 : 0) add_ms=\(addMS) whole=\(found == data ? 1 : 0) read_ms=\(readMS) removed=\(items.remove("big") ? 1 : 0)")
}

@main
enum KeychainProof {
    /// One command per launch, then the app ends: it never shows a screen.
    static func main() {
        let arguments = CommandLine.arguments
        let numbers = arguments.compactMap { Int($0) }
        if arguments.contains("fill"), numbers.count == 2 {
            fill(count: numbers[0], bytes: numbers[1])
        } else if arguments.contains("read") {
            read()
        } else if arguments.contains("big"), numbers.count == 1 {
            big(bytes: numbers[0])
        } else if arguments.contains("clear") {
            say("clear removed=\((items.list() ?? [:]).keys.count { items.remove($0) })")
        } else {
            say("unknown \(arguments.dropFirst())")
        }
        exit(0)
    }
}
