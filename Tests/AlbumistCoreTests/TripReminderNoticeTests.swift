import Foundation
import Testing
@testable import AlbumistCore

/// What iOS is given of a reminder and what is taken back (`TripReminderNotice`), and which trip a tap opens (`TripReminderTarget`).
@Suite("A reminder as iOS is given it")
struct TripReminderNoticeTests {
    static func notice(_ trip: String, _ year: Int = 2027, title: String = "Heute vor einem Jahr", firstDay: Int? = nil) throws -> TripReminderNotice {
        let day = try TripAnniversaryTests.day(year, 2, 28)
        let first = try firstDay ?? TripAnniversaryTests.day(2024, 2, 29)
        let reminder = TripReminders.Reminder(trip: AlbumistID(trip), firstDay: first, day: day, years: year - 2024)
        return TripReminderNotice(reminder, title: title, body: "Da ging deine Reise los.")
    }

    static func pending(_ notices: [TripReminderNotice]) -> [TripReminderNotice.Pending] {
        notices.map { TripReminderNotice.Pending(identifier: $0.identifier, userInfo: $0.userInfo) }
    }

    @Test("The calendar day it comes on, one identifier per trip and year")
    func date() throws {
        let notice = try Self.notice("abc")
        #expect((notice.year, notice.month, notice.day) == (2027, 2, 28))
        #expect(notice.identifier == "trip.anniversary.abc.2027")
        #expect(notice.identifier.hasPrefix(TripReminderNotice.start(of: id("abc"))))
        #expect(!notice.identifier.hasPrefix(TripReminderNotice.start(of: id("ab"))), "never another trip's")
        #expect(TripReminderTarget(userInfo: notice.userInfo) == notice.target)
    }

    @Test("The second opening changes nothing")
    func secondOpening() throws {
        let wanted = [try Self.notice("a"), try Self.notice("b"), try Self.notice("c", 2028)]
        let first = TripReminderNotice.changes(from: [], to: wanted)
        #expect(first.remove.isEmpty)
        #expect(first.add == wanted)
        let second = TripReminderNotice.changes(from: Self.pending(wanted).reversed(), to: wanted)
        #expect(second.remove.isEmpty)
        #expect(second.add.isEmpty)
    }

    @Test("Gone trips and changed texts are taken back, everything else of Albumist stays")
    func changes() throws {
        let old = [try Self.notice("a"), try Self.notice("b"), try Self.notice("c")]
        let foreign = [
            TripReminderNotice.Pending(identifier: "analysis.finished", userInfo: [:]),
            TripReminderNotice.Pending(identifier: "analysis.progress", userInfo: ["trip": "a"]),
        ]
        // b speaks another language now, c is gone, d is new.
        let wanted = [try Self.notice("a"), try Self.notice("b", title: "One year ago today"), try Self.notice("d")]
        let changes = TripReminderNotice.changes(from: foreign + Self.pending(old), to: wanted)
        #expect(changes.remove == ["trip.anniversary.c.2027"], "b is replaced in one step")
        #expect(changes.add == [wanted[1], wanted[2]])
        // Everything off: all of its own, none of the others.
        #expect(TripReminderNotice.changes(from: foreign + Self.pending(old), to: []).remove == old.map(\.identifier))
        // One of an earlier build without the mark is handed over again.
        let bare = TripReminderNotice.Pending(identifier: wanted[0].identifier, userInfo: [:])
        #expect(TripReminderNotice.changes(from: [bare], to: [wanted[0]]).add == [wanted[0]])
        // The trip begins on another day now, though the reminder comes on the same one.
        let moved = try Self.notice("a", firstDay: TripAnniversaryTests.day(2024, 2, 28))
        #expect(TripReminderNotice.changes(from: Self.pending(old), to: [moved]).add == [moved])
    }

    @Test("Another calendar on the iPhone: told anew, in its years")
    func anotherCalendar() throws {
        let reminder = TripReminders.Reminder(trip: id("a"), firstDay: 100, day: 465, years: 1)
        let old = TripReminderNotice(reminder, title: "t", body: "b", calendar: "gregorian")
        let new = TripReminderNotice(reminder, title: "t", body: "b", calendar: "buddhist")
        #expect(TripReminderNotice.changes(from: Self.pending([old]), to: [new]).add == [new])
        #expect(old.identifier == new.identifier)
    }

    // MARK: - Where a tap leads

    @Test("The trip with that id and day")
    func theTrip() {
        let target = TripReminderTarget(trip: id("a"), firstDay: 100)
        #expect(target.found(among: [id("a"): 100...110, id("b"): 100...105]) == id("a"))
        #expect(target.found(among: [id("a"): 98...110]) == id("a"), "it begins earlier now, still the same trip")
    }

    @Test("Split, put together or found anew: the trip that has the day")
    func changedTrips() {
        let target = TripReminderTarget(trip: id("a"), firstDay: 100)
        #expect(target.found(among: [id("a"): 105...110, id("b"): 100...104]) == id("b"), "the id stayed with the later part")
        #expect(target.found(among: [id("z"): 90...110, id("y"): 120...130]) == id("z"), "put together with the one before")
        #expect(target.found(among: [id("y"): 100...104, id("x"): 90...101]) == id("y"), "another id on a new iPhone")
        #expect(target.found(among: [id("y"): 120...130, id("x"): 80...99]) == nil)
        #expect(target.found(among: [:]) == nil)
        // The one before ended on the day this one began: this one is gone (Z621, E4).
        #expect(target.found(among: [id("x"): 90...100]) == nil)
    }

    @Test("What is no reminder leads nowhere")
    func foreign() {
        #expect(TripReminderTarget(userInfo: [:]) == nil)
        #expect(TripReminderTarget(userInfo: ["trip": "a"]) == nil)
        #expect(TripReminderTarget(userInfo: ["trip": "", "firstDay": "3"]) == nil)
        #expect(TripReminderTarget(userInfo: ["trip": "a", "firstDay": "soon"]) == nil)
        #expect(TripReminderTarget(userInfo: ["trip": "a", "firstDay": "-3"])?.firstDay == -3)
    }
}
