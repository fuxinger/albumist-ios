import Foundation
import SwiftUI
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// A small library for the screens, the same in every run: four trips with their photos and
/// places, as their suggestions. No photo exists in Photos, so every picture is the calm ground
/// Albumist shows while a photo loads. Made-up names only (the repository is public).
@MainActor
enum ScreenFixture {
    struct Trip: Sendable {
        var title: String
        var code: String
        var city: String
        var latitude: Double
        var longitude: Double
        var year: Int
        var month: Int
        var photos: Int
    }

    nonisolated static let trips = [
        Trip(title: "Roma 2024", code: "IT", city: "Roma", latitude: 41.9028, longitude: 12.4964, year: 2024, month: 10, photos: 14),
        Trip(title: "Lisboa 2025", code: "PT", city: "Lisboa", latitude: 38.7223, longitude: -9.1393, year: 2025, month: 5, photos: 14),
        Trip(title: "København 2025", code: "DK", city: "København", latitude: 55.6761, longitude: 12.5683, year: 2025, month: 8, photos: 12),
        Trip(title: "Dolomiti 2025", code: "IT", city: "Cortina", latitude: 46.5405, longitude: 11.893, year: 2025, month: 2, photos: 14),
    ]

    /// The card on the start page while the decisions of the copy did not come back yet, with
    /// "Erneut versuchen" (audit 9.12.2026, PRIV-14); its other states differ only in their words
    /// (RestoreCardWordsTests, SafetyBackupWiringTests).
    static let restoreNotYet = AppModel.BackupRestore(date: Date(timeIntervalSince1970: 1_790_000_000), albums: .noAlbums,
                                                      restored: false, notYet: .decisions)

    /// The model of the main screens: analysed, with the trips' suggestions open. `ids`: one list per trip of photos that are in the
    /// simulator's library (`PageLightProbe`), instead of made-up ones.
    static func model(ids photos: [[AssetID]]? = nil) -> AppModel {
        let model = AppModel()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        var facts: [AssetFacts] = []
        var proposals: [AlbumProposal] = []
        for (index, trip) in trips.enumerated() {
            let id = AlbumistID("screen-fixture-trip-\(index)")
            let start = calendar.date(from: DateComponents(year: trip.year, month: trip.month, day: 3, hour: 10)) ?? .now
            var ids: [AssetID] = []
            for photo in 0..<(photos?[index].count ?? trip.photos) {
                let asset = photos?[index][photo] ?? AssetID("screen-fixture-\(index)-\(photo)")
                ids.append(asset)
                let taken = start.addingTimeInterval(Double(photo) * 4 * 3_600)
                let place = GeoCoordinate(latitude: trip.latitude + Double(photo) * 0.001, longitude: trip.longitude)
                facts.append(AssetFacts(asset: AssetSnapshot(id: asset, creationDate: taken, location: place),
                                        place: PlaceComponents(isoCountryCode: trip.code, locality: trip.city), tripID: id))
            }
            let end = start.addingTimeInterval(Double(ids.count) * 4 * 3_600)
            proposals.append(AlbumProposal(id: id, kind: .trip, title: trip.title, assetIDs: Set(ids),
                                           reasons: [.photosInPlaceDuringPeriod(count: ids.count, place: trip.city, start: start, end: end)],
                                           dateRange: DateInterval(start: start, end: end),
                                           placeKeys: [PlaceKey(level: .country, path: trip.code)]))
        }
        model.setFactsForTesting(facts)
        // Analysed and not sorted yet: each photo's place unsorted, its trip suggested, so the
        // library's "Unsortiert" shows them (a photo without a state is only in "Alle").
        model.states = Dictionary(uniqueKeysWithValues: facts.map {
            ($0.id, AssetOrganizationState(assetID: $0.id, areas: [.places: .unorganized, .trips: .proposed]))
        })
        model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: proposals, matches: [:])
        // Analysed as the doc says, as an iPhone has it after its first analysis: every photo counted and analysed, the
        // run went through. Before, the start page drew a state no iPhone comes to ("Noch nicht gezählt" above
        // "Analyse aktuell", design panel A144, D-19), and every review of these pictures judged it.
        model.analysisCounts = AppModel.AnalysisCounts(photos: facts.count, analyzed: facts.count)
        var report = AnalysisPipeline.Report()
        report.completedStages = AnalysisPipeline.Stage.allCases
        model.analysis.lastReport = report
        model.phase = .ready
        return model
    }

    /// The photos of one trip, in the order they were taken.
    static func photoIDs(trip: Int) -> [AssetID] {
        (0..<trips[trip].photos).map { AssetID("screen-fixture-\(trip)-\($0)") }
    }

    /// The plan of the preview, the same plan carried out, and the albums afterwards.
    struct Plans {
        var draft: ChangePlan
        var done: ChangePlan
        var inventory: CollectionInventory
    }

    /// The first two trips as new albums in the folder "Albumist", as the preview shows them,
    /// then carried out on a library in memory (nothing reaches Photos) for the result and the
    /// receipt, with that library's albums afterwards.
    static func plans(_ model: AppModel) async throws -> Plans {
        let confirmed = model.proposals.prefix(2).map { ConfirmedProposal(proposal: $0, decision: .createNew(title: nil, folderPath: nil)) }
        let draft = OrganizationPlanner(rootFolderTitle: "Albumist").makePlan(from: Array(confirmed), inventory: CollectionInventory())
        var confirmedPlan = draft
        confirmedPlan.confirmedAt = .now
        confirmedPlan.status = .confirmed
        let library = InMemoryPhotoLibrary(assets: Set(model.facts.map(\.asset.id)))
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(confirmedPlan)
        return Plans(draft: draft, done: done, inventory: await library.inventory)
    }

    /// The sorting show's albums (the trips).
    static func showAlbums() -> [SortingShow.Album] {
        trips.enumerated().map { index, trip in
            let ids = (0..<trip.photos).map { AssetID("screen-fixture-\(index)-\($0)") }
            return SortingShow.Album(id: index, title: trip.title, assets: ids, shown: ids, cover: ids, hidesPreview: false)
        }
    }
}
