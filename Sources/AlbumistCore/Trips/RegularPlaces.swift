import Foundation

/// A place far from home that belongs to the user's everyday life, found by Albumist itself (A274; Fuchs 30.12.2026, E30-229, E30-235): a
/// partner every second or third weekend, a second flat. In `times` stays there are no trips, as after „Ja, hier bin ich öfter“;
/// at any other time they are. An answer of the user for the same place always wins (`RecurringPlaceAnswers.often`).
public struct RegularPlace: Hashable, Sendable, Codable, Identifiable {
    /// The id the user's own answer for this center would get (`RecurringPlaceAnswers.answerID`), so an answer later keeps the place's album.
    public var id: AlbumistID
    public var center: GeoCoordinate
    /// In order. The last one has no end (`Date.distantFuture`) as long as the user still goes there.
    public var times: [DateInterval]
    /// The trips in them that stay trips, because the user chose, named, joined or split them or made their album before the place was found:
    /// nothing they decided changes by itself.
    public var trips: [DateInterval]
    /// The homes the visits were seen from: they are asked again, also once the photos tell of another one.
    public var homes: [GeoCoordinate]

    public init(id: AlbumistID, center: GeoCoordinate, times: [DateInterval], trips: [DateInterval] = [], homes: [GeoCoordinate] = []) {
        self.id = id
        self.center = center
        self.times = times
        self.trips = trips
        self.homes = homes
    }

    /// Whether stays there at `date` are no trips.
    public func holds(at date: Date) -> Bool { times.contains { $0.contains(date) } && !trips.contains { $0.contains(date) } }
}

extension [RegularPlace] {
    /// The diagnostic report's line: numbers only, no place, no date.
    public func diagnosticLine(answers: RecurringPlaceAnswers) -> String {
        let shown = RecurringPlaceAnswers(places: answers.places, regular: self).regularWithoutAnswer, times = shown.flatMap(\.times)
        return "regular places \(count), answered by the user \(count - shown.count), times \(times.count), going on "
            + "\(times.count { $0.end == .distantFuture }), trips kept \(shown.reduce(0) { $0 + $1.trips.count })"
    }
}

/// Finds them by date and place alone (A274, version 3 of the rule, 30.12.2026). The user is regularly at a place when they come there from
/// home again and again, close enough together and for long enough, stay overnight, and are at the very same spot: whoever comes back to
/// one flat is with someone, whoever sees a town each time from another hotel travels.
///
/// Measured: 16,000 random people with a yes for 131, none of whom got more trips; 40 of 41 of them right, by the judgement of readers who
/// did not know the rule, and none clearly wrong. Rare visits (every four weeks or more seldom) stay trips, however well the place is known.
enum RegularPlaces {
    /// Nearer than this to home nothing is a trip anyway (`TripDetector.Configuration.homeRadiusMeters`).
    static let awayMeters = 30_000.0
    /// Photos this close to the middle of a place are at it.
    static let placeMeters = RecurringPlaceAnswers.matchRadiusMeters
    /// The side of a cell for one spot, in degrees of latitude: 75 m. A spot is a cell with those around it.
    static let spotDegrees = 1 / 1_480.0
    /// A position less sure than this says nothing about the spot.
    static let sureMeters = 100.0
    /// With more than one in this many stays the user cannot have made themselves (`Stay.isDoubtful`) the photos tell of someone else.
    static let staysPerDoubtful = 4
    /// After more days than this without any photo nobody knows where the user was: whoever is there again has come again.
    static let pauseDays = 10
    /// Nobody visits for longer: they live there, or are on a long journey. Such a stay ends a regular time and is no part of one.
    static let longStayDays = 60
    /// While the last stay is not longer ago than this, the user still goes there.
    static let openDays = 70
    /// Two regular times less than a year apart: single stays of a few nights between them belong to them, a longer holiday there is a trip.
    static let betweenDays = 365, shortStayNights = 4

    /// How often someone comes to a place that belongs to their everyday life.
    struct Rhythm {
        /// Days from one arrival to the next, in the middle of any `arrivals` of them in a row.
        let between: Double
        let arrivals: Int
        /// For this many days altogether.
        let days: Int
        /// Without a pause of more days than this.
        let pause: Int
    }

    /// Every two to three weeks, for four months.
    static let often = Rhythm(between: 24, arrivals: 5, days: 120, pause: 70)
    /// Every week, for more than two months: then the nights are enough, however often the flat changes (Fuchs 30.12.2026, E30-226).
    static let weekly = Rhythm(between: 9, arrivals: 8, days: 61, pause: 16)

    /// One photo with what the rule needs of it.
    struct Photo {
        var place: GeoCoordinate
        /// The day by its number, and the seconds of it passed, on the clock of home.
        var day: Int, second: Double
        /// When, whatever the clock.
        var time: TimeInterval
        var isSure: Bool
        /// Seen from one home (`seen`): far from it, and how many photos at home and long pauses came before. Photos of one place with the same
        /// number are of one stay: a day out, or a holiday on from there, does not make a second arrival.
        var isAway = false, stay = 0
        /// Whoever took the photos at home before and after it cannot have taken it: nobody is that fast (`TripDetector.minimumTravelTime`).
        var isImpossible = false
    }

