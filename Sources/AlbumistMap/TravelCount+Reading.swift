import Foundation
import AlbumistCore

/// Where a trip mostly went: the country (or "disputed-<id>") with the most photos on the ground (of two as many the first
/// by code), the town (else country name, else code) with the most, and a disputed area's name. By the photos that still belong
/// to it (`GroundPhoto.isTakenOut`), as its page and the map have it.
struct MainPlace {
    var country: String?
    var place: String?
    var area: String?

    /// A picture loaded five times is one here as well (Z778): Zermatt stood over a trip whose four photos are from Cahors.
    init(_ ground: [GroundPhoto]) {
        var countries: [String: Int] = [:], names: [String: Int] = [:], shots: Set<Int> = []
        for photo in ground where !photo.isTakenOut && !photo.isOffshore && shots.insert(photo.shot).inserted {
            countries[photo.key, default: 0] += 1
            names[photo.town ?? photo.countryName ?? photo.key, default: 0] += 1
        }
        country = countries.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        place = names.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        area = country.flatMap { key in
            guard key.hasPrefix(MapCountries.disputedPrefix) else { return nil }
            return ground.lazy.compactMap { $0.key == key && !$0.isTakenOut ? $0.countryName : nil }.first
        }
    }
}

/// The clocks of one trip's photos, as the map reads them (`TripGeometryBuilder`, rule P17-R3): a photo's own clock
/// (`AssetFacts.timeZone`, else its place's zone); without one the trip's zone, the one most of its photos on the map
/// have (of two as frequent the first by name), else the device's.
struct TripClock {
    private let zones: [TimeZone?]
    private let fallback: TimeZone

    /// `takenOut`: photos that do not vote, as the map does not have them (`TripReading`).
    init(_ list: [AssetFacts], homes: TravelCount.Homes, flights: FlightJudgement, deviceTimeZone: TimeZone, takenOut: Set<AssetID> = []) {
        var known: [String: TimeZone?] = [:]
        var votes: [String: Int] = [:]
        zones = list.map { fact in
            guard let identifier = fact.timeZone?.identifier ?? fact.gpsPlace?.timeZoneIdentifier else { return nil }
            let zone = known[identifier] ?? TimeZone(identifier: identifier)
            known[identifier] = zone
            if zone != nil && !takenOut.contains(fact.id) && Self.isOnTheMap(fact, homes: homes, flights: flights) { votes[identifier, default: 0] += 1 }
            return zone
        }
        let trip = votes.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        fallback = trip.flatMap { known[$0] ?? nil } ?? deviceTimeZone
    }

    /// The local day of the trip's photo number `index`, taken at `date`.
    func day(of index: Int, _ date: Date) -> LocalDay { LocalDay(date, timeZone: zones[index] ?? fallback) }

    /// A photo the map draws (`MapSummary.isDrawn`, none near today's home on any trip): its votes make the trip's zone.
    static func isOnTheMap(_ fact: AssetFacts, homes: TravelCount.Homes, flights: FlightJudgement) -> Bool {
        fact.asset.usableLocation != nil && GroundPhoto.isOnTheGround(fact, homes: homes, fromToday: true, flights: flights)
    }
}
