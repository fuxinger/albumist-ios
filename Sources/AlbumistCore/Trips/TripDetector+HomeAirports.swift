import Foundation

extension TripDetector {
    /// The photos at the airport near home that belong to each of `trips` (the places of its first and last photo in
    /// `photos`): on the way out and back, „Fotos am Flughafen nahe zu Hause“ (Fuchs 17.12.2026, E30-91 R4). An airport
    /// farther from home than the home radius is away from home already, and its photos are the trip's own.
    ///
    /// On the way out these are the last photos before the trip, as long as each was taken at an airport at home, before a
    /// photo of the trip a flight away (`AirportStay.homeFlightMeters`) at most a day and the flight later (the first
    /// photo after an evening flight often comes the next day), and not sooner than the flight takes: a photo sent from
    /// the airport at home is not the user's way (R5). A photo elsewhere at home ends the row, and so does the user's
    /// split. On the way back the same, mirrored. Between two trips a photo goes to the one nearer in time. No photo of
    /// someone who lives at this airport: there it says nothing about a trip.
    func homeAirports(of trips: [ClosedRange<Int>], in photos: [AssetSnapshot], home: HomeReference,
                      breaks: [Date]) -> [(out: [Int], back: [Int])?] {
        func isAtHomeAirport(_ index: Int) -> Bool {
            let date = photos[index].creationDate!, coordinate = photos[index].usableLocation!
            guard home.isAtHome(coordinate, at: date), let airport = Airports.airport(at: coordinate) else { return false }
            let toAirport = GeoMath.distance(coordinate, Airports.all[airport])
            return home.referenceCenters(at: date).allSatisfy {
                Airports.airport(at: $0) != airport && GeoMath.distance($0, coordinate) > toAirport
            }
        }
        /// The row of such photos next to `edge`, the trip's first (`step` -1) or last photo (`step` 1), nearest first.
        func row(beside edge: Int, in trip: ClosedRange<Int>, step: Int) -> [Int] {
            guard photos.indices.contains(edge + step), isAtHomeAirport(edge + step) else { return [] }
            let from = photos[edge + step].usableLocation!
            var far = edge
            while GeoMath.distance(photos[far].usableLocation!, from) < AirportStay.homeFlightMeters {
                far -= step
                guard trip.contains(far) else { return [] }
            }
            let flight = Self.minimumTravelTime(meters: GeoMath.distance(photos[far].usableLocation!, from))
            var row: [Int] = []
            var next = edge + step
            while photos.indices.contains(next), isAtHomeAirport(next) {
                let date = photos[next].creationDate!, inner = photos[next - step].creationDate!
                let way = abs(photos[far].creationDate!.timeIntervalSince(date))
                guard way >= flight, way <= flight + AirportStay.seconds,
                      !breaks.contains(where: { $0 > min(date, inner) && $0 <= max(date, inner) }) else { break }
                row.append(next)
                next += step
            }
            return row
        }
        var found = trips.map { trip in
            (out: Array(row(beside: trip.lowerBound, in: trip, step: -1).reversed()), back: row(beside: trip.upperBound, in: trip, step: 1))
        }
        for later in found.indices.dropFirst() {
            let earlier = later - 1
            let both = Set(found[earlier].back).intersection(found[later].out)
            guard !both.isEmpty else { continue }
            let end = photos[trips[earlier].upperBound].creationDate!, start = photos[trips[later].lowerBound].creationDate!
            let backs = both.filter { index in
                let date = photos[index].creationDate!
                return date.timeIntervalSince(end) <= start.timeIntervalSince(date)
            }
            found[earlier].back.removeAll { both.contains($0) && !backs.contains($0) }
            found[later].out.removeAll { backs.contains($0) }
        }
        return found.map { $0.out.isEmpty && $0.back.isEmpty ? nil : $0 }
    }
}
