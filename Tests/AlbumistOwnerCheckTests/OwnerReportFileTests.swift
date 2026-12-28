import Foundation
import Testing
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// The report on the iPhone (A226): only ever encrypted, one at a time, out of the backup, in an archive every app opens, and gone once
/// it was handed on.
struct OwnerReportFileTests {
    static let sealed = Data(OwnerEnvelope.mark.utf8) + Data((0..<5_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })

    private static func file(_ body: (OwnerReportFile) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-report-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(OwnerReportFile(folder: folder))
    }

    private static func names(_ file: OwnerReportFile) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: file.folder.path)) ?? []).sorted() }

    @Test func nothingIsStoredThatIsNotEncrypted() throws {
        try Self.file { file in
            for open in [Data("{\"schema\":\"albumist-owner-report/1\"}".utf8), Data(), Data(OwnerEnvelope.mark.utf8.dropLast(2))] {
                #expect(throws: OwnerReportFile.NotEncrypted.self) { try file.write(open) }
            }
            #expect(!file.isThere && Self.names(file).isEmpty)
        }
    }

    @Test func oneReportAtATimeAndGoneAfterwards() throws {
        try Self.file { file in
            #expect(!file.isThere)
            try file.write(Self.sealed)
            try file.write(Self.sealed + Data([7]))
            #expect(try file.isThere && file.read() == Self.sealed + Data([7]) && Self.names(file).count == 1)
            _ = try file.archive(made: Fixture.date("2026-12-28 07:12"))
            #expect(Self.names(file).count == 2)
            file.removeCopies()
            #expect(file.isThere && Self.names(file).count == 1)
            try file.remove()
            #expect(!file.isThere && Self.names(file).isEmpty)
            #expect(throws: (any Error).self) { try file.archive(made: Date()) }
            #expect(Self.names(file).isEmpty, "without a report nothing is left behind")
            try file.remove()
        }
    }

    /// Python's own reader takes the archive apart: names, checksum and content are right.
    @Test func theArchiveIsAZipFile() throws {
        try Self.file { file in
            try file.write(Self.sealed)
            let archive = try file.archive(made: Fixture.date("2026-12-28 07:12"))
            #expect(archive.lastPathComponent.wholeMatch(of: /albumist-selbsttest-2026-12-28-\d{4}\.zip/) != nil, "\(archive.lastPathComponent)")
            let content = try Data(contentsOf: archive)
            #expect(content.starts(with: [0x50, 0x4B, 3, 4]) && content.range(of: Self.sealed) != nil)
            #if os(Linux)
            let python = Process(), out = Pipe()
            python.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            python.arguments = ["python3", "-I", "-c", """
            import sys, zipfile
            a = zipfile.ZipFile(sys.argv[1])
            assert a.testzip() is None
            [entry] = a.infolist()
            assert entry.filename.endswith('.albumist') and entry.date_time[0] == 1980
            print(len(a.read(entry)), sum(a.read(entry)))
            """, archive.path]
            python.standardOutput = out
            try python.run()
            let said = String(bytes: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
            python.waitUntilExit()
            #expect(python.terminationStatus == 0)
            #expect(said == "\(Self.sealed.count) \(Self.sealed.reduce(0) { $0 + Int($1) })\n")
            #endif
        }
    }

    /// The check value every description of CRC-32 names.
    @Test func theChecksumIsCRC32() {
        #expect(ZipArchive.checksum(Data("123456789".utf8)) == 0xCBF4_3926 && ZipArchive.checksum(Data()) == 0)
    }

    @Test func theSummaryCountsWhatWasFound() async throws {
        var report = try await OwnerCheckWorld().report()
        let rules = report.checks.count
        report.checks += [.init(code: "S1b", isFault: true, count: 3, why: nil, suggestions: [2], seconds: 1),
                          .init(code: "V1", isFault: false, count: 2, why: nil, suggestions: [], seconds: 1),
                          .init(code: "N1", isFault: true, count: nil, why: "stopped", suggestions: [], seconds: nil)]
        let summary = OwnerCheckSummary(report, seconds: 12.5, bytes: 4_711)
        #expect(summary.faults == ["S1b": 3] && summary.notLooked == 1 && summary.looked == rules + 2 && summary.bytes == 4_711)
        #expect(summary.photos == report.library.assets.count && summary.version == "1.0 (7)" && summary.made == OwnerCheckWorld.made)
        #expect(summary.worthALook == 1 + report.checks.dropLast(3).filter { !$0.isFault && ($0.count ?? 0) > 0 }.count)
        #expect(try JSONDecoder().decode(OwnerCheckSummary.self, from: JSONEncoder().encode(summary)) == summary)
    }

    /// The bar only ever moves on: each step begins where the one before ends.
    @Test func theStepsFollowEachOther() {
        let stages = OwnerCheckWork.Stage.allCases
        #expect(stages.first?.fraction(0) == 0 && abs((stages.last?.fraction(1) ?? 0) - 1) < 1e-9)
        for (stage, next) in zip(stages, stages.dropFirst()) { #expect(abs(stage.fraction(1) - next.fraction(0)) < 1e-9) }
        #expect(OwnerCheckWork.Stage.detection.fraction(7) == OwnerCheckWork.Stage.detection.fraction(1))
    }
}
