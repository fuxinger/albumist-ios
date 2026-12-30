import Foundation
import Testing
@testable import AlbumistCore

/// Which trip is reminded of on which morning (`TripReminders`, A158, E30-126): the day it began, at most one in a week, taking turns.
@Suite("Reminders of trips")
struct TripRemindersTests {
    typealias Trip = TripReminders.Trip

    static func day(_ year: Int, _ month: Int, _ day: Int) throws -> Int { try TripAnniversaryTests.day(year, month, day) }

    static func trip(_ id: String, _ first: Int, nights: Int = 6, photos: Int = 40, favorites: Int = 0) -> Trip {
        Trip(id: AlbumistID(id), days: first...first + nights, photos: photos, favorites: favorites)
    }

    static let morning = 8 * 60, evening = 20 * 60

    @Test("Every trip on its day of the coming year, the next one first")
    func theYear() throws {
        let today = try Self.day(2026, 12, 24)
        let trips = [
            Self.trip("spring", try Self.day(2024, 4, 10)), Self.trip("autumn", try Self.day(2025, 10, 3)),
            Self.trip("outing", try Self.day(2025, 5, 1), nights: 0), Self.trip("few", try Self.day(2025, 6, 1), photos: 9),
            Self.trip("now", try Self.day(2026, 12, 20)), Self.trip("leap", try Self.day(2024, 2, 29)),
        ]
        let plan = TripReminders.plan(trips, today: today, minute: Self.evening)
        #expect(plan.map(\.trip.rawValue) == ["leap", "spring", "autumn", "now"])
        #expect(plan.map(\.years) == [3, 3, 2, 1])
        #expect(plan.map(\.day) == [try Self.day(2027, 2, 28), try Self.day(2027, 4, 10), try Self.day(2027, 10, 3), try Self.day(2027, 12, 20)])
        #expect(plan.map(\.firstDay) == [trips[5], trips[0], trips[1], trips[4]].map(\.days.lowerBound))
    }

    @Test("This morning's only until nine o'clock, and next year's not yet")
    func thisMorning() throws {
        let today = try Self.day(2026, 9, 24)
        let trips = [Self.trip("a", try Self.day(2025, 9, 24))]
        #expect(TripReminders.plan(trips, today: today, minute: 8 * 60 + 59).map(\.day) == [today])
        #expect(TripReminders.plan(trips, today: today, minute: 9 * 60).isEmpty, "the one in a year is planned from tomorrow on")
        #expect(TripReminders.plan(trips, today: today + 1, minute: 0).map(\.years) == [2])
    }

