import Foundation
import AlbumistCore

extension TravelCount {
    /// Counts `input` (see `TravelCount`). `facts` and `flights`: the facts with each id once (`MapSummary.uniqueFacts`)
    /// and their flight judgement, where the caller has them already (`MapSummary.build`); else made here the same way.
    ///
    /// About linear in the photos: each trip's photos are gone through once (`MapSummaryLoadTests`).
    public static func make(_ input: TravelCountInput, facts unique: [AssetFacts]? = nil, flights given: FlightJudgement? = nil) -> TravelCount {
        let facts = unique ?? MapSummary.uniqueFacts(input.facts)
        let flights = given ?? AirborneFilter.judge(facts.map(\.asset), altitudes: input.altitudes)
        let homes = Homes(input: input, facts: facts)
        var members: [AlbumistID: [AssetFacts]] = [:]
        for fact in facts {
            guard let trip = fact.tripID, input.countedTrips?.contains(trip) ?? true else { continue }
            members[trip, default: []].append(fact)
        }
        var count = TravelCount()
        count.rules = input.rules
        count.homeCountry = homes.today
        var seen = Set<AlbumistID>()
        for trip in input.trips.sorted(by: { ($0.start, $0.id.rawValue, $0.end) < ($1.start, $1.id.rawValue, $1.end) }) {
            guard seen.insert(trip.id).inserted, let list = members[trip.id] else { continue }
            let reading = TripReading(list, homes: homes, fromToday: homes.isFromToday(trip.id), flights: flights,
                                      deviceTimeZone: input.deviceTimeZone)
            if let counted = reading.counted(trip, home: homes.countries(of: trip.id), input: input) {
                count.trips.append(counted)
            }
        }
        count.trips.sort { ($0.start, $0.id.rawValue) < ($1.start, $1.id.rawValue) }
        count.gatherCountries()
        count.pickFavorite()
        return count
    }

    /// The visited countries of all trips (P4-R3), the hatched ones (P4-R5).
    mutating func gatherCountries() {
        var byCode: [String: Country] = [:]
        for trip in trips {
            for (code, visit) in trip.countries {
                guard var country = byCode[code] else {
                    byCode[code] = Country(code: code, firstVisit: visit, tripIDs: [trip.id], photoCount: visit.photos)
                    continue
                }
                if visit.date < country.firstVisit.date { country.firstVisit = visit }
                country.tripIDs.append(trip.id)
                country.photoCount += visit.photos
                byCode[code] = country
            }
        }
        countries = byCode.values.sorted { ($0.firstVisit.date, $0.code) < ($1.firstVisit.date, $1.code) }
        transferCountries = Set(trips.flatMap(\.transfers)).subtracting(byCode.keys).sorted()
    }

    /// The town with the most photos over all trips (of two as many the first by country and name) and its best photo on
    /// them (`Cover`).
    mutating func pickFavorite() {
        var photos: [Town: Int] = [:]
        for trip in trips { for (town, count) in trip.towns { photos[town, default: 0] += count } }
        let town = photos.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        favoriteTown = town?.name
        favoriteCover = town.flatMap { town in trips.compactMap { $0.covers[town] }.max()?.id }
    }

    /// Where home was: today exactly (a trip's photo nearer to it than the house's rounding counts as taken at home, as
    /// on the map) and the home countries, today's and each trip's (T1-F2 b).
    struct Homes {
        let exactToday: GeoCoordinate?
        let today: String?
        let byTrip: [AlbumistID: String]
        /// Each trip's home, rounded: where it came from and went back to.
        let places: [AlbumistID: GeoCoordinate]

        init(input: TravelCountInput, facts: [AssetFacts]) {
            exactToday = MapSummary.exactHome(settings: input.homeSettings, detected: input.detectedHome, now: input.now)
            today = MapHome.current(facts: facts, settings: input.homeSettings, detected: input.detectedHome, now: input.now)?.countryCode
            let homes = MapHome.homes(for: input.trips, facts: facts, settings: input.homeSettings, detected: input.detectedHome)
            byTrip = homes.compactMapValues(\.countryCode)
            places = homes.mapValues(\.coordinate)
        }

