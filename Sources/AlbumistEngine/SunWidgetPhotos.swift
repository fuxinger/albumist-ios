import AlbumistCore
import AlbumistMap
import AlbumistStore
import Foundation

/// The photos the sun widget may show (A254, E30-203), found in what the analysis read of them: no picture is looked at again.
public struct SunWidgetPhotos: Sendable {
    public struct Trip: Sendable {
        public var id: AlbumistID
        public var photos: Set<AssetID>

        public init(id: AlbumistID, photos: Set<AssetID>) { (self.id, self.photos) = (id, photos) }
    }

    struct Taken: Sendable {
        var asset: AssetSnapshot
        var trip: AlbumistID
        /// The day on the photo's own clock (`LocalTime.day`).
        var day: Int
    }

    let taken: [Taken]

    /// - Parameter zone: for photos whose place is not known.
    public init(of trips: [Trip], in facts: [AssetFacts], zone: TimeZone) {
        var tripOf: [AssetID: AlbumistID] = [:], finder = TimeZoneFinder()
        for trip in trips { for photo in trip.photos { tripOf[photo] = trip.id } }
        taken = facts.compactMap { fact in
            // One taken at home, as at the airport on the way, stands under no trip's name; the film leaves it out too.
            guard let trip = tripOf[fact.asset.id], !fact.atHome, fact.asset.kind == .image, let date = fact.asset.creationDate else { return nil }
            let clock = LocalTime.wallClock(date, in: finder.zone(of: fact.place, at: fact.asset.usableLocation) ?? zone)
            return Taken(asset: fact.asset, trip: trip, day: LocalTime.day(clock))
        }
    }
}

extension AnalysisPipeline {
    /// Those of `photos` the sun widget may show, with how well each suits. Photos not looked at yet are not among them.
    public func sunWidgetCandidates(_ photos: SunWidgetPhotos) async throws -> [SunWidgetChoice.Candidate] {
        var out: [SunWidgetChoice.Candidate] = [], rest = photos.taken[...]
        while !rest.isEmpty {
            try Task.checkCancellation()
            let some = rest.prefix(500)
            rest = rest.dropFirst(500)
            let read = try await store.analyzedResults(ContentAnalysis.self, kind: "content", version: Self.contentVersion, of: some.map(\.asset.id))
            out += some.compactMap { photo in
                read[photo.asset.id].flatMap { SunWidgetChoice.rank($0, of: photo.asset) }
                    .map { .init(photo: photo.asset.id, trip: photo.trip, day: photo.day, rank: $0) }
            }
        }
        return out
    }
}
