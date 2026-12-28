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
    /// What lies at each of `many`, from its first to its last byte: the file it is read from, or nil for memory of the process itself.
    private static func files(of many: [Data]) throws -> [String?] {
        // To its end by a file handle: `String(contentsOfFile:)` stops after the first page of it (100 of them: 37 seen).
        let handle = try FileHandle(forReadingFrom: URL(filePath: "/proc/self/maps"))
        defer { try? handle.close() }
        let text = try #require(String(bytes: handle.readToEnd() ?? Data(), encoding: .utf8))
        let maps = text.split(separator: "\n").compactMap { line in
            // "7f12a000-7f32a000 r--p 00000000 fd:00 1234  /tmp/aside-… (deleted)"; without a name for the process's own memory.
            let parts = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            let ends = (parts.first ?? "").split(separator: "-").compactMap { UInt($0, radix: 16) }
            return ends.count == 2 && parts.count == 6 ? (from: ends[0], until: ends[1], name: String(parts[5])) : nil
        }
        return many.map { data in
            data.withUnsafeBytes { bytes in
                let first = UInt(bitPattern: bytes.baseAddress)
                return maps.first { $0.from <= first && first + UInt(bytes.count) <= $0.until }?.name
            }
        }
    }

    /// Read where they lie, not how much more the process holds afterwards: every other test runs in the same process beside this one, and on a
    /// busy machine they alone took 148 MB meanwhile (CI, 25.12.2026, Z585).
    @Test("They take no memory of the app's own: 200 MB of them, as the pictures of a long trip")
    func takesNoMemory() throws {
        let aside = (0..<100).compactMap { index in BytesAside.put(Data(repeating: UInt8(index), count: 2 * 1_048_576)) }
        #expect(aside.count == 100 && aside[99][7] == 99)
        let files = try Self.files(of: aside)
        #expect(files.allSatisfy { $0?.contains("/aside-") == true }, "\(files.filter { $0 == nil }.count) in the app's own memory")
        // The same bytes held as usual lie in no file. Linux names its own ground for them too, now and then: "[heap]" (28.12.2026).
        #expect(try Self.files(of: [Data(repeating: 7, count: 2 * 1_048_576)]).allSatisfy { $0?.hasPrefix("/") != true })
    }
    #endif

    @Test("Without room for a file it says so, and leaves nothing behind")
    func noFolder() {
        let bytes = Data([1, 2, 3])
        #expect(BytesAside.put(bytes, in: URL(filePath: "/nowhere/at/all")) == nil)
    }
}
