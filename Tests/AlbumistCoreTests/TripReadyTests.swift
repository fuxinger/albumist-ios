import Foundation
import Testing
@testable import AlbumistCore

/// "Deine Reise ist fertig" (`TripReady`, A277): which trip, on which morning, and only when it is sure that it is over. The cases are those
/// of the independent check of 30.12.2026.
@Suite("A trip that is over")
struct TripReadyTests {
    typealias Trip = TripReminders.Trip
    typealias Photo = TripReady.HomePhoto

    static let today = 9_494 // a Wednesday
    static let night = 2 * 60, evening = 20 * 60
    static let home = GeoCoordinate(latitude: 52.5, longitude: 13.4), nearby = GeoCoordinate(latitude: 52.6, longitude: 13.5)
    static let holiday = GeoCoordinate(latitude: 38.7, longitude: -9.1)

    /// A trip of `length` days whose last day was `ago` days ago.
    static func trip(_ id: String = "a", ago: Int, length: Int = 7, photos: Int = 40, isOftenHere: Bool = false) -> Trip {
        Trip(id: AlbumistID(id), days: (today - ago - length + 1)...(today - ago), photos: photos, isOftenHere: isOftenHere)
    }

    /// At home before every trip here, and again yesterday.
    static let homeAgain = [Photo(day: today - 200, place: home), Photo(day: today - 1, place: nearby)]

    /// A log that knows of the reminders since long ago.
    static func log(_ reminders: [TripReminders.Reminder] = [], on day: Int = today, minute: Int = night) -> TripReminderLog {
        var log = TripReminderLog()
        log.planned([], today: day - 100, minute: minute)
        log.planned(reminders, today: day, minute: minute)
        return log
    }

    static func ready(_ trips: [Trip], home: [Photo] = homeAgain, log: TripReminderLog = log(), today: Int = today,
                      minute: Int = night) -> [TripReminders.Reminder] {
        TripReminders.plan(trips, home: home, log: log, today: today, minute: minute).filter(\.isReady)
    }

    // MARK: Which trip

    @Test("Told on the next morning, with its own days")
    func theNextMorning() {
        let trip = Self.trip(ago: 5)
        #expect(Self.ready([trip]) == [TripReminders.Reminder(trip: trip.id, days: trip.days, day: Self.today)])
        #expect(Self.ready([trip], minute: 9 * 60 - 1).map(\.day) == [Self.today])
        #expect(Self.ready([trip], minute: 9 * 60).map(\.day) == [Self.today + 1], "this morning is over")
    }

    @Test("Its last day was three to fourteen days ago on that morning", arguments: [(2, false), (3, true), (14, true), (15, false)])
    func theAge(_ ago: Int, _ isTold: Bool) {
        let home = [Photo(day: Self.today - 200, place: Self.home), Photo(day: Self.today - 1, place: Self.home)]
        #expect(Self.ready([Self.trip(ago: ago)], home: home).isEmpty != isTold)
        // In the evening the morning is tomorrow's.
        #expect(Self.ready([Self.trip(ago: ago - 1)], home: home, minute: Self.evening).isEmpty != isTold)
    }

    @Test("Two days and ten photos, as for the anniversaries", arguments: [(1, 40, false), (2, 10, true), (2, 9, false)])
    func aTripThatCounts(_ length: Int, _ photos: Int, _ isTold: Bool) {
        #expect(Self.ready([Self.trip(ago: 5, length: length, photos: photos)]).isEmpty != isTold)
    }

    @Test("An outing on the Saturday after it does not hide the big trip, a second trip does")
    func theNewestThatCounts() {
        let italy = Self.trip("italy", ago: 8, length: 21)
        #expect(Self.ready([italy, Self.trip("outing", ago: 4, length: 1)]).map(\.trip) == [italy.id])
        #expect(Self.ready([italy, Self.trip("second", ago: 4, length: 3)]).map(\.trip.rawValue) == ["second"])
    }