        /// Taken at home: so the analysis says, or, on a trip made from today's home (`fromToday`, `isFromToday`), within
        /// the rounding of today's home.
        func atHome(_ fact: AssetFacts, fromToday: Bool) -> Bool {
            if fact.atHome { return true }
            guard fromToday, let exactToday, let location = fact.asset.usableLocation else { return false }
            return GeoMath.distance(location, exactToday) <= MapHome.maximumRoundingMeters
        }

        /// Whether `trip` was made from today's home: its home (rounded) no farther from today's than the trip detection's
        /// home radius and the rounding, or none known. A trip from a former home to the town that is home today is a trip
        /// there, its photos travel photos (Fable B1-F3; P4-R7 and the reference's case C9 go by the home of the time).
        /// The map still draws none of them (`MapSummary.isDrawn`: today's home stays private).
        func isFromToday(_ trip: AlbumistID) -> Bool {
            guard let exactToday, let home = places[trip] else { return true }
            return GeoMath.distance(home, exactToday) <= MapHome.countryRadiusMeters + MapHome.maximumRoundingMeters
        }

        /// The countries that never count on the trip: today's home country and the one of the home it was made from.
        func countries(of trip: AlbumistID) -> Set<String> { Set([today, byTrip[trip]].compactMap { $0 }) }
    }
}

/// A photo of a trip that counts for a country and a town: taken on the ground (`FlightJudgement`), away from home, no
/// screenshot, with a date and a place from its location (`AssetFacts.gpsPlace`) in a country or disputed area.
struct GroundPhoto {
    var date: Date
    var day: LocalDay
    var coordinate: GeoCoordinate?
    /// The country's code, or "disputed-<id>".
    var key: String
    var town: String?
    var countryName: String?
    /// The photo for a share picture, when it can be one (`TravelCount.Cover`) and has a town.
    var cover: TravelCount.Cover?

    static func isOnTheGround(_ fact: AssetFacts, homes: TravelCount.Homes, fromToday: Bool, flights: FlightJudgement) -> Bool {
        fact.asset.creationDate != nil && !fact.asset.isScreenshotLike && flights.isOnTheGround(fact.id)
            && !homes.atHome(fact, fromToday: fromToday)
    }
}

/// One trip's photos read once: their local days, the photo the trip begins with away from home, and the photos on the
/// ground by country.
struct TripReading {
    var firstDay: LocalDay?
    var lastDay: LocalDay?
    var firstPhoto: (date: Date, day: LocalDay)?
    var ground: [GroundPhoto] = []
    var drawn = false
    var photoCount: Int

    /// `fromToday`: the trip was made from today's home (`TravelCount.Homes.isFromToday`).
    init(_ list: [AssetFacts], homes: TravelCount.Homes, fromToday: Bool, flights: FlightJudgement, deviceTimeZone: TimeZone) {
        photoCount = list.count
        let clock = TripClock(list, homes: homes, flights: flights, deviceTimeZone: deviceTimeZone)
        for (index, fact) in list.enumerated() {
            guard let date = fact.asset.creationDate else { continue }
            let day = clock.day(of: index, date)
            if firstDay.map({ day < $0 }) ?? true { firstDay = day }
            if lastDay.map({ day > $0 }) ?? true { lastDay = day }
            guard !homes.atHome(fact, fromToday: fromToday) else { continue }
            if firstPhoto.map({ date < $0.date }) ?? true { firstPhoto = (date, day) }
            guard GroundPhoto.isOnTheGround(fact, homes: homes, fromToday: fromToday, flights: flights) else { continue }
            if fact.asset.usableLocation != nil { drawn = true }
            guard let place = fact.gpsPlace, let key = MapCountries.countryKey(of: place) else { continue }
            let town = place.locality.flatMap { $0.isEmpty ? nil : $0 }
            let asset = fact.asset
            let cover = town != nil && asset.kind == .image && PreviewRank(fact) == .photo
                ? TravelCount.Cover(id: fact.id, favorite: asset.isFavorite, pixels: asset.pixelWidth * asset.pixelHeight) : nil
            ground.append(GroundPhoto(date: date, day: day, coordinate: asset.usableLocation, key: key, town: town,
                                      countryName: place.country, cover: cover))
        }
    }

