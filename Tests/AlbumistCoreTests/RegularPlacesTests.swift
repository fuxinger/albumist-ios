import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A life near one home with stays at other places, written down before the rule was built (A274): every photo at a flat lies within 25 m of one
/// point, an outing is a photo 25 km away during the stay.
struct VisitLife: Sendable, CustomTestStringConvertible {
    struct Stay: Sendable {
        var first: Int, nights: Int, place = VisitLife.partner
        /// On every such day the afternoon is spent elsewhere (0: never). A hotel is another house each time. A day out is there and back.
        var outing = 0, isHotel = false, isDayOut = false
    }

    /// Invented: the middle of nowhere in particular.
    static let home = GeoCoordinate(latitude: 48.1, longitude: 11.6), partner = GeoCoordinate(latitude: 50.9, longitude: 13.3)
    static let other = GeoCoordinate(latitude: 53.5, longitude: 10), earlierHome = GeoCoordinate(latitude: 52.4, longitude: 9.7)
    static let start = Fixture.date("2020-01-01")

    let name: String
    /// The trips with the rule; nil: as many as without it.
    let trips: Int?
    var stays: [Stay]
    var days = 900, atHome = 0.5, movedAt = 0
    var testDescription: String { name }

    init(_ name: String, _ trips: Int?, _ stays: [Stay], days: Int = 900, atHome: Double = 0.5, movedAt: Int = 0) {
        (self.name, self.trips, self.stays, self.days, self.atHome, self.movedAt) = (name, trips, stays, days, atHome, movedAt)
    }

    static func every(_ step: Int, from first: Int, _ count: Int, nights: Int = 2, at place: GeoCoordinate = partner, outing: Int = 0,
                      hotel: Bool = false) -> [Stay] {
        (0..<count).map { Stay(first: first + $0 * step, nights: nights, place: place, outing: outing, isHotel: hotel) }
    }

    var photos: [AssetSnapshot] {
        var random = SeededRandom(seed: UInt64(name.utf8.reduce(7) { $0 &* 31 &+ Int($1) }.magnitude)), photos: [AssetSnapshot] = [], away = Set<Int>()
        func photo(_ day: Int, _ hour: Int, _ place: GeoCoordinate) {
            let spot = GeoCoordinate(latitude: place.latitude + random.double(-0.0002, 0.0002), longitude: place.longitude + random.double(-0.0002, 0.0002))
            let date = Self.start + Double(day * 86_400 + hour * 3_600 + random.int(0, 1_799))
            photos.append(AssetSnapshot(id: AssetID(String(format: "p%06d", photos.count)), kind: .image, creationDate: date, location: spot))
        }
        for stay in stays {
            var house = stay.place
            if stay.isHotel { (house.latitude, house.longitude) = (house.latitude + random.double(-0.03, 0.03), house.longitude + random.double(-0.03, 0.03)) }
            for day in 0...stay.nights {
                for hour in stay.isDayOut ? [11, 15] : day == 0 ? [20, 22] : day == stay.nights ? [8, 15] : [8, 14, 19, 22] {
                    let isOut = stay.outing > 0 && (hour == 14 || hour == 15) && day % stay.outing == stay.outing - 1
                    photo(stay.first + day, hour, isOut ? GeoCoordinate(latitude: stay.place.latitude + 0.225, longitude: stay.place.longitude) : house)
                }
                if !stay.isDayOut { away.insert(stay.first + day) }
            }
        }
        for day in 0..<days where !away.contains(day) && random.chance(atHome) {
            for hour in [8, 19] { photo(day, hour, day < movedAt ? Self.earlierHome : Self.home) }
        }
        return photos.sorted { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }
    }

