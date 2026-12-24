import Foundation
import AlbumistCore

/// The photos the closing album comes apart into (`TravelBookFarewell`): many small ones of all trips, most of them from the trip that was
/// just watched, a few large ones that come close, and the evening photo they fly off into. Only photos the film may show by itself
/// (`TravelBookTrip.photos`: never a screenshot, a document or a hidden one, A70).
public struct TravelBookFlock: Hashable, Sendable {
    public let small: [AssetID]
    public let big: [AssetID]
    /// A photo of this trip with an evening or a morning sky; nil: the sky is painted.
    public let evening: AssetID?

    /// Of the small photos so many are the trip's own while there are others to go with them.
    static let own = 40
    /// Among so many of its best photos a large one that moves is looked for.
    static let looked = 24
    static let evenings: Set<String> = ["sunset_sunrise"]
    static let skies: Set<String> = ["sky", "blue_sky", "cloudy", "night_sky", "ocean", "beach", "mountain"]

    /// `place`: where the trip was, for how low the sun stood when a photo was taken.
    public init(trip: TravelBookTrip, others: [TravelBookTrip], place: GeoCoordinate?) {
        let others = others.filter { $0.id != trip.id && !$0.photos.isEmpty }
        evening = Self.evening(of: trip, place: place)
        big = Self.big(of: trip, others)
        // One of each other trip after the other, so that every trip flies.
        let most = TravelBookFarewell.kinds
        var beside: [AssetID] = [], round = 0
        while beside.count < most, others.contains(where: { $0.photos.count > round }) {
            beside += others.compactMap { $0.photos.indices.contains(round) ? $0.photos[round] : nil }
            round += 1
        }
        let mine = Array(trip.photos.prefix(max(Self.own, most - beside.count)))
        var seen: Set<AssetID> = []
        small = (mine + beside).filter { seen.insert($0).inserted }.prefix(most).map { $0 }
    }

    /// Three of this trip and two of the others, what moves first; where one side has too few, more of the other.
    private static func big(of trip: TravelBookTrip, _ others: [TravelBookTrip]) -> [AssetID] {
        func best(_ trip: TravelBookTrip) -> [AssetID] {
            let chosen = Array(trip.photos.prefix(looked)), moving = chosen.filter { trip.looks[$0]?.moves == true }
            return moving + TravelBookPages.chosen(trip, most: TravelBookFarewell.mostBig).filter { !moving.contains($0) }
        }
        let most = TravelBookFarewell.mostBig, mine = best(trip)
        func moves(_ trip: TravelBookTrip) -> Bool { trip.photos.prefix(looked).contains { trip.looks[$0]?.moves == true } }
        let lively = others.sorted { a, b in
            let (first, second) = (moves(a), moves(b))
            return first != second ? first : a.start != b.start ? a.start > b.start : a.id.rawValue < b.id.rawValue
        }
        let firsts = lively.map(best).filter { !$0.isEmpty }, all = firsts.map { $0[0] } + firsts.flatMap { $0.dropFirst() }
        let own = Array(mine.prefix(most - min(all.count, 2))), theirs = Array(all.prefix(most - own.count))
        // They leave the album in turns: this trip's, another's.
        var taken: [AssetID] = [], left = (own[...], theirs[...])
        while !left.0.isEmpty || !left.1.isEmpty {
            if let next = left.0.popFirst() { taken.append(next) }
            if let next = left.1.popFirst() { taken.append(next) }
        }
        return Array(taken.prefix(most))
    }

    /// One photo of the row over the closing titles.
    public enum RowPhoto: Hashable, Sendable {
        /// The start page's large photo (A204), out of which its stage grows again.
        case title
        /// The stop's own, as the film has always shown it.
        case own
        /// Another one: the stop's own is the start page's photo, which lies in the middle already.
        case other(AssetID)
        /// The one that would lie in the middle.
        case middle
    }

    /// Where the start page's photo lies in a row of so many.
    public static func middle(of count: Int) -> Int { count / 2 }

    /// The row with the start page's photo in its middle, no photo twice. `own`: what the film shows of each stop of the row (nil: nobody knows
    /// which it is); `more`: the stop's other photos, the best first.
    public static func row(own: [AssetID?], more: [[AssetID]], title: AssetID) -> [RowPhoto] {
        let middle = middle(of: own.count)
        var taken = Set(own.compactMap { $0 })
        taken.insert(title)
        return own.indices.map { index in
            if index == middle { return .title }
            guard own[index] == title else { return .own }
            if let next = more.indices.contains(index) ? more[index].first(where: { !taken.contains($0) }) : nil {
                taken.insert(next)
                return .other(next)
            }
            return .middle
        }
    }

    /// The best photo the analysis saw a low sun in; else one with a sky, taken while the sun stood low. Wide ones first: the sky fills the
    /// screen while the camera looks up.
    private static func evening(of trip: TravelBookTrip, place: GeoCoordinate?) -> AssetID? {
        func shaped(_ photos: [AssetID]) -> AssetID? {
            photos.first { (1.2...2.4).contains(trip.looks[$0]?.aspect ?? 0) } ?? photos.first { (0.5...2.4).contains(trip.looks[$0]?.aspect ?? 0) }
        }
        let seen = trip.photos.filter { !(trip.looks[$0]?.keywords ?? []).isDisjoint(with: evenings) }
        if let photo = shaped(seen) { return photo }
        guard let place else { return nil }
        return shaped(trip.photos.filter { photo in
            guard let look = trip.looks[photo], let taken = look.taken, !look.keywords.isDisjoint(with: skies) else { return false }
            return (-5.0...7).contains(FilmSolar.position(at: place, taken: taken).elevation)
        })
    }
}
