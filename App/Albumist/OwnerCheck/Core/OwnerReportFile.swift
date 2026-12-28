#if ALBUMIST_OWNER
import Foundation

/// The one report on the iPhone, only ever encrypted (`OwnerEnvelope`): it waits in a folder of its own until it was handed on or the
/// next pass replaces it. For the share sheet it goes into a ZIP archive, a kind of file every app takes.
struct OwnerReportFile: Sendable {
    var folder: URL

    private var file: URL { folder.appendingPathComponent("report.sealed") }
    /// Copies for the share sheet; removed when it closes, and at the next launch.
    private var copies: URL { folder.appendingPathComponent("share", isDirectory: true) }

    struct NotEncrypted: Error {}

    var isThere: Bool { FileManager.default.fileExists(atPath: file.path) }

    /// Stores `sealed`, and nothing that is not encrypted.
    func write(_ sealed: Data) throws {
        guard sealed.starts(with: Data(OwnerEnvelope.mark.utf8)) else { throw NotEncrypted() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var here = folder, outOfBackup = URLResourceValues()
        outOfBackup.isExcludedFromBackup = true
        try? here.setResourceValues(outOfBackup)
        try sealed.write(to: file, options: .atomic)
    }

    func read() throws -> Data { try Data(contentsOf: file) }

    func remove() throws {
        removeCopies()
        if isThere { try FileManager.default.removeItem(at: file) }
    }

    /// The report as a ZIP archive named after its time, in a folder that `removeCopies` clears.
    func archive(made: Date, named kind: String = "albumist-selbsttest") throws -> URL {
        removeCopies()
        // First, so that without a report no empty folder stays.
        let sealed = try read(), time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyy-MM-dd-HHmm"
        let name = "\(kind)-\(time.string(from: made))"
        try FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)
        let archive = copies.appendingPathComponent(name + ".zip")
        try ZipArchive.holding(sealed, named: name + ".albumist").write(to: archive, options: .atomic)
        return archive
    }

    func removeCopies() { try? FileManager.default.removeItem(at: copies) }
}

/// A ZIP archive with one file in it, stored as it is: encrypted data does not get smaller. (Foundation makes archives only of folders,
/// and only on Apple's systems, where no Linux test sees them.)
enum ZipArchive {
    static func holding(_ content: Data, named name: String) -> Data {
        let name = Data(name.utf8), size = UInt32(content.count), sum = checksum(content)
        // Version 2.0, names in UTF-8, stored, 1.1.1980 00:00.
        let common = le(UInt16(20)) + le(UInt16(0x0800)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0x0021))
            + le(sum) + le(size) + le(size) + le(UInt16(name.count)) + le(UInt16(0))
        let file = le(UInt32(0x0403_4B50)) + common + name + content
        let entry = le(UInt32(0x0201_4B50)) + le(UInt16(20)) + common + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt32(0)) + le(UInt32(0)) + name
        let end = le(UInt32(0x0605_4B50)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(1)) + le(UInt16(1)) + le(UInt32(entry.count))
            + le(UInt32(file.count)) + le(UInt16(0))
        return file + entry + end
    }

    /// CRC-32 (ISO 3309), as ZIP has it.
    static func checksum(_ data: Data) -> UInt32 {
        let table = (0..<256).map { start in (0..<8).reduce(UInt32(start)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ value >> 1 : value >> 1 } }
        return ~data.reduce(~UInt32(0)) { $0 >> 8 ^ table[Int(($0 ^ UInt32($1)) & 0xFF)] }
    }

    private static func le(_ value: some FixedWidthInteger) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
}
#endif