    /// The 32 lives, with what the two checks of the rule asked for (30.12.2026).
    static let all: [VisitLife] = [
        // Holidays in one house, with days out: trips, however often they come.
        .init("Whitsun and summer in the same house", 2, [Stay(first: 300, nights: 15, outing: 3), Stay(first: 371, nights: 15, outing: 3)]),
        .init("summer and autumn in the same house", 2, [Stay(first: 300, nights: 15, outing: 2), Stay(first: 371, nights: 9, outing: 2)]),
        .init("Easter, Whitsun, summer", 3, [Stay(first: 260, nights: 14, outing: 3), Stay(first: 320, nights: 14, outing: 3),
                                             Stay(first: 380, nights: 15, outing: 3)]),
        .init("one stay of ten weeks", 1, [Stay(first: 300, nights: 70, outing: 7)]),
        .init("one winter of five months", 1, [Stay(first: 300, nights: 150, outing: 7)]),
        // Rare visits stay trips.
        .init("friends every four weeks", 10, every(28, from: 200, 10, outing: 2)),
        .init("friends every five weeks", 10, every(35, from: 200, 10, outing: 2)),
        .init("friends every six weeks", 10, every(42, from: 200, 10, outing: 2)),
        .init("friends every six weeks, always in the house", 8, every(42, from: 200, 8)),
        .init("a hotel once a month", 10, every(30, from: 200, 10, outing: 2)),
        .init("four weekends", 4, every(21, from: 200, 4, outing: 2)),
        .init("eight weekends, then nothing", 8, every(7, from: 200, 8), atHome: 1),
        .init("four weekends, seven weeks nothing, four weekends", 8, every(7, from: 200, 4) + every(7, from: 270, 4), atHome: 1),
        // A partner, a second flat: no trips.
        .init("partner every two weeks", 0, every(14, from: 200, 20)),
        .init("partner every two weeks, with outings", 0, every(14, from: 200, 20, outing: 2)),
        .init("partner every three weeks, with outings", 0, every(21, from: 200, 14, outing: 2)),
        .init("every weekend for half a year", 0, every(7, from: 200, 26, outing: 2)),
        .init("a caravan every two weeks for five months", 0, every(14, from: 200, 11)),
        // Only in the times it was so.
        .init("weekends in hotels, two years later a flat there", 12, every(21, from: 100, 12, hotel: true) + every(7, from: 700, 14), atHome: 1),
        .init("two years of weekends in hotels, then a flat there", 39, every(21, from: 60, 40, hotel: true) + every(7, from: 900, 14),
              days: 1_100, atHome: 1),
        .init("a partner here, later one there, a holiday here", 1,
              every(7, from: 60, 14) + every(7, from: 700, 14, at: other) + [Stay(first: 815, nights: 14)]),
        .init("weekly, a holiday there in the pause, weekly", 1, every(7, from: 60, 16) + [Stay(first: 290, nights: 14)] + every(7, from: 480, 16)),
        .init("every two weeks, three visits in eight months, every two weeks", 0, every(14, from: 100, 12)
              + [330, 390, 450].map { Stay(first: $0, nights: 2) } + every(14, from: 520, 12)),
        .init("every two weeks, then at Christmas only", 2, every(14, from: 100, 12) + [500, 865].map { Stay(first: $0, nights: 3) }),
        .init("weekly, two years with one holiday 22 km away, weekly", 1, every(7, from: 60, 16)
              + [Stay(first: 450, nights: 14, place: .init(latitude: 51.1, longitude: 13.3))] + every(7, from: 900, 16), days: 1_100),
        // One long stay is no visit, and makes the few beside it none.
        .init("one semester, then four weekends", nil, [Stay(first: 300, nights: 150, outing: 7)] + every(14, from: 470, 4)),
        .init("four weekends, then one semester", nil, every(14, from: 230, 4) + [Stay(first: 300, nights: 150, outing: 7)]),
        .init("one summer of ten weeks, then four weekends", nil, [Stay(first: 300, nights: 70, outing: 7)] + every(14, from: 385, 4)),
        .init("a semester with every second weekend elsewhere", nil, (0..<10).map { Stay(first: 300 + 15 * $0, nights: 12) }
              + (0..<9).map { Stay(first: 312 + 15 * $0, nights: 2, place: other) }),
        .init("the same holiday every year, a move, four visits", nil,
              (0..<4).map { Stay(first: 180 + 365 * $0, nights: 14) } + every(14, from: 1_319, 4), days: 2_600, atHome: 0.6, movedAt: 1_295),
        // Too few in a row on either side of two weeks elsewhere: the app asks about the place, as before.
        .init("seven weekends, two weeks elsewhere, seven weekends", nil,
              every(7, from: 200, 7) + [Stay(first: 249, nights: 12, place: other)] + every(7, from: 263, 7), atHome: 1),
        .init("a flat in the first year, in the third only days there and a week in a hotel", 1, every(14, from: 60, 12)
              + [Stay(first: 860, nights: 7, place: .init(latitude: 50.95, longitude: 13.3))]
              + [800, 814, 828, 842, 874, 888, 902, 916, 930, 944, 958].map { Stay(first: $0, nights: 0, isDayOut: true) }, days: 1_100),
    ]
}

