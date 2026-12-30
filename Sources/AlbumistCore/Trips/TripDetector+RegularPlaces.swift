import Foundation

/// The places the user is regularly at, found by Albumist itself (`RegularPlace`, A274): from the photos and the homes the trips are detected
/// with.
extension TripDetector {
    /// Each home the user had is asked for its places: seen from the home of today the visits to a partner's flat were none once the user moved
    /// in there, and all of them would have come back as trips. From a home of before only what began while they lived there.
    ///
    /// Without a home nobody can tell a visit from a journey: then there are none.
    /// - Parameter known: those of the last analysis. Such a place keeps its id and its center, so its album keeps the user's decisions, and it is
    ///   asked for again from the home it was found from. In a year of 141 random people with such a place one in eight lost it in some week, nearly
    ///   always because the photos told of another home then, and their trips would have come and gone with it.
    public func regularPlaces(in assets: [AssetSnapshot], corrections: TripCorrections = .init(), places: RecurringPlaceAnswers = .init(),
                              home settings: HomeSettings = .init(), known: [RegularPlace] = [],
                              stoppingWhen stop: () -> Bool = { false }) throws -> [RegularPlace] {
        func check() throws { if stop() { throw CancellationError() } }
        try check()
        // A photo someone sent tells where they were.
        let photos = Self.located(assets, corrections: corrections).filter { !ForwardedMedia.isForwarded($0, inMessengerAlbum: false) }
        guard let last = photos.last?.creationDate else { return [] }
        let detection = (homeRule ?? HomeRule(for: photos, calendar: calendar))
            .detection(assets: photos, calendar: calendar, configuration: configuration, places: places)
        try check()
        let home = HomeReference(detection: detection, settings: settings, radius: configuration.homeRadiusMeters, extraHomes: [])
        let today = home.main(at: last)
        guard today != nil || settings.currentMode != .none && !known.isEmpty else { return [] }
        let all = RegularPlaces.photos(photos, calendar: calendar)
        var found = today.map { RegularPlaces.found(in: all, home: $0) } ?? []
        for (before, days) in RegularPlaces.homes(all, dates: photos.map(\.creationDate!), at: home.main) where today != nil && before != today {
            try check()
            for place in RegularPlaces.found(in: all, home: before) {
                found.add(place, during: days)
            }
        }
        for place in known {
            let times = place.times.map(days)
            for home in place.homes {
                try check()
                let again = RegularPlaces.found(in: all, home: home).min { place.distance($0.center) < place.distance($1.center) }
                if let again, place.isNear(again.center) { found.add(again, overlapping: times) }
            }
        }
        // Each place of before goes on as the nearest one found now.
        let next = known.map { before in
            found.indices.filter { before.isNear(found[$0].center) }.min { before.distance(found[$0].center) < before.distance(found[$1].center) }
        }
        try check()
        return found.indices.compactMap { index in
            let before = known.indices.filter { next[$0] == index }.map { known[$0] }
            let place = regularPlace(found[index], before.min { $0.distance(found[index].center) < $1.distance(found[index].center) })
            return !before.isEmpty || isAway(place, in: photos, home) ? place : nil
        }
    }

    /// Whether some stay there was away from the home of its day. The flat one lived in, seen from the home of today, is no such place.
    private func isAway(_ place: RegularPlace, in photos: [AssetSnapshot], _ home: HomeReference) -> Bool {
        photos.contains { photo in
            place.isNear(photo.usableLocation!) && place.holds(at: photo.creationDate!)
                && home.distanceToUsualHome(place.center, at: photo.creationDate!) > configuration.homeRadiusMeters
        }
    }

    /// Twelve hours from midnight: the same day also when the clock of home is another one since.
    private func days(_ time: DateInterval) -> ClosedRange<Int> {
        let first = HabitualArea.dayNumber(time.start + 43_200, in: calendar)
        return first...(time.end == .distantFuture ? .max : max(first, HabitualArea.dayNumber(time.end - 43_200, in: calendar)))
    }

