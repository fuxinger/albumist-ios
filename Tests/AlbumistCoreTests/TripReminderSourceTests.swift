import Foundation
import Testing
import AlbumistTestSupport

/// The reminders of trips as the App wires them (A158, Fuchs 23.12.2026, E30-126); the rules are in `TripRemindersTests`,
/// `TripReminderNoticeTests`, `TripReminderUpkeepTests` and `ReminderSettingsTests`. The App does not build on Linux, so these read its code.
@Suite("Reminders of trips in the App")
struct TripReminderSourceTests {
    static let center = "App/Albumist/Platform/TripReminderNotifications.swift"
    static let card = "App/Albumist/Views/Start/TripReminderCard.swift"
    static let model = "App/Albumist/Model/AppModel+Reminders.swift"
    static let app = "App/Albumist/Model/AppModel.swift"
    static let router = "App/Albumist/Platform/NotificationRouter.swift"

    static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path), keepStrings: true) }

    static func body(_ path: [String], in file: String) throws -> String {
        try #require(AppSource.body(of: path, in: try code(file)), "\(path) is not there")
    }

    // MARK: What the notification gives away

    /// "Auf dem Sperrbildschirm steht nie, wo du warst": what iOS shows is the title and the text, which know only the years, and nothing
    /// else is put into the notification: no picture, no second line, no name.
    @Test func theNotificationShowsNoPlaceNoNameNoPhoto() throws {
        let request = try Self.body(["static func request("], in: Self.center)
        let set = request.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("content.") }
            .compactMap { $0.split(separator: " ").first.map(String.init) }
        #expect(set == ["content.title", "content.body", "content.categoryIdentifier", "content.interruptionLevel", "content.userInfo"])
        #expect(request.contains("content.interruptionLevel = .passive"), "it may light up the screen")
        let plan = try Self.body(["func keepReminders("], in: Self.model)
        #expect(plan.contains("TripReminderNotice($0, title: TripReminderWords.title(of: $0), body: TripReminderWords.body(of: $0), calendar: calendar)"))
        let words = try Self.body(["enum TripReminderWords"], in: Self.center)
        for wrong in ["title:", "place", "proposal", "AlbumProposal"] { #expect(!words.contains(wrong), "\(wrong) in the words") }
    }

    /// With previews hidden iOS shows the title, which gives nothing away, and "Eine deiner Reisen".
    @Test func hiddenPreviewsStayUseful() throws {
        let category = try Self.body(["static var notificationCategory"], in: Self.center)
        #expect(category.contains("hiddenPreviewsBodyPlaceholder: String(localized: \"Eine deiner Reisen\")"))
        #expect(category.contains(".hiddenPreviewsShowTitle"))
    }

    /// Nine o'clock where the iPhone is then: a time zone in the trigger would hold the one of the day it was planned.
    @Test func nineOClockWhereTheIPhoneIsThen() throws {
        let center = try Self.code(Self.center)
        #expect(!center.lowercased().contains("timezone"))
        #expect(try Self.body(["static func day("], in: Self.center).contains("TripReminders.hour"))
    }

    /// Every call of `setNotificationCategories` replaces all categories: with a second one the buttons of the first were gone.
    @Test func allCategoriesAreSetInOneCall() throws {
        let calls = try AppSource.swiftFiles(under: "App/Albumist").flatMap { AppSource.calls(of: "setNotificationCategories(", in: try Self.code($0)) }
        #expect(calls == ["[finished, TripReminderNotifications.notificationCategory]"])
    }

    // MARK: The way into the app

    /// A tap leads through `arrival`, which closes what lies over the tabs first (Z483); "Nicht an diese Reise erinnern" opens nothing.
    @Test func whatComesFromOutsideWaitsForTheTabs() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            #expect(!(try Self.code(path)).contains("AppModel.shared.route"), "\(path) opens a page under whatever lies over the tabs")
        }
        let tapped = try Self.body(["func reminderTapped("], in: Self.router)
        #expect(tapped.contains("AppModel.shared.arrival = .trip(target)"))
        #expect(tapped.contains("AppModel.shared.leaveOut(target)"))
        #expect(try Self.code(Self.router).contains("AppModel.shared.arrival = .page(.proposals)"))
        #expect(try Self.body(["struct MainTabs"], in: "App/Albumist/Views/RootView.swift").contains(".opensArrivals {"))
    }

    /// Z606: with the `async` form of the delegate's method Swift calls iOS's completion handler on a thread of its pool, and UIKit may end
    /// the app there ("Call must be made on main thread"). So nowhere in the App, and here every way through a tap ends on the main thread.
    @Test func iOSHearsOfATapOnTheMainThread() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let flat = try Self.code(path).filter { !$0.isWhitespace }
            #expect(!flat.contains("didReceiveresponse:UNNotificationResponse)async"), "\(path)")
            #expect(!flat.contains("willPresentnotification:UNNotification)async"), "\(path)") // Z665
        }
        let tap = try Self.body(["withCompletionHandler completionHandler: @escaping () -> Void)"], in: Self.router)
        let task = try #require(tap.range(of: "Task { @MainActor in"))
        #expect(tap.components(separatedBy: "completionHandler").count == 2 && tap[..<task.lowerBound].contains("Answered(call: completionHandler)"))
        #expect(!tap.contains("return") && !tap.contains("guard"), "a way out without an answer")
        #expect(tap[task.upperBound...].components(separatedBy: "answered.call()").count == 2)
        #expect(tap.filter { !$0.isWhitespace }.hasSuffix("answered.call()}}"), "\(tap)")
    }

    /// Everything the app lays over the tabs closes when a tap leads elsewhere: every sheet by its size, every full screen in its own view.
    /// One that did not would hide the page the tap opened, as all did before (Z483).
    @Test func everythingOverTheTabsClosesForATap() throws {
        let sheetSize = try Self.body(["struct SheetSizeModifier", "func body("], in: "App/Albumist/DesignSystem/SheetSize.swift")
        #expect(sheetSize.contains(".closesForArrival(size == .fitted ? .stays : .closes)"), "the purchase sheet must stay, the others close")
        let fullScreens = [
            "PhotoViewer(": "App/Albumist/Views/PhotoViewer.swift", "StartFilm(": "App/Albumist/Views/Start/StartTravel.swift",
            "PassportMomentView(": "App/Albumist/Views/Passport/PassportMomentView.swift",
            "PhotoStoryView(": "App/Albumist/Map/World/PhotoStoryView.swift", "WorldMapView(": "App/Albumist/Map/World/WorldMapView.swift",
            "TimeJourneyView(": "App/Albumist/Views/Journey/TimeJourneyView.swift",
            "OwnWorldFilm(": "App/Albumist/OwnWorld/OwnWorldPage.swift",
        ]
        for (name, file) in fullScreens {
            #expect(try Self.body(["struct \(name.dropLast())", "var body"], in: file).contains(".closesForArrival"), "\(name) stays over the tabs")
        }
        var covers = 0
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let code = try Self.code(path)
            for part in code.components(separatedBy: ".fullScreenCover(").dropFirst() {
                covers += 1
                let start = String(part.prefix(260))
                #expect(fullScreens.keys.contains { start.contains($0) }, "\(path): a full screen that this test does not know: \(start.prefix(80))")
            }
        }
        #expect(covers > 15, "\(covers)")
    }

    /// A sheet without the app's size rule would not close either: the ones of these two files stand inside another sheet or full screen,
    /// which closes with them.
    @Test func everySheetHasItsSize() throws {
        let inside: Set = ["App/Albumist/Views/HomeSettingsView.swift", "App/Albumist/Map/World/WorldMapView.swift"]
        for path in AppSource.swiftFiles(under: "App/Albumist") where !inside.contains(path) {
            let code = try Self.code(path)
            let sheets = code.components(separatedBy: ".sheet(").count - 1, sizes = code.components(separatedBy: ".sheetSize(").count - 1
            #expect(sheets <= sizes, "\(path): \(sheets) sheets, \(sizes) sizes")
        }
    }

    /// The trip on its page as a suggestion that exists, found again by its days under a new id; gone, it is said, but not while the trips
    /// are being made.
    @Test func aTripThatIsGoneIsSaid() throws {
        let go = try Self.body(["struct ArrivalGate", "func go("], in: "App/Albumist/Views/ArrivalGate.swift")
        #expect(go.contains("model.arrival = nil"), "it would lead there again")
        #expect(go.contains("if model.knowsTrips { model.message = .tripGone }"))
        #expect(try Self.body(["var knowsTrips"], in: Self.model).contains("snapshot != nil && !suggestionsRebuilding && restoreFailed == nil"))
    }

    // MARK: The choices

    /// Both ways to say no reach the stored settings: the switch, the card and the menus at once, the notification also when iOS woke
    /// Albumist only for it.
    @Test func everyChoiceIsStored() throws {
        for name in ["func choose(", "func takeThoseLeftOut(", "func answerReminders("] {
            #expect(try Self.body([name], in: Self.model).contains("saveSettings()"), "\(name)")
        }
        #expect(try Self.code("App/Albumist/Views/SettingsView.swift").contains(".onChange(of: model.settings) { model.saveSettings() }"))
        let load = try Self.body(["func load("], in: Self.app)
        let settings = try #require(load.range(of: "followReminders(store)"), "the start does not take in what the notification was told")
        let pipeline = try #require(load.range(of: "pipeline = AnalysisPipeline("))
        #expect(settings.upperBound < pipeline.lowerBound)
        #expect(try Self.body(["func followReminders("], in: Self.app).contains("store.setValue(settings, forKey: Key.settings)"))
    }

    /// The copy of the decisions, taken in after the start, never brings a reminder back that was said no to meanwhile.
    @Test func aRestoreKeepsTheQuieterChoice() throws {
        let restored = try Self.body(["func reloadRestoredState("], in: Self.app)
        #expect(restored.contains("settings.reminders.keepingQuieterChoices(of: chosen.reminders)"))
        #expect(restored.contains("if keepsChoice || keepsReminders { saveSettings() }"))
    }

    /// The first question about the reminders is not the one after the analysis: "Bescheid sagen" says nothing about an analysis nobody asked for.
    @Test func theirQuestionPromisesNothingAboutTheAnalysis() throws {
        #expect(try Self.body(["func ask("], in: "App/Albumist/Views/Start/RingCard.swift").contains("if forFinish && granted"))
        #expect(try Self.code(Self.model).contains("ask.ask(forFinish: false)"))
        #expect(try Self.code(Self.card).contains("notifications.ask(forFinish: false)"))
        #expect(!(try Self.code(Self.card)).contains(".ask()"))
    }

    /// The question is the last card and never beside another one: every card over it makes the page busy.
    @Test func theQuestionStandsAlone() throws {
        let file = "App/Albumist/Views/OverviewView.swift"
        let cards = try Self.body(["struct StartTopCards", "var body"], in: file), busy = try Self.body(["struct StartTopCards", "var needsTheUser"], in: file)
        let slot = try #require(cards.range(of: "TripReminderSlot(isBusy: needsTheUser)"))
        for (card, reason) in [("InterruptedPlanCard(", "model.interruptedPlan != nil"), ("RestoredFromBackupCard(", "model.restoredFromBackup != nil"),
                               ("HomeQuestionSlot(", "model.homeQuestionStep != nil"), ("RecheckedSuggestionsCard(", "model.recheckedSuggestions > 0"),
                               ("HomeChangeCard(", "model.homeChangeNotice != nil"), ("LimitedAccessCard(", "model.access == .limited"),
                               ("EmptyLibraryCard(", "empty != nil"), ("place == .startTop", "place == .startTop"), ("firstFinishAgain", "firstFinishAgain")] {
            let at = try #require(cards.range(of: card), "\(card)")
            #expect(at.upperBound < slot.lowerBound, "\(card) stands under the question")
            #expect(busy.contains(reason), "\(card) does not hold the question back")
        }
        #expect(cards.components(separatedBy: "Card(").count - 1 == 6, "a new card: it must hold the question back too")
    }

    /// Every way to leave a trip out: its page, the long press on its card and on the big photo, and none for a trip that is never reminded of.
    @Test func aTripIsLeftOutWhereItsOtherActionsAre() throws {
        let page = try Self.body(["var moreActions"], in: "App/Albumist/Views/ProposalViews.swift")
        #expect(page.contains("if let choice = model.reminderChoice(for: proposal) {"))
        #expect(try Self.code("App/Albumist/Model/AppModel+LongPress.swift").contains("reminder: { reminderChoice(for: proposal) }"))
        #expect(try Self.code("App/Albumist/Views/Start/Stage/TravelStageView.swift").contains(".modifier(TripReminderPhotoMenu(hero: hero))"))
        #expect(try Self.body(["struct TripReminderPhotoMenu", "func body("], in: Self.card).contains("if case .anniversary = hero.reason {"))
    }

    // MARK: Quiet where nobody asked

    /// iOS is not touched by the unit tests' host, nor by a UI run that does not ask for it, whose start page shows no question either.
    @Test func testRunsKnowNothingOfThem() throws {
        let allowed = try Self.body(["struct TripReminderKeeper", "static var isAllowed"], in: Self.card)
        #expect(allowed.contains("UITestSupport.isRunning ? UITestSupport.asksTripReminders : !Purchases.hostsUnitTests"))
        let card = try Self.body(["func reminderCard("], in: Self.model)
        #expect(card.contains("guard !UITestSupport.isRunning || UITestSupport.asksTripReminders else { return nil }"))
        #expect(try Self.code("App/Albumist/App/AlbumistApp.swift").contains(".modifier(TripReminderKeeper())"))
    }

    /// A trip that is over is told of on the next morning although Albumist was not opened (A277). iOS starts the app for that without a
    /// screen: its answer about notifications is not known yet, and after a refresh that failed the trips are none or those of before. Then
    /// the plan would be empty and take back the reminders of a whole year.
    @Test func theNightRunKeepsThemToo() throws {
        let night = try Self.body(["func keepRemindersAtNight("], in: Self.model)
        #expect(night.contains("guard TripReminderKeeper.isAllowed, phase == .ready, settings.reminders.isOn == true else { return }"))
        let asked = try #require(night.range(of: "await ask.refresh()")), kept = try #require(night.range(of: "await keepReminders("))
        #expect(asked.upperBound < kept.lowerBound)
        #expect(night.contains("knowsTrips: knowsTrips && isFresh") && night.contains("permission: ask.permission"))
        let run = try Self.body(["func runBackgroundRefinement("], in: Self.app)
        let isFresh = "derivedCalls.lastShown > refreshes && derivedCalls.isNewest(derivedCalls.lastShown)"
        let plan = try #require(run.range(of: "await keepRemindersAtNight(isFresh: \(isFresh))"))
        #expect(run[..<plan.lowerBound].contains("if succeeded, next == .nothing, !refinementHeldByPause {"))
        // What may use up the window comes after it.
        for later in ["selfCheck.lookAtNight(", "OwnerCheckStore.shared.night("] {
            #expect(try #require(run.range(of: later)).lowerBound > plan.upperBound, "\(later) before the reminders")
        }
    }

    /// One plan for the open app and the night run, made from everything: two would take back each other's.
    @Test func thereIsOnePlan() throws {
        let plan = try Self.body(["func keepReminders("], in: Self.model)
        #expect(plan.contains("TripReminders.plan(trips, home: home, log: log, today: today, minute: minute)"))
        let trips = try Self.body(["func tripsToRemindOf("], in: Self.model)
        #expect(trips.contains("mayRemind(of: trip, days: $0)") && trips.contains("films.trip(trip.id)?.isSample != true"))
        #expect(trips.contains("recurringPlaceQuestion(for: $0) != nil") && trips.contains("isOftenHere: oftenHere.contains(trip.id)"))
        for path in AppSource.swiftFiles(under: "App/Albumist") where path != Self.model {
            #expect(!(try Self.code(path)).contains("TripReminders.plan("), "\(path) plans on its own")
        }
    }

    /// The diagnosis says how it stands, never which trip or when.
    @Test func theDiagnosisNamesNoTripAndNoDay() throws {
        #expect(try Self.body(["func diagnosticReport("], in: Self.app).contains("lines.append(reminderReport)"))
        let report = try Self.body(["var reminderReport"], in: Self.model) + Self.body(["func summary("], in: "App/Albumist/Model/TripReminderStore.swift")
        for wrong in [".title", "rawValue", ".date", "formatted"] { #expect(!report.contains(wrong), "\(wrong)") }
    }

    /// Every text is there in English too.
    @Test func theTextsAreTranslated() throws {
        let data = try Data(contentsOf: AppSource.root.appendingPathComponent("App/Albumist/Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: Any])
        for key in ["Nicht an diese Reise erinnern", "Wieder an diese Reise erinnern", "Eine deiner Reisen", "Da ging deine Reise los. Weißt du noch, wohin?",
                    "Deine Reise ist fertig", "Deine Fotos sind geordnet. Erlebe die Reise noch einmal.",
                    "Heute vor einem Jahr ging es los", "Vor einem Jahr ging es los", "Heute vor %@ Jahren ging es los", "Vor %@ Jahren ging es los",
                    "Soll Albumist dich an deine Reisen erinnern?", "Ja, erinnern", "Nein, danke", "Albumist erinnert dich an deine Reisen.",
                    "Mitteilungen", "An deine Reisen erinnern", "In den iPhone-Einstellungen erlauben", "Reise nicht gefunden",
                    "Diese Reise ist nicht mehr in deinen Fotos."] {
            #expect(strings[key] != nil, "\(key)")
        }
    }
}
