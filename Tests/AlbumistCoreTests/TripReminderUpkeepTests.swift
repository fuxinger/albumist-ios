import Foundation
import Testing
@testable import AlbumistCore

/// iOS's list of notifications, as far as the reminders use it.
actor FakeReminderCenter: TripReminderCenter {
    private(set) var list: [String: [String: String]]
    private(set) var log: [String] = []
    /// iOS takes only so many of Albumist's.
    var room = 64
    var refused: Set<String> = []

    init(_ list: [String: [String: String]] = [:]) { self.list = list }

    func refuse(_ identifiers: Set<String>) { refused = identifiers }
    func forgetLog() { log = [] }

    func pending() -> [TripReminderNotice.Pending] {
        list.sorted { $0.key < $1.key }.map { TripReminderNotice.Pending(identifier: $0.key, userInfo: $0.value) }
    }

    func remove(_ identifiers: [String]) {
        log.append("remove \(identifiers.count)")
        identifiers.forEach { list[$0] = nil }
    }

    func add(_ notice: TripReminderNotice) throws {
        log.append("add")
        guard !refused.contains(notice.identifier), list.count < room else { throw CancellationError() }
        list[notice.identifier] = notice.userInfo
    }
}

/// When the reminders are planned anew and what iOS has afterwards (`TripReminderUpkeep`), and a trip left out from the notification
/// itself (`TripReminderInbox`).
@Suite("Keeping iOS's reminders right")
struct TripReminderUpkeepTests {
    static func notices(_ trips: [String], title: String = "t") -> [TripReminderNotice] {
        trips.enumerated().map { index, trip in
            TripReminderNotice(.init(trip: id(trip), firstDay: 100 + index * 10, day: 9_500 + index * 7, years: 3), title: title, body: "b")
        }
    }

    typealias Step = TripReminderUpkeep.Step

    static func step(_ isOn: Bool? = true, _ permission: FinishNotice.Permission? = .allowed, access: Bool = true, knows: Bool = true) -> Step {
        TripReminderUpkeep.step(.init(isOn: isOn, permission: permission, hasPhotoAccess: access, knowsTrips: knows))
    }

    @Test("Planned only with a yes, iOS's and the photos'; without one of them all go at once")
    func steps() {
        #expect(Self.step() == .plan)
        #expect(Self.step(nil) == .clear, "not asked yet")
        #expect(Self.step(false) == .clear)
        #expect(Self.step(true, .denied) == .clear)
        #expect(Self.step(true, .notAsked) == .clear)
        #expect(Self.step(true, .allowed, access: false) == .clear, "nothing leads to a trip nobody can see")
        #expect(Self.step(false, nil, knows: false) == .clear, "a no waits for nothing")
    }

    @Test("While the trips are made anew, or iOS did not answer, what is planned stays")
    func notKnown() {
        #expect(Self.step(knows: false) == .leave)
        #expect(Self.step(true, nil) == .leave)
        #expect(Self.step(true, .denied, knows: false) == .clear)
    }

    @Test("iOS has exactly the reminders wanted, and a second time nothing is done")
    func bring() async {
        let center = FakeReminderCenter(["analysis.finished": [:], "trip.anniversary.gone.2027": [:]])
        let wanted = Self.notices(["a", "b", "c"])
        #expect(await TripReminderUpkeep.bring(wanted, to: center) == wanted)
        #expect(await Set(center.pending().map(\.identifier)) == Set(wanted.map(\.identifier) + ["analysis.finished"]))
        await center.forgetLog()
        #expect(await TripReminderUpkeep.bring(wanted, to: center) == wanted)
        #expect(await center.log.isEmpty)
        // Another language: the same three, replaced.
        #expect(await TripReminderUpkeep.bring(Self.notices(["a", "b", "c"], title: "One year ago today"), to: center).count == 3)
        #expect(await center.log == ["add", "add", "add"])
        #expect(await center.pending().count == 4)
        // Off: only what is not Albumist's reminders is left.
        #expect(await TripReminderUpkeep.bring([], to: center).isEmpty)
        #expect(await center.pending().map(\.identifier) == ["analysis.finished"])
    }

