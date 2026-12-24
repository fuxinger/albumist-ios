#if DEBUG && targetEnvironment(simulator)
import Foundation
import Photos
import AlbumistCore

/// `-AlbumistUITestAnalysedLibrary` (rebuild stage S4; debug builds on the simulator, UI runs
/// only, `AnalysedLibraryGate`): the demo library's photos get fixed analysis results
/// (`DemoAnalysis`) instead of Vision's, so a UI test that needs an analysed library but does not
/// test the analysis waits seconds for it instead of minutes. The rest of the analysis runs as in
/// any launch, so the analysed state is the current code's. Every other photo (the simulator's
/// own, the video, a large library's) goes to `base`, Vision, as always. A photo with a demo file
/// name that is no entry of the table ends the app (red, never a silent fallback to Vision).
///
/// The UI tests pass the argument only in the launches that prepare the library
/// (`UITestOnboarding.analysedLibrary`); a launch that tests the analysis itself (a rebuild under
/// a heat script, the speed measurement, test1, the stress test) runs without it.
struct AnalysedLibraryAnalyzer: ContentAnalyzing {
    private let base: any ContentAnalyzing
    private let table: DemoAnalysis.Table
    /// The entries given a fixed result in this launch, for the line at the end of each image step.
    private let fixed = FixedEntries()

    /// Where a launch with the fixed results leaves their stamp (`DemoAnalysis.Stamp`): format
    /// version, checksum and seal of the results the library on this simulator was analysed with.
    static let stampKey = DemoAnalysis.stampKey

    /// Ends the app with the refusal: the UI test that launched it fails red.
    static func refuse(_ refusal: DemoAnalysis.Refusal, _ what: String) -> Never {
        NSLog("UITEST_ANALYSED_LIBRARY refused (%@): %@", what, "\(refusal)")
        fatalError("UITEST_ANALYSED_LIBRARY refused (\(what)): \(refusal)")
    }

    /// The analyzer, after the stamp a launch before left was checked against this build's
    /// results. A stamp of another format, another checksum or a damaged one ends the app
    /// (`UITEST_ANALYSED_LIBRARY refused`): the UI test that launched it fails red, it never goes
    /// on with a library analysed by other results and never falls back to Vision silently.
    static func checked(base: any ContentAnalyzing, table: DemoAnalysis.Table) -> AnalysedLibraryAnalyzer {
        switch DemoAnalysis.verify(stored: UserDefaults.standard.data(forKey: stampKey), against: table) {
        case .success(let stamp):
            NSLog("UITEST_ANALYSED_LIBRARY stamp %@", stamp.map { "v\($0.version) \($0.checksum) verified" } ?? "none yet")
        case .failure(let refusal):
            refuse(refusal, "stamp")
        }
        return AnalysedLibraryAnalyzer(base: base, table: table)
    }

    private init(base: any ContentAnalyzing, table: DemoAnalysis.Table) {
        self.base = base
        self.table = table
    }

    /// The entry `asset` is, nil for a photo Vision looks at; a photo with a demo file name that
    /// matches no entry ends the app.
    private func entry(for asset: AssetSnapshot) -> DemoAnalysis.Entry? {
        switch table.required(for: asset) {
        case .success(let entry)?: return entry
        case .failure(let refusal)?: Self.refuse(refusal, "photo")
        case nil: return nil
        }
    }

    /// Before the first fixed result of this launch is stored, content or text: the library now
    /// holds results of this stamp.
    private func noteFixed(_ entry: DemoAnalysis.Entry) {
        guard fixed.insert(entry.index) else { return }
        UserDefaults.standard.set(DemoAnalysis.Stamp(table: table).encoded(), forKey: Self.stampKey)
        NSLog("UITEST_ANALYSED_LIBRARY fixed results for the demo library (%@ photos)", "\(table.entries.count)")
    }

    func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
        guard let entry = entry(for: asset) else { return try await base.analyzeContent(asset, request: request) }
        noteFixed(entry)
        return DemoAnalysis.content(for: entry, request: request)
    }

    func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
        guard let entry = entry(for: asset) else { return try await base.recognizeText(asset, allowNetwork: allowNetwork) }
        noteFixed(entry)
        return DemoAnalysis.text(for: entry)
    }

    func previewShowsNoText(_ asset: AssetSnapshot) async throws -> Bool {
        guard let entry = entry(for: asset) else { return try await base.previewShowsNoText(asset) }
        return DemoAnalysis.text(for: entry).text.isEmpty
    }

    /// Only the photos Vision looks at have their previews loaded ahead.
    func willAnalyze(_ upcoming: [AssetSnapshot]) async {
        await base.willAnalyze(upcoming.filter { table.entry(for: $0) == nil })
    }

    func contentEnded() {
        let count = fixed.count
        if count > 0 { NSLog("UITEST_ANALYSED_LIBRARY fixed %@ of %@ demo photos in this launch", "\(count)", "\(table.entries.count)") }
        base.contentEnded()
    }
}

/// The entries given a fixed result in one launch (a class: a lock cannot be copied with the struct).
final class FixedEntries: @unchecked Sendable {
    private let lock = NSLock()
    private var found = Set<Int>()

    /// Adds `index`; true when it is the first entry of the launch.
    func insert(_ index: Int) -> Bool {
        lock.withLock {
            let first = found.isEmpty
            found.insert(index)
            return first
        }
    }

    var count: Int { lock.withLock { found.count } }
}

