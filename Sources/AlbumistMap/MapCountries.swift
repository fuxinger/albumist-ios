import Foundation
import AlbumistCore

/// The visited countries of "Deine Welt" and the towns counted beside them (concept §5, "Länder"
/// and "Städte": as the travel atlas counts them today, `TravelAtlas.compute`). Two differences
/// to the atlas: a place counts only when it comes from GPS (`AssetFacts.gpsPlace`, never a place
/// guessed from the picture), and only photos on the ground count (`FlightJudgement`: none taken
/// in flight or maybe taken in flight; concept §5: "Flugzeugfotos zählen nicht").
public enum MapCountries {
    /// The countries with at least `minimumPhotos` photos on the ground, first visit order (then
    /// code). `airborne` and `maybeInFlight`: the photos taken in flight and maybe taken in flight
    /// (`FlightJudgement`), which count for nothing.
    ///
    /// - A photo counts for the ISO code of its GPS place. A disputed area has no code (decision
    ///   18.11.2026), so its photos make no country; a code always wins over an area, as in the
    ///   atlas (`TravelAtlas.countryKey`).
    /// - A photo listed twice (the same asset id) counts once, so a duplicated single photo can
    ///   never reach the minimum (concept §5: one wrong photo makes no country).
    /// - `firstVisit` is the earliest dated photo there. A country whose photos all lack a date is
    ///   left out: it has no first visit, so it could get no year on its stamp, no place in the
    ///   time travel and no ordinal for "Neues Land". (The atlas counts it, sorted last; PhotoKit
    ///   almost always dates a photo, so this is a damaged library, where showing less is safer
    ///   than showing a made-up year.)
    /// - `firstVisitYear`: the Gregorian year of `firstVisit` on the clock where that photo was
    ///   taken (`AssetFacts.timeZone`, else the zone of its GPS place, else `timeZone`, the
    ///   device's), as the app's albums, a trip's days (`TripGeometry.build`) and every year of
    ///   the map count it (`MapYears.compute`): a first visit on New Year's Eve in New York is one
    ///   of the old year wherever the iPhone is.
    /// - `tripIDs`: the trips (`AssetFacts.tripID`) with at least one counted photo there, ordered
    ///   by their start in `tripStarts`, then id; a trip missing from `tripStarts` comes last.
    public static func compute(facts: [AssetFacts], airborne: Set<AssetID>, maybeInFlight: Set<AssetID> = [], tripStarts: [AlbumistID: Date],
                               minimumPhotos: Int = MapSummary.minimumPhotosPerCountry, timeZone: TimeZone = .current) -> [MapCountry] {
        // The tallies by code; photos come mostly in runs in one country, so the last one's tally
        // is at hand without a look-up.
        var tallies: [Tally] = [], codes: [String] = [], index: [String: Int] = [:]
        var last: (code: String, tally: Int)?
        let leftOut = notOnTheGround(airborne, maybeInFlight)
        for fact in facts {
            guard let code = isoCode(fact.gpsPlace?.isoCountryCode), !leftOut.contains(fact.id) else { continue }
            let tally: Int
            if let last, last.code == code {
                tally = last.tally
            } else if let known = index[code] {
                tally = known
            } else {
                tally = tallies.count
                index[code] = tally
                tallies.append(Tally())
                codes.append(code)
            }
            tallies[tally].add(fact)
            last = (code, tally)
        }
        let countries = zip(codes, tallies).compactMap { code, tally -> MapCountry? in
            guard tally.photos.count >= minimumPhotos, let firstVisit = tally.firstVisit else { return nil }
            let trips = tally.trips.sorted { a, b in
                (tripStarts[a] ?? .distantFuture, a.rawValue) < (tripStarts[b] ?? .distantFuture, b.rawValue)
            }
            let clock = TimeZone(identifier: tally.firstVisitZone) ?? timeZone
            return MapCountry(code: code, firstVisit: firstVisit, firstVisitYear: LocalDay(firstVisit, timeZone: clock).year,
                              photoCount: tally.photos.count, tripIDs: trips,
                              isState: WorldStates.isState(code), continent: Continent.forCountryCode(code),
                              region: WorldRegion.of(countryCode: code))
        }
        return inFirstVisitOrder(countries)
    }

