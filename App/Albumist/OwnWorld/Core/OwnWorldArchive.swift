#if ALBUMIST_OWNER
import Foundation

/// The one file Fuchs loads the landscape from: a zip whose files lie in it as they are (they are pictures, there is nothing left to
/// squeeze). Read as a whole before anything of it is used, each file by its own checksum.
struct OwnWorldArchive: Sendable {
    enum Problem: Error, Hashable, Sendable {
        /// No zip at all.
        case noArchive
        /// Its end is missing, or a file reaches past it: half a download.
        case cutOff
        /// Packed some other way than our package.
        case otherwisePacked
        /// This file is not what it was when it was packed.
        case damaged(String)
        /// A name that would leave its folder.
        case unsafeName
        case tooLarge
    }

    struct Entry: Hashable, Sendable {
        var name: String
        fileprivate var start: Int
        var size: Int
        fileprivate var checksum: UInt32
    }

    /// Ours has 27 MB in 108 files, with photos at most 45.
    static let mostBytes = 250_000_000
    static let mostFiles = 2_000

    let entries: [Entry]
    private let data: Data

    init(_ data: Data) throws(Problem) {
        guard data.count <= Self.mostBytes else { throw .tooLarge }
        self.data = data
        entries = try Self.entries(ByteReader(data))
    }

    /// The file's bytes, checked.
    func contents(of entry: Entry) throws(Problem) -> Data {
        let from = data.startIndex + entry.start, bytes = data[from..<(from + entry.size)]
        guard Self.checksum(bytes) == entry.checksum else { throw .damaged(entry.name) }
        return bytes
    }

    // MARK: How a zip is laid out

    private struct ByteReader {
        let data: Data
        init(_ data: Data) { self.data = data }
        var count: Int { data.count }
        func byte(_ at: Int) -> Int { Int(data[data.startIndex + at]) }
        func short(_ at: Int) -> Int { byte(at) | byte(at + 1) << 8 }
        func long(_ at: Int) -> Int { short(at) | short(at + 2) << 16 }
        func text(_ at: Int, _ length: Int) -> String? {
            String(bytes: data[(data.startIndex + at)..<(data.startIndex + at + length)], encoding: .utf8)
        }
    }

    private static func entries(_ bytes: ByteReader) throws(Problem) -> [Entry] {
        guard bytes.count >= 4, bytes.long(0) == 0x0403_4b50 else { throw .noArchive }
        let end = try tableEnd(bytes), count = bytes.short(end + 10), first = bytes.long(end + 16)
        guard count < 0xffff, first < 0xffff_ffff, count <= mostFiles else { throw .tooLarge }
        var entries: [Entry] = [], at = first
        for _ in 0..<count {
            if let entry = try entry(bytes, at: &at, end: end) { entries.append(entry) }
        }
        guard !entries.isEmpty, Set(entries.map(\.name)).count == entries.count else { throw .otherwisePacked }
        return entries
    }

    /// Where the table of contents ends: at the file's end, before a comment at most.
    private static func tableEnd(_ bytes: ByteReader) throws(Problem) -> Int {
        var end = bytes.count - 22
        let last = max(end - 65_535, 0)
        while end >= last, bytes.long(end) != 0x0605_4b50 { end -= 1 }
        guard end >= last else { throw .cutOff }
        return end
    }

    /// The file named at `at` of the table, which goes on to the next; nil: a folder.
    private static func entry(_ bytes: ByteReader, at: inout Int, end: Int) throws(Problem) -> Entry? {
        guard at + 46 <= end, bytes.long(at) == 0x0201_4b50 else { throw .cutOff }
        let flags = bytes.short(at + 8), method = bytes.short(at + 10), sum = UInt32(bytes.long(at + 16))
        let packed = bytes.long(at + 20), size = bytes.long(at + 24), name = bytes.short(at + 28), local = bytes.long(at + 42)
        let next = at + 46 + name + bytes.short(at + 30) + bytes.short(at + 32)
        guard next <= end, let title = bytes.text(at + 46, name) else { throw .cutOff }
        at = next
        if title.hasSuffix("/") { return nil }
        guard method == 0, flags & 1 == 0, packed == size else { throw .otherwisePacked }
        guard isSafe(title) else { throw .unsafeName }
        guard local + 30 <= bytes.count, bytes.long(local) == 0x0403_4b50 else { throw .cutOff }
        let start = local + 30 + bytes.short(local + 26) + bytes.short(local + 28)
        guard start + size <= bytes.count else { throw .cutOff }
        return Entry(name: title, start: start, size: size, checksum: sum)
    }

    /// Only plain names below the folder.
    static func isSafe(_ name: String) -> Bool {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        return !parts.isEmpty && !name.contains("\\") && !name.contains("\0") && parts.allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") }
    }

    // MARK: The checksum every zip has for each of its files (CRC-32)

    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xedb8_8320 ^ (value >> 1) : value >> 1 }
    }

    static func checksum(_ bytes: Data) -> UInt32 {
        table.withUnsafeBufferPointer { table in
            bytes.withUnsafeBytes { raw in
                var value: UInt32 = 0xffff_ffff
                for byte in raw { value = table[Int((value ^ UInt32(byte)) & 0xff)] ^ (value >> 8) }
                return value ^ 0xffff_ffff
            }
        }
    }
}
#endif
