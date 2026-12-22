import Foundation
import AlbumistCore

extension TravelCount {
    /// The trips of `input` that were nothing but hours at airports (`TripReading.isOnlyAtAirports`), each with its photos
    /// that count for no place: „Land und Stadt nicht besucht, kein Stadtalbum“, also again and again (Fuchs 22.12.2026,
    /// E30-106 rule 5). The suggestions take them from here (`AnalysisSnapshot.airportStays`), so that they and the count
    /// judge the same photos in the same way: with their own look at every photo with a place, a photo out of the window or
    /// at the airport one flew from gave the town an album from the third visit on (BEFUNDE Z389).
    ///
    /// Photos in the home country stay out of the set: the airport one flew from is a place there like any other. On a trip
    /// within the home country all are in it.
    ///
    /// Every stored trip is judged, whatever `countedTrips` says: which are suggested is not known yet. The photos are
    /// judged for flights only when some trip has a photo at an airport.
    public static func airportStays(_ input: TravelCountInput) -> [AlbumistID: Set<AssetID>] {
        let near = tripsWithAnAirport(input)
        guard !near.isEmpty else { return [:] }
        let facts = MapSummary.uniqueFacts(input.facts)
        let flights = AirborneFilter.judge(facts.map(\.asset), altitudes: input.altitudes)
        var candidates = input
        candidates.trips = input.trips.filter { near.contains($0.id) }
        let homes = Homes(input: candidates, facts: facts)
        let members = Dictionary(grouping: facts.lazy.filter { $0.tripID.map(near.contains) ?? false }, by: \.tripID)
        var stays: [AlbumistID: Set<AssetID>] = [:]
        for trip in candidates.trips where stays[trip.id] == nil {
            guard let list = members[trip.id] else { continue }
            let reading = TripReading(list, homes: homes, fromToday: homes.isFromToday(trip.id), flights: flights,
                                      deviceTimeZone: input.deviceTimeZone)
            guard reading.isOnlyAtAirports(trip: trip.id, homes: homes, rules: input.rules) else { continue }
            let located = list.filter { !$0.atHome && $0.asset.usableLocation != nil }, home = homes.countries(of: trip.id)
            let abroad = located.filter { fact in fact.gpsPlace.flatMap(MapCountries.countryKey(of:)).map { !home.contains($0) } ?? true }
            stays[trip.id] = Set((abroad.isEmpty ? located : abroad).map(\.id))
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