    /// One stay at a place, by the photos `photos` of the library.
    struct Stay {
        var first: Int, last: Int, hasNight: Bool, photos: ArraySlice<Int>
        /// Not the user's own: in a library shared with a partner, theirs lie between the user's at home, or the other way round. Each looks
        /// like an arrival, and five a month would make a place seen every fifth week a regular one.
        var isDoubtful: Bool
        var days: Int { last - first }
    }

    /// A time in which the user came to a place regularly.
    struct RegularTime {
        var stays: ClosedRange<Int>
        /// The spot most of its stays share; nil for a weekly time, which does not ask for it.
        var spot: Cell?
        /// With the nights, and at one spot: it belongs to everyday life.
        var isProven: Bool
    }

    struct Cell: Hashable, Comparable {
        var row: Int, column: Int
        static func < (a: Cell, b: Cell) -> Bool { (a.row, a.column) < (b.row, b.column) }
        /// The cells of 1/`perDegree` of a degree of latitude, as wide as they are high.
        init(_ place: GeoCoordinate, perDegree: Double, at latitude: Double? = nil) {
            row = Int((place.latitude * perDegree).rounded(.toNearestOrEven))
            column = Int((place.longitude * perDegree * cos((latitude ?? place.latitude) * .pi / 180)).rounded(.toNearestOrEven))
        }
        private init(row: Int, column: Int) { (self.row, self.column) = (row, column) }
        /// It and the eight around it.
        var around: [Cell] { (-1...1).flatMap { up in (-1...1).map { Cell(row: row + up, column: column + $0) } } }
    }

    /// The places in `photos` (in time order) someone who lives at `home` is regularly at, the one with the most days first.
    static func found(in photos: [Photo], home: GeoCoordinate) -> [Found] {
        guard let last = photos.last?.day else { return [] }
        let photos = seen(photos, from: home)
        return places(photos).compactMap { place in
            let stays = stays(place.photos, in: photos)
            let days = everydayDays(stays, regularTimes(stays, in: photos), in: photos, until: last)
            return days.isEmpty ? nil : Found(center: place.center, days: days, homes: [home])
        }
    }

    private static func seen(_ photos: [Photo], from home: GeoCoordinate) -> [Photo] {
        var photos = photos, stay = 0
        for index in photos.indices {
            photos[index].isAway = GeoMath.distance(photos[index].place, home) >= awayMeters
            if !photos[index].isAway || index > 0 && photos[index].day - photos[index - 1].day > pauseDays { stay += 1 }
            photos[index].stay = stay
        }
        markImpossible(&photos, photos.indices)
        markImpossible(&photos, photos.indices.reversed())
        return photos
    }

    /// Those away from home too soon after the last photo at home, in the `order` of time or against it.
    private static func markImpossible(_ photos: inout [Photo], _ order: some Sequence<Int>) {
        var atHome: Photo?
        for index in order {
            let photo = photos[index]
            guard photo.isAway else {
                atHome = photo
                continue
            }
            // Longer than any way takes: nothing to work out.
            guard let atHome, abs(photo.time - atHome.time) < 86_400 else { continue }
            let way = TripDetector.minimumTravelTime(meters: GeoMath.distance(photo.place, atHome.place))
            if abs(photo.time - atHome.time) < way { photos[index].isImpossible = true }
        }
    }

    // MARK: Places and stays

    /// The places far from home: from cells of about 5 km the one with the most days first, with every cell near its middle.
    private static func places(_ photos: [Photo]) -> [(center: GeoCoordinate, photos: [Int])] {
        var cells = [Cell: (photos: [Int], days: Int)]()
        for (index, photo) in photos.enumerated() where photo.isAway {
            let cell = Cell(photo.place, perDegree: 20, at: photo.place.latitude.rounded(.toNearestOrEven))
            let isNewDay = cells[cell].map { photos[$0.photos.last!].day != photo.day } ?? true
            cells[cell, default: ([], 0)].photos.append(index)
            if isNewDay { cells[cell]!.days += 1 }
        }
        var left = cells.keys.sorted(), found: [(GeoCoordinate, [Int])] = []
        for cell in cells.filter({ $0.value.days >= 3 }).sorted(by: { (-$0.value.days, $0.key) < (-$1.value.days, $1.key) }).map(\.key) {
            guard left.contains(cell) else { continue }
            let own = cells[cell]!.photos.map { photos[$0].place }, middle = own.count / 2
            let center = GeoCoordinate(latitude: own.map(\.latitude).sorted()[middle], longitude: own.map(\.longitude).sorted()[middle])
            let near = left.filter { isNear(photos[cells[$0]!.photos[0]].place, center) }
            left.removeAll(where: Set(near).contains)
            let members = near.flatMap { cells[$0]!.photos }.sorted()
            // Fewer days than a regular time has arrivals: nothing to look for.
            if Set(members.map { photos[$0].day }).count >= often.arrivals { found.append((center, members)) }
        }
        return found
    }