    /// The school holidays: the same week every year. The one with the most favourites begins, then it is the others' turn.
    @Test("Several in one week take turns over the years, one a week")
    func turns() throws {
        // 24, 25 and 27 July 2023: Monday to Thursday. In 2024 Wednesday to Saturday, in 2025 Thursday to Sunday.
        let trips = [
            Self.trip("a", try Self.day(2023, 7, 24), favorites: 3), Self.trip("b", try Self.day(2023, 7, 25), favorites: 9),
            Self.trip("c", try Self.day(2023, 7, 27), favorites: 1),
        ]
        var chosen: [String] = []
        for year in 2024...2029 {
            let plan = TripReminders.plan(trips, today: try Self.day(year, 7, 1), minute: 0).filter { $0.years == year - 2023 }
            for (a, b) in zip(plan, plan.dropFirst()) { #expect(TripReminders.week(of: a.day) != TripReminders.week(of: b.day)) }
            chosen += plan.map(\.trip.rawValue)
        }
        // In 2026 and 2027 the 27th is in a week of its own; from 2028 on all three share one again.
        #expect(chosen == ["b", "a", "b", "c", "a", "c", "b", "a"])
    }

    /// The plan made with a simple look at each day, for the trips of `library(seed:)`.
    static func reference(_ trips: [Trip], today: Int, minute: Int) -> [TripReminders.Reminder] {
        var last: [AlbumistID: Int] = [:], plan: [TripReminders.Reminder] = []
        let first = (trips.map(\.days.lowerBound).min() ?? today)
        for week in TripReminders.week(of: first)...TripReminders.week(of: today + TripReminders.horizon) {
            let days = (week * 7..<week * 7 + 7)
            let all = days.flatMap { day in
                trips.compactMap { trip in
                    TripAnniversary.years(of: trip.days, photos: trip.photos, today: day).map { (trip, day, $0) }
                }
            }
            let best = all.min { a, b in
                let (la, lb) = (last[a.0.id] ?? .min, last[b.0.id] ?? .min)
                return (la, -a.0.favorites, -a.0.days.lowerBound) < (lb, -b.0.favorites, -b.0.days.lowerBound)
            }
            guard let (trip, day, years) = best else { continue }
            last[trip.id] = day
            if day > today || (day == today && minute < 540), day < today + 365 {
                plan.append(TripReminders.Reminder(trip: trip.id, firstDay: trip.days.lowerBound, day: day, years: years))
            }
        }
        return Array(plan.prefix(30))
    }

    static func library(seed: UInt64, count: Int, years: Int) throws -> [Trip] {
        var random = SeededRandom(seed: seed)
        let start = try Self.day(2027 - years, 1, 1)
        // Every trip begins on a day of its own: ties of the day are decided by the id, which the reference leaves out.
        let firsts = Array((start..<start + years * 365).shuffled(using: &random).prefix(count))
        return firsts.enumerated().map { index, first in
            Trip(
                id: AlbumistID("trip-\(index)"), days: first...first + Int.random(in: 0...9, using: &random),
                photos: Int.random(in: 5...60, using: &random), favorites: Int.random(in: 0...4, using: &random)
            )
        }
    }

    @Test("The same as looking at each day by hand, whatever the order of the trips", arguments: 1...12 as ClosedRange<UInt64>)
    func matchesTheReference(seed: UInt64) throws {
        let trips = try Self.library(seed: seed, count: 60, years: 8)
        var random = SeededRandom(seed: seed &* 7)
        let today = try Self.day(2026, 1, 1) + Int.random(in: 0..<700, using: &random)
        for minute in [0, 539, 540, 1_439] {
            let plan = TripReminders.plan(trips, today: today, minute: minute)
            #expect(plan == Self.reference(trips, today: today, minute: minute))
            #expect(plan == TripReminders.plan(trips.shuffled(using: &random), today: today, minute: minute))
        }
    }

    /// The choice for a week does not hang on the day the app was opened: what iOS was given stays right.
    @Test("Opened every day of a year, each week keeps its trip")
    func opensNeverChangeAWeek() throws {
        let trips = try Self.library(seed: 3, count: 30, years: 4)
        let start = try Self.day(2027, 1, 1)
        var byWeek: [Int: TripReminders.Reminder] = [:]
        for today in start..<start + 365 {
            for reminder in TripReminders.plan(trips, today: today, minute: 0) {
                let week = TripReminders.week(of: reminder.day)
                #expect(byWeek[week, default: reminder] == reminder, "week \(week) seen on day \(today - start)")
                byWeek[week] = reminder
            }
        }
        #expect(byWeek.count > 20)
    }

    @Test("A thousand trips of forty years: at most 30 reminders, and the choice takes a moment")
    func aThousandTrips() throws {
        let trips = try Self.library(seed: 9, count: 1_000, years: 40)
        let today = try Self.day(2026, 12, 24)
        let clock = ContinuousClock()
        var plan: [TripReminders.Reminder] = []
        let time = clock.measure { plan = TripReminders.plan(trips, today: today, minute: 0) }
        #expect(plan.count == TripReminders.limit)
        #expect(Set(plan.map { TripReminders.week(of: $0.day) }).count == plan.count)
        #expect(plan.map(\.day) == plan.map(\.day).sorted())
        // Unoptimised and beside thousands of other tests; the iPhone's build is many times faster.
        #expect(time < .seconds(2), "\(time)")
    }

    @Test("The last week of the year and the first of the next one are the same week when they are")
    func aroundNewYear() throws {
        // 1 January 2027 is a Friday: Tuesday 29 December and Saturday 2 January share a week, Monday 4 January does not.
        let trips = [
            Self.trip("dec", try Self.day(2025, 12, 29), favorites: 1), Self.trip("jan", try Self.day(2026, 1, 2)),
            Self.trip("monday", try Self.day(2026, 1, 4)),
        ]
        let plan = TripReminders.plan(trips, today: try Self.day(2026, 12, 24), minute: 0)
        #expect(plan.map(\.trip.rawValue) == ["dec", "monday"])
    }

    @Test("Weeks run from Monday to Sunday, also before 2001")
    func weeks() throws {
        #expect(TripReminders.week(of: 0) == 0)
        #expect(TripReminders.week(of: 6) == 0)
        #expect(TripReminders.week(of: 7) == 1)
        #expect(TripReminders.week(of: -1) == -1)
        #expect(TripReminders.week(of: -7) == -1)
        #expect(TripReminders.week(of: -8) == -2)
        #expect(TripReminders.week(of: try Self.day(2026, 12, 21)) + 1 == TripReminders.week(of: try Self.day(2026, 12, 28)), "two Mondays")
    }

    @Test("A clock set back or no trips: nothing, and no trap")
    func nothing() throws {
        let today = try Self.day(2026, 12, 24)
        #expect(TripReminders.plan([], today: today, minute: 0).isEmpty)
        let trips = [Self.trip("later", today + 400), Self.trip("next", today + 30)]
        #expect(TripReminders.plan(trips, today: today, minute: 0).isEmpty)
        #expect(TripReminders.ofToday(trips, today: today) == nil)
        #expect(TripReminders.plan([Self.trip("a", today - 400)], today: today - 12_000, minute: 0).isEmpty)
    }

    // MARK: - The start page's day

    @Test("The start page names the trip the reminder names")
    func theSameTripOnTheStartPage() throws {
        // All of them began on 24 September, a Friday in 2027 and a Sunday in 2028.
        let trips = [
            Self.trip("a", try Self.day(2023, 9, 24), favorites: 2), Self.trip("b", try Self.day(2025, 9, 24), favorites: 5),
            Self.trip("c", try Self.day(2026, 9, 24), favorites: 5),
        ]
        for year in 2024...2040 {
            let today = try Self.day(year, 9, 24)
            let page = TripReminders.ofToday(trips, today: today)
            #expect(page == TripReminders.plan(trips, today: today, minute: 0).first, "\(year)")
            #expect(page.map { TripReminders.ofToday(trips.reversed(), today: today) == $0 } == true, "\(year)")
        }
        #expect(TripReminders.ofToday(trips, today: try Self.day(2027, 9, 23)) == nil)
    }

    /// The reminder went to another trip of this week: the page still shows the one that began today.
    @Test("A day whose week belongs to another trip still has its own on the start page")
    func theDayOfAnother() throws {
        let trips = [Self.trip("mon", try Self.day(2025, 9, 21), favorites: 9), Self.trip("thu", try Self.day(2025, 9, 24))]
        let thursday = try Self.day(2026, 9, 24)
        #expect(TripReminders.plan(trips, today: thursday - 3, minute: 0).filter { $0.years == 1 }.map(\.trip.rawValue) == ["mon"])
        #expect(TripReminders.ofToday(trips, today: thursday)?.trip == id("thu"))
    }

    // MARK: - What was sent

    /// The trips can change after a reminder came (found anew, set aside): no second one in that week.
    @Test("A week that had its reminder gets no second one")
    func noSecondInAWeek() throws {
        let monday = try Self.day(2026, 9, 21)
        let first = Self.trip("first", try Self.day(2025, 9, 21), favorites: 9), second = Self.trip("second", try Self.day(2025, 9, 24))
        var log = TripReminderLog()
        log.planned(TripReminders.plan([first, second], today: monday, minute: 0), today: monday, minute: 0)
        // Before nine nothing came yet: when the first is set aside, the second takes the week.
        #expect(log.spent(today: monday, minute: Self.morning).isEmpty)
        #expect(TripReminders.plan([second], today: monday, minute: Self.morning, spent: []).first?.trip == id("second"))
        // After nine it came.
        let spent = log.spent(today: monday, minute: 540)
        #expect(spent == [TripReminders.week(of: monday)])
        #expect(TripReminders.plan([second], today: monday, minute: 540, spent: spent).isEmpty)
        // Planning again keeps that in mind, the week after it is forgotten.
        log.planned([], today: monday, minute: 600)
        #expect(log.days == [monday])
        #expect(log.spent(today: monday + 6, minute: 0) == spent)
        #expect(log.spent(today: monday + 7, minute: 0).isEmpty)
        log.planned([], today: monday + 7, minute: 0)
        #expect(log.days.isEmpty)
    }

    /// BEFUNDE Z621, E3: shown on Sunday in Auckland, then a flight to Honolulu, where it is Saturday, or to Los Angeles, where it is early on
    /// the same Sunday. The week had its reminder.
    @Test("Over the date line it does not come again")
    func overTheDateLine() throws {
        let sunday = try Self.day(2026, 9, 27), trip = Self.trip("first", try Self.day(2025, 9, 27))
        var log = TripReminderLog()
        log.planned(TripReminders.plan([trip], today: sunday - 2, minute: 600), today: sunday - 2, minute: 600)
        #expect(log.days.first == sunday)
        let noon = log.spent(today: sunday, minute: 720)
        log.planned(TripReminders.plan([trip], today: sunday, minute: 720, spent: noon), today: sunday, minute: 720)
        for (today, minute) in [(sunday - 1, 1_200), (sunday, 390)] {
            #expect(log.spent(today: today, minute: minute) == [TripReminders.week(of: sunday)])
        }
        // What an earlier build wrote is read as it was; what this one writes keeps it.
        let old = try JSONDecoder().decode(TripReminderLog.self, from: Data(#"{"days":[\#(sunday)]}"#.utf8))
        #expect(old == TripReminderLog(days: [sunday]) && old.spent(today: sunday - 1, minute: 1_200).isEmpty)
        #expect(try JSONDecoder().decode(TripReminderLog.self, from: JSONEncoder().encode(log)) == log)
        // The week after it is forgotten, as ever.
        log.planned([], today: sunday + 1, minute: 0)
        var fresh = TripReminderLog()
        fresh.planned([], today: sunday - 2, minute: 600)
        #expect(log == fresh, "only since when it knows of the reminders is left (A277)")
    }

    @Test("A plan taken back before its morning was never sent")
    func takenBack() throws {
        let monday = try Self.day(2026, 9, 21)
        var log = TripReminderLog(days: [monday + 2, monday + 20])
        log.planned([], today: monday, minute: 600)
        #expect(log.days.isEmpty)
        #expect(log.spent(today: monday + 3, minute: 0).isEmpty)
    }
}
