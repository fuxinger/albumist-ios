import Foundation
import Synchronization
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistWorldMap
import AlbumistTestSupport

/// DeviceConditionUITests.test04 here instead of on the simulator (rebuild stage S6, plan of
/// 26.11.2026 section 4): seven photos without a readable preview yet (`-AlbumistUITestUnreadable
/// 7`, `UITestAnalyzer`), screenshots whose originals are only in iCloud
/// (`-AlbumistUITestICloudOnly`) and no network (`-AlbumistUITestOffline`, `OfflineGeocoder`).
/// The UI test waited up to 15 minutes for the demo library and read the sheet "Analyse"; here
/// the same pipeline runs on a library with trips to nine countries, and the sheet's numbers are
/// read where `AppModel` reads them: the run's report (`placesPendingOnline`,
/// `textWaitingForOriginal`) and the overview's count (`DerivedLibraryStatus`, `refreshDerived`
/// to `analysisCounts`). The sheet's sentences are `UnreadableOfflineWordsTests` below.
@Suite("Unreadable photos, iCloud only, offline: the analysis completes and says what waits")
struct UnreadableOfflineRunTests {
    static let map: OfflineWorldMap = DeviceConditionRunTests.map

    /// A preview that is still syncing: the error `VisionAnalyzer` throws when PhotoKit hands
    /// back no image, for the photos in `unreadable` (`UITestAnalyzer`).
    final class SyncingAnalyzer: ContentAnalyzing, Sendable {
        let base: FakeContentAnalyzer
        let unreadable: Set<AssetID>

        init(base: FakeContentAnalyzer, unreadable: Set<AssetID>) {
            self.base = base
            self.unreadable = unreadable
        }

        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            if unreadable.contains(asset.id) { throw AnalysisError.unreadable }
            return try await base.analyzeContent(asset, request: request)
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            try await base.recognizeText(asset, allowNetwork: allowNetwork)
        }
    }

    /// The run's clock, which a test moves on (a class: a struct cannot hold the lock).
    final class Clock: Sendable {
        let now = Locked(Fixture.date("2026-09-01 12:00"))
    }

    struct Setup {
        var store: AlbumistStore
        var reader: InMemoryLibraryReader
        var settings: OrganizationSettings
        var unreadable: Set<AssetID>
        var screenshots: [AssetID]
        var photos: Int
        let clock = Clock()

        /// A pipeline as the app makes one (`AppModel.load`: an online budget of 60 lookups).
        func pipeline(analyzer: any ContentAnalyzing, geocoder: any ReverseGeocoding) -> AnalysisPipeline {
            AnalysisPipeline(store: store, reader: reader, analyzer: analyzer, geocoder: geocoder, map: UnreadableOfflineRunTests.map,
                             conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar, time: ManualTime().source,
                             batchSize: 10, foregroundOnlineBudget: 60, now: { clock.now.withLock { $0 } })
        }

        /// The overview's numbers as `AppModel.refreshDerived` reads them.
        func overview(_ pipeline: AnalysisPipeline) async throws -> DerivedLibrary {
            try await pipeline.derivedLibrary(snapshot: try await pipeline.latestProposals(), settings: settings, managed: [],
                                              scope: .all, ownAlbums: [])
        }
    }

    /// Home in Munich and a trip of four days to each of nine countries, screenshots in between.
    struct Trip {
        let from: String
        let to: String
        let at: GeoCoordinate
    }

    static let trips: [Trip] = [
        Trip(from: "2026-01-10", to: "2026-01-13", at: Fixture.Places.rome),
        Trip(from: "2026-02-07", to: "2026-02-10", at: GeoCoordinate(latitude: 48.8566, longitude: 2.3522)),
        Trip(from: "2026-03-07", to: "2026-03-10", at: GeoCoordinate(latitude: 40.4168, longitude: -3.7038)),
        Trip(from: "2026-04-04", to: "2026-04-07", at: GeoCoordinate(latitude: 38.7223, longitude: -9.1393)),
        Trip(from: "2026-05-02", to: "2026-05-05", at: GeoCoordinate(latitude: 48.2082, longitude: 16.3738)),
        Trip(from: "2026-05-30", to: "2026-06-02", at: GeoCoordinate(latitude: 50.0755, longitude: 14.4378)),
        Trip(from: "2026-06-27", to: "2026-06-30", at: GeoCoordinate(latitude: 52.3676, longitude: 4.9041)),
        Trip(from: "2026-07-25", to: "2026-07-28", at: GeoCoordinate(latitude: 37.9838, longitude: 23.7275)),
        Trip(from: "2026-08-15", to: "2026-08-18", at: GeoCoordinate(latitude: 55.6761, longitude: 12.5683)),
    ]

    func setup() throws -> Setup {
        var lib = LibraryBuilder()
        var screenshots: [AssetID] = []
        let home = lib.daily(from: "2026-01-01", to: "2026-08-31", at: Fixture.Places.munichHome, perDay: 1, hour: 18,
                             skipping: Self.trips.map { ($0.from, $0.to) })
        for trip in Self.trips {
            lib.daily(from: trip.from, to: trip.to, at: trip.at, perDay: 4, hour: 10)
        }
        for month in 1...8 {
            screenshots.append(lib.photo(at: Fixture.date(String(format: "2026-%02d-20 21:00", month)), nil, subtypes: .screenshot))
        }
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let unreadable = Set(home.prefix(7))
        return Setup(store: try AlbumistStore(url: nil), reader: InMemoryLibraryReader(assets: lib.assets), settings: settings,
                     unreadable: unreadable, screenshots: screenshots, photos: lib.assets.count)
    }

    /// Everything DeviceConditionUITests.test04 asserted, offline and then back online.
    @Test func theAnalysisCompletesAndSaysWhatWaits() async throws {
        let s = try setup()
        let documents = FakeContentAnalyzer(cloudOnly: Set(s.screenshots), text: { _ in "Rechnung 42,00 EUR" })
        let offline = FakeGeocoder(failures: Array(repeating: .offline, count: 10_000))
        let pipeline = s.pipeline(analyzer: SyncingAnalyzer(base: documents, unreadable: s.unreadable), geocoder: offline)

        // "The analysis did not complete with unreadable photos, iCloud documents and no network":
        // no error, not paused, nothing waits for a tap.
        let report = try await pipeline.run()
        #expect(report.isComplete)
        #expect(report.pausedBecause == nil)
        let end = AnalysisRunEnd(report: report, settings: s.settings, pauseTapped: false, catchUpRequested: false, mayStart: true)
        #expect(end.isFinished && !end.needsResume && !end.keepsPause, "Offline the analysis ended as paused")
        // The sheet's three notes: "7 Fotos konnten noch nicht gelesen werden", "Dokumente liegen
        // nur in iCloud", "Orte werden später genauer bestimmt".
        let overview = try await s.overview(pipeline)
        #expect(overview.status.unreadable == 7, "The sheet does not say that 7 photos could not be read")
        #expect(overview.status.photos == s.photos)
        #expect(overview.status.photos - overview.status.analyzed == 7, "The sheet does not leave out exactly the 7 unreadable photos")
        #expect(report.textWaitingForOriginal > 0, "The sheet does not say that documents wait for iCloud")
        #expect(report.placesPendingOnline > 0, "The sheet does not say that places wait for the network")
        // Countries come from the offline map: at least eight on the passport's tile.
        let countries = overview.travelCount.countryCodes
        #expect(countries.count >= 8, "Offline the passport knows too few countries: \(countries.sorted())")
        // No error loop: the next run right away finds nothing to do and nothing goes wrong.
        let again = try await pipeline.run()
        #expect(again.isComplete && again.pausedBecause == nil)
        #expect(again.contentAnalyzed == 0)

        // Online again and every preview readable: "Neu prüfen" runs calmly. A photo that could
        // not be read is tried again only an hour later (`ContentAnalysis.retrySpacing`), so the
        // note stays meanwhile ("Albumist versucht es später noch einmal"), and then it goes.
        let online = s.pipeline(analyzer: documents, geocoder: FakeGeocoder())
        let check = try await online.run()
        #expect(check.isComplete && check.pausedBecause == nil, "Online \"Neu prüfen\" did not finish")
        #expect(try await s.overview(online).status.unreadable == 7)
        s.clock.now.withLock { $0 += ContentAnalysis.retrySpacing + 60 }
        let later = try await online.run()
        #expect(later.isComplete)
        #expect(try await s.overview(online).status.unreadable == 0)
    }
}

