import Foundation

/// Looks for the journey's photos (A195): hands out the candidates of the years (`JourneyPlan`) in turns and takes what the image
/// recognition said about each, until every year has its five or none are left. Only about one travel photo in seven may be shown
/// (`JourneyScenery`), so it goes on per year for as long as it needs, up to a limit, instead of a fixed number each.
///
/// First one photo for every year, then the oldest years are filled up: the flight begins as soon as there is enough to begin with,
/// and the later years are ready by the time it gets there.
public struct JourneySearch: Sendable {
    /// In the first round so many photos are looked at per year before the others have their turn.
    static let firstRound = 16
    /// The first year waits for so many photos before the flight begins, so that it does not stand there alone.
    static let firstStopPhotos = 3

    private struct Found: Sendable {
        var photo: TimeJourney.Photo
        var rank: Double
        var order: Int
    }

    private struct Entry: Sendable {
        var year: Int
        var places: [TimeJourney.Place]
        var candidates: [AssetSnapshot]
        /// Candidates handed out so far, and those not answered yet.
        var asked = 0
        var open = 0
        /// Answers that came before one of an earlier candidate, by their place in `candidates`; `taken`: those before it are counted.
        var early: [Int: Double?] = [:]
        var taken = 0
        var found: [Found] = []

        var isFull: Bool { found.count >= TimeJourney.photosPerStop }
        var isDone: Bool { isFull || asked >= candidates.count }
        func needsFirst(_ limit: Int) -> Bool { found.isEmpty && asked < min(limit, candidates.count) }
    }

    private var years: [Entry]
    private var placeOf: [AssetID: (year: Int, candidate: Int)] = [:]
    /// Set once the journey can begin: no year joins after that, as the flight would have passed it.
    private var stops: Set<Int>?

    public init(_ plan: JourneyPlan) {
        years = plan.isWorthwhile ? plan.years.map { Entry(year: $0.year, places: $0.places, candidates: $0.candidates) } : []
        for (index, entry) in years.enumerated() {
            for (candidate, photo) in entry.candidates.enumerated() { placeOf[photo.id] = (index, candidate) }
        }
    }

    /// The photos it may ask for (an earlier run may have looked at some already).
    public var candidates: [AssetSnapshot] { years.flatMap(\.candidates) }

    /// The next photo to look at; nil when there is none for now (or none at all: `isOver`).
    public mutating func next() -> AssetSnapshot? {
        guard let index = nextYear() else { return nil }
        let photo = years[index].candidates[years[index].asked]
        years[index].asked += 1
        years[index].open += 1
        return photo
    }

    private func nextYear() -> Int? {
        let usable = years.indices.filter { stops?.contains(years[$0].year) ?? true }
        // One for every year: the one asked least, the oldest of them.
        let waiting = usable.filter { years[$0].needsFirst(Self.firstRound) }
        if let least = waiting.min(by: { (years[$0].asked, $0) < (years[$1].asked, $1) }) { return least }
        // Then the oldest that is not full: of those that have one already, as more are likely there; of those without any first
        // while there are too few years for a journey.
        let open = usable.filter { !years[$0].isDone }
        let withPhotos = open.filter { !years[$0].found.isEmpty }, without = open.filter { years[$0].found.isEmpty }
        let isShort = usable.count { !years[$0].found.isEmpty } < TimeJourney.minimumStops
        let order = isShort ? without + withPhotos : withPhotos + without
        // Those still looked at count half: a lane never waits for them.
        return order.first { years[$0].found.count + years[$0].open / 2 < TimeJourney.photosPerStop } ?? order.first
    }

    /// What came of `photo`: `rank` when it may be shown (`JourneyScenery.rank`), nil when not.
    ///
    /// Several are looked at side by side and answer in any order. They count in the order of the candidates, so a year has the same
    /// photos each time the journey is made, however quick each answer was.
    public mutating func note(_ photo: AssetSnapshot, rank: Double?) {
        guard let (index, candidate) = placeOf[photo.id], candidate >= years[index].taken, candidate < years[index].asked,
              years[index].early[candidate] == nil else { return }
        years[index].open -= 1
        years[index].early[candidate] = .some(rank)
        while let answer = years[index].early.removeValue(forKey: years[index].taken) {
            let taken = years[index].candidates[years[index].taken]
            years[index].taken += 1
            guard let rank = answer, !years[index].isFull else { continue }
            let shown = TimeJourney.Photo(id: taken.id, aspect: Double(taken.pixelWidth) / Double(max(1, taken.pixelHeight)))
            years[index].found.append(Found(photo: shown, rank: rank, order: years[index].found.count))
        }
        if stops == nil, canBegin { stops = Set(years.filter { !$0.found.isEmpty }.map(\.year)) }
    }

    private var canBegin: Bool {
        guard !years.contains(where: { $0.needsFirst(Self.firstRound) || ($0.found.isEmpty && $0.open > 0) }), journeySoFar.isWorthwhile,
              let first = years.first(where: { !$0.found.isEmpty }) else { return false }
        return first.found.count >= Self.firstStopPhotos || first.isDone
    }

    /// The journey as far as it is found, once it can begin; nil before, and when there are too few photos for one.
    public var journey: TimeJourney? { stops == nil ? nil : journeySoFar }

    /// Nothing more to look at.
    public var isOver: Bool {
        years.allSatisfy { entry in
            if let stops, !stops.contains(entry.year) { return true }
            return entry.isDone && entry.open == 0
        }
    }

    private var journeySoFar: TimeJourney {
        TimeJourney(stops: years.compactMap { entry in
            guard !entry.found.isEmpty, stops?.contains(entry.year) ?? true else { return nil }
            let photos = entry.found.sorted { ($0.rank, $1.order) > ($1.rank, $0.order) }.map(\.photo)
            return .init(year: entry.year, places: entry.places, photos: photos)
        })
    }
}
