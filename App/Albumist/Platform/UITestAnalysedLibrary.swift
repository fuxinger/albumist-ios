#if DEBUG && targetEnvironment(simulator)
import Foundation
import AlbumistCore

/// `-AlbumistUITestAnalysedLibrary` (rebuild stage S4; debug builds on the simulator, UI runs
/// only, `AnalysedLibraryGate`): the demo library's photos get fixed analysis results
/// (`DemoAnalysis`) instead of Vision's, so a UI test that needs an analysed library but does not
/// test the analysis waits seconds for it instead of minutes. The rest of the analysis runs as in
/// any launch, so the analysed state is the current code's. Every other photo (the simulator's
/// own, the video, a large library's) goes to `base`, Vision, as always.
///
/// The UI tests pass the argument only in the launches that prepare the library
/// (`UITestOnboarding.analysedLibrary`); a launch that tests the analysis itself (a rebuild under
/// a heat script, the speed measurement, test1, the stress test) runs without it.
struct AnalysedLibraryAnalyzer: ContentAnalyzing {
    private let base: any ContentAnalyzing
    private let table: DemoAnalysis.Table
    private let fixed = UITestCounter()

    /// Where a launch with the fixed results leaves their stamp (`DemoAnalysis.Stamp`): format
    /// version, checksum and seal of the results the library on this simulator was analysed with.
    static let stampKey = "uitest.analysedLibrary.stamp"

    /// The analyzer, after the stamp a launch before left was checked against this build's
    /// results. A stamp of another format, another checksum or a damaged one ends the app
    /// (`UITEST_ANALYSED_LIBRARY refused`): the UI test that launched it fails red, it never goes
    /// on with a library analysed by other results and never falls back to Vision silently.
    static func checked(base: any ContentAnalyzing, table: DemoAnalysis.Table) -> AnalysedLibraryAnalyzer {
        switch DemoAnalysis.verify(stored: UserDefaults.standard.data(forKey: stampKey), against: table) {
        case .success(let stamp):
            NSLog("UITEST_ANALYSED_LIBRARY stamp %@", stamp.map { "v\($0.version) \($0.checksum) verified" } ?? "none yet")
        case .failure(let refusal):
            NSLog("UITEST_ANALYSED_LIBRARY refused: %@", "\(refusal)")
            fatalError("UITEST_ANALYSED_LIBRARY refused the analysed library on this simulator: \(refusal)")
        }
        return AnalysedLibraryAnalyzer(base: base, table: table)
    }

    private init(base: any ContentAnalyzing, table: DemoAnalysis.Table) {
        self.base = base
        self.table = table
    }

    func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
        guard let entry = table.entry(for: asset) else { return try await base.analyzeContent(asset, request: request) }
        if fixed.next() == 1 {
            // Before the first fixed result is stored: the library now holds results of this stamp.
            UserDefaults.standard.set(DemoAnalysis.Stamp(table: table).encoded(), forKey: Self.stampKey)
            NSLog("UITEST_ANALYSED_LIBRARY fixed results for the demo library (%@ photos)", "\(table.entries.count)")
        }
        return DemoAnalysis.content(for: entry, request: request)
    }

    func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
        guard let entry = table.entry(for: asset) else { return try await base.recognizeText(asset, allowNetwork: allowNetwork) }
        return DemoAnalysis.text(for: entry)
    }

    /// Only the photos Vision looks at have their previews loaded ahead.
    func willAnalyze(_ upcoming: [AssetSnapshot]) async {
        await base.willAnalyze(upcoming.filter { table.entry(for: $0) == nil })
    }

    func contentEnded() {
        base.contentEnded()
    }
}
#endif
