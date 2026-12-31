import Foundation
import AlbumistCore

extension TravelAtlas {
    /// The atlas from the one count (A159 point 4, `TravelCount`), so the tile on „Reisen“, the atlas, its share picture,
    /// the map and a film's end show the same trips, countries and towns (rule P4-R1). Of all years, or of one (`year`, „Mein
    /// Reisejahr“: the counted trips that began in it, `TravelCount.only(year:)`); then `newCountryCodes` are its countries
    /// whose first trip of all began in that year (Fable B1-W2: a trip over New Year makes its countries new in the year
    /// whose atlas shows it).
    public init(count all: TravelCount, year: Int? = nil) {
        let count = year.map { all.only(year: $0) } ?? all
        self.init()
        countryCodes = count.countryCodes
        stateCount = count.stateCount
        cityCount = count.towns.count
        tripCount = count.trips.count
        sinceYear = count.sinceYear
        longestTripDays = count.longestTrip?.days
        favoriteTripCity = count.favoriteTown
        favoriteTripCover = count.favoriteCover
        firstVisits = Dictionary(count.countries.map { ($0.code, $0.firstVisit.date) }, uniquingKeysWith: min)
        trips = count.trips.compactMap(Self.summary)
        self.year = year
        if let year {
            let tripYears = Dictionary(all.trips.map { ($0.id, $0.firstPhoto.year) }, uniquingKeysWith: min)
            // The photos on no trip the user counts (a yes to „Warst du hier?“) make a country new in their own year.
            let firstYears = Dictionary(all.countries.map { country in
                let loose = all.loose[country.code].flatMap { $0.isCounted ? $0.visit.year : nil }
                return (country.code, (country.tripIDs.compactMap { tripYears[$0] } + [loose].compactMap { $0 }).min())
            }, uniquingKeysWith: { $0 ?? $1 })
            newCountryCodes = countryCodes.filter { firstYears[$0] == year }
        }
    }

    /// The atlas's line of one counted trip: where it mostly went (a disputed area by its name, without a country code),
    /// when it began, its days and photos. None for a trip without a place on the ground yet.
    static func summary(_ trip: TravelCount.CountedTrip) -> TripSummary? {
        guard let place = trip.mainPlace, let key = trip.mainCountry else { return nil }
        let disputed = key.hasPrefix(MapCountries.disputedPrefix)
        return TripSummary(place: place, countryCode: disputed ? "" : key, start: trip.start, days: trip.days, photoCount: trip.photoCount,
                           areaName: disputed ? trip.areaName : nil, tripID: trip.id)
    }
}
