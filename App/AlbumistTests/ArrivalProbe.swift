import Foundation
import QuartzCore
import SwiftUI
import Testing
import UIKit
import UserNotifications
import AlbumistCore
@testable import Albumist

/// What only a Mac can show of the reminders of trips (A158, Z483), once in the Mac proof (`FilmProofGate`): a tap on a notification closes
/// what lies over the app's real tabs and then opens the trip, and iOS keeps the reminders as it is told. The tap itself is
/// `AppModel.arrival`, which is all the notification sets.
///
/// Among the picture tests, so that it never has the screen together with one of them.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn), arguments: ArrivalCover.allCases)
    func anArrivalClosesWhatIsOpen(_ cover: ArrivalCover) async throws { try await ArrivalProbe.arrive(over: cover) }

    /// "Spiel meinen Film aus …" (A217): the page of the trip comes, and its film over it.
    @Test(.enabled(if: FilmProofGate.isOn), arguments: [ArrivalCover.nothing, .settings, .film])
    func aFilmAskedForPlaysOnItsTripsPage(_ cover: ArrivalCover) async throws { try await ArrivalProbe.arrive(over: cover, film: true) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func iOSKeepsTheReminders() async throws { try await ArrivalProbe.keepReminders() }
}

/// What lies over the tabs when the tap comes.
enum ArrivalCover: String, CaseIterable, Sendable {
    case nothing, settings, photo, photoAndItsFacts, film
    /// Apple's map of all places, from the globe; its list is a sheet over it.
    case map
    /// It stays, and the trip opens once it is closed.
    case purchase
    /// The trip is gone: the start page, and a word about it.
    case settingsForATripThatIsGone

    var count: Int {
        switch self {
        case .nothing: 0
        case .photoAndItsFacts, .map: 2
        default: 1
        }
    }
}

@MainActor
private enum ArrivalProbe {
    // MARK: The way into the app