    @Test("A place the user is often at is not announced, week after week")
    func theWeekAtWork() {
        for week in 0..<12 {
            let trip = Self.trip("w\(week)", ago: 3 + week % 7, length: 5, isOftenHere: true)
            #expect(Self.ready([trip]).isEmpty)
        }
    }

    // MARK: Home again

    @Test("Without a photo at home after it nobody knows that it is over")
    func notHomeYet() {
        let trip = Self.trip(ago: 5), before = Photo(day: Self.today - 200, place: Self.home)
        #expect(Self.ready([trip], home: []).isEmpty, "no home known")
        #expect(Self.ready([trip], home: [before]).isEmpty)
        #expect(Self.ready([trip], home: [before, Photo(day: trip.days.upperBound, place: Self.home)]).isEmpty, "on its last day")
        #expect(Self.ready([trip], home: [before, Photo(day: trip.days.upperBound + 1, place: Self.home)]).count == 1)
    }

    @Test("A photo dated in the future says nothing: a camera with a wrong year")
    func theFuture() {
        let trip = Self.trip(ago: 5), before = Photo(day: Self.today - 200, place: Self.home)
        #expect(Self.ready([trip], home: [before, Photo(day: Self.today + 1_500, place: Self.home)]).isEmpty)
        #expect(Self.ready([trip], home: [before, Photo(day: Self.today, place: Self.home)]).count == 1)
        let ahead = Trip(id: AlbumistID("ahead"), days: (Self.today + 300)...(Self.today + 310), photos: 40)
        #expect(Self.ready([trip, ahead]).map(\.trip) == [trip.id], "a trip dated ahead hides none")
    }

    /// Two of 71 real trips were told in the middle: for some nights the analysis took the holiday flat for the home.
    @Test("A home that was none before the trip is the trip's own place")
    func theHolidayFlat() {
        let trip = Self.trip(ago: 5), before = Photo(day: trip.days.lowerBound - 30, place: Self.home)
        #expect(Self.ready([trip], home: [before, Photo(day: Self.today - 1, place: Self.holiday)]).isEmpty)
        #expect(Self.ready([trip], home: [Photo(day: Self.today - 1, place: Self.holiday)]).isEmpty, "none known before it")
        let onTheFirstDay = Photo(day: trip.days.lowerBound, place: Self.home)
        #expect(Self.ready([trip], home: [onTheFirstDay, Photo(day: Self.today - 1, place: Self.home)]).isEmpty, "the first day is not before it")
        // Moved within the town: 14 km.
        #expect(Self.ready([trip], home: [before, Photo(day: Self.today - 1, place: Self.nearby)]).count == 1)
    }

    @Test("Fifty thousand photos at home are looked at in a moment")
    func manyPhotos() {
        var home = (0..<50_000).map { index in
            Photo(day: Self.today - 300 - index % 3_000, place: GeoCoordinate(latitude: 52 + Double(index % 700) / 1_000, longitude: 13.4))
        }
        home += (0..<3_000).map { index in
            Photo(day: Self.today - 1 - index % 3, place: GeoCoordinate(latitude: 40 + Double(index % 900) / 1_000, longitude: -3.7))
        }
        let clock = ContinuousClock(), start = clock.now
        #expect(Self.ready([Self.trip(ago: 5)], home: home).isEmpty)
        #expect(clock.now - start < .seconds(5))
    }

    // MARK: Once, and one a week

