import Foundation
import AlbumistCore

// Which countries count, and which the passport asks about („Warst du hier?“, `TravelCount.OpenCountry`).

extension TravelCount {
    /// The photos of a country on no counted trip (`Loose`). None the user took out of a trip: that said it is no photo of a journey.
    mutating func gather(_ facts: [AssetFacts], homes: Homes, flights: FlightJudgement, input: TravelCountInput) {
        let home = homes.countriesEver
        for fact in facts where !fact.atHome {
            guard let key = fact.gpsPlace.flatMap(MapCountries.countryKey(of:)) ?? input.offshore[fact.id], !home.contains(key),
                  !key.hasPrefix(MapCountries.disputedPrefix), GroundPhoto.isOnTheGround(fact, homes: homes, fromToday: true, flights: flights),
                  fact.tripID.map({ input.takenOut[$0]?.contains(fact.id) != true }) ?? true, let date = fact.asset.creationDate else { continue }
            let day = LocalDay(date, timeZone: fact.timeZone ?? input.deviceTimeZone), isOffshore = fact.gpsPlace == nil
            var there = loose[key] ?? Loose(parts: [:], isCounted: input.countedTransfers.contains(key))
            if var part = there.parts[day.year] {
                part.visit.date = min(part.visit.date, date)
                part.visit.photos += 1
                part.days.insert(day)
                part.isOffshore = part.isOffshore && isOffshore
                there.parts[day.year] = part
            } else {
                there.parts[day.year] = LooseYear(visit: Visit(date: date, year: day.year), days: [day], isOffshore: isOffshore)
            }
            loose[key] = there
        }
    }

    /// The visited countries of all trips (P4-R3), the hatched ones (P4-R5), and all the passport asks about.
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
        // What the user said yes to is all of the country's photos the passport asked about, not only those on a trip; and it stays so when
        // a trip there comes later: the first visit does not move from 2019 to 2025 (BEFUNDE Z790).
        for (code, there) in loose where there.isCounted {
            guard var country = byCode[code] else {
                byCode[code] = Country(code: code, firstVisit: there.visit, tripIDs: [], photoCount: there.visit.photos)
                continue
            }
            if there.visit.date < country.firstVisit.date { country.firstVisit = there.visit }
            country.photoCount += there.visit.photos
            byCode[code] = country
        }
        countries = byCode.values.sorted { ($0.firstVisit.date, $0.code) < ($1.firstVisit.date, $1.code) }
        transferCountries = Set(trips.flatMap(\.transfers)).subtracting(byCode.keys).sorted()
        openCountries = open(besides: Set(byCode.keys))
    }

    private func open(besides visited: Set<String>) -> [OpenCountry] {
        var open: [String: OpenCountry] = [:]
        func add(_ code: String, _ few: Few, _ reason: OpenReason, trip: AlbumistID?) {
            guard !visited.contains(code) else { return }
            guard var country = open[code] else {
                open[code] = OpenCountry(code: code, reason: reason, first: few.visit, firstDay: few.firstDay, tripIDs: [trip].compactMap { $0 },
                                         isDeclined: declined.contains(code))
                return
            }
            if few.visit.date < country.first.date {
                (country.first.date, country.first.year, country.firstDay) = (few.visit.date, few.visit.year, few.firstDay)
            }
            country.first.photos += few.visit.photos
            if let trip { country.tripIDs.append(trip) }
            // Hours at an airport say what the user did there, and a photo ashore more than one from the ship.
            if reason == .planes || country.reason == .water { country.reason = reason }
            open[code] = country
        }
        for trip in trips {
            for (code, few) in trip.few { add(code, few, few.isTransfer ? .planes : few.isOffshore ? .water : .few, trip: trip.id) }
        }
        for (code, there) in loose {
            let day = there.days.min() ?? LocalDay(year: there.visit.year, month: 1, day: 1)
            add(code, Few(visit: there.visit, firstDay: day), there.isOffshore ? .water : .few, trip: nil)
        }
        return open.values.sorted { ($0.first.date, $0.code) < ($1.first.date, $1.code) }
    }
}

