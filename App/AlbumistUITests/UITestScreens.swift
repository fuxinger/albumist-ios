import XCTest

/// The screens of design wave 1 as every UI test reaches them, by identifier wherever a screen
/// gives one: the words change with the design and the language, the identifiers stay.
///
/// - Tabs (6B; the first one "Reisen" since draft 1 of A95): "Reisen · Unsortiert · Alben · Suche" (`Tabs`).
/// - Cards of the start page (`Cards`): a `PhotoCard` is a container named by the screen's
///   identifier (`suggestion.card.<create|add|name|look|made>`); its body (`photoCard.body`)
///   opens it. A trip on the start page has no other button than "▶" (Entwurf A, E30-100); in a
///   list the action ("Anlegen", "Ergänzen …", "Benennen …", "Ansehen …") is a real button after
///   the body, named with the album for VoiceOver („Kyoto, Oktober 2024“ anlegen).
/// - The analysis (`Analysis`): the start page shows it only while it works or needs the user, and right after a long run
///   "Analyse fertig" with the suggestions waiting (`analysis.finished`). At rest its line is in the first section of the
///   settings (E30-134): "Alle N Fotos analysiert", "58 von 246 Fotos analysiert" (cut off part way), "Fertig, 1 Foto ließ
///   sich nicht lesen" or "Analyse fertig" (something follows later) (`analysis.summary`; none without a photo, D-19); the
///   start page says the same words, to the tests only (`analysis.atRest`). The line opens the sheet "Analyse" with the count,
///   the photos that could not be read and "Neu prüfen" (which closes the sheet).
/// - The start page's ways to several suggestions at once (`StartPage`): "Deine ersten Alben"
///   (`starterSet.create`), "Deine Reisen · Alle anzeigen" and "Weitere Alben" (`startPage.all.trips`,
///   `startPage.all.more`).
/// - The list of suggestions (`SuggestionList`): cards two in a row (`suggestion.row`), and
///   "Auswählen" as in Photos: "Alle auswählen", then "N Alben ansehen" opens the preview.
/// - One suggestion (`SuggestionPage`): the facts line "16 Fotos · 12. bis 16. Oktober", the
///   photos by day (`proposalPhotos.photo`) and the page's own bar (`proposal.bar`).
/// - After "Anlegen" on a card (`QuickCreate`): the banner "„Name“ angelegt" with "Rückgängig".
/// - The purchase sheet (`Purchase`): "Albumist freischalten" with the price, "Kauf
///   wiederherstellen", "Code einlösen" and "Schließen".
/// - The tab "Unsortiert" (`Unsorted`): its filters `library.filter.<area>`, and "Ansehen" in
///   its sheet "Zu Album hinzufügen" (`addToAlbum.create`).
/// - The tab "Alben" (`Albums`): "Verlauf und Rückgängig" (`albums.history`), the only way to
///   the history since 5C, and the album tiles (`album.tile`) with "…" and "Rückgängig machen".
///
/// Each part is `@MainActor` of its own: a type nested in a main-actor type is not on the main
/// actor by itself, and XCUIApplication and XCUIElement belong to it.
///
/// The tabs and the cards are here; the search, the analysis with the trial year, the start
/// page with the suggestions and the purchase sheet, and the tabs "Unsortiert" and "Alben" are
/// in files beside it (`UITestScreens+Search.swift` and the like).
@MainActor
enum UITestScreens {
    /// The tab names as Localizable.xcstrings says them (the search tab carries the system's own).
    struct Tabs: Sendable {
        let suggestions: String
        let unsorted: String
        let albums: String

        /// `suggestions`: the first tab (`MainTab.suggestions`), "Reisen" since draft 1 of A95 (Fuchs 4.12.2026).
        static let german = Tabs(suggestions: "Reisen", unsorted: "Unsortiert", albums: "Alben")
        static let english = Tabs(suggestions: "Trips", unsorted: "Unsorted", albums: "Albums")
        /// The names of before 6B, and the first tab's of before A95: a tab bar that still shows one of them is an old
        /// frame.
        static let before = ["Übersicht", "Mediathek", "Overview", "Library", "Vorschläge", "Suggestions"]
    }

