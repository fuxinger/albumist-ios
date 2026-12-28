import Foundation
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// The user of the app who takes photos out of trips and changes the trips (Z594), each act as the app brings it to the store
/// (`AppModel.takeOut`, `putBack`, `splitTrip`, `mergeTrips`, `undoTripChange`). `out` is their last word on each photo, kept beside
/// the app: what `differences` compares every screen with.
struct TripUser {
    typealias Analysis = LibraryPropertyTests.Analysis

    var analysis: Analysis
    let dates: [AssetID: Date]
    /// The photos taken out of a trip and not put back since.
    var out: Set<AssetID> = []

    init(_ assets: [AssetSnapshot], storeURL: URL? = nil) throws {
        analysis = try Analysis(assets, albums: [], storeURL: storeURL)
        dates = DerivedLibrary.creationDates(of: assets.map { AssetFacts(asset: $0) })
    }

    // MARK: What the app shows

    func analyse() async throws {
        guard try await analysis.pipeline.run().isComplete else { throw Failure("the analysis did not finish") }
    }

    struct Failure: Error { let what: String; init(_ what: String) { self.what = what } }

    func snapshot() async throws -> ProposalSnapshot {
        guard let snapshot = try await analysis.pipeline.latestProposals() else { throw Failure("no suggestions") }
        return snapshot
    }

    /// The trips suggested, in the order of time.
    func trips() async throws -> [AlbumProposal] {
        try await snapshot().proposals.filter { $0.kind == .trip }.sorted { ($0.dateRange!.start, $0.id.rawValue) < ($1.dateRange!.start, $1.id.rawValue) }
    }

    func derived() async throws -> DerivedLibrary {
        try await analysis.pipeline.derivedLibrary(snapshot: snapshot(), settings: Analysis.settings, managed: analysis.store.managedAlbums(),
                                                   scope: .all, ownAlbums: [])
    }

    /// How many photos each trip has on its page, in the order of time.
    func counts() async throws -> [Int] {
        let removed = try await derived().removed
        return try await trips().map { $0.assetIDs.subtracting(removed[$0.id] ?? []).count }
    }

    /// All photos of `trip` are gone from Photos during `work`.
    func withoutPhotos(of trip: AlbumProposal, _ work: () async throws -> Void) async throws {
        let all = await analysis.reader.assets
        await analysis.reader.set(assets: all.filter { !trip.assetIDs.contains($0.id) })
        try await work()
        await analysis.reader.set(assets: all)
    }

    // MARK: What the user does

    mutating func takeOut(_ photos: Set<AssetID>, of trip: AlbumProposal) async throws {
        guard !photos.isEmpty else { return }
        try await analysis.store.changeOverrides(adding: photos.sorted().map { UserOverride(scope: .assetInSource($0, trip.id), decision: .neverAdd) })
        _ = try await analysis.pipeline.rematch()
        out.formUnion(photos)
    }

    mutating func putBack(_ photos: Set<AssetID>, into trip: AlbumProposal) async throws {
        guard !photos.isEmpty else { return }
        _ = try await analysis.pipeline.putBack(photos, into: trip)
        _ = try await analysis.pipeline.rematch()
        out.subtract(photos)
    }

    /// `index`: the day of the workshop the second trip starts with.
    func split(_ trip: AlbumProposal, before index: Int) async throws {
        let days = try await days(of: trip)
        guard days.indices.contains(index), index > 0 else { throw Failure("no split before day \(index)") }
        try await analysis.pipeline.setTripCorrections(analysis.pipeline.tripCorrections().splitting(at: TripWorkshop.splitInstant(before: days[index])))
        try await analyse()
    }

    /// The days the workshop offers to split a trip at: those with a photo on its page.
    func days(of trip: AlbumProposal) async throws -> [TripWorkshop.Day] {
        let takenOut = try await derived().removed[trip.id] ?? []
        return TripWorkshop.days(of: trip.assetIDs.subtracting(takenOut), dates: dates, calendar: Fixture.calendar)
    }

    func merge(_ a: AlbumProposal, _ b: AlbumProposal) async throws {
        let interval = TripWorkshop.mergeInterval(a.dateRange!, b.dateRange!, members: Array(a.assetIDs) + Array(b.assetIDs), dates: dates)
        try await analysis.pipeline.setTripCorrections(analysis.pipeline.tripCorrections().merging(interval))
        try await analyse()
    }

    /// "Aufheben" of the split or merge at `index`, all of them in the order of time.
    func undoChange(_ index: Int) async throws {
        let corrections = try await analysis.pipeline.tripCorrections()
        let changes = (corrections.forcedBreaks.map(TripChange.split) + corrections.forcedJoins.map(TripChange.merge)).sorted { $0.date < $1.date }
        try await analysis.pipeline.setTripCorrections(corrections.removing(changes[index]))
        try await analyse()
    }

    /// Everything that shows a trip with a photo the user took out, or without one they did not (`TakenOutCheck`).
    func differences() async throws -> [TakenOutCheck.Difference] {
        let albums = try await analysis.store.loadInventory()
        return TakenOutCheck.differences(out: out, in: try await derived(), try await snapshot(),
                                         with: .init(albums: albums, home: Fixture.Places.munichHome, calendar: Fixture.calendar))
    }
}