    private func regularPlace(_ place: RegularPlaces.Found, _ before: RegularPlace?) -> RegularPlace {
        // Noon on the clock of home: that of Greenwich is the next day already in Auckland.
        func start(of day: Int) -> Date {
            let noon = Date(timeIntervalSinceReferenceDate: (Double(day) + 0.5) * 86_400)
            return calendar.startOfDay(for: noon - Double(calendar.timeZone.secondsFromGMT(for: noon)))
        }
        let times = RegularPlaces.joined(place.days).map { days in
            DateInterval(start: start(of: days.lowerBound), end: days.upperBound == .max ? .distantFuture : start(of: days.upperBound + 1))
        }
        let center = before?.center ?? place.center
        return RegularPlace(id: before?.id ?? RecurringPlaceAnswers.answerID(center), center: center, times: times, homes: place.homes)
    }
}

private extension RegularPlace {
    func distance(_ other: GeoCoordinate) -> Double { GeoMath.distance(center, other) }
    func isNear(_ other: GeoCoordinate) -> Bool { distance(other) <= RegularPlaces.placeMeters }
}

extension RegularPlaces {
    /// A place and the days in which it belongs to everyday life, in order; the last without an end: `Int.max`.
    struct Found {
        var center: GeoCoordinate
        var days: [ClosedRange<Int>]
        /// The homes they were found from, one of those within 5 km of each other.
        var homes: [GeoCoordinate]
    }

    /// `photos` (in time order, each with a date and a place) as the rule reads them.
    static func photos(_ photos: [AssetSnapshot], calendar: Calendar) -> [Photo] {
        var result: [Photo] = [], dayStart = Date.distantPast, nextDay = Date.distantPast, day = 0
        result.reserveCapacity(photos.count)
        for photo in photos {
            guard let place = photo.usableLocation, let date = photo.creationDate else { continue }
            if date >= nextDay {
                dayStart = calendar.startOfDay(for: date)
                nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? date
                day = HabitualArea.dayNumber(dayStart, in: calendar)
            }
            result.append(Photo(place: place, day: day, second: date.timeIntervalSince(dayStart), time: date.timeIntervalSinceReferenceDate,
                                isSure: photo.locationAccuracy.map { $0 <= sureMeters } ?? true))
        }
        return result
    }

    /// The homes the user had, the newest first, each with the days in which they had it.
    static func homes(_ photos: [Photo], dates: [Date], at home: (Date) -> GeoCoordinate?) -> [(home: GeoCoordinate, days: [ClosedRange<Int>])] {
        var homes: [(home: GeoCoordinate, days: [ClosedRange<Int>])] = [], current: GeoCoordinate?, day = Int.min
        for (photo, date) in zip(photos, dates) where photo.day != day {
            day = photo.day
            let now = home(date)
            defer { current = now }
            guard let now else { continue }
            let index = homes.firstIndex { $0.home == now } ?? homes.endIndex
            if index == homes.endIndex { homes.append((now, [])) }
            if now == current, let time = homes[index].days.popLast() {
                homes[index].days.append(time.lowerBound...day)
            } else {
                homes[index].days.append(day...day)
            }
        }
        return homes.sorted { ($0.days.last?.upperBound ?? 0) > ($1.days.last?.upperBound ?? 0) }
    }
}

extension [RegularPlaces.Found] {
    /// Another look at a place, from another home: its times that begin `during` these days, or lie in some of `overlapping`. To one found before
    /// that is the same.
    mutating func add(_ place: RegularPlaces.Found, during: [ClosedRange<Int>]? = nil, overlapping: [ClosedRange<Int>]? = nil) {
        let days = place.days.filter { time in
            during?.contains { $0.contains(time.lowerBound) } ?? overlapping?.contains { $0.overlaps(time) } ?? true
        }
        guard !days.isEmpty else { return }
        func distance(_ index: Int) -> Double { GeoMath.distance(self[index].center, place.center) }
        // The nearest: a flat 14 km from another is a place of its own.
        guard let index = indices.min(by: { distance($0) < distance($1) }), distance(index) <= RegularPlaces.placeMeters else {
            append(.init(center: place.center, days: days, homes: place.homes))
            return
        }
        let homes = self[index].homes, others = place.homes.filter { new in !homes.contains { GeoMath.distance($0, new) < 5_000 } }
        self[index].homes = homes + others
        self[index].days += days
    }
}

extension RegularPlaces {
    /// `days` in order, those that touch as one.
    static func joined(_ days: [ClosedRange<Int>]) -> [ClosedRange<Int>] {
        days.sorted { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }.reduce(into: []) { joined, time in
            if let last = joined.last, time.lowerBound <= last.upperBound {
                joined[joined.count - 1] = last.lowerBound...max(last.upperBound, time.upperBound)
            } else {
                joined.append(time)
            }
        }
    }
}