    /// "Ist unklar, ob ein Schritt geklappt hat, gilt er als nicht erledigt."
    @Test("One that iOS did not take is not planned, and comes the next time")
    func refused() async {
        let center = FakeReminderCenter()
        let wanted = Self.notices(["a", "b", "c"])
        await center.refuse([wanted[1].identifier])
        #expect(await TripReminderUpkeep.bring(wanted, to: center) == [wanted[0], wanted[2]])
        await center.refuse([])
        #expect(await TripReminderUpkeep.bring(wanted, to: center) == wanted)
        // An older one stays under the identifier when its successor is refused: it is not what was wanted.
        let changed = Self.notices(["a", "b", "c"], title: "other")
        await center.refuse([changed[0].identifier])
        #expect(await TripReminderUpkeep.bring(changed, to: center) == [changed[1], changed[2]])
    }

    @Test("Stopped half way, the next one brings the rest")
    func stopped() async {
        let center = FakeReminderCenter(["trip.anniversary.gone.2027": [:]])
        let wanted = Self.notices(["a", "b"])
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            #expect(await TripReminderUpkeep.bring(wanted, to: center).isEmpty)
        }.value
        #expect(await center.pending().isEmpty, "what is wanted no more goes all the same")
        #expect(await TripReminderUpkeep.bring(wanted, to: center) == wanted)
    }

    // MARK: - Left out from the notification

    @Test("The choice waits until the stored settings have it")
    func inbox() {
        var inbox = TripReminderInbox()
        inbox.add(TripReminderTarget(trip: id("a"), firstDay: 100))
        inbox.add(TripReminderTarget(trip: id("a"), firstDay: 100))
        #expect(inbox.trips.count == 1)
        var settings = inbox.added(to: ReminderSettings(isOn: true))
        #expect(settings.isMuted(id("a"), days: 100...110))
        #expect(settings.isMuted(id("new"), days: 95...110), "put together with the days before it")
        #expect(settings.isOn == true)
        // Storing failed: read again, it is still there.
        inbox.isStored(in: ReminderSettings(isOn: true))
        #expect(inbox.trips.count == 1)
        settings = inbox.added(to: ReminderSettings(isOn: true), days: [id("a"): 100...112])
        #expect(settings.isMuted(id("later"), days: 104...112), "with the trip's own days")
        inbox.isStored(in: settings)
        #expect(inbox.trips.isEmpty)
    }

    /// BEFUNDE Z621, E2: at the start the trips are not known yet, and the choice is stored with the first day only. Split later, the second
    /// part has another id: it stays left out, as after the same choice in the trip's menu.
    @Test("Left out while Albumist was not running, then split")
    func leftOutThenSplit() {
        var inbox = TripReminderInbox()
        inbox.add(TripReminderTarget(trip: id("a"), firstDay: 100))
        let atTheStart = inbox.added(to: ReminderSettings(isOn: true))
        let known = inbox.added(to: atTheStart, days: [id("a"): 100...114])
        #expect(known.muted == [id("a"): 100...114])
        #expect(known.isMuted(id("a"), days: 100...106) && known.isMuted(id("second"), days: 107...114))
        // Stored before the trips were known: the next look at them makes up for it, though the inbox is empty by then.
        inbox.isStored(in: atTheStart)
        #expect(inbox.trips.isEmpty && inbox.added(to: atTheStart, days: [id("a"): 100...114]) == known)
        // The days of a choice made in the menu stay as they were: put together and split again, the other part was never left out.
        var menu = ReminderSettings()
        menu.mute(id("a"), days: 100...106)
        menu.know([id("a"): 100...114])
        #expect(menu.muted == [id("a"): 100...106])
    }

    @Test("Wanted again meanwhile, it is not left out by the old choice")
    func inboxAndUnmute() {
        var inbox = TripReminderInbox()
        inbox.add(TripReminderTarget(trip: id("a"), firstDay: 100))
        inbox.add(TripReminderTarget(trip: id("b"), firstDay: 200))
        inbox.unmute(id("a"), days: 100...110)
        #expect(inbox.trips.map(\.trip) == [id("b")])
        #expect(!inbox.added(to: ReminderSettings()).isMuted(id("a"), days: 100...110))
    }

    // MARK: - What lies over the tabs

    @Test("What lies over the tabs closes first, but not a purchase or while albums are made")
    func covers() {
        var covers = OpenCovers<Int>()
        #expect(covers.step(makingAlbums: false, buying: false) == .goes)
        #expect(covers.step(makingAlbums: true, buying: false) == .goes, "the preview is a page, not a cover")
        covers.opened(1, .closes)
        covers.opened(2, .closes)
        #expect(covers.step(makingAlbums: false, buying: false) == .closes)
        #expect(covers.step(makingAlbums: true, buying: false) == .waits)
        #expect(covers.step(makingAlbums: false, buying: true) == .waits, "the settings buy too (Z622)")
        covers.opened(3, .stays)
        #expect(covers.step(makingAlbums: false, buying: false) == .waits)
        covers.closed(3)
        covers.closed(1)
        covers.closed(1)
        #expect(covers.step(makingAlbums: false, buying: false) == .closes)
        #expect(!covers.isEmpty)
        covers.closed(2)
        #expect(covers.isEmpty)
        #expect(covers.step(makingAlbums: false, buying: false) == .goes)
    }

    // MARK: - The menus and the big photo

    @Test("Only a trip there is a reminder of offers it")
    func choice() {
        var reminders = ReminderSettings(isOn: true)
        #expect(reminders.choice(for: id("a"), days: 100...101, photos: 10) == .mute)
        #expect(reminders.choice(for: id("a"), days: 100...100, photos: 90) == nil)
        #expect(reminders.choice(for: id("a"), days: 100...109, photos: 9) == nil)
        reminders.mute(id("a"), days: 100...101)
        #expect(reminders.choice(for: id("a"), days: 100...101, photos: 10) == .unmute)
    }

    @Test("The long press has it before Not now, in the open suggestion's order")
    func menu() {
        let items = SuggestionMenu(.init(action: .create, canReshape: true, offersNotATrip: true, reminder: .mute)).items
        #expect(items.suffix(4) == [.reshapeTrip, .notATrip, .reminder(.mute), .notNow])
        #expect(!SuggestionMenu(.init(action: .create)).items.contains { $0.id.hasPrefix("remind") })
        #expect(SuggestionMenu(.init(action: .create, setAside: true, reminder: .unmute)).entries.last?.id == "remindAgain")
        var asked = 0
        _ = SuggestionMenu(action: .create, made: true, working: false, waits: false, selecting: false, setAside: { false }, canReshape: { false },
                           offersNotATrip: { false }, canAnswerNotATrip: { true }, reminder: { asked += 1; return .mute })
        #expect(asked == 0, "a card without a menu reads nothing")
    }

    @Test("Left out, the trip of this day gives up the big photo at once, any other trip keeps it")
    func bigPhoto() {
        var visit = StartVisit()
        visit.hero = TravelHero(trip: id("a"), reason: .anniversary(years: 1))
        visit.remindsNoMore(of: id("b"))
        #expect(visit.hero != nil)
        visit.remindsNoMore(of: id("a"))
        #expect(visit.hero == nil)
        visit.hero = TravelHero(trip: id("a"), reason: .newest)
        visit.remindsNoMore(of: id("a"))
        #expect(visit.hero != nil)
    }
}
