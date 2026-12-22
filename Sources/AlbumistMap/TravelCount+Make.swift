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
            if let counted = reading.counted(trip, homes: homes, input: input) {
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
        let settings: HomeSettings
        let detected: DetectedHome?

        init(input: TravelCountInput, facts: [AssetFacts]) {
            settings = input.homeSettings
            detected = input.detectedHome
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

        /// Home when `date` was (P4-R5 A10: the home of the day of a stay's first or last photo), for how far a stay at an
        /// airport is from it (S3): where the user put it, else the home Albumist found from its move-in on, else the home
        /// the map starts the trip from (rounded, worked out from the photos at home around it). None for „Kein Zuhause“
        /// or when no home is known. Only ever in memory, as `exactToday`.
        func place(at date: Date, trip: AlbumistID) -> GeoCoordinate? {
            switch settings.home(at: date) {
            case .none: return nil
            case .chosen(let place): return place.center.isPlausible ? place.center : places[trip]
            case .detected:
                if let detected, detected.center.isPlausible, detected.since.map({ $0 <= date }) ?? true { return detected.center }
                return places[trip]
            }
        }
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

/// A photo of a trip on the ground, away from home, with a spot on the map (P4-R5 „Bodenfoto“): what the stays of a trip
/// and the photos next to them are made of. `key`: its country or area, nil where its place has none or is not known yet;
/// such a photo is outside every country (the reference's reading), and where it is still tells how the way went.
struct Stop {
    var date: Date
    var id: AssetID
    var coordinate: GeoCoordinate
    var key: String?

    /// Earlier, of two at the same moment the one with the smaller id (the order of the rule, P4-R5 A9).
    static func precedes(_ a: (date: Date, id: AssetID), _ b: (date: Date, id: AssetID)) -> Bool {
        a.date != b.date ? a.date < b.date : a.id.rawValue < b.id.rawValue
    }
}

/// One trip's photos read once: their local days, the photo the trip begins with away from home, and the photos on the
/// ground by country.
struct TripReading {
    var firstDay: LocalDay?
    var lastDay: LocalDay?
    var firstPhoto: (date: Date, day: LocalDay)?
    var ground: [GroundPhoto] = []
    /// The photos on the ground with a spot on the map, in time order (`Stop.precedes`).
    var stops: [Stop] = []
    /// Its stays, in time order: the longest runs of `stops` in one country, with none elsewhere between them (out and back
    /// are two); photos taken in flight and photos without a spot on the map belong to none and part none.
    var stays: [ClosedRange<Int>] = []
    /// The trip's photos taken in flight (`FlightJudgement`, P4-R5 S1), away from home.
    var inFlight: [(date: Date, id: AssetID)] = []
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
            if !flights.isOnTheGround(fact.id) { inFlight.append((date, fact.id)) }
            guard GroundPhoto.isOnTheGround(fact, homes: homes, fromToday: fromToday, flights: flights) else { continue }
            let key = fact.gpsPlace.flatMap(MapCountries.countryKey(of:))
            if let location = fact.asset.usableLocation {
                drawn = true
                stops.append(Stop(date: date, id: fact.id, coordinate: location, key: key))
            }
            guard let place = fact.gpsPlace, let key else { continue }
            let town = place.locality.flatMap { $0.isEmpty ? nil : $0 }
            let asset = fact.asset
            let cover = town != nil && asset.kind == .image && PreviewRank(fact) == .photo
                ? TravelCount.Cover(id: fact.id, favorite: asset.isFavorite, pixels: asset.pixelWidth * asset.pixelHeight) : nil
            ground.append(GroundPhoto(date: date, day: day, coordinate: asset.usableLocation, key: key, town: town,
                                      countryName: place.country, cover: cover))
        }
        stops.sort { Stop.precedes(($0.date, $0.id), ($1.date, $1.id)) }
        for index in stops.indices {
            if let stay = stays.last, stops[stay.lowerBound].key == stops[index].key {
                stays[stays.count - 1] = stay.lowerBound...index
            } else {
                stays.append(index...index)
            }
        }
    }

    /// The trip as counted, or nil when it has no photo on the ground away from home with a location. The countries of
    /// `homes.countries(of:)` never count on it.
    func counted(_ trip: Trip, homes: TravelCount.Homes, input: TravelCountInput) -> TravelCount.CountedTrip? {
        guard drawn, let firstDay, let lastDay, let firstPhoto else { return nil }
        let rules = input.rules
        let home = homes.countries(of: trip.id)
        var byKey: [String: [Int]] = [:]
        for (index, photo) in ground.enumerated() { byKey[photo.key, default: []].append(index) }
        var countries: [String: TravelCount.Visit] = [:]
        var transfers: [String] = []
        for (key, indices) in byKey where !key.hasPrefix(MapCountries.disputedPrefix) && !home.contains(key) {
            guard indices.count >= rules.minimumPhotos else { continue }
            if !input.countedTransfers.contains(key) && isTransfer(key, trip: trip.id, homes: homes, rules: rules) {
                transfers.append(key)
                continue
            }
            let first = indices.min { ground[$0].date < ground[$1].date } ?? indices[0]
            countries[key] = TravelCount.Visit(date: ground[first].date, year: ground[first].day.year, photos: indices.count)
        }
        let main = MainPlace(ground, byKey: byKey)
        // Within the home country a few hours at an airport visit no town either (E30-106 rule 5).
        let within = byKey.keys.allSatisfy(home.contains) && isOnlyAtAirports(trip: trip.id, homes: homes, rules: rules)
        let towns = towns(leavingOut: within ? home : Set(transfers), minimum: rules.minimumPhotos)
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

    /// A pure change of planes (P4-R5 as the Test strand put it for Fuchs' word, sortly-review/a159-sollwerte/t1/
    /// P4-R5-NEU.md; E30-90 „reines Umsteigen zählt nicht“; F-27: „nur mit Fotos an einem Ort zwischen zwei Flügen“):
    /// every stay in the country (`stays`) is a change of planes. How many photos does not matter.
    ///
    /// A trip that was nowhere else (`wasElsewhere`) went there (U5), unless it was only „ein paar Stunden beruflich an einem
    /// Flughafen und zurück“ (Fuchs 22.12.2026, E30-106 rule 5; BEFUNDE Z361): that is judged closer (`isAFewHours`), so a
    /// day in Salzburg's old town, 3.2 km from its airport, stays a visit.
    func isTransfer(_ key: String, trip: AlbumistID, homes: TravelCount.Homes, rules: TravelCount.Rules) -> Bool {
        let there = stays.filter { stops[$0.lowerBound].key == key }
        guard !there.isEmpty, there.allSatisfy({ isChangeOfPlanes($0, trip: trip, homes: homes, rules: rules) }) else { return false }
        return wasElsewhere(than: key, home: homes.countries(of: trip), rules: rules) || there.allSatisfy { isAFewHours($0, rules: rules) }
    }

    /// Whether the trip was somewhere else than in the country `key` (U5): in a third country, there for more than hours at
    /// one airport. Photos in its home country (`home`) do not show that, nor hours at an airport abroad: they are on the
    /// way there and back, at the airport one flew from or changed planes at. With such a photo a day in Salzburg's old town
    /// was no visit to Austria (BEFUNDE Z388); now and then a long change of planes counts instead. A photo without a
    /// country may be anywhere.
    private func wasElsewhere(than key: String, home: Set<String>, rules: TravelCount.Rules) -> Bool {
        stays.contains { stay in
            guard let country = stops[stay.lowerBound].key else { return true }
            return country != key && !home.contains(country) && !isAtOneAirport(stay, rules: rules)
        }
    }

    /// Whether the trip was nothing but hours at airports, so that no country counts on it (`isTransfer`): every stay abroad a
    /// change of planes, and its photos in the home country at airports. A trip within the home country: all of it a few
    /// hours at one airport. For the suggestions (`TravelCount.airportStays`).
    func isOnlyAtAirports(trip: AlbumistID, homes: TravelCount.Homes, rules: TravelCount.Rules) -> Bool {
        let home = homes.countries(of: trip), keys = Set(stops.map(\.key))
        let abroad = keys.filter { key in key.map { !home.contains($0) } ?? true }
        guard !abroad.isEmpty else { return keys.count == 1 && stops[0].key.map { isTransfer($0, trip: trip, homes: homes, rules: rules) } ?? false }
        return abroad.allSatisfy { key in key.map { isTransfer($0, trip: trip, homes: homes, rules: rules) } ?? false }
            && stops.allSatisfy { abroad.contains($0.key) || rules.isAtAirport($0.coordinate, alone: false) }
    }

    /// One stay (its range in `stops`) is a change of planes: hours at one airport (`isAtOneAirport`), flown to and from (U4,
    /// `isFlown`; T1-F11). So a day trip by land to Gibraltar or a flight out of Salzburg after the drive there is a visit,
    /// though all its photos are next to an airport.
    private func isChangeOfPlanes(_ stay: ClosedRange<Int>, trip: AlbumistID, homes: TravelCount.Homes, rules: TravelCount.Rules) -> Bool {
        guard isAtOneAirport(stay, rules: rules) else { return false }
        let first = stops[stay.lowerBound]
        let last = stops[stay.upperBound]
        let before = stay.lowerBound > 0 ? stops[stay.lowerBound - 1] : nil
        let after = stay.upperBound + 1 < stops.count ? stops[stay.upperBound + 1] : nil
        let flownThere = isFlown(first, neighbour: before, later: false, home: before == nil ? homes.place(at: first.date, trip: trip) : nil,
                                 rules: rules)
        let flownAway = isFlown(last, neighbour: after, later: true, home: after == nil ? homes.place(at: last.date, trip: trip) : nil,
                                rules: rules)
        return rules.flightOnBothSides ? flownThere && flownAway : flownThere || flownAway
    }

    /// Hours at one airport: shorter than `Rules.transferSeconds` (U3), every photo at an airport (U1), and no two photos
    /// farther apart than `Rules.onePlaceMeters` (U2). Two that are lie not both within half of that of the first photo, so
    /// only the photos farther from it are measured against the others.
    private func isAtOneAirport(_ stay: ClosedRange<Int>, rules: TravelCount.Rules) -> Bool {
        guard seconds(of: stay) < rules.transferSeconds, stay.allSatisfy({ rules.isAtAirport(stops[$0].coordinate, alone: false) }) else {
            return false
        }
        let first = stops[stay.lowerBound].coordinate
        return stay.allSatisfy { one in
            GeoMath.distance(first, stops[one].coordinate) <= rules.onePlaceMeters / 2
                || stay.allSatisfy { GeoMath.distance(stops[one].coordinate, stops[$0].coordinate) <= rules.onePlaceMeters }
        }
    }

    /// „Ein paar Stunden an einem Flughafen“ (E30-106 rule 5): no longer than `Rules.aloneSeconds`, and every photo within
    /// `Rules.aloneMeters` of an airport.
    private func isAFewHours(_ stay: ClosedRange<Int>, rules: TravelCount.Rules) -> Bool {
        seconds(of: stay) <= rules.aloneSeconds && stay.allSatisfy { rules.isAtAirport(stops[$0].coordinate, alone: true) }
    }

    /// From a stay's first photo to its last.
    private func seconds(of stay: ClosedRange<Int>) -> TimeInterval {
        stops[stay.upperBound].date.timeIntervalSince(stops[stay.lowerBound].date)
    }

    /// Whether the way between `stop` (a stay's first photo, or with `later` its last) and the photo next to it on that
    /// side (`neighbour`; else `home`, the home of that day) was flown (P4-R5 S1 to S4): a photo taken in flight between
    /// them (S1; with no photo next to it: any before or after), quicker than the fastest way by land (S2), farther than
    /// `Rules.flightMeters` (S4), or home farther than `Rules.homeFlightMeters` (S3). With no home known, only a photo in
    /// flight tells.
    private func isFlown(_ stop: Stop, neighbour: Stop?, later: Bool, home: GeoCoordinate?, rules: TravelCount.Rules) -> Bool {
        let here = (stop.date, stop.id)
        let there = neighbour.map { ($0.date, $0.id) }
        let photoInFlight = inFlight.contains { photo in
            later ? Stop.precedes(here, photo) && (there.map { Stop.precedes(photo, $0) } ?? true)
                : (there.map { Stop.precedes($0, photo) } ?? true) && Stop.precedes(photo, here)
        }
        if photoInFlight { return true }
        if let neighbour {
            let meters = GeoMath.distance(neighbour.coordinate, stop.coordinate)
            let seconds = abs(stop.date.timeIntervalSince(neighbour.date))
            return seconds * rules.landMetersPerSecond < meters || meters > rules.flightMeters
        }
        guard let home else { return false }
        return GeoMath.distance(home, stop.coordinate) > rules.homeFlightMeters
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