extension TripDetector {
    /// The trips of `photos` that stay trips beside the places `found`, and the photos in the albums that stand for the others. Trips that are a
    /// habit anyway (E30-50) are among them: only what the places change is asked here.
    func trips(in photos: [AssetSnapshot], beside found: [RegularPlace], answers: RecurringPlaceAnswers = .init(), home: HomeSettings = .init(),
               theirs: Set<AlbumistID> = [], corrections: TripCorrections = .init()) -> (trips: [Trip], album: Set<AssetID>) {
        let all = analyse(in: photos, corrections: corrections, places: answers, home: home).trips
        let visits = found.without(answers).visits(among: all, theirs: theirs, corrections: corrections)
        let facts = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, AssetFacts(asset: $0)) })
        let regular = ProposalEngine(settings: OrganizationSettings(), calendar: calendar).regularDestinations(all, facts: facts, regularVisits: visits)
        let routine = regular.outings.intersection(visits.keys)
        let destinations = regular.destinations.filter { !routine.isDisjoint(with: $0.trips) }
        return (all.filter { !routine.contains($0.id) }, Set(destinations.flatMap(\.members)))
    }
}

/// The places the user is regularly at, found by themselves (A274, E30-229, E30-235).
@Suite("Places the user is regularly at")
struct RegularPlacesTests {
    let detector = TripDetector(calendar: Fixture.calendar)

    func trips(_ photos: [AssetSnapshot], _ regular: [RegularPlace], answers: [PlaceAnswer] = []) -> [Trip] {
        detector.trips(in: photos, beside: regular, answers: .init(places: answers)).trips
    }

    @Test(arguments: VisitLife.all)
    func everyLifeHasItsTrips(_ life: VisitLife) throws {
        let photos = life.photos, found = try detector.regularPlaces(in: photos)
        let today = trips(photos, []), trips = trips(photos, found)
        #expect(trips.count == life.trips ?? today.count, "today \(today.count), found \(found.map(\.times))")
        #expect(found.isEmpty == (trips.count == today.count))
        // It only ever takes trips away: those left are those of before.
        #expect(trips.allSatisfy(today.contains))
    }

    @Test func theLivesAreWhole() {
        #expect(VisitLife.all.count == 32)
        #expect(Set(VisitLife.all.map(\.name)).count == 32)
    }

    // MARK: One place

    /// The partner every two weeks for a year and a half, and a holiday elsewhere.
    static let weekends = VisitLife("weekends", 1, VisitLife.every(21, from: 200, 28) + [.init(first: 395, nights: 8, place: VisitLife.other)], days: 800)
    static func day(_ number: Int) -> Date { VisitLife.start + Double(number) * 86_400 }

    @Test func aPlaceHasItsMiddleItsTimeAndTheIDOfAnAnswer() throws {
        let photos = Self.weekends.photos, places = try detector.regularPlaces(in: photos), place = try #require(places.first)
        #expect(places.count == 1)
        #expect(GeoMath.distance(place.center, VisitLife.partner) < 30)
        #expect(place.times == [DateInterval(start: Self.day(200), end: .distantFuture)])
        #expect(RecurringPlaceAnswers().answering(false, at: place.center, name: nil, date: .now).places.first?.id == place.id)
        // Only the holiday is a trip, and every photo of the visits is in one album.
        let there = Set(photos.filter { GeoMath.distance($0.location!, VisitLife.partner) < 1_000 }.map(\.id))
        let now = detector.trips(in: photos, beside: places)
        #expect(now.trips.count == 1)
        #expect(now.album == there)
        // Nobody is asked about it.
        let analysis = detector.analyse(in: photos), before = RecurringPlaceReport(analysis, trips: analysis.trips, answers: .init())
        #expect(before.candidates.count == 1)
        let report = before.with(places, home: .init())
        #expect(report.candidates.isEmpty)
        #expect(report.regular == places)
    }

    /// The user's own answer wins, in both directions.
    @Test func anAnswerOfTheUserWins() throws {
        let photos = Self.weekends.photos, found = try detector.regularPlaces(in: photos), center = try #require(found.first).center
        let today = trips(photos, []).count
        #expect(today > 10)
        #expect(trips(photos, found).count == 1)
        for (isOften, count) in [(false, today), (true, 1)] {
            let answers = RecurringPlaceAnswers().answering(isOften, at: center, name: nil, date: .now)
            let still = try detector.regularPlaces(in: photos, places: answers)
            #expect(still == found, "found all the same, for the day the answer is taken back")
            #expect(still.without(answers).isEmpty)
            #expect(trips(photos, still, answers: answers.places).count == count)
        }
    }

