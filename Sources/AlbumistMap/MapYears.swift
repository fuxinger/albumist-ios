import Foundation
import AlbumistCore

/// The years of the time travel and of the first look's waves (concept §3, moments 1 and 5;
/// §4.6 and §4.7).
public enum MapYears {
    /// Every year from the first trip's to `year` (the year of `MapSummary.computedAt`), years
    /// without a trip included, oldest first; no trips: none.
    ///
    /// A trip belongs to the year of its first local day (`TripGeometry.firstDay`, on the clock
    /// where its first photo was taken, as the app's albums count days), a country to the year
    /// of its first visit (`MapCountry.firstVisitYear`, the same clock). So the time travel, the
    /// numbers' "seit 2011", the arcs' and pins' years, the stamps and the postcard all count a
    /// trip in the same year, and it is the year the user remembers: a trip that starts on New
    /// Year's Eve in New York is one of the old year, wherever the iPhone is now. It counts in
    /// that year with all its days, photos and kilometres, even when it lasts into January.
    /// These are Gregorian years whatever calendar the device uses (`LocalDay`).
    ///
    /// - `newCountries`: first visited in the year (`MapCountry.firstVisitYear`), first
    ///   visit order.
    /// - `countriesSoFar`: first visited up to the end of the year, including countries visited
    ///   before the first trip (the home country from everyday photos).
    /// - `tripsSoFar`: trips started up to the end of the year.
    /// - `daysAway`, `photoCount`, `metersTraveled`: the year's trips added up (`TripGeometry.days`,
    ///   `TripGeometry.photoCount`, `TripStats.metersTraveled`).
    /// Trips and countries dated after `year` (a camera clock set wrong) are in no year; when even
    /// the first trip is, there are no years.
    public static func compute(trips: [MapTrip], countries: [MapCountry], through year: Int) -> [MapYear] {
        let trips = chronological(trips)
        let tripYears = trips.map(\.geometry.firstDay.year)
        guard let first = tripYears.min(), first <= year else { return [] }
        // Indices into `trips` per year, oldest first.
        var tripsOfYear: [Int: [Int]] = [:]
        for (index, tripYear) in tripYears.enumerated() where tripYear <= year { tripsOfYear[tripYear, default: []].append(index) }
        var newOfYear: [Int: [String]] = [:]
        var countriesSoFar = 0
        for country in MapCountries.inFirstVisitOrder(countries) {
            let visitYear = country.firstVisitYear
            if visitYear < first { countriesSoFar += 1 } else { newOfYear[visitYear, default: []].append(country.code) }
        }
        var years: [MapYear] = []
        years.reserveCapacity(year - first + 1)
        var tripsSoFar = 0
        for y in first...year {
            var entry = MapYear(year: y, tripIDs: [], newCountries: newOfYear[y] ?? [], countriesSoFar: 0, tripsSoFar: 0, daysAway: 0,
                                photoCount: 0, metersTraveled: 0)
            for index in tripsOfYear[y] ?? [] {
                let trip = trips[index]
                entry.tripIDs.append(trip.id)
                entry.daysAway += trip.geometry.days
                entry.photoCount += trip.geometry.photoCount
                entry.metersTraveled += TripStats.finiteMeters(trip.stats.metersTraveled)
            }
            tripsSoFar += entry.tripIDs.count
            countriesSoFar += entry.newCountries.count
            entry.tripsSoFar = tripsSoFar
            entry.countriesSoFar = countriesSoFar
            years.append(entry)
        }
        return years
    }

    // MARK: Helpers

    /// `trips` by start, then id: a total order, whatever order they come in, so sums of their
    /// kilometres come out the same to the last digit and ties are broken the same way.
    static func chronological(_ trips: [MapTrip]) -> [MapTrip] {
        // Sorted by index on keys taken once, so the comparisons do not copy whole trips.
        let keys = trips.map { ($0.geometry.start, $0.id.rawValue) }
        return trips.indices.sorted { keys[$0] < keys[$1] }.map { trips[$0] }
    }
}
