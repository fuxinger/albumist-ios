#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// How many photos came into the library long after they were taken, and on how many trips that holds for every photo (finding Z274: photos of
/// others that were sent to him become trips of his). It only counts, for the report: no rule of the trips uses it. `PHAsset.addedDate` is the
/// day a photo was added on the device that added it; whether it survives the move to a new iPhone Apple does not say, so the one day on which
/// most of them came is counted too.
struct OwnerArrivals: Equatable, Sendable {
    /// So much later than it was taken is „later“: a camera's photo is there within seconds, one that waited for the internet within a day.
    static let day = 86_400.0
    /// The steps the later ones are counted in, days.
    static let steps = [1, 7, 30, 365]

    struct Trips: Equatable, Sendable {
        /// Every photo of the trip came later.
        var all = 0
        /// At least half of them, some of them, none.
        var half = 0
        var some = 0
        var none = 0
        /// Photos says nothing of some, and all others came later, or it says nothing of any: not to be told.
        var unknown = 0
        /// Of `all`: every photo came on the one day on which most came.
        var allOnTheDay = 0
    }

    private(set) var known = 0
    private(set) var unknown = 0
    /// More than `steps` days after they were taken; each holds the next one.
    private(set) var later = Self.steps.map { _ in 0 }
    /// Added more than a day before they were taken: a date that was changed, or a clock that was wrong.
    private(set) var before = 0
    /// Of those later than a day.
    private(set) var withPlace = 0
    private(set) var fromMessenger = 0
    /// The days on which those came (UTC), and how many came on the one with the most.
    private(set) var days = 0
    private(set) var most = 0
    private(set) var trips = Trips()

    /// `added`: what Photos says, a photo it says nothing of is left out.
    init(_ facts: [AssetFacts], trips: [Trip], added: [AssetID: Date]) {
        var isLater: [AssetID: Bool] = [:], dayOf: [AssetID: Int] = [:]
        for fact in facts {
            guard let taken = fact.asset.creationDate, let came = added[fact.id] else {
                unknown += 1
                continue
            }
            known += 1
            let gap = came.timeIntervalSince(taken)
            if gap < -Self.day { before += 1 }
            later = zip(Self.steps, later).map { gap > Double($0) * Self.day ? $1 + 1 : $1 }
            isLater[fact.id] = gap > Self.day
            guard gap > Self.day else { continue }
            dayOf[fact.id] = Int((came.timeIntervalSince1970 / Self.day).rounded(.down))
            if fact.asset.location != nil { withPlace += 1 }
            if fact.isForwarded { fromMessenger += 1 }
        }
        let came = Dictionary(dayOf.values.map { ($0, 1) }, uniquingKeysWith: +)
        let fullest = came.max { ($0.value, $1.key) < ($1.value, $0.key) }
        (days, most) = (came.count, fullest?.value ?? 0)
        for trip in trips { count(trip.allAssetIDs, isLater: isLater, dayOf: dayOf, theDay: fullest?.key) }
    }

    private mutating func count(_ photos: [AssetID], isLater: [AssetID: Bool], dayOf: [AssetID: Int], theDay: Int?) {
        let said = photos.compactMap { isLater[$0] }, late = said.count { $0 }
        if late == photos.count, !photos.isEmpty {
            trips.all += 1
            if photos.allSatisfy({ dayOf[$0] == theDay }) { trips.allOnTheDay += 1 }
        } else if late == said.count { trips.unknown += 1 } else if late == 0 { trips.none += 1 } else if late * 2 >= said.count {
            trips.half += 1
        } else { trips.some += 1 }
    }

    /// Two lines more for the diagnostic report in the file.
    var lines: [String] {
        let steps = zip(Self.steps, later).map { "\($0) d \($1)" }.joined(separator: ", ")
        return ["photos added later than taken: known \(known), unknown \(unknown), more than \(steps); a day before \(before); of those a day later: "
                    + "with a place \(withPlace), from a messenger \(fromMessenger), on \(days) days, most on one day \(most)",
                "trips of photos added later: all photos \(trips.all) (on the one day \(trips.allOnTheDay)), half or more \(trips.half), some \(trips.some), "
                    + "none \(trips.none), unknown \(trips.unknown)"]
    }
}
#endif
