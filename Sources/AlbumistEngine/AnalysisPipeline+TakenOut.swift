import Foundation
import AlbumistCore
import AlbumistStore

/// The photos the user took out of a trip, when the trips are others (`TakenOutOfTrips`, Z594).
extension AnalysisPipeline {
    /// "Rückgängig" after "Aus Vorschlag entfernen": these photos are in `proposal` again. For a trip, what was said of the trips they
    /// were in since goes too (`TakenOutOfTrips.puttingBack`); for another suggestion exactly what was said of it.
    /// - Parameter earlier: the IDs the suggestion had since (`ChangeNote.earlier`).
    /// - Returns: what is stored now.
    public func putBack(_ photos: Set<AssetID>, into proposal: AlbumProposal, earlier: Set<AlbumistID> = []) async throws -> [UserOverride] {
        try await store.putBack(photos, into: earlier.union([proposal.id]), ofATrip: proposal.kind == .trip)
    }

    /// Once trips are stored, and before suggestions are made or matched with the albums (the user may have taken photos out of the
    /// trips shown until then): what was taken out of a trip is out of the one it is in now.
    func keepTakenOutPhotosOut() async throws {
        try await store.keepTakenOutPhotosOut()
    }
}

/// Reading and writing in one step each: nothing the user takes out or puts back meanwhile is missed or written over.
extension AlbumistStore {
    fileprivate typealias Key = AnalysisPipeline.Key

    fileprivate func keepTakenOutPhotosOut() throws {
        let overrides = try overrides()
        // Mostly none: then the trips are not read.
        guard overrides.contains(where: { if case .assetInSource = $0.scope { $0.decision == .neverAdd } else { false } }) else { return }
        try changeOverrides(adding: TakenOutOfTrips.goingOn(overrides, trips: try trips(), known: try tripsEver()))
    }

    fileprivate func putBack(_ photos: Set<AssetID>, into sources: Set<AlbumistID>, ofATrip: Bool) throws -> [UserOverride] {
        let overrides = try overrides()
        let back = ofATrip ? TakenOutOfTrips.puttingBack(photos, into: sources, overrides, trips: try trips(), known: try tripsEver())
            : sources.flatMap { DerivedLibrary.takenOut(photos, of: $0, in: overrides) }
        try changeOverrides(removing: back)
        return try self.overrides()
    }

    private func trips() throws -> [Trip] { try value([Trip].self, forKey: Key.trips) ?? [] }

    /// The IDs of all trips found so far whose photos are still there. One this build cannot read counts as none.
    private func tripsEver() throws -> Set<AlbumistID> {
        do { return Set(try value([TripIdentity].self, forKey: Key.tripIdentities)?.map(\.id) ?? []) } catch is DecodingError { return [] }
    }
}