    /// A trip the user chose, named, split or joined, or that has its album stays one, those around it go.
    @Test func aTripOfTheUserStays() throws {
        let photos = Self.weekends.photos, all = trips(photos, []), mine = all[5], found = try detector.regularPlaces(in: photos)
        let left = detector.trips(in: photos, beside: found, theirs: [mine.id]).trips
        #expect(left.count == 2 && left.contains(mine))
        // Split on its second evening: both parts.
        let split = TripCorrections(forcedBreaks: [mine.start + 86_400])
        #expect(detector.trips(in: photos, beside: found, corrections: split).trips.count { $0.span.intersects(mine.span) } == 2)
        // Joined with the next: one trip.
        let joined = TripCorrections(forcedJoins: [DateInterval(start: mine.start, end: all[6].end)])
        #expect(detector.trips(in: photos, beside: found, corrections: joined).trips.count { $0.span.intersects(mine.span) } == 1)
    }

    /// The partner every weekend, then moving in there: seen from the home of today those weekends were at home, but not then. The user says since
    /// when they live there, and the weekends before are no trips either.
    @Test func theVisitsBeforeMovingInStayNone() throws {
        let visits = VisitLife.every(7, from: 100, 40), moved = 400, photos = VisitLife("moved in", nil, visits, days: moved).photos
            + (0..<500).flatMap { day in [8, 19].map { hour in
                AssetSnapshot(id: AssetID("new-\(day)-\(hour)"), kind: .image, creationDate: Self.day(moved + day) + Double(hour) * 3_600,
                              location: VisitLife.partner)
            } }
        let home = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: VisitLife.partner, components: nil), confirmedFrom: Self.day(moved))
            .addingFormer(FormerHome(place: HomePlace(center: VisitLife.home, components: nil), until: Self.day(moved)), date: .now)
        func trips(_ found: [RegularPlace], _ home: HomeSettings) -> Int {
            detector.trips(in: photos, beside: found, home: home).trips.count
        }
        #expect(trips([], home) > 20)
        let found = try detector.regularPlaces(in: photos, home: home)
        #expect(found.contains { GeoMath.distance($0.center, VisitLife.partner) < 1_000 })
        #expect(trips(found, home) == 0)
        // „Dein Zuhause“ does not list the home itself as another place.
        #expect(found.toShow(beside: VisitLife.partner, .init()).isEmpty)
        #expect(found.toShow(beside: VisitLife.home, .init()) == found && found.toShow(beside: nil, .init()) == found)
        // One 20 km from the home of today is listed: the visits before the move are taken back there.
        #expect(found.toShow(beside: GeoCoordinate(latitude: VisitLife.partner.latitude + 0.18, longitude: VisitLife.partner.longitude), .init()) == found)
        // As long as the user has not said it, the photos tell of one home, and nothing was a trip.
        let unsaid = try detector.regularPlaces(in: photos)
        #expect(trips([], .init()) == 0 && trips(unsaid, .init()) == 0)
    }

    /// Without a home nobody can tell a visit from a journey.
    @Test func withoutAHomeThereAreNone() throws {
        let photos = Self.weekends.photos
        #expect(try detector.regularPlaces(in: photos, home: HomeSettings(mode: .none)).isEmpty)
        #expect(try detector.regularPlaces(in: []).isEmpty)
        #expect(try detector.regularPlaces(in: photos.filter { GeoMath.distance($0.location!, VisitLife.home) > 1_000 }).isEmpty)
    }

    /// Photos the partner sent say where they were. And one spot needs sure positions.
    @Test func onlyOwnPhotosWithASurePositionCount() throws {
        func changed(_ change: (inout AssetSnapshot) -> Void) -> [AssetSnapshot] {
            Self.weekends.photos.map { photo in
                var photo = photo
                if GeoMath.distance(photo.location!, VisitLife.partner) < 1_000 { change(&photo) }
                return photo
            }
        }
        #expect(try detector.regularPlaces(in: changed { $0.originalFilename = "IMG-20200719-WA0004.jpg" }).isEmpty)
        #expect(try detector.regularPlaces(in: changed { $0.locationAccuracy = 1_500 }).isEmpty)
        #expect(try detector.regularPlaces(in: changed { $0.locationAccuracy = 40 }).count == 1)
    }

    // MARK: Later

    /// Found once, it is asked for again from the home it was found from: photos that tell of another home later do not bring all the trips back
    /// and take them away again (in a year of 141 random people with such a place one in eight lost it in some week). Its id and its center stay.
    @Test func aPlaceIsAskedForAgainFromItsHome() throws {
        let photos = Self.weekends.photos, known = try detector.regularPlaces(in: photos)
        #expect(known.first?.homes.count == 1)
        #expect(GeoMath.distance(try #require(known.first?.homes.first), VisitLife.home) < 1_000)
        // The photos tell of a home near the partner for all times.
        let other = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: .init(latitude: 50.95, longitude: 13.3), components: nil))
        #expect(try detector.regularPlaces(in: photos, home: other).contains { GeoMath.distance($0.center, VisitLife.partner) < 1_000 } == false)
        let still = try detector.regularPlaces(in: photos, home: other, known: known).filter { $0.id == known[0].id }
        #expect(still == known)
        // The middle moves a little with new photos: the same place.
        var moved = known
        moved[0].center.latitude += 0.05
        let again = try detector.regularPlaces(in: photos, known: moved)
        #expect(again.map(\.center) == moved.map(\.center) && again.map(\.times) == known.map(\.times))
    }

    /// But what the photos of the place itself say counts: without half of the nights it is none any more.
    @Test func withoutItsPhotosItIsNoneAnyMore() throws {
        let photos = Self.weekends.photos, known = try detector.regularPlaces(in: photos)
        let fewer = photos.filter { GeoMath.distance($0.location!, VisitLife.partner) > 1_000 || $0.creationDate! < Self.day(230) }
        #expect(try detector.regularPlaces(in: fewer, known: known).isEmpty)
    }

    /// Found again from what was found: nothing changes, on every clock.
    @Test(arguments: ["Europe/Berlin", "America/New_York", "Pacific/Auckland", "Asia/Kolkata"])
    func theSecondTimeIsAsTheFirst(zone: String) throws {
        var calendar = Fixture.calendar
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        for life in [Self.weekends, VisitLife.all[21], VisitLife.all[23]] {
            let photos = life.photos, first = try TripDetector(calendar: calendar).regularPlaces(in: photos)
            #expect(!first.isEmpty)
            #expect(try TripDetector(calendar: calendar).regularPlaces(in: photos, known: first) == first)
            // The clock of home is another since: the same days.
            let later = try detector.regularPlaces(in: photos, known: first)
            #expect(later.map(\.times.count) == first.map(\.times.count))
            #expect(trips(photos, later).count == trips(photos, try detector.regularPlaces(in: photos)).count)
        }
    }

    /// The visits end: the time ends with the last of them once it is ten weeks ago, and a holiday there a year later is a trip.
    @Test func theTimeEndsWithTheVisits() throws {
        let visits = VisitLife.every(14, from: 100, 20), last = 368
        func known(_ days: Int, _ known: [RegularPlace] = []) throws -> [RegularPlace] {
            try detector.regularPlaces(in: VisitLife("visits end", nil, visits, days: days, atHome: 1).photos, known: known)
        }
        let open = try known(last + 60)
        #expect(open.first?.times == [DateInterval(start: Self.day(100), end: .distantFuture)])
        let closed = try known(last + 90, open)
        #expect(closed.first?.times == [DateInterval(start: Self.day(100), end: Self.day(last + 1))])
        #expect(closed == (try known(last + 90)))
        let holiday = VisitLife("visits end", 1, visits + [.init(first: 750, nights: 12)])
        #expect(trips(holiday.photos, try detector.regularPlaces(in: holiday.photos, known: closed)).count == 1)
    }

    @Test func theDiagnosticReportHasNumbersOnly() throws {
        let found = try detector.regularPlaces(in: Self.weekends.photos)
        #expect(found.diagnosticLine(answers: .init()) == "regular places 1, answered by the user 0, times 1, going on 1")
        let no = RecurringPlaceAnswers().answering(false, at: found[0].center, name: "Musterstadt", date: .now)
        #expect(found.diagnosticLine(answers: no) == "regular places 1, answered by the user 1, times 0, going on 0")
    }

    @Test func aStopIsHeard() {
        #expect(throws: CancellationError.self) { try detector.regularPlaces(in: Self.weekends.photos, stoppingWhen: { true }) }
    }

    /// They are found again by every analysis and stored with what it found, never with the user's own answers.
    @Test func theyAreStoredWithTheReport() throws {
        let found = try detector.regularPlaces(in: Self.weekends.photos)
        let report = RecurringPlaceReport().with(found, home: .init())
        #expect(try JSONDecoder().decode(RecurringPlaceReport.self, from: JSONEncoder().encode(report)).regular == found)
    }
}
