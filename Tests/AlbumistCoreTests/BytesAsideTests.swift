import Foundation
import Testing
@testable import AlbumistCore

/// Bytes that wait on the storage instead of in the memory (`BytesAside`).
struct BytesAsideTests {
    private static func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "bytes-aside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test("They read the same, and their file has no name any more while they are used")
    func readsTheSame() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let many = (0..<5).map { kind in Data((0..<2_000_003).map { UInt8(truncatingIfNeeded: ($0 &* 31) ^ kind) }) }
        let aside = many.compactMap { BytesAside.put($0, in: folder) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path()).isEmpty)
        #expect(aside == many)
        #expect(aside[3].subdata(in: 1_999_990..<2_000_003) == many[3].subdata(in: 1_999_990..<2_000_003))
        #expect(BytesAside.put(Data(), in: folder) == nil)
    }

    #if os(Linux)
    /// What the process itself holds, without what it reads from files (`RssAnon`), megabytes.
    private static func held() throws -> Int {
        let status = try String(contentsOfFile: "/proc/self/status", encoding: .utf8)
        let line = try #require(status.split(separator: "\n").first { $0.hasPrefix("RssAnon") })
        return (Int(line.filter(\.isNumber)) ?? 0) / 1_024
    }

    @Test("They take no memory of the app's own: 200 MB of them, as the pictures of a long trip")
    func takesNoMemory() throws {
        let before = try Self.held()
        let aside = (0..<100).compactMap { index in BytesAside.put(Data(repeating: UInt8(index), count: 2 * 1_048_576)) }
        let after = try Self.held()
        #expect(aside.count == 100 && aside[99][7] == 99)
        // Other tests run beside this one.
        #expect(after - before < 100, "\(after - before) MB more")
    }
    #endif

    @Test("Without room for a file it says so, and leaves nothing behind")
    func noFolder() {
        let bytes = Data([1, 2, 3])
        #expect(BytesAside.put(bytes, in: URL(filePath: "/nowhere/at/all")) == nil)
    }
}