extension TripReading {
    /// What one trip has of the countries it has photos of (the properties of the same names of `TravelCount.CountedTrip`).
    struct Countries {
        var counted: [String: TravelCount.Visit] = [:]
        var transfers: [String] = []
        var countedTransfers: Set<String> = []
        var days: [String: Set<LocalDay>] = [:]
        var few: [String: TravelCount.Few] = [:]
        var tapped: Set<String> = []
    }

    func countries(of trip: AlbumistID, homes: TravelCount.Homes, input: TravelCountInput) -> Countries {
        let rules = input.rules, home = homes.countries(of: trip), days = days.sorted()
        var byKey: [String: [Int]] = [:], found = Countries()
        for (index, photo) in ground.enumerated() { byKey[photo.key, default: []].append(index) }
        for (key, there) in byKey where !key.hasPrefix(MapCountries.disputedPrefix) && !home.contains(key) {
            // All its photos there tell whether it was a visit; the ones the user left in the trip are the visit (E30-168).
            let indices = there.filter { !ground[$0].isTakenOut }
            guard let first = indices.min(by: { ground[$0].date < ground[$1].date }) else { continue }
            let visit = TravelCount.Visit(date: ground[first].date, year: ground[first].day.year, photos: indices.count)
            let ashore = shots(in: there.filter { !ground[$0].isOffshore }), isTransfer = isTransfer(key, trip: trip, homes: homes, rules: rules)
            if isTransfer || ashore < rules.minimumPhotos {
                guard input.countedTransfers.contains(key) else {
                    // The map hatches a change of planes with enough photos of it; the passport calls one or two photos so, too.
                    if ashore >= rules.minimumPhotos { found.transfers.append(key) }
                    found.few[key] = TravelCount.Few(visit: visit, firstDay: ground[first].day, isOffshore: ashore == 0, isTransfer: isTransfer)
                    continue
                }
                found.tapped.insert(key)
                if isTransfer { found.countedTransfers.insert(key) }
            }
            found.days[key] = Self.stayed(on: Set(indices.map { ground[$0].day }), of: days)
            found.counted[key] = visit
        }
        return found
    }

    /// How many shots the photos at `places` of `ground` are: a picture loaded again is one with the first (`GroundPhoto.shot`). Where a
    /// number of photos makes a visit; the numbers the app shows count every photo, as the albums hold them.
    func shots(in places: [Int]) -> Int { Set(places.map { ground[$0].shot }).count }

    /// `found` and the days without a photo between two of them (`TravelCount.CountedTrip.countryDays`). `days`: of all its photos, in order.
    private static func stayed(on found: Set<LocalDay>, of days: [LocalDay]) -> Set<LocalDay> {
        zip(days, days.dropFirst()).reduce(into: found) { all, next in
            guard found.contains(next.0), found.contains(next.1) else { return }
            all.formUnion((next.0.dayNumber...next.1.dayNumber).map(LocalDay.init(dayNumber:)))
        }
    }
}

extension GroundPhoto {
    /// A photo in a country, or off the coast of `offshore`; nil for one in none.
    init?(_ fact: AssetFacts, date: Date, day: LocalDay, isTakenOut: Bool, offshore: String?) {
        let coordinate = fact.asset.usableLocation
        if let place = fact.gpsPlace, let key = MapCountries.countryKey(of: place) {
            let town = place.locality.flatMap { $0.isEmpty ? nil : $0 }
            self.init(date: date, day: day, coordinate: coordinate, key: key, town: town, countryName: place.country,
                      cover: town == nil || isTakenOut ? nil : TripReading.cover(fact), isTakenOut: isTakenOut)
        } else if let offshore, !isTakenOut {
            self.init(date: date, day: day, coordinate: coordinate, key: offshore, isOffshore: true)
        } else {
            return nil
        }
    }
}
