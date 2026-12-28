import Foundation

/// The photos behind a hint of the self-check (A157): on each day in question those of the trip beside those taken at home.
/// The trip's own page holds only its photos, so nobody could see there why Albumist asks.
public struct SelfCheckComparison: Equatable, Sendable {
    /// The photos of one side of a day, in time order.
    public struct Side: Equatable, Sendable {
        public let photos: [AssetID]
        /// "3 Fotos" / "3 photos".
        public let countText: String
        /// The first and the last one on the clock where they were taken, read in UTC (`LocalTime.wallClock`).
        public let first: Date, last: Date
    }

    public struct Day: Equatable, Sendable, Identifiable {
        /// The day's number (`LocalTime.day`).
        public let id: Int
        /// "Mittwoch, 9. Oktober" / "Wednesday, October 9".
        public let title: String
        /// Nil on a day of the trip without a photo of it.
        public let trip: Side?
        public let home: Side
    }

    public let reason: SelfCheckKind
    /// The days with photos at home, the oldest first; never empty.
    public let days: [Day]

    /// Nil when nothing about the trip is suspicious any more.
    ///
    /// - Parameter fallback: the home time zone, for photos whose facts tell none.
    /// - Parameter takenOut: the photos the user took out of the trip: they are on no side any more (Z654).
    public init?(of trip: Trip, in suspicions: SelfCheckSuspicions, facts: FactsByID, fallback: TimeZone, words: ProposalWords = .german,
                 takenOut: Set<AssetID> = []) {
        let kinds = suspicions.kinds(of: trip), home = suspicions.photosAtHome(during: trip)
        guard let reason = SelfCheckSummary.reasons.first(where: kinds.contains) else { return nil }
        func wall(_ id: AssetID) -> Date? { facts[id]?.wallClock(or: fallback) }
        func side(_ ids: [AssetID]) -> Side? {
            let taken = ids.compactMap { id in wall(id).map { (id: id, wall: $0) } }.sorted { ($0.wall, $0.id) < ($1.wall, $1.id) }
            guard let first = taken.first, let last = taken.last else { return nil }
            return Side(photos: taken.map(\.id), countText: words.photos(taken.count), first: first.wall, last: last.wall)
        }
        let ofTrip = Dictionary(grouping: trip.albumAssetIDs.filter { !takenOut.contains($0) }) { wall($0).map(LocalTime.day) }
        let days = PhotoDays.group(home, facts: facts, fallback: fallback, words: words).compactMap { day -> Day? in
            guard let number = day.day, let atHome = side(day.ids) else { return nil }
            return Day(id: number, title: day.title, trip: side(ofTrip[number] ?? []), home: atHome)
        }
        if days.isEmpty { return nil }
        self.reason = reason
        self.days = days
    }
}