    /// The trip as counted, or nil when it has no photo on the ground away from home with a location. `home`: the countries
    /// that never count on it.
    func counted(_ trip: Trip, home: Set<String>, input: TravelCountInput) -> TravelCount.CountedTrip? {
        guard drawn, let firstDay, let lastDay, let firstPhoto else { return nil }
        let rules = input.rules
        var byKey: [String: [Int]] = [:]
        for (index, photo) in ground.enumerated() { byKey[photo.key, default: []].append(index) }
        var countries: [String: TravelCount.Visit] = [:]
        var transfers: [String] = []
        for (key, indices) in byKey where !key.hasPrefix(MapCountries.disputedPrefix) && !home.contains(key) {
            guard indices.count >= rules.minimumPhotos else { continue }
            if !input.countedTransfers.contains(key) && byKey.count > 1 && isTransfer(key, rules: rules) {
                transfers.append(key)
                continue
            }
            let first = indices.min { ground[$0].date < ground[$1].date } ?? indices[0]
            countries[key] = TravelCount.Visit(date: ground[first].date, year: ground[first].day.year, photos: indices.count)
        }
        let main = MainPlace(ground, byKey: byKey)
        let towns = towns(leavingOut: Set(transfers), minimum: rules.minimumPhotos)
        var covers: [TravelCount.Town: TravelCount.Cover] = [:]
        for photo in ground {
            guard let cover = photo.cover, let name = photo.town else { continue }
            let town = TravelCount.Town(country: photo.key, name: name)
            if towns[town] != nil, covers[town].map({ $0 < cover }) ?? true { covers[town] = cover }
        }
        return TravelCount.CountedTrip(
            id: trip.id, start: firstPhoto.date, countries: countries, transfers: transfers.sorted(), towns: towns, covers: covers,
            firstDay: firstDay, lastDay: lastDay, firstPhoto: TravelCount.Visit(date: firstPhoto.date, year: firstPhoto.day.year, photos: 1),
            mainCountry: main.country, mainPlace: main.place, areaName: main.area, photoCount: photoCount)
    }

    /// A pure change of planes (P4-R5; Fuchs' finding F-27: „Länder ohne Übernachtung und nur mit Fotos an einem Ort
    /// zwischen zwei Flügen“). The caller asks only when the trip has photos on the ground in another country or area too
    /// (U3). Each stay in the country (its photos one after the other, with none on the ground elsewhere between them) is
    /// one at an airport: all its photos at one airport (U1), within `Rules.transferSeconds` (U2, T1-F8), and not a day
    /// trip by land in the middle of the trip (U4, `isChangeOfPlanes`). How many photos does not matter. Two such stays
    /// (out and back) are still only changes of planes.
    func isTransfer(_ key: String, rules: TravelCount.Rules) -> Bool {
        let order = ground.indices.sorted { (ground[$0].date, $0) < (ground[$1].date, $1) }
        var position = 0
        while position < order.count {
            guard ground[order[position]].key == key else {
                position += 1
                continue
            }
            var end = position
            while end + 1 < order.count, ground[order[end + 1]].key == key { end += 1 }
            guard isChangeOfPlanes(Array(order[position...end]), before: neighbour(order, from: position - 1, step: -1),
                                   after: neighbour(order, from: end + 1, step: 1), rules: rules) else { return false }
            position = end + 1
        }
        return true
    }