    @Test("Planned the same at every look until its morning, then never again")
    func once() {
        let trip = Self.trip(ago: 5)
        var log = Self.log()
        for minute in [Self.night, 7 * 60, 8 * 60 + 59] {
            let plan = Self.ready([trip], log: log, minute: minute)
            #expect(plan.map(\.day) == [Self.today])
            log.planned(plan, today: Self.today, minute: minute)
        }
        for (day, minute) in [(Self.today, 9 * 60), (Self.today + 1, Self.night), (Self.today + 7, Self.night)] {
            let plan = Self.ready([trip], log: log, today: day, minute: minute)
            #expect(plan.isEmpty, "told again on day \(day - Self.today)")
            log.planned(plan, today: day, minute: minute)
        }
        // Back over the date line, the day is one earlier again (Z621, E3).
        #expect(Self.ready([trip], log: log, minute: Self.night).isEmpty)
    }

    /// Taken back before nine (reminders off, the trip left out): it was not told.
    @Test("Taken back before its morning it may still come")
    func takenBack() {
        let trip = Self.trip(ago: 5)
        var log = Self.log(Self.ready([trip]))
        log.planned([], today: Self.today, minute: 3 * 60)
        #expect(Self.ready([trip], log: log, minute: 4 * 60).map(\.day) == [Self.today])
    }

    @Test("Found again under another id, grown at an end, or put together it is the same trip")
    func theSameTrip() {
        let trip = Self.trip(ago: 5), days = trip.days
        var log = Self.log([TripReminders.Reminder(trip: trip.id, days: days, day: Self.today)])
        log.planned([], today: Self.today + 1, minute: Self.night)
        let homeLater = Self.homeAgain + [Photo(day: Self.today + 6, place: Self.home)]
        func told(_ id: String, _ days: ClosedRange<Int>) -> Bool {
            let again = [Trip(id: AlbumistID(id), days: days, photos: 40)]
            #expect(!Self.ready(again, home: homeLater, today: Self.today + 7).isEmpty, "without the log it would come")
            return Self.ready(again, home: homeLater, log: log, today: Self.today + 7).isEmpty
        }
        #expect(told("b", days) && told("a", days.lowerBound...days.upperBound + 1) && told("b", days.lowerBound...days.upperBound + 2))
        #expect(told("b", days.lowerBound - 3...days.upperBound) && told("b", days.lowerBound + 3...days.upperBound))
        #expect(!told("c", days.upperBound + 1...days.upperBound + 5), "the next one is another trip")
    }

    @Test("Only trips that were not over when the reminders first knew of it")
    func noOldTrips() {
        let trip = Self.trip(ago: 5)
        #expect(Self.ready([trip], log: TripReminderLog()).isEmpty, "the first look")
        var log = TripReminderLog()
        log.planned([], today: trip.days.upperBound + 1, minute: Self.night)
        #expect(Self.ready([trip], log: log).isEmpty)
        log = TripReminderLog()
        log.planned([], today: trip.days.upperBound, minute: Self.night)
        #expect(Self.ready([trip], log: log).count == 1)
        // The clock stood in 2031 on the first day.
        log = TripReminderLog()
        log.planned([], today: Self.today + 1_800, minute: Self.night)
        log.planned([], today: trip.days.upperBound - 2, minute: Self.night)
        #expect(Self.ready([trip], log: log).count == 1)
    }