/// The sheet "Analyse"'s notes as the App says them (`AnalysisSummarySheet`), read from its
/// code: the sentences DeviceConditionUITests.test04 looked for on the simulator.
@Suite("Unreadable photos, iCloud only, offline: the sheet's words")
struct UnreadableOfflineWordsTests {
    @Test(arguments: [
        ("trying", "Fotos konnten noch nicht gelesen werden. Albumist versucht es später noch einmal."),
        ("placesPendingOnline", "Fotos fehlt noch der Name der Stadt."),
        ("textWaitingForOriginal", "Dokumente liegen nur in iCloud und werden später gelesen."),
    ])
    func eachNoteSaysWhatWaits(number: String, words: String) throws {
        let code = AppSource.code(try AppSource.read("App/Albumist/Views/AnalysisSummarySheet.swift"), keepStrings: true)
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false)
        let shown = try #require(lines.firstIndex { $0.contains(number) && $0.contains("> 0") }, "The sheet shows no note for \(number)")
        // The note is the Label right under its condition.
        let label = lines[(shown + 1)...].prefix(2).joined(separator: "\n")
        #expect(label.contains("Label(") && label.contains(words), "The note for \(number) does not say \"\(words)\": \(label)")
    }

    /// The photos given up are not among those still tried: they have their own part, which shows them (Z490).
    @Test func thePhotosGivenUpAreSaidByThemselves() throws {
        let code = AppSource.code(try AppSource.read("App/Albumist/Views/AnalysisSummarySheet.swift"), keepStrings: true)
        let summary = try #require(AppSource.body(of: ["struct AnalysisSummarySheet", "private var summary: some View"], in: code))
        #expect(summary.contains("let trying = counts.unreadable - counts.givenUp.count"), "\(summary)")
        #expect(summary.contains("if !counts.givenUp.isEmpty {") && summary.contains("GivenUpPhotos(photos: counts.givenUp)"), "\(summary)")
        // A tap opens the photo; each says when it was taken and, once known, why it could not be read.
        #expect(code.contains("PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)"))
        let row = try #require(AppSource.body(of: ["struct GivenUpPhotos", "private func row("], in: code))
        #expect(row.contains("open(photo.id)") && row.contains("Text(taken(photo))") && row.contains("Self.reason(photo)"), "\(row)")
    }
}