    /// The element of `query` that can be tapped: a sheet at half height leaves the page below
    /// it in the tree, with buttons of the same name ("Neu prüfen" is on both when the library
    /// is empty).
    static func reachable(_ query: XCUIElementQuery) -> XCUIElement {
        query.allElementsBoundByIndex.first(where: \.isHittable) ?? query.firstMatch
    }

    /// The photo viewer's position ("3 von 176") of the photo on screen ("viewer.position"): the
    /// photo's value, its label being where and when it was taken. Nil when it cannot be read.
    static func viewerPosition(_ element: XCUIElement) -> String? {
        guard let snapshot = try? element.snapshot() else { return nil }
        return snapshot.value as? String
    }

    // MARK: Tabs

    /// Back by the bar's first button, never by the start page's gear, which is the first one at
    /// its root. Right after a launch the app can stand still for longer than a test waits for
    /// that page's title: the tap then opened the settings over everything, and test1c went on
    /// tapping in them (full run 51544517030, 24.12.2026).
    static func back(_ app: XCUIApplication) {
        let first = app.navigationBars.firstMatch.buttons.element(boundBy: 0)
        guard first.exists else { return }
        if (try? first.snapshot())?.identifier == "overview.settings" {
            print("UI_FACT back: no back button, the start page is showing")
            return
        }
        first.tap()
    }

    /// A tab bar button by its name ("Reisen", "Unsortiert", "Alben"; the search tab is
    /// `Search.button`): the one every UI test class uses (review S7 of H14; the photo grid's
    /// and the show's tests keep their own copies for now, neither searches). While a search
    /// field shows and the button is missing or cannot be tapped, the search is left first
    /// (`Search.leave`): iOS may fold the tabs into one button beside an active search, and the
    /// keyboard covers the bar (review S4). Then up to two swipes down for a bar that scrolled
    /// away; never a tap into the bar, whose middle is another tab (review S10; in UI runs the
    /// bar does not shrink, `tabBarMinimizeBehavior(.never)`).
    static func tabButton(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let button = app.tabBars.buttons[name]
        func ready() -> Bool { button.exists && button.isHittable }
        if !ready(), app.searchFields.firstMatch.exists {
            Search.leave(app, "tab \(name)")
        }
        expandTabBar(app) { ready() }
        if !ready() { print("UI_FACT tab \(name) cannot be tapped; the tab bar shows \(Search.barFacts(app))") }
        return button
    }

    /// Brings back a tab bar that scrolled away: up to two swipes down, each followed by up to a
    /// second for `done`. No tap into the bar (review S10 of H14).
    static func expandTabBar(_ app: XCUIApplication, until done: () -> Bool) {
        var swipes = 0
        while !done() && swipes < 2 {
            app.swipeDown()
            // The bar expands after the swipe: on as soon as `done`, else the next swipe.
            _ = UITestWait.holds(timeout: 1, done)
            swipes += 1
        }
    }

    // MARK: Cards

    @MainActor
    enum Cards {
        /// The four actions a suggestion card can have (`ProposalCardAction`).
        static let actions = ["create", "add", "name", "look"]

        /// The suggestion cards on screen with `action` ("create", "add", "name" or "look"), or
        /// with any action when nil. A made card (`suggestion.card.made`) is not among them.
        static func cards(_ app: XCUIApplication, action: String? = nil) -> XCUIElementQuery {
            let identifiers = (action.map { [$0] } ?? actions).map { "suggestion.card.\($0)" }
            return app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", identifiers))
        }

        /// The first card with `action`, scrolled to: a shelf or a list may build a card only
        /// once it comes near. Up to `swipes` swipes up.
        static func first(_ app: XCUIApplication, action: String? = nil, swipes: Int = 6, timeout: TimeInterval = 10) -> XCUIElement? {
            let card = cards(app, action: action).firstMatch
            if card.waitUntilExists(timeout: timeout) { return card }
            var tries = 0
            while !card.exists && tries < swipes {
                app.swipeUp()
                tries += 1
                _ = card.waitUntilExists(timeout: 1)
            }
            return card.exists ? card : nil
        }

