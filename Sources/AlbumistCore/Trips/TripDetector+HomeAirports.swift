import Foundation

extension TripDetector {
    /// The photos at the airport near home that belong to a trip, as places in the photos.
    struct AtHomeAirport {
        var out: [Int], back: [Int]
        /// At a change of planes: the trip's last photo before them, and they.
        var changes: [(after: Int, photos: [Int])]
        var isEmpty: Bool { out.isEmpty && back.isEmpty && changes.isEmpty }
    }

    /// A trip as places in the photos, for `homeAirports`.
    struct Span {
        /// From its first to its last photo.
        var trip: ClosedRange<Int>
        /// Each run of photos at home between two of its own.
        var atHome: [ClosedRange<Int>] = []
        /// Its photos that would begin a trip of their own had the user not joined them to it, in time order.
        var joins: [Int] = []
        /// Only the user's split parts it from the trip before.
        var isSplitOff = false

        /// The trip before the photos at home `run`, and the one after them. Nothing of a trip the user joined to either: what
        /// `run` shows must not change with it (sixth check of Z391, 23.12.2026).
        func sides(of run: ClosedRange<Int>) -> (before: ClosedRange<Int>, after: ClosedRange<Int>) {
            let next = run.upperBound + 1
            let start = joins.last { $0 < run.lowerBound } ?? trip.lowerBound, end = joins.first { $0 > next }.map { $0 - 1 } ?? trip.upperBound
            return (start...run.lowerBound - 1, next...end)
        }
    }

    /// The photos at the airport near home that belong to each of `trips`: on the way out and back, „Fotos am Flughafen nahe
    /// zu Hause“ (Fuchs 17.12.2026, E30-91 R4). An airport farther from home than the home radius is away from home
    /// already, and its photos are the trip's own.
    ///
    /// On the way out these are the last photos before the trip, as long as each was taken at an airport at home, before a
    /// photo of the trip a flight away (`AirportStay.homeFlightMeters`) at most a day and the flight later (the first
    /// photo after an evening flight often comes the next day), and not sooner than the flight takes: a photo sent from
    /// the airport at home is not the user's way (R5). A photo elsewhere at home ends the row, and so does the user's
    /// split. On the way back the same, mirrored. Between two trips a photo goes to the one nearer in time. No photo of
    /// someone who lives at this airport: there it says nothing about a trip.
    ///
    /// The same where the user changes planes there in the middle of a trip (random library backToBack 13046, Z391): the
    /// photos next to the trip's own before or after them, where the ways from its last photo before and to its first after them
    /// were possible and one of them is a flight. Only where the trip goes on at another place (`farApartMeters`) or the user joined
    /// two trips there: a trip that goes on where it was shows photos sent from home (P1-14, R5). A photo out of the window counts
    /// as a place too: with one on each side they are in no album, as nothing tells them from a drive with a photo sent meanwhile.
    /// Where the user split a trip at a change of planes, each part keeps the photos on its side of the split.
    func homeAirports(of trips: [Span], in photos: [AssetSnapshot], home: HomeReference, breaks: [Date]) -> [AtHomeAirport?] {
        let rows = Rows(photos: photos, home: home, breaks: breaks, farApartMeters: configuration.farApartMeters)
        var found = trips.map { span in
            AtHomeAirport(out: rows.row(beside: span.trip.lowerBound, in: span.trip, step: -1).reversed(),
                          back: rows.row(beside: span.trip.upperBound, in: span.trip, step: 1),
                          changes: span.atHome.compactMap { rows.change($0, in: span) })
        }
        let unsplit = Rows(photos: photos, home: home, breaks: [], farApartMeters: configuration.farApartMeters)
        for later in found.indices.dropFirst() where trips[later].isSplitOff {
            let earlier = later - 1, last = trips[earlier].trip.upperBound, first = trips[later].trip.lowerBound
            let whole = Span(trip: trips[earlier].trip.lowerBound...trips[later].trip.upperBound, joins: trips[earlier].joins + trips[later].joins)
            guard first - last > 1, let split = breaks.first(where: { $0 > photos[last].creationDate! && $0 <= photos[first].creationDate! }),
                  let change = unsplit.change(last + 1...first - 1, in: whole) else { continue }
            found[earlier].back = Set(found[earlier].back).union(change.photos.filter { photos[$0].creationDate! < split }).sorted()
            found[later].out = Set(found[later].out).union(change.photos.filter { photos[$0].creationDate! >= split }).sorted()
        }
        for later in found.indices.dropFirst() {
            let earlier = later - 1
            let both = Set(found[earlier].back).intersection(found[later].out)
            guard !both.isEmpty else { continue }
            let end = photos[trips[earlier].trip.upperBound].creationDate!, start = photos[trips[later].trip.lowerBound].creationDate!
            let backs = both.filter { index in
                let date = photos[index].creationDate!
                return date.timeIntervalSince(end) <= start.timeIntervalSince(date)
            }
            found[earlier].back.removeAll { both.contains($0) && !backs.contains($0) }
            found[later].out.removeAll { backs.contains($0) }
        }
        return found.map { $0.isEmpty ? nil : $0 }
    }

