import Foundation
import AlbumistCore

extension TravelCount {
    /// The trips of `input` that visited nothing abroad but airports (`TripReading.isOnlyAtAirports`), each with its photos that
    /// count for no place: „Land und Stadt nicht besucht, kein Stadtalbum“, also again and again (Fuchs 22.12.2026, E30-106
    /// rule 5). The suggestions take them from here (`AnalysisSnapshot.airportStays`), so that they and the count judge the
    /// same photos in the same way: with their own look at every photo with a place, a photo out of the window or at the
    /// airport one flew from gave the town an album from the third visit on (BEFUNDE Z389).
    ///
    /// Photos in the home country stay out of the set: they are at a place there like any other. On a trip that stayed within
    /// the home country, by its photos on the ground, all are in it.
    ///
    /// Every stored trip is judged, whatever `countedTrips` says: which are suggested is not known yet. The photos are
    /// judged for flights only when some trip has a photo at an airport.
    public static func airportStays(_ input: TravelCountInput) -> [AlbumistID: AirportHours] {
        let near = tripsWithAnAirport(input)
        guard !near.isEmpty else { return [:] }
        let facts = MapSummary.uniqueFacts(input.facts)
        let flights = AirborneFilter.judge(facts.map(\.asset), altitudes: input.altitudes)
        var candidates = input
        candidates.trips = input.trips.filter { near.contains($0.id) }
        let homes = Homes(input: candidates, facts: facts)
        let members = Dictionary(grouping: facts.lazy.filter { $0.tripID.map(near.contains) ?? false }, by: \.tripID)
        var stays: [AlbumistID: AirportHours] = [:]
        for trip in candidates.trips where stays[trip.id] == nil {
            guard let list = members[trip.id] else { continue }
            let reading = TripReading(list, homes: homes, fromToday: homes.isFromToday(trip.id), flights: flights,
                                      deviceTimeZone: input.deviceTimeZone)
            // A country the user counts all the same is a visit (`countedTransfers`).
            guard reading.stops.allSatisfy({ $0.key.map { !input.countedTransfers.contains($0) } ?? true }),
                  reading.isOnlyAtAirports(trip: trip.id, homes: homes, rules: input.rules) else { continue }
            let home = homes.countries(of: trip.id)
            let withinHome = reading.stops.allSatisfy { $0.key.map(home.contains) ?? false }
            let photos = list.filter { fact in
                guard !fact.atHome, fact.asset.usableLocation != nil else { return false }
                return withinHome || fact.gpsPlace.flatMap(MapCountries.countryKey(of:)).map { !home.contains($0) } ?? true
            }
            let atAirports = reading.stops.count { input.rules.isAtAirport($0.coordinate, alone: true) }
            stays[trip.id] = AirportHours(photos: Set(photos.map(\.id)), isMostOfTheTrip: 2 * atAirports >= reading.stops.count)
        }
        return stays
    }

    /// The trips with a photo within `Rules.aloneMeters` of an airport: no other can be one of a few hours there. With no
    /// airport within `Rules.airportMeters` of a photo, there is none that near to the photos around it, and most photos
    /// need no look at the airports.
    private static func tripsWithAnAirport(_ input: TravelCountInput) -> Set<AlbumistID> {
        let rules = input.rules, clear = rules.airportMeters - rules.aloneMeters
        var near = Set<AlbumistID>(), noAirport: GeoCoordinate?
        for fact in input.facts {
            guard let trip = fact.tripID, let place = fact.asset.usableLocation, !near.contains(trip) else { continue }
            if let noAirport, GeoMath.distance(noAirport, place) <= clear { continue }
            if rules.isAtAirport(place, alone: true) {
                near.insert(trip)
            } else if !rules.isAtAirport(place, alone: false) {
                noAirport = place
            }
        }
        return near
    }
}

extension TripReading {
    /// Whether the trip visited nothing abroad but airports: no country counts on it, as every stay abroad was a change of planes
    /// (`isTransfer`). Where its photos in the home country were taken does not matter, as in the count: one on the way
    /// through the next town gave the town at the airport an album. A trip within the home country: all of it a few hours at
    /// one airport. For the suggestions (`TravelCount.airportStays`).
    func isOnlyAtAirports(trip: AlbumistID, homes: TravelCount.Homes, rules: TravelCount.Rules) -> Bool {
        let home = homes.countries(of: trip), keys = Set(stops.map(\.key))
        let abroad = keys.filter { key in key.map { !home.contains($0) } ?? true }
        guard !abroad.isEmpty else { return keys.count == 1 && stops[0].key.map { isTransfer($0, trip: trip, homes: homes, rules: rules) } ?? false }
        return abroad.allSatisfy { key in key.map { isTransfer($0, trip: trip, homes: homes, rules: rules) } ?? false }
    }

    /// A trip within the home country that was nothing but a few hours at an airport: the town there is not visited either,
    /// though the home country never appears as a change of planes (E30-106 rule 5: „Land und Stadt nicht besucht“).
    func isWithinHomeAtAnAirport(trip: AlbumistID, homes: TravelCount.Homes, rules: TravelCount.Rules) -> Bool {
        let home = homes.countries(of: trip)
        return ground.allSatisfy { home.contains($0.key) } && isOnlyAtAirports(trip: trip, homes: homes, rules: rules)
    }
}