    /// One country's photos, first visit and trips, as `compute` counts them.
    private struct Tally {
        var photos = Set<AssetID>()
        var firstVisit: Date?
        /// The clock of the first visit's photo (`clock(of:)`); "": `timeZone`.
        var firstVisitZone = ""
        var trips = Set<AlbumistID>()
        /// The trip last inserted: photos of a trip come mostly in a run.
        var lastTrip: AlbumistID?

        mutating func add(_ fact: AssetFacts) {
            photos.insert(fact.id)
            // A later photo changes nothing, whatever its clock: naming the clock only when
            // it may decide keeps it out of the loop over every photo.
            if let date = fact.asset.creationDate, firstVisit.map({ date <= $0 }) ?? true {
                // The earlier photo, or of two at the same moment the one whose clock comes
                // first by name, so the order of the facts never changes the year.
                let zone = MapCountries.clock(of: fact)
                if firstVisit.map({ (date, zone) < ($0, firstVisitZone) }) ?? true {
                    firstVisit = date
                    firstVisitZone = zone
                }
            }
            // A photo at the airport at home belongs to a trip elsewhere (`Trip.homeAirport`).
            if !fact.atHome, let trip = fact.tripID, trip != lastTrip {
                trips.insert(trip)
                lastTrip = trip
            }
        }
    }

    /// The identifier of the clock a photo was taken on: its own (`AssetFacts.timeZone`), else
    /// its GPS place's zone, as `TripGeometry.build` dates its day; "" when neither is known.
    static func clock(of fact: AssetFacts) -> String {
        fact.timeZone?.identifier ?? fact.gpsPlace?.timeZoneIdentifier ?? ""
    }

    /// Distinct towns, as the atlas counts them: a town is its country key and its name, so
    /// "Frankfurt" in Germany and in the US are two, and towns in a disputed area count (keyed by
    /// the area, decision 18.11.2026 and the second review of 752ba07). GPS places only, of photos
    /// on the ground (`compute`): a single photo makes a town, so one window photo over a town
    /// would.
    public static func cityCount(facts: [AssetFacts], airborne: Set<AssetID>, maybeInFlight: Set<AssetID> = []) -> Int {
        struct Town: Hashable {
            var country: String
            var name: String
        }
        var towns = Set<Town>()
        // Photos come mostly in runs at one town: one already counted needs no look at the set.
        var last: Town?
        let leftOut = notOnTheGround(airborne, maybeInFlight)
        for fact in facts {
            guard let place = fact.gpsPlace, let town = place.locality, !town.isEmpty, let country = countryKey(of: place) else { continue }
            if let last, last.name == town, last.country == country { continue }
            guard !leftOut.contains(fact.id) else { continue }
            let key = Town(country: country, name: town)
            towns.insert(key)
            last = key
        }
        return towns.count
    }

    /// The photos that count for nothing, in one set: one look-up per photo.
    static func notOnTheGround(_ airborne: Set<AssetID>, _ maybeInFlight: Set<AssetID>) -> Set<AssetID> {
        maybeInFlight.isEmpty ? airborne : airborne.union(maybeInFlight)
    }

    /// `countries` by first visit, then code: the order of the passport's stamps, of "Neu: …" and
    /// of the ordinals of "Neues Land". A total order, whatever order they come in.
    static func inFirstVisitOrder(_ countries: [MapCountry]) -> [MapCountry] {
        countries.sorted { ($0.firstVisit, $0.code) < ($1.firstVisit, $1.code) }
    }

    /// The prefix of a disputed area's key, as the atlas writes it (`TravelAtlas.disputedPrefix`).
    static let disputedPrefix = "disputed-"

    /// A place's country code, or "disputed-<id>" in a disputed area (no code there), as the
    /// atlas keys it (`TravelAtlas.countryKey`).
    static func countryKey(of place: PlaceComponents) -> String? {
        if let code = isoCode(place.isoCountryCode) { return code }
        guard let area = place.disputedArea, !area.isEmpty else { return nil }
        return disputedPrefix + area
    }

    /// An ISO code in upper case (a place made through `PlaceComponents.init` already has it so,
    /// a decoded one may not), or `nil` for no code, an empty one or a disputed area's key.
    static func isoCode(_ code: String?) -> String? {
        guard let code, !code.isEmpty, !code.hasPrefix(disputedPrefix) else { return nil }
        return code.utf8.contains(where: { (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) }) ? code.uppercased() : code
    }
}