    /// Which photos next to a trip's own, all at home, show its way through the airport near home (`homeAirports`).
    private struct Rows {
        let photos: [AssetSnapshot], home: HomeReference, breaks: [Date], farApartMeters: Double
        /// A day and the flight to the other side of the world.
        static let longestWay = AirportStay.seconds + TripDetector.minimumTravelTime(meters: 20_040_000)

        func distance(_ a: Int, _ b: Int) -> Double { GeoMath.distance(photos[a].usableLocation!, photos[b].usableLocation!) }
        func seconds(_ a: Int, _ b: Int) -> TimeInterval { abs(photos[a].creationDate!.timeIntervalSince(photos[b].creationDate!)) }
        func isAtHome(_ index: Int) -> Bool { home.isAtHome(photos[index].usableLocation!, at: photos[index].creationDate!) }

        func isAtHomeAirport(_ index: Int) -> Bool {
            let date = photos[index].creationDate!, coordinate = photos[index].usableLocation!
            guard home.isAtHome(coordinate, at: date), let airport = Airports.airport(at: coordinate) else { return false }
            let toAirport = GeoMath.distance(coordinate, Airports.all[airport])
            return home.referenceCenters(at: date).allSatisfy {
                Airports.airport(at: $0) != airport && GeoMath.distance($0, coordinate) > toAirport
            }
        }

        /// The photo of the trip a flight away from the photo `index` at the airport, the nearest to `edge`, its first (`step`
        /// -1) or last photo (`step` 1). Nil when there is none that a day and the longest flight reach.
        func aFlightAway(from index: Int, beside edge: Int, in trip: ClosedRange<Int>, step: Int) -> Int? {
            var far = edge
            while distance(far, index) < AirportStay.homeFlightMeters || isAtHome(far) {
                far -= step
                guard trip.contains(far), seconds(far, index) <= Self.longestWay else { return nil }
            }
            return far
        }

        /// The trip's own photo next to the photo `index` at the airport: the nearest to `edge`, its last photo before (`step` 1) or
        /// its first after the airport (`step` -1). Not one at the same airport beyond the home radius, which Munich's lies on.
        func stop(from index: Int, beside edge: Int, in trip: ClosedRange<Int>, step: Int) -> Int {
            stride(from: edge, through: step > 0 ? trip.lowerBound : trip.upperBound, by: -step)
                .first { !isAtHome($0) && distance($0, index) > AirportStay.onePlaceMeters } ?? edge
        }

        /// The row of such photos next to `edge`, the trip's first (`step` -1) or last photo (`step` 1), nearest first.
        func row(beside edge: Int, in trip: ClosedRange<Int>, step: Int) -> [Int] {
            guard photos.indices.contains(edge + step), isAtHomeAirport(edge + step) else { return [] }
            let from = photos[edge + step].usableLocation!
            guard let far = aFlightAway(from: edge + step, beside: edge, in: trip, step: step) else { return [] }
            let flight = TripDetector.minimumTravelTime(meters: GeoMath.distance(photos[far].usableLocation!, from))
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

        /// The photos of `run`, all at home between two photos of the trip, that show a change of planes. Where only the user holds the
        /// trip together they are those both trips had on their own.
        func change(_ run: ClosedRange<Int>, in span: Span) -> (after: Int, photos: [Int])? {
            let (before, after) = span.sides(of: run)
            let rows = Set(row(beside: before.upperBound, in: before, step: 1) + row(beside: after.lowerBound, in: after, step: -1)).sorted()
            guard let first = rows.first, let last = rows.last else { return nil }
            if span.joins.contains(after.lowerBound) { return (before.upperBound, rows) }
            let from = stop(from: first, beside: before.upperBound, in: before, step: 1), to = stop(from: last, beside: after.lowerBound, in: after, step: -1)
            guard distance(from, to) >= farApartMeters, max(distance(from, first), distance(to, last)) >= AirportStay.homeFlightMeters else { return nil }
            let there = rows.filter { index in
                [from, to].allSatisfy { seconds($0, index) >= TripDetector.minimumTravelTime(meters: distance($0, index)) }
            }
            return there.isEmpty ? nil : (before.upperBound, there)
        }
    }
}