    static func arrive(over cover: ArrivalCover, film: Bool = false) async throws {
        guard AccessibilityHost.enabled else { throw ScreenRendering.RenderError.noAccessibility }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("arrival-\(UUID().uuidString)", isDirectory: true)
        let model = try PassportFixture.modelWithMap(in: folder), window = UIWindow(windowScene: scene)
        ScreenImageTests.keepPhotos(for: model, width: window.bounds.width - 2 * Theme.Spacing.l)
        window.rootViewController = UIHostingController(rootView: MainTabs().environment(model).environment(Purchases.shared))
        window.makeKeyAndVisible()
        defer {
            model.quickCreatePurchase = nil
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        try #require(await until(15) { object("overview.settings", in: window) != nil }, "\(cover): the start page did not draw")
        try #require(await until(20) { model.travel.map?.summary != nil }, "\(cover): no map of the trips")
        try? await Task.sleep(for: .seconds(1))
        #expect(CoverStack.shared.open.step(makingAlbums: false, buying: false) == .goes, "\(cover): something said it was open before anything was")
        try await lay(cover, model, window)
        try? await Task.sleep(for: .seconds(1))
        let lying = covers(over: window)
        #expect(lying == cover.count, "\(cover): \(lying) over the tabs")

        // Lisbon: another trip than the one whose page the photo was opened from.
        let trip = try #require(model.proposals.first { film ? model.travel.plays($0.id) : $0.title == ScreenFixture.trips[1].title })
        let first = try #require(model.factsByID.tripDays[trip.id]).lowerBound
        if film { return try await playAtArrival(TripReminderTarget(trip: trip.id, firstDay: first), over: cover, model, window) }
        let isGone = cover == .settingsForATripThatIsGone
        let began = CACurrentMediaTime()
        // A day before all the trips: the fixture's span several years, and a day within one finds it.
        model.arrival = .trip(isGone ? TripReminderTarget(trip: AlbumistID("gone"), firstDay: 1)
                                     : TripReminderTarget(trip: trip.id, firstDay: first))
        if cover == .purchase {
            try? await Task.sleep(for: .seconds(3))
            #expect(covers(over: window) == 1 && model.arrival != nil, "the purchase sheet did not stay")
            model.quickCreatePurchase = nil
        }
        if isGone {
            let isSaid = await until(8) { model.message?.title == AppMessage.tripGone.title && covers(over: window) == 1 }
            #expect(isSaid, "nothing says that the trip is gone")
            model.message = nil
        }
        let isThere = await until(8) {
            covers(over: window) == 0 && model.arrival == nil && (isGone ? pages(in: window) == 1 : shows(ScreenFixture.trips[1].city, in: window))
        }
        print("SCREEN_FACT arrival over \(cover): there \(isThere) after \(Int((CACurrentMediaTime() - began) * 1_000)) ms, "
              + "\(covers(over: window)) over the tabs, \(pages(in: window)) pages, taken \(model.arrival == nil)")
        #expect(isThere, "\(cover): the trip's page did not come")
        #expect(CoverStack.shared.open.step(makingAlbums: false, buying: false) == .goes, "\(cover): one still says it is open")
        try? await Task.sleep(for: .seconds(1))
    }

    /// The film asked for with Siri: what lay over the tabs is gone, the trip's page is there, and its film alone lies over it.
    private static func playAtArrival(_ target: TripReminderTarget, over cover: ArrivalCover, _ model: AppModel, _ window: UIWindow) async throws {
        let began = CACurrentMediaTime(), before = window.rootViewController?.presentedViewController
        model.arrival = .film(target)
        let plays = await until(20) {
            guard let film = window.rootViewController?.presentedViewController, film !== before, !film.isBeingDismissed else { return false }
            return covers(over: window) == 1 && pages(in: window) > 1 && model.arrival == nil && model.filmAtArrival == nil
        }
        print("SCREEN_FACT film asked for over \(cover): plays \(plays) after \(Int((CACurrentMediaTime() - began) * 1_000)) ms, "
              + "\(covers(over: window)) over the tabs, \(pages(in: window)) pages, message \(model.message?.title ?? "none")")
        #expect(plays && model.message == nil, "\(cover): the film did not come")
        #expect(CoverStack.shared.open.step(makingAlbums: false, buying: false) == .closes, "\(cover): nothing says that a film is open")
        // Its first seconds, for the recording; and it stays.
        try? await Task.sleep(for: .seconds(6))
        #expect(covers(over: window) == 1 && pages(in: window) > 1, "\(cover): the film did not stay")
    }

    private static func lay(_ cover: ArrivalCover, _ model: AppModel, _ window: UIWindow) async throws {
        switch cover {
        case .nothing:
            break
        case .settings, .settingsForATripThatIsGone:
            try await tap("overview.settings", in: window) { covers(over: window) == 1 }
        case .film:
            // The large trip of the start page changes from one opening to the next, and not each one plays as a film (Mac run 51629176064):
            // then one on the shelf under it does.
            let buttons = ["startPage.hero.play", "startPage.trip.play"]
            _ = await until(8) { buttons.contains { object($0, in: window) != nil } }
            try await tap(buttons.first { object($0, in: window) != nil } ?? buttons[0], in: window) { covers(over: window) == 1 }
        case .map:
            try await tap("startPage.map", in: window) { pages(in: window) > 1 }
            try? await Task.sleep(for: .seconds(2))
            try await tap("world.map", in: window) { covers(over: window) == cover.count }
        case .photo, .photoAndItsFacts:
            let trip = try #require(model.proposals.first { $0.title == ScreenFixture.trips[0].title })
            model.route = .suggestion(trip.id)
            try #require(await until(8) { pages(in: window) > 1 }, "the trip's page did not open")
            try #require(await until(10) { scrollOn(to: "proposalPhotos.photo", in: window) }, "no photo on the trip's page")
            try await tap("proposalPhotos.photo", in: window) { object("viewer.close", in: window) != nil }
            if cover == .photoAndItsFacts { try await tap("viewer.info", in: window) { covers(over: window) == 2 } }
        case .purchase:
            model.quickCreatePurchase = QuickCreatePurchase(id: try #require(model.proposals.first).id)
            try #require(await until(8) { covers(over: window) == 1 }, "the purchase sheet did not come")
        }
    }

    private static func tap(_ id: String, in window: UIWindow, until isDone: () -> Bool) async throws {
        let isDrawn = await until(8) { object(id, in: window) != nil }
        let known = ScreenTree.objects(in: window).map { ScreenTree.identifier(of: $0) }.filter { !$0.isEmpty }
        try #require(isDrawn, "no \(id) among \(known)")
        let isTaken = object(id, in: window)?.accessibilityActivate() == true || press(id, in: window)
        #expect(isTaken, "\(id) took no tap")
        let isOpen = await until(8, isDone)
        try #require(isOpen, "\(id) opened nothing")
    }

    /// A button of the photo viewer's bar is one of UIKit's own, which leaves VoiceOver's tap to a touch in its middle.
    private static func press(_ id: String, in window: UIWindow) -> Bool {
        guard let place = object(id, in: window)?.accessibilityFrame else { return false }
        let middle = CGPoint(x: place.midX, y: place.midY)
        let under = ScreenTree.views(in: window, of: UIControl.self).filter { $0.convert($0.bounds, to: nil).contains(middle) }
        guard let button = under.min(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) else { return false }
        print("SCREEN_FACT arrival: \(id) pressed as \(type(of: button))")
        button.sendActions(for: .touchUpInside)
        return true
    }

    /// One screen further down, until the thing is there.
    private static func scrollOn(to id: String, in window: UIWindow) -> Bool {
        if object(id, in: window) != nil { return true }
        guard let page = ScreenTree.views(in: window, of: UIScrollView.self).max(by: { $0.contentSize.height < $1.contentSize.height }) else { return false }
        let lowest = page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.height
        page.contentOffset.y = min(lowest, page.contentOffset.y + page.bounds.height * 0.6)
        window.layoutIfNeeded()
        return false
    }

    /// How many sheets and full screens lie over the tabs, an alert too.
    private static func covers(over window: UIWindow) -> Int {
        var count = 0, top = window.rootViewController
        while let next = top?.presentedViewController {
            count += 1
            top = next
        }
        return count
    }

    /// How many pages the tab in front has on its stack.
    private static func pages(in window: UIWindow) -> Int {
        var waiting = [window.rootViewController].compactMap { $0 }
        while let next = waiting.popLast() {
            if let stack = next as? UINavigationController, stack.viewIfLoaded?.window != nil { return stack.viewControllers.count }
            waiting += next.children
        }
        return 0
    }

    /// The page on top is this trip's, not only its card on the start page.
    private static func shows(_ name: String, in window: UIWindow) -> Bool {
        guard pages(in: window) > 1, object("proposal.more", in: window) != nil else { return false }
        return ScreenTree.objects(in: window).contains { $0.accessibilityLabel?.contains(name) == true }
    }

    private static func object(_ id: String, in window: UIWindow) -> NSObject? {
        ScreenTree.objects(in: window).last { ScreenTree.identifier(of: $0) == id }
    }

    private static func until(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    // MARK: iOS's own list

    /// iOS takes a year of reminders, each for nine o'clock on its day, gives back what is not wanted any more, and knows the button.
    /// The provisional permission is the one iOS gives without asking.
    static func keepReminders() async throws {
        let isAllowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .provisional])
        try #require(isAllowed, "iOS allowed no notifications")
        let today = LocalTime.day(LocalTime.wallClock(.now, in: .current))
        // Three trips a year or two ago, whose days come in two, thirty and three hundred days.
        let trips = [2, 30, 300].map { days in
            let first = today + days - 365
            return TripReminders.Trip(id: AlbumistID("proof-\(days)"), days: first...(first + 4), photos: 40, favorites: 2)
        }
        let wanted = TripReminders.plan(trips, today: today, minute: 0, spent: []).map {
            TripReminderNotice($0, title: TripReminderWords.title(years: $0.years), body: TripReminderWords.body, calendar: "\(Calendar.current.identifier)")
        }
        #expect(wanted.count >= 3, "planned \(wanted.count)")
        let live = TripReminderNotifications()
        // On 24.12.2026 (run 51545423476) iOS said "provisional" and still took no notification at all from the test's app ("Source is not
        // authorized"), a plain one no more than a reminder. So that is asked first, for a while; without it nothing is proven here.
        var said = await Self.whatIOSSays(of: try #require(wanted.first))
        for _ in 0..<10 where !said.takesAny {
            try? await Task.sleep(for: .seconds(1))
            said = await Self.whatIOSSays(of: wanted[0])
        }
        print("SCREEN_FACT reminders: \(said.words)")
        guard said.takesAny else {
            print("SCREEN_FACT reminders: NOT PROVEN, iOS takes no notification from this app")
            return
        }
        let has = await TripReminderUpkeep.bring(wanted, to: live)
        #expect(has == wanted, "iOS took \(has.count) of \(wanted.count)")
        let days = await Self.days()
        for notice in wanted {
            let day = days[notice.identifier]
            #expect(day == [notice.year, notice.month, notice.day, 9, 0], "\(notice.year)-\(notice.month)-\(notice.day): iOS has \(day ?? [])")
        }
        print("SCREEN_FACT reminders: iOS has \(days.count) of \(wanted.count), \(days.values.sorted { $0.lexicographicallyPrecedes($1) })")
        await TripReminderNotifications.remove(of: trips[0].id)
        let left = await Self.days()
        #expect(left.keys.allSatisfy { !$0.hasPrefix(TripReminderNotice.start(of: trips[0].id)) } && left.count < days.count)
        await TripReminderUpkeep.bring([], to: live)
        let none = await Self.days()
        #expect(none.isEmpty, "iOS kept \(none.count)")
        let buttons = await Self.buttons()
        #expect(buttons[TripReminderNotifications.category] == [TripReminderNotifications.muteAction], "\(buttons)")
        print("SCREEN_FACT reminders: buttons \(buttons)")
    }

    /// What iOS answers to a reminder and to a plain notification in ten minutes, which it keeps until it is taken back here.
    nonisolated private static func whatIOSSays(of notice: TripReminderNotice) async -> (takesAny: Bool, words: String) {
        let center = UNUserNotificationCenter.current(), content = UNMutableNotificationContent(), plain = "proof.plain"
        content.title = "Plain"
        var words = ["status \(await center.notificationSettings().authorizationStatus.rawValue)"], takesAny = false
        do {
            let later = UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false)
            try await center.add(UNNotificationRequest(identifier: plain, content: content, trigger: later))
            takesAny = await center.pendingNotificationRequests().contains { $0.identifier == plain }
            words.append("a plain one: taken, there \(takesAny)")
        } catch {
            words.append("a plain one: \(error)")
        }
        do {
            try await TripReminderNotifications().add(notice)
            let isThere = await center.pendingNotificationRequests().contains { $0.identifier == notice.identifier }
            words.append("a reminder: taken, there \(isThere)")
        } catch {
            words.append("a reminder: \(error)")
        }
        center.removePendingNotificationRequests(withIdentifiers: [plain, notice.identifier])
        return (takesAny, words.joined(separator: "; "))
    }

    /// When iOS shows each reminder it has: year, month, day, hour, minute on this clock.
    nonisolated private static func days() async -> [String: [Int]] {
        var days: [String: [Int]] = [:]
        for request in await UNUserNotificationCenter.current().pendingNotificationRequests() where request.identifier.hasPrefix(TripReminderNotice.prefix) {
            let date = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            let parts = date.map { Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: $0) }
            days[request.identifier] = [parts?.year, parts?.month, parts?.day, parts?.hour, parts?.minute].map { $0 ?? -1 }
        }
        return days
    }

    /// The buttons iOS knows, by category.
    nonisolated private static func buttons() async -> [String: [String]] {
        var buttons: [String: [String]] = [:]
        for category in await UNUserNotificationCenter.current().notificationCategories() {
            buttons[category.identifier] = category.actions.map(\.identifier)
        }
        return buttons
    }
}