    /// Day 9,494 is a Wednesday, its week goes from 9,492 to 9,498.
    @Test("An anniversary keeps its week, before and after its day; the trip comes in the next one while it is news")
    func anniversariesFirst() throws {
        let monday = TripReminders.week(of: Self.today) * 7
        #expect(Self.today - monday == 2)
        func anniversary(on day: Int) throws -> Trip {
            let date = TripAnniversary.date(day)
            let first = try TripAnniversaryTests.day(try #require(date.year) - 2, try #require(date.month), try #require(date.day))
            return Trip(id: AlbumistID("old"), days: first...first + 5, photos: 40)
        }
        for day in [Self.today, monday + 6] {
            let trips = [Self.trip(ago: 5), try anniversary(on: day)]
            let plan = TripReminders.plan(trips, home: Self.homeAgain, log: Self.log(), today: Self.today, minute: Self.night)
            #expect(plan.prefix(2).map(\.day) == [day, monday + 7] && plan.prefix(2).map(\.isReady) == [false, true])
        }
        // This week's was shown on Monday.
        let shown = TripReminders.Reminder(trip: AlbumistID("old"), firstDay: 9_000, day: monday, years: 1)
        var log = Self.log([shown], on: monday)
        log.planned([], today: monday + 1, minute: Self.night)
        #expect(Self.ready([Self.trip(ago: 5)], log: log).map(\.day) == [monday + 7])
        // On Monday it is fifteen days old: no news any more.
        #expect(Self.ready([Self.trip(ago: 10)], log: log).isEmpty)
    }

    @Test("Two trips in a row are told a week apart, never two at once")
    func twoTrips() {
        let first = Self.trip("first", ago: 12, length: 4), second = Self.trip("second", ago: 5, length: 4)
        var log = Self.log(), mornings: [String: Int] = [:]
        for day in (Self.today - 9)...(Self.today + 14) {
            let known = [first, second].filter { $0.days.upperBound < day }
            let home = [Photo(day: Self.today - 200, place: Self.home)] + known.map { Photo(day: $0.days.upperBound + 1, place: Self.home) }
            let plan = Self.ready(known, home: home, log: log, today: day)
            #expect(plan.count <= 1)
            for reminder in plan where reminder.day == day {
                #expect(mornings.updateValue(day, forKey: reminder.trip.rawValue) == nil, "\(reminder.trip.rawValue) twice")
            }
            log.planned(plan, today: day, minute: Self.night)
        }
        #expect(mornings.count == 2)
        #expect(Set(mornings.values.map(TripReminders.week(of:))).count == 2)
    }

    /// Random lives, every night asked: at most one a week, each trip once, only within its days, and never while it goes on.
    @Test("Over years of nights each trip is told once at most, on a morning that fits", arguments: 0..<20)
    func years(_ seed: Int) {
        var random = SplitMix(UInt64(seed)), trips: [Trip] = [], day = 9_000
        while day < 9_700 {
            let length = Int.random(in: 1...16, using: &random)
            trips.append(Trip(id: AlbumistID("t\(trips.count)"), days: day...day + length - 1, photos: Int.random(in: 5...60, using: &random)))
            day += length + Int.random(in: 1...40, using: &random)
        }
        let away = trips.flatMap { Array($0.days) }
        let homeDays = Set((8_900..<9_700).filter { _ in Int.random(in: 0..<4, using: &random) == 0 }).subtracting(away)
        var log = TripReminderLog(), told: [AlbumistID: Int] = [:], weeks: [Int] = []
        for night in 8_950..<9_700 {
            // The analysis knows the photos up to yesterday: of a trip that goes on, its days so far.
            let seen = trips.filter { $0.days.lowerBound < night }.map { trip in
                Trip(id: trip.id, days: trip.days.lowerBound...min(trip.days.upperBound, night - 1), photos: trip.photos)
            }
            let home = homeDays.filter { $0 < night }.map { Photo(day: $0, place: Self.home) }
            let plan = TripReminders.plan(seen, home: home, log: log, today: night, minute: Self.night)
            for reminder in plan where reminder.day == night {
                weeks.append(TripReminders.week(of: night))
                guard reminder.isReady, let trip = trips.first(where: { $0.id == reminder.trip }) else { continue }
                #expect(told.updateValue(night, forKey: trip.id) == nil)
                #expect(TripReady.age.contains(night - trip.days.upperBound) && trip.counts)
                #expect(homeDays.contains { trip.days.upperBound < $0 && $0 < night })
            }
            log.planned(plan, today: night, minute: Self.night)
        }
        #expect(weeks.count == Set(weeks).count, "two in one week")
        #expect(!told.isEmpty)
    }

    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    // MARK: What is kept, and what iOS is given

    @Test("The log of the build before is read as it is, and this one's comes back whole")
    func theStoredLog() throws {
        let old = try JSONDecoder().decode(TripReminderLog.self, from: Data(#"{"days":[9492],"shown":[9492]}"#.utf8))
        #expect(old.since == nil && old.ready.isEmpty && old.spent(today: Self.today, minute: Self.night) == [TripReminders.week(of: 9_492)])
        let log = Self.log(Self.ready([Self.trip(ago: 5)]))
        #expect(log.ready.count == 1)
        #expect(try JSONDecoder().decode(TripReminderLog.self, from: JSONEncoder().encode(log)) == log)
    }

    @Test("What was told long ago is forgotten")
    func theLogStaysSmall() {
        var log = Self.log(Self.ready([Self.trip(ago: 5)]))
        log.planned([], today: Self.today + 30, minute: Self.night)
        #expect(log.ready.count == 1 && log.told(today: Self.today + 30, minute: Self.night).count == 1)
        log.planned([], today: Self.today + 70, minute: Self.night)
        #expect(log.ready.isEmpty)
    }

    /// 27 December to 3 January: the first anniversary is in the year the trip was told as ready.
    @Test("Of one trip iOS keeps both, and takes both back when the trip is left out")
    func ownIdentifier() throws {
        let trip = AlbumistID("newyear"), days = try TripAnniversaryTests.day(2026, 12, 27)...TripAnniversaryTests.day(2027, 1, 3)
        let ready = TripReminderNotice(.init(trip: trip, days: days, day: days.upperBound + 4), title: "Deine Reise ist fertig", body: "")
        let anniversary = TripReminders.Reminder(trip: trip, firstDay: days.lowerBound, day: days.lowerBound + 365, years: 1)
        let year = TripReminderNotice(anniversary, title: "Heute vor einem Jahr", body: "")
        #expect(ready.year == 2027 && year.year == 2027 && ready.identifier != year.identifier)
        for notice in [ready, year] { #expect(notice.identifier.hasPrefix(TripReminderNotice.start(of: trip))) }
        #expect(TripReminderNotice.changes(from: [], to: [ready, year]).add.count == 2)
        // The switch off: all go, "Analyse fertig" stays.
        let pending = [ready, year].map { TripReminderNotice.Pending(identifier: $0.identifier, userInfo: $0.userInfo) }
            + [TripReminderNotice.Pending(identifier: "analysis.finished", userInfo: [:])]
        #expect(Set(TripReminderNotice.changes(from: pending, to: []).remove) == [ready.identifier, year.identifier])
        #expect(TripReminderNotice.changes(from: pending, to: [ready, year]).add.isEmpty)
        #expect(TripReminderTarget(userInfo: ready.userInfo)?.firstDay == days.lowerBound)
    }

    /// The photos at home as the plan gets them: with a place and a date, on their own clocks, without Albumist's sample photos.
    @Test("Which photos stand for home")
    func photosAtHome() throws {
        let date = try #require(ISO8601DateFormatter().date(from: "2026-12-20T23:30:00Z")), sample = try #require(SampleLibrary.specs().first)
        func fact(_ id: String, atHome: Bool, at place: GeoCoordinate?, _ created: Date?) -> AssetFacts {
            var fact = AssetFacts(asset: AssetSnapshot(id: AssetID(id), kind: .image, creationDate: created, location: place))
            fact.atHome = atHome
            return fact
        }
        let facts = [
            fact("home", atHome: true, at: Self.home, date), fact("away", atHome: false, at: Self.holiday, date),
            fact("noPlace", atHome: true, at: nil, date), fact("noDate", atHome: true, at: Self.home, nil),
            fact("sample", atHome: true, at: Self.home, sample.date),
        ]
        let zone = try #require(TimeZone(identifier: "UTC"))
        #expect(FactsByID(facts).photosAtHome(zone: zone) == [Photo(day: try TripAnniversaryTests.day(2026, 12, 20), place: Self.home)])
    }
}