        /// The card's action button: any button of the card but its body and the big trip's "Film abspielen" (PR #102
        /// run 48223517959: the trip card's first button was the film's, out of reach, and two tests failed on it).
        static func action(of card: XCUIElement) -> XCUIElement {
            card.buttons.matching(NSPredicate(format: "identifier != %@ AND identifier != %@", "photoCard.body", "startPage.trip.play")).firstMatch
        }

        /// The card's button says `word` ("anlegen", "ergänzen", "benennen", "ansehen" or, once
        /// made, "angelegt"). VoiceOver's name of it holds the album since the second review of
        /// the cards („Kyoto, Oktober 2024“ anlegen, „Toskana“ ergänzen); the button shows only
        /// the word ("Anlegen", "Ergänzen …"), which was its name before.
        static func button(_ button: XCUIElement, says word: String) -> Bool {
            let label = button.label
            return label.hasSuffix("“ \(word)") || label.lowercased().hasPrefix(word)
        }

        /// Elements named as `button(_:says:)` takes them, for `containing` on a list's cards.
        static func saying(_ word: String) -> NSPredicate {
            NSPredicate(format: "label ENDSWITH %@ OR label BEGINSWITH[c] %@", "“ \(word)", word)
        }

        /// The album's name in the card's button („Kyoto, Oktober 2024“ anlegen: Kyoto, Oktober
        /// 2024; for "ergänzen" the album that gets the photos); nil for a button named only by
        /// its word.
        static func albumName(of card: XCUIElement) -> String? {
            let label = action(of: card).label
            guard let open = label.firstIndex(of: "„"), let close = label.lastIndex(of: "“"), open < close else { return nil }
            return String(label[label.index(after: open)..<close])
        }

        /// The card named `identifier` whose body starts with `title` ("Kyoto, Oktober 2024, 16
        /// Fotos · …": the line under the name may change meanwhile).
        static func card(_ app: XCUIApplication, identifier: String, titled title: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: identifier)
                .containing(NSPredicate(format: "identifier == %@ AND (label == %@ OR label BEGINSWITH %@)",
                                        "photoCard.body", title, "\(title), ")).firstMatch
        }

        /// Taps the card's action ("Anlegen", "Ergänzen …", "Benennen …", "Ansehen …"), scrolled
        /// into reach first. A card without an action button fails here with what is missing:
        /// never a tap at a guessed point, which could open the card instead.
        @discardableResult
        static func tapAction(of card: XCUIElement, in app: XCUIApplication, _ what: String,
                              file: StaticString = #filePath, line: UInt = #line) -> Bool {
            let button = action(of: card)
            guard card.exists, button.waitUntilExists(timeout: 3) else {
                print("UI_STEP_MISSING \(what): \(card.exists ? "the card has no action button" : "no card")")
                XCTFail("\(what): \(card.exists ? "the card '\(card.identifier)' has no button besides photoCard.body" : "no card")",
                        file: file, line: line)
                return false
            }
            reach(button, in: app)
            print("UI_STEP_OK \(what): '\(button.label)' on \(card.identifier)")
            // A card in a sideways shelf can stand partly beyond the screen's side, and its button with it: a tap at the
            // button's middle lands off the screen and nothing opens (PR #103, UI run 48255206604, test8: the second card
            // of "Deine Reisen", its button's middle at x 427 on a screen 402 pt wide). Then the middle of its part on
            // the screen (`tapVisible`); a button within the screen's sides is tapped as before.
            if let frame = frameIfThere(button), frame.minX < app.frame.minX || frame.maxX > app.frame.maxX,
               let point = tapVisible(button, in: app) {
                print("UI_FACT \(what): the button stood beyond the screen's side, tapped at \(Int(point.x)),\(Int(point.y))")
                return true
            }
            button.tap()
            return true
        }

        /// Opens the card, as a tap on its photo or its name does.
        @discardableResult
        static func open(_ card: XCUIElement, in app: XCUIApplication, _ what: String,
                         file: StaticString = #filePath, line: UInt = #line) -> Bool {
            guard card.exists else {
                print("UI_STEP_MISSING \(what): no card")
                XCTFail("\(what): no card", file: file, line: line)
                return false
            }
            let body = card.buttons["photoCard.body"]
            let target = body.exists ? body : card
            reach(target, in: app)
            print("UI_STEP_OK \(what) (\(body.exists ? "photoCard.body" : "the card"))")
            target.tap()
            return true
        }