/// Every launch of a UI run without the argument: a Vision result for a demo photo (a rebuilt
/// database, "Analyse neu aufbauen", a catch-up) means the library no longer holds only fixed
/// results, so the stamp goes (`AnalysedLibraryAnalyzer.stampKey`). The next launch with the
/// argument then starts afresh instead of refusing a stamp of results that are gone.
struct StampClearingAnalyzer: ContentAnalyzing {
    let base: any ContentAnalyzing
    let table: DemoAnalysis.Table

    private func clear(_ asset: AssetSnapshot) {
        guard table.entry(for: asset) != nil, UserDefaults.standard.data(forKey: AnalysedLibraryAnalyzer.stampKey) != nil else { return }
        UserDefaults.standard.removeObject(forKey: AnalysedLibraryAnalyzer.stampKey)
        NSLog("UITEST_ANALYSED_LIBRARY stamp cleared: Vision analysed a demo photo")
    }

    func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
        let result = try await base.analyzeContent(asset, request: request)
        clear(asset)
        return result
    }

    func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
        let result = try await base.recognizeText(asset, allowNetwork: allowNetwork)
        clear(asset)
        return result
    }

    func previewShowsNoText(_ asset: AssetSnapshot) async throws -> Bool {
        let result = try await base.previewShowsNoText(asset)
        clear(asset)
        return result
    }

    func willAnalyze(_ upcoming: [AssetSnapshot]) async { await base.willAnalyze(upcoming) }

    func contentEnded() { base.contentEnded() }
}

/// The library on this simulator against the table (`DemoAnalysis.Table.coverage`), once the demo
/// library is there in a launch with the argument: every photo with a demo file name is an entry
/// and every entry is in Photos, so a seed that drifted from the table ends the app (red). A photo
/// that is there twice it does not see (second review of A100 1a-1c, round 2, N2; `count` does).
/// Only the photos whose capture date is one of the table's are read with their file names.
///
/// Its steps go into the UI test's watch file (`UITestLifecycle.demoSteps`): begun, the photos
/// fetched, every hundredth one read with its file name, its result: "ok", or "refused" just before
/// the refusal ends the app, so the test fails there and does not read an end first (BEFUNDE Z44;
/// second review of A100 1a-1c, K2: "demo-check-end" came before the refusal). Since this check came
/// (S4, 30.11.2026) a group's first preparation took 279 to 678 s (180 to 309 s before; 279 s and
/// 678 s within one run, so the Mac's load counts much), and in night run 46722226192 the seed of
/// test3 had not ended after 600 s. The steps then showed where (UI run 46775196128): between the
/// fetch and the hundredth photo read, 437 s in contrast and 217 s in flow-full, then 1 to 5 s for
/// the rest; 3 s in flow-other. So it runs once per run (A100 1a, `UITestSupport.checksDemoLibrary`):
/// what it compares is the same on every simulator of a run.
enum AnalysedLibraryCheck {
    static func run(_ table: DemoAnalysis.Table) async {
        let watch = MainThreadWatch.shared
        watch.noteLoadStep("demo-check-begin")
        let refusal = await Task.detached(priority: .utility) { () -> DemoAnalysis.Refusal? in
            let seconds = Set(table.entries.map { Int($0.date.timeIntervalSince1970.rounded()) })
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            let result = PHAsset.fetchAssets(with: options)
            watch.noteLoadStep("demo-check-fetched-\(result.count)")
            var snapshots: [AssetSnapshot] = []
            result.enumerateObjects { asset, _, _ in
                guard let date = asset.creationDate else { return }
                let second = Int(date.timeIntervalSince1970.rounded())
                guard seconds.contains(second) || seconds.contains(second - 1) || seconds.contains(second + 1) else { return }
                autoreleasepool { snapshots.append(PhotoKitLibrary.snapshot(asset, withResources: true)) }
                if snapshots.count % 100 == 0 { watch.noteLoadStep("demo-check-read-\(snapshots.count)") }
            }
            return table.coverage(of: snapshots)
        }.value
        if let refusal {
            watch.noteLoadStep("demo-check-refused")
            AnalysedLibraryAnalyzer.refuse(refusal, "library")
        }
        watch.noteLoadStep("demo-check-ok")
        NSLog("UITEST_ANALYSED_LIBRARY library holds every one of the %@ demo photos", "\(table.entries.count)")
    }

    /// The photos at the table's capture dates, in every launch with the analysed library that does
    /// not run the whole check (`run`, once per run): "demo-count-<photos>-of-<entries>" in the watch
    /// file. A seed that a test's end broke off is written again from its start by the next launch,
    /// and its photos are then in Photos twice. The whole check never saw that (its entries are a
    /// set); this count is the first that does: 240 of 240 as written, more with a batch twice
    /// (second review of 1a-1c, K5, and its round 2, N2). Fast: no file names are read. Started
    /// without waiting for it (N1). Reported only, until a full run shows that both numbers match
    /// in every group (docs/TEST_PLAN.md, "Einmal je Lauf").
    static func count(_ table: DemoAnalysis.Table) async {
        let found = await Task.detached(priority: .utility) { () -> Int in
            let seconds = Set(table.entries.map { Int($0.date.timeIntervalSince1970.rounded()) })
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            var matches = 0
            PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
                guard let date = asset.creationDate else { return }
                let second = Int(date.timeIntervalSince1970.rounded())
                if seconds.contains(second) || seconds.contains(second - 1) || seconds.contains(second + 1) { matches += 1 }
            }
            return matches
        }.value
        MainThreadWatch.shared.noteLoadStep("demo-count-\(found)-of-\(table.entries.count)")
    }
}
#endif