    /// Whether `place` is within `placeMeters` of `center`; the latitude alone (111 km a degree) tells most apart, and faster.
    static func isNear(_ place: GeoCoordinate, _ center: GeoCoordinate) -> Bool {
        abs(place.latitude - center.latitude) * 110_000 <= placeMeters && GeoMath.distance(place, center) <= placeMeters
    }

    /// The stays at a place, by its photos `members`. A night there: two photos one after the other on two days in a row, the first in the
    /// evening (from 17 h) or the second in the morning (before 11 h).
    private static func stays(_ members: [Int], in photos: [Photo]) -> [Stay] {
        var stays: [Stay] = [], start = 0
        for end in members.indices where end + 1 == members.count || photos[members[end + 1]].stay != photos[members[end]].stay {
            let own = members[start...end]
            let hasNight = zip(own, own.dropFirst()).contains { before, after in
                photos[after].day == photos[before].day + 1 && (photos[before].second >= 17 * 3_600 || photos[after].second < 11 * 3_600)
            }
            stays.append(Stay(first: photos[own.first!].day, last: photos[own.last!].day, hasNight: hasNight, photos: own,
                              isDoubtful: own.contains { photos[$0].isImpossible }))
            start = end + 1
        }
        return stays
    }

    // MARK: Regular times

    private static func regularTimes(_ stays: [Stay], in photos: [Photo]) -> [RegularTime] {
        let everyFewWeeks = times(of: stays, often).map { time -> RegularTime in
            let own = stays[time], nights = own.count { $0.hasNight }, spot = busiestSpot(own, in: photos)
            // A quarter of the nights and a third at one spot, at least four of each.
            let isProven = nights >= 4 && nights * 4 >= own.count && isFixed(spot.stays, of: own.count) && areTheUsers(own)
            return RegularTime(stays: time, spot: spot.cell, isProven: isProven)
        }
        return everyFewWeeks + times(of: stays, weekly).map { time in
            RegularTime(stays: time, spot: nil, isProven: stays[time].count { $0.hasNight } * 2 >= time.count && areTheUsers(stays[time]))
        }
    }

    private static func areTheUsers(_ stays: ArraySlice<Stay>) -> Bool { stays.count(where: \.isDoubtful) * staysPerDoubtful <= stays.count }

    /// The times in which one came in this `rhythm`.
    private static func times(of stays: [Stay], _ rhythm: Rhythm) -> [ClosedRange<Int>] {
        var parts: [[Int]] = [[]]
        for (index, stay) in stays.enumerated() {
            guard stay.days <= longStayDays else {
                parts.append([])
                continue
            }
            if index > 0, stay.first - stays[index - 1].last > rhythm.pause { parts.append([]) }
            parts[parts.count - 1].append(index)
        }
        var found: [ClosedRange<Int>] = []
        for part in parts where part.count >= rhythm.arrivals {
            var fits = Set<Int>()
            for start in 0...(part.count - rhythm.arrivals) {
                let some = part[start..<start + rhythm.arrivals]
                if median(zip(some, some.dropFirst()).map { stays[$1].first - stays[$0].first }) <= rhythm.between { fits.formUnion(some) }
            }
            for run in part.split(whereSeparator: { !fits.contains($0) }) where run.count >= rhythm.arrivals
                && stays[run.last!].last - stays[run.first!].first >= rhythm.days {
                found.append(run.first!...run.last!)
            }
        }
        return found
    }

    private static func median(_ values: [Int]) -> Double {
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? Double(sorted[middle - 1] + sorted[middle]) / 2 : Double(sorted[middle])
    }

    /// The spot most of `stays` have a photo at with a sure position, and how many have.
    private static func busiestSpot(_ stays: ArraySlice<Stay>, in photos: [Photo]) -> (stays: Int, cell: Cell?) {
        let cells = staysPerCell(stays, in: photos)
        var best: (stays: Int, cell: Cell?) = (0, nil)
        for (cell, _) in cells.sorted(by: { (-$0.value.count, $0.key) < (-$1.value.count, $1.key) }).prefix(12) {
            let count = staysAt(cell, cells)
            if count > best.stays { best = (count, cell) }
        }
        return best
    }

    static func staysPerCell(_ stays: ArraySlice<Stay>, in photos: [Photo]) -> [Cell: Set<Int>] {
        var cells = [Cell: Set<Int>]()
        for (index, stay) in stays.enumerated() {
            for photo in stay.photos where photos[photo].isSure {
                cells[Cell(photos[photo].place, perDegree: 1 / spotDegrees), default: []].insert(index)
            }
        }
        return cells
    }

    static func staysAt(_ spot: Cell, _ cells: [Cell: Set<Int>]) -> Int {
        spot.around.reduce(into: Set<Int>()) { $0.formUnion(cells[$1] ?? []) }.count
    }
}
