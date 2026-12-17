import Foundation

/// A place a stay away was at, from the first to the last photo of its days there.
public struct StayPlace: Hashable, Sendable, Codable {
    public var center: GeoCoordinate
    public var start: Date
    public var end: Date
}

extension RecurringPlaces {
    /// Where a stay mostly was: one point per day (`GeoMath.dayPoint`: where most of the day's
    /// photos were), then the centre of the day points that have the most other days within
    /// `radius`. A day trip from the holiday flat does not move the place; a road trip gets its
    /// longest stop.
    public static func mainPlace(of photos: [(date: Date, coordinate: GeoCoordinate)], calendar: Calendar,
                                 radius: Double = RecurringPlaceAnswers.matchRadiusMeters) -> GeoCoordinate? {
        places(of: photos, calendar: calendar, radius: radius, apart: .infinity).first?.center
    }

    /// The destinations of a stay: first where it mostly was (`mainPlace`), then, by the days there, each further place
    /// of at least one day (where most of the day's photos were) that is at least `apart` from every destination before
    /// it, as „zwei weit entfernte Ziele“ are (E30-69, `TripDetector.Configuration.farApartMeters`). A place that close
    /// to a destination is part of it, like the day trip from the holiday flat; the days at one place count once,
    /// however often the stay comes back to it (E30-73: no fragments counted up). Each place runs from the first to the
    /// last photo of the stay within `radius` of it: an arrival in the evening of a day mostly elsewhere counts from that
    /// evening (Fable review of Z266, K1).
    public static func places(of photos: [(date: Date, coordinate: GeoCoordinate)], calendar: Calendar,
                              radius: Double = RecurringPlaceAnswers.matchRadiusMeters, apart: Double) -> [StayPlace] {
        guard !photos.isEmpty else { return [] }
        var perDay: [Date: [(date: Date, coordinate: GeoCoordinate)]] = [:]
        for photo in photos { perDay[calendar.startOfDay(for: photo.date), default: []].append(photo) }
        // The day's point as in the home detection (`GeoMath.dayPoint`): a sample over the whole
        // day in time order, not its first 15 photos (review 18.11.2026, G1-02).
        let days = perDay.keys.sorted().map { day in
            perDay[day]!.sorted {
                ($0.date, $0.coordinate.latitude, $0.coordinate.longitude) < ($1.date, $1.coordinate.latitude, $1.coordinate.longitude)
            }
        }
        let points = days.map { day in GeoMath.dayPoint(day.map(\.coordinate)) ?? day[0].coordinate }
        func near(_ other: Int, _ day: Int) -> Bool { GeoMath.distance(points[other], points[day]) <= radius }
        // How many days left lie around each day, as counts (a stay of years at one place would make lists of
        // neighbours millions long, Fable K2): the square of the days once, then once more for each day taken.
        var around = points.indices.map { day in points.indices.reduce(0) { near($1, day) ? $0 + 1 : $0 } }
        var left = Array(repeating: true, count: points.count)
        var places: [StayPlace] = []
        while true {
            // The day with the most days left around it, the earliest of equals.
            var best: Int?
            for day in points.indices where left[day] && (best.map { around[day] > around[$0] } ?? true) { best = day }
            guard let chosen = best else { break }
            let members = points.indices.filter { left[$0] && near($0, chosen) }
            for day in members { left[day] = false }
            for day in members { for other in points.indices where left[other] && near(day, other) { around[other] -= 1 } }
            let center = GeoMath.centroid(members.map { points[$0] }) ?? points[chosen]
            if places.allSatisfy({ GeoMath.distance($0.center, center) >= apart }) {
                let there = photos.filter { GeoMath.distance($0.coordinate, center) <= radius }.map(\.date)
                places.append(StayPlace(center: center, start: there.min() ?? days[members[0]][0].date,
                                        end: there.max() ?? days[members[members.count - 1]].last!.date))
            }
            if apart == .infinity { break }
        }
        return places
    }
}

extension RecurringPlaceReport {
    /// Whether the question is about the place the trip mostly was at („Bist du hier öfter?“); otherwise about another
    /// of its destinations, at least `TripDetector.Configuration.farApartMeters` away, which the card names (Z266).
    /// The center of a place moves a little with each stay there, hence twice its radius.
    public func isMainPlace(_ candidate: RecurringPlaceCandidate, ofTrip id: AlbumistID) -> Bool {
        tripPlaces[id].map { GeoMath.distance($0, candidate.center) <= 2 * RecurringPlaceAnswers.matchRadiusMeters } ?? true
    }

    /// The question about the place a suggestion mostly was at („hier“): on a trip only the one about its main place,
    /// never one about another of its destinations (Z266); on an album of several trips `question(for:tripOf:)`.
    public func questionHere(for proposal: AlbumProposal, tripOf: (AssetID) -> AlbumistID?) -> RecurringPlaceCandidate? {
        guard proposal.kind == .trip else { return question(for: proposal, tripOf: tripOf) }
        return candidates.first { $0.tripIDs.contains(proposal.id) && isMainPlace($0, ofTrip: proposal.id) }
    }

    /// The place „Keine Reise, hier bin ich öfter“ marks: the place of the question about where the suggestion mostly
    /// was, else that place itself (`place(for:tripOf:)`). Never another destination of the trip, whatever its card asks
    /// or was answered (Fable review of Z266, S1: after „Nein“ to Barcelona on a trip mostly in New York, „Keine Reise“
    /// marked Barcelona).
    public func placeToMark(for proposal: AlbumProposal, tripOf: (AssetID) -> AlbumistID?) -> GeoCoordinate? {
        questionHere(for: proposal, tripOf: tripOf)?.center ?? place(for: proposal, tripOf: tripOf)
    }
}
