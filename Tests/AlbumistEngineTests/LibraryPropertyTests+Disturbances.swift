import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// A148 G9 (Fable's generator gaps, `sortly-review/a148-fable/regel-luecken-r1.md`: „Immer ein Lauf ohne Störung“; rule
/// F9): the analysis under what an iPhone does to it, on the random libraries. Each ends with the suggestions of one run
/// without the disturbance:
/// - the app ends at a random point and starts again on its database file (a new connection, a new pipeline, nothing
///   kept in memory), again and again (Prüfliste: Neustart);
/// - access to only some of the photos, then to all, then to some and all again (limited access; Prüfliste: fehlende
///   Rechte);
/// - the disk full at a random point of the analysis, then space again (Prüfliste: Fehler): the run stops on SQLite's
///   "full" error and the database stays intact.
/// A pause anywhere and the order of the photos are in `LibraryPropertyTests`. A red property shrinks its library
/// like those (`expect`).
extension LibraryPropertyTests {
    /// A database file in a folder of its own, removed with the folder when the check is done.
    final class DatabaseFolder {
        let folder: URL
        var url: URL { folder.appendingPathComponent("albumist.sqlite") }

        init() throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-g9-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        deinit {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    // MARK: the app ends anywhere and starts again

    /// Ended at random points again and again and each time started anew on the database file, the analysis ends, and
    /// one more start after the hour gives the suggestions of one run. The hour as in `pauseMatters`: until then a run
    /// does not ask Apple for the towns a stop cut off.
    static func restartMatters(_ library: Library, seed: Int) async throws -> String? {
        guard let first = try await once(library) else { return "the analysis did not finish" }
        let (straight, checks) = first
        var random = random(seed, 0xA148_0009)
        let file = try DatabaseFolder()
        var analysis = try Analysis(library.assets, albums: library.albums,
                                    pauseAfterChecks: Int.random(in: 0..<max(1, checks), using: &random), storeURL: file.url)
        var starts = 1
        while !(try await analysis.pipeline.run().isComplete) {
            guard starts < maximumRuns else {
                return "not complete after \(starts) starts (one run without an end makes \(checks) checks)"
            }
            starts += 1
            // An app that ended writes nothing more; the early suggestions it was still making did here, into the file the next
            // start had open ("database is locked", Z328, seeds 2270161 and 2400238).
            await analysis.pipeline.waitForEarlyLeftBehind()
            analysis = try analysis.restarted(at: file.url,
                                              pauseAfterChecks: Int.random(in: max(1, checks / 8)...max(1, checks / 2), using: &random))
        }
        analysis.later(by: AnalysisPipeline.foregroundOnlineCooldown + 60)
        await analysis.pipeline.waitForEarlyLeftBehind()
        analysis = try analysis.restarted(at: file.url, pauseAfterChecks: nil)
        guard try await analysis.pipeline.run().isComplete, let resumed = try await analysis.outcome() else {
            return "the start after the hour did not finish (after \(starts) starts)"
        }
        let differences = straight.differences(from: resumed)
        return differences.isEmpty ? nil : "after \(starts) starts and one after the hour: " + differences.joined(separator: "; ")
    }

    @Test(arguments: seeds)
    func aRestartAnywhereGivesTheSameResult(seed: Int) async throws {
        try await Self.expect(seed: seed, "A restart anywhere gives the same result (G9)") { try await Self.restartMatters($0, seed: seed) }
    }

    // MARK: some photos, then all

    /// Access to some of the photos (the ones the user picked; the albums with only those), then to all, then to the
    /// same few and all again: with some photos every suggestion holds only those, and with all of them the suggestions
    /// are those of one run with all. The photos are picked at random, not by date: the user picks them in any order,
    /// unlike the library growing day by day (`twoStagesGiveWhatOneGives`).
    static func accessMatters(_ library: Library, seed: Int) async throws -> String? {
        guard let whole = try await once(library)?.outcome else { return "the analysis did not finish" }
        var random = random(seed, 0xA148_000A)
        let share = Double.random(in: 0.2...0.8, using: &random)
        var picked = library.assets.filter { _ in Double.random(in: 0..<1, using: &random) < share }
        if picked.isEmpty { picked = Array(library.assets.prefix(1)) }
        let pickedIDs = Set(picked.map(\.id))
        let pickedAlbums = library.albums.map { album in
            var album = album
            album.assetIDs.formIntersection(pickedIDs)
            return album
        }
        let analysis = try Analysis(picked, albums: pickedAlbums)
        let steps = [("some", picked, pickedAlbums), ("all", library.assets, library.albums),
                     ("the same some again", picked, pickedAlbums), ("all again", library.assets, library.albums)]
        for (step, assets, albums) in steps {
            // As the iPhone says it: "Ausgewählte Fotos" or all (Z455: until then the test said "all" for both).
            await analysis.reader.set(access: assets.count < library.assets.count ? .limited : .full)
            await analysis.reader.set(assets: assets)
            await analysis.reader.set(inventory: CollectionInventory(albums))
            guard try await analysis.pipeline.run().isComplete, let outcome = try await analysis.outcome() else {
                return "the run with \(step) photos did not finish"
            }
            let access = "\(picked.count) of \(library.assets.count) photos, then all (\(step))"
            if assets.count < library.assets.count {
                let visible = Set(assets.map(\.id))
                let stray = outcome.proposals.values.filter { !$0.assetIDs.isSubset(of: visible) }.map(\.title).sorted()
                if let title = stray.first { return "\(access): „\(title)“ holds photos the app cannot see" }
            } else {
                let differences = whole.differences(from: outcome)
                if !differences.isEmpty { return "\(access): " + differences.joined(separator: "; ") }
            }
        }
        return nil
    }

    /// The library whose trip lies where two towns meet in one raster cell (Z455), in every run besides the seeds.
    static let accessSeeds = seeds + [510_310_120].filter { !seeds.contains($0) }

    @Test(arguments: accessSeeds)
    func someOfThePhotosThenAllGiveWhatAllGive(seed: Int) async throws {
        try await Self.expect(seed: seed, "Some of the photos, then all (G9)") { try await Self.accessMatters($0, seed: seed) }
    }

    // MARK: a full disk anywhere

    /// The disk full at a random point of the analysis, then space again: the run on the full disk stops on SQLite's
    /// "full" error (or ends, if it had nothing left to write), the database stays intact, and the runs after it give
    /// the suggestions of one run. `DeviceConditionRunTests` checks the same for one library and the progress card.
    static func fullDiskMatters(_ library: Library, seed: Int) async throws -> String? {
        guard let first = try await once(library) else { return "the analysis did not finish" }
        let (straight, checks) = first
        var random = random(seed, 0xA148_000B)
        let file = try DatabaseFolder()
        let analysis = try Analysis(library.assets, albums: library.albums,
                                    pauseAfterChecks: Int.random(in: 0..<max(1, checks), using: &random), storeURL: file.url)
        _ = try await analysis.pipeline.run()
        try await analysis.store.fillDiskForTest()
        analysis.conditions.set(pauseAfterChecks: nil)
        do {
            _ = try await analysis.pipeline.run()
        } catch let error as SQLiteError where error.code == 13 {
            // SQLITE_FULL: the run stopped on the full disk, as on the iPhone.
        } catch {
            return "the run on the full disk failed with \(error) instead of the full disk"
        }
        let report = try await analysis.store.integrityReportForTest()
        guard report == "ok" else { return "the database after the full disk: \(report)" }
        try await analysis.store.freeDiskForTest()
        var runs = 1
        while !(try await analysis.pipeline.run().isComplete) {
            guard runs < maximumRuns else { return "not complete after \(runs) runs with space again" }
            runs += 1
        }
        analysis.later(by: AnalysisPipeline.foregroundOnlineCooldown + 60)
        guard try await analysis.pipeline.run().isComplete, let resumed = try await analysis.outcome() else {
            return "the run after the hour did not finish"
        }
        let differences = straight.differences(from: resumed)
        return differences.isEmpty ? nil : "a full disk, then space again: " + differences.joined(separator: "; ")
    }

    @Test(arguments: seeds)
    func aFullDiskAnywhereThenSpaceGivesTheSameResult(seed: Int) async throws {
        try await Self.expect(seed: seed, "A full disk anywhere, then space (G9)") { try await Self.fullDiskMatters($0, seed: seed) }
    }
}

extension LibraryPropertyTests.Analysis {
    /// The app started again on the database file at `url`: a new connection and a new pipeline, with the same photos,
    /// clock and throttle time; nothing the last pipeline held in memory.
    func restarted(at url: URL, pauseAfterChecks: Int?) throws -> Self {
        try Self(reader: reader, store: AlbumistStore(url: url), conditions: FakeConditions(pauseAfterChecks: pauseAfterChecks),
                 time: time, clock: clock, calendar: Fixture.calendar)
    }
}