        /// Swipes until `element` lies in the band where a tap lands on the page (`visibleBand`), at most four times, in
        /// the direction that brings it there (`ReachPlan.swipe`): up while its lower edge is under the tab bar or a bar at
        /// the bottom (a tap there lands on the bar), down while it starts under the navigation bar or off the top of the
        /// screen with its middle close to the band's edge. Never back the other way: at a turn it is as near as swipes
        /// bring it (an element taller than the band). Frames come from snapshots, so an element that goes away meanwhile
        /// ends the swiping instead of failing the test. UI night 8.12. (run 47968584243, test11): the swipes only went up, while the element "could not be
        /// tapped"; the atlas card near the page's top went to y -1059 and the tap after it landed off the screen. UI
        /// night 6.12. (47596792864, Z121): the analysis line went away while `isHittable` and `frame` were read, a hard
        /// failure ("Failed to get matching snapshot").
        static func reach(_ element: XCUIElement, in app: XCUIApplication) {
            var last: ReachPlan.Swipe?
            for _ in 0..<4 {
                guard let frame = frameIfThere(element) else { return }
                let band = visibleBand(app)
                guard let swipe = ReachPlan.swipe(for: frame, top: band.top, bottom: band.bottom, after: last) else { return }
                if swipe == .up { app.swipeUp() } else { app.swipeDown() }
                last = swipe
            }
        }

        /// `element` wholly between the bars by slow drags of just the way it lacks, each held at its end so nothing flies
        /// on (`ReachPlan.drag`): for what one swipe (`reach`) flings from under one bar to under the other. The finger goes
        /// over the page's left edge, where no card's button is.
        static func bring(_ element: XCUIElement, in app: XCUIApplication) {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            for _ in 0..<6 {
                guard let frame = frameIfThere(element) else { return }
                let band = visibleBand(app)
                guard let way = ReachPlan.drag(for: frame, top: band.top, bottom: band.bottom) else { return }
                let from = way < 0 ? band.bottom - 24 : band.top + 24
                origin.withOffset(CGVector(dx: app.frame.minX + 8, dy: from))
                    .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: app.frame.minX + 8, dy: from + way + (way < 0 ? -10 : 10))),
                           withVelocity: .default, thenHoldForDuration: 0.3)
            }
        }

        /// The frame of `element` from one snapshot, nil when it is not there (no hard failure).
        static func frameIfThere(_ element: XCUIElement) -> CGRect? {
            (try? element.snapshot())?.frame
        }

        /// The part of the screen where a tap lands on the page, as y values: below the navigation bar, above the tab
        /// bar and above a bar at the bottom (a toolbar in the lower half of the screen).
        static func visibleBand(_ app: XCUIApplication) -> (top: CGFloat, bottom: CGFloat) {
            let screen = app.frame
            let top = frameIfThere(app.navigationBars.firstMatch)?.maxY ?? screen.minY
            var bottom = frameIfThere(app.tabBars.firstMatch)?.minY ?? screen.maxY
            if let bar = frameIfThere(app.toolbars.firstMatch), bar.minY > screen.midY { bottom = min(bottom, bar.minY) }
            return (top, bottom)
        }

        /// Taps the middle of the part of `element` that lies in the band (`visibleBand`) and on the screen, by
        /// coordinate, from one snapshot; the point tapped, or nil with nothing tapped when the element is gone or no
        /// part of it lies there. Never a tap off the screen: the UI night of 8.12. tapped at y -944, iOS took it as a tap
        /// on the status bar (the page went back to its top) and nothing opened.
        @discardableResult
        static func tapVisible(_ element: XCUIElement, in app: XCUIApplication) -> CGPoint? {
            guard let frame = frameIfThere(element) else { return nil }
            let band = visibleBand(app)
            let screen = app.frame
            guard let point = ReachPlan.tapPoint(for: frame, top: band.top, bottom: band.bottom, left: screen.minX,
                                                 right: screen.maxX) else { return nil }
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
            return point
        }
    }
}