    /// One stay (`stay`: its photos in time order) at one airport, the photos on the ground before and after it `before`
    /// and `after`. A day trip by land in the middle of the trip is a visit (U4: Gibraltar from Málaga, Macau from Hong
    /// Kong): the photos right before and right after it both less than `Rules.flightMeters` away. Any other stay at an
    /// airport is a change of planes: one side far, or no photo on one side. The home never stands in for a missing side
    /// (Fable B1-F1: people drive to an airport abroad, Prague from Regensburg, or take a short flight to a hub, Munich to
    /// Zurich, before flying on).
    private func isChangeOfPlanes(_ stay: [Int], before: GeoCoordinate?, after: GeoCoordinate?, rules: TravelCount.Rules) -> Bool {
        var airport: Int?
        for index in stay {
            guard let coordinate = ground[index].coordinate, let at = Airports.airport(at: coordinate, within: rules.airportMeters),
                  airport.map({ $0 == at }) ?? true else { return false }
            airport = at
        }
        guard let first = stay.first, let last = stay.last, let here = ground[first].coordinate,
              ground[last].date.timeIntervalSince(ground[first].date) < rules.transferSeconds else { return false }
        guard let before, let after else { return true }
        return [before, after].contains { GeoMath.distance($0, here) >= rules.flightMeters }
    }

    /// The nearest photo on the ground with a location from `position` on in time order (`step` -1: back), if any.
    private func neighbour(_ order: [Int], from position: Int, step: Int) -> GeoCoordinate? {
        var position = position
        while order.indices.contains(position) {
            if let coordinate = ground[order[position]].coordinate { return coordinate }
            position += step
        }
        return nil
    }

    /// The towns with at least `minimum` of the trip's photos on the ground, not in a country it only changed planes in.
    func towns(leavingOut transfers: Set<String>, minimum: Int) -> [TravelCount.Town: Int] {
        var towns: [TravelCount.Town: Int] = [:]
        for photo in ground where !transfers.contains(photo.key) {
            if let name = photo.town { towns[TravelCount.Town(country: photo.key, name: name), default: 0] += 1 }
        }
        return towns.filter { $0.value >= minimum }
    }
}

/// Where a trip mostly went: the country (or "disputed-<id>") with the most photos on the ground (of two as many the first
/// by code), the town (else country name, else code) with the most, and a disputed area's name.
struct MainPlace {
    var country: String?
    var place: String?
    var area: String?

    init(_ ground: [GroundPhoto], byKey: [String: [Int]]) {
        country = byKey.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key
        var names: [String: Int] = [:]
        for photo in ground { names[photo.town ?? photo.countryName ?? photo.key, default: 0] += 1 }
        place = names.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        area = country.flatMap { key in
            key.hasPrefix(MapCountries.disputedPrefix) ? byKey[key]?.lazy.compactMap({ ground[$0].countryName }).first : nil
        }
    }
}

/// The clocks of one trip's photos, as the map reads them (`TripGeometryBuilder`, rule P17-R3): a photo's own clock
/// (`AssetFacts.timeZone`, else its place's zone); without one the trip's zone, the one most of its photos on the map
/// have (of two as frequent the first by name), else the device's.
struct TripClock {
    private let zones: [TimeZone?]
    private let fallback: TimeZone

    init(_ list: [AssetFacts], homes: TravelCount.Homes, flights: FlightJudgement, deviceTimeZone: TimeZone) {
        var known: [String: TimeZone?] = [:]
        var votes: [String: Int] = [:]
        zones = list.map { fact in
            guard let identifier = fact.timeZone?.identifier ?? fact.gpsPlace?.timeZoneIdentifier else { return nil }
            let zone = known[identifier] ?? TimeZone(identifier: identifier)
            known[identifier] = zone
            if zone != nil && Self.isOnTheMap(fact, homes: homes, flights: flights) { votes[identifier, default: 0] += 1 }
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
