import XCTest

/// The start page's ways to several suggestions, the list and the page of one suggestion, the
/// banner after "Anlegen" and the purchase sheet as the UI tests reach them (`UITestScreens`;
/// a file of its own for SwiftLint's file length).
extension UITestScreens {
    // MARK: Start page

    @MainActor
    enum StartPage {
        /// The start page's title (and its tab's name; "Vorschläge" before draft 1 of A95). The trips' list says
        /// "Deine Reisen", so the two never share a title.
        static let title = "Reisen"

        /// The page's ways to a list of suggestions: "Deine Reisen · Alle anzeigen" (`startPage.all.trips`) and "Weitere
        /// Alben" with every other one (`startPage.all.more`; Entwurf A, E30-100). Trips first, they are the ones the demo
        /// library has most of; else the other one.
        static func allSuggestions(_ app: XCUIApplication, area: String = "trips") -> XCUIElement {
            let wanted = app.buttons["startPage.all.\(area)"]
            if wanted.exists { return wanted }
            let any = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "startPage.all.")).firstMatch
            return any.exists ? any : wanted
        }

        /// "Deine ersten Alben": up to ten suggestions as one preview, while nothing is made yet.
        static func starterSet(_ app: XCUIApplication) -> XCUIElement {
            app.buttons["starterSet.create"]
        }

        /// Opens a list of suggestions from the start page (`allSuggestions`), scrolled to first. True once a card of the list shows (`suggestion.row`).
        @discardableResult
        static func openList(_ app: XCUIApplication, area: String = "trips", _ what: String,
                             timeout: TimeInterval = 20) -> Bool {
            var all = allSuggestions(app, area: area)
            var swipes = 0
            while !all.exists && swipes < 6 {
                app.swipeUp()
                swipes += 1
                _ = all.waitUntilExists(timeout: 1)
                all = allSuggestions(app, area: area)
            }
            guard all.waitUntilExists(timeout: timeout) else {
                print("UI_FACT \(what): no way to a list of suggestions on the start page; it shows \(facts(app))")
                return false
            }
            Cards.reach(all, in: app)
            // Read before the tap: the pushed list takes the start page out of the tree, and an
            // element read after it fails the test (UI run 44852630315, `UITestHelperSourceTests`).
            let identifier = all.identifier
            all.tap()
            print("UI_STEP_OK \(what): \(identifier)")
            return UITestWait.holds(timeout: 10) { SuggestionList.cards(app).firstMatch.exists }
        }

        /// A plan that an earlier test left half done (the card "Anlegen wurde unterbrochen"): Albumist makes no album until it
        /// is decided, so a test that needs one ends here, red, and says that it is only a consequence. Run 51367907259 (Z492)
        /// showed "Missing: apply …" and "No card … made its album at once" after test07, like two faults of their own.
        static func hasPlanLeftOpen(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> Bool {
            guard app.buttons["interrupted.resume"].exists else { return false }
            print("UI_STEP_MISSING no plan of an earlier test open")
            XCTFail("Only a consequence: an earlier test left its plan half done, and no album can be made until it is decided. "
                    + "The fault is that test's.", file: file, line: line)
            return true
        }

        /// What the start page shows, for the line of a step that found nothing there: its parts
        /// (`startPage.…`, at most twelve), how many suggestion cards, the bar's title and the
        /// selected tab. Read from one snapshot, so nothing goes away between two reads.
        static func facts(_ app: XCUIApplication) -> String {
            guard let root = try? app.snapshot() else { return "nothing (no snapshot of the app)" }
            var parts: [String] = []
            var cards = 0
            var bar = "-"
            var tab = "-"
            var stack: [(node: any XCUIElementSnapshot, inTabBar: Bool)] = [(root, false)]
            while let entry = stack.popLast() {
                let node = entry.node
                let identifier = node.identifier
                if identifier.hasPrefix("startPage."), parts.count < 12 { parts.append(identifier) }
                if identifier.hasPrefix("suggestion.card.") { cards += 1 }
                if node.elementType == .navigationBar, bar == "-" { bar = identifier.isEmpty ? node.label : identifier }
                if entry.inTabBar, node.elementType == .button, node.isSelected { tab = node.label }
                let below = entry.inTabBar || node.elementType == .tabBar
                for child in node.children.reversed() { stack.append((child, below)) }
            }
            return "parts [\(parts.joined(separator: ", "))], \(cards) suggestion cards, bar '\(bar)', tab '\(tab)'"
        }

        /// The preview of several suggestions, as a new user makes it: "Deine ersten Alben" while
        /// the page offers it, else a list (`allSuggestions`) with "Auswählen", "Alle auswählen"
        /// and "N Alben ansehen". True once the preview ("Vorschau") shows; false (with a log
        /// line) when the page offers neither, which the caller judges.
        @discardableResult
        static func openPlan(_ app: XCUIApplication, _ what: String, timeout: TimeInterval = 30) -> Bool {
            let starter = starterSet(app)
            let anyAll = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "startPage.all.")).firstMatch
            _ = UITestWait.holds(timeout: timeout) { starter.exists || anyAll.exists }
            if starter.exists {
                Cards.reach(starter, in: app)
                starter.tap()
                print("UI_STEP_OK \(what): Deine ersten Alben")
                return app.navigationBars["Vorschau"].waitUntilExists(timeout: 30)
            }
            guard openList(app, what, timeout: 5) else {
                print("UI_FACT \(what): neither \"Deine ersten Alben\" nor a list of suggestions on the start page")
                return false
            }
            return SuggestionList.createAll(app, what)
        }
    }

    // MARK: List of suggestions

    @MainActor
    enum SuggestionList {
        /// The cards of the list (`suggestion.row`): body `photoCard.body`, one action button.
        static func cards(_ app: XCUIApplication) -> XCUIElementQuery {
            app.descendants(matching: .any).matching(identifier: "suggestion.row")
        }

        /// The first card whose name or status contains `text`, scrolled to: the list builds
        /// its cards only once they come near. Nil when none shows within `swipes` swipes.
        static func card(_ app: XCUIApplication, containing text: String, swipes: Int = 8) -> XCUIElement? {
            let card = cards(app).containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            if card.waitUntilExists(timeout: 5) { return card }
            var tries = 0
            while !card.exists && tries < swipes {
                app.swipeUp()
                tries += 1
                _ = card.waitUntilExists(timeout: 1)
            }
            return card.exists ? card : nil
        }

        /// "Auswählen" (`suggestions.select`): the list ticks instead of opening; true once
        /// "Alle auswählen" shows. False when the list has nothing a tick can take (the button
        /// is off: every card needs its own page first).
        @discardableResult
        static func select(_ app: XCUIApplication, _ what: String) -> Bool {
            let select = app.buttons["suggestions.select"]
            guard select.waitUntilExists(timeout: 10) else {
                print("UI_FACT \(what): no \"Auswählen\" in the list")
                return false
            }
            guard UITestWait.holds(timeout: 5, { select.isEnabled }) else {
                print("UI_FACT \(what): \"Auswählen\" is off, nothing in the list can be ticked")
                return false
            }
            select.tap()
            return app.buttons["suggestions.selectAll"].waitUntilExists(timeout: 5)
        }

        /// "N Alben ansehen" (`suggestions.createSelected`) while the list ticks.
        static func createSelected(_ app: XCUIApplication) -> XCUIElement {
            app.buttons["suggestions.createSelected"]
        }

        /// "Auswählen", "Alle auswählen", "N Alben ansehen": the preview of every suggestion of
        /// the list a tick can take. True once the preview ("Vorschau") shows.
        @discardableResult
        static func createAll(_ app: XCUIApplication, _ what: String) -> Bool {
            guard select(app, what) else { return false }
            let create = createSelected(app)
            app.buttons["suggestions.selectAll"].tap()
            guard UITestWait.holds(timeout: 5, { create.exists && create.isEnabled }) else {
                print("UI_FACT \(what): \"Alle auswählen\" ticked nothing (\(create.exists ? create.label : "no button"))")
                return false
            }
            print("UI_STEP_OK \(what): '\(create.label)'")
            create.tap()
            return app.navigationBars["Vorschau"].waitUntilExists(timeout: 30)
        }
    }

    // MARK: One suggestion

    /// The page of one suggestion (draft E2): cover, facts, photos by day, its own bar.
    @MainActor
    enum SuggestionPage {
        /// What only the page has, while photos are picked too: its bar ("Nicht jetzt" and the
        /// filled button; a trip's: its film and its album) or its "Auswählen"/"Fertig" for the photos. The bar's title stays
        /// "Vorschlag", but since wave 1 the bar shows the album's name (a principal item) once
        /// the page's own title went under it, so the title alone is not relied on.
        static func marker(_ app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", [
                "proposal.bar", "proposal.create", "proposalPhotos.select", "proposalPhotos.selectDone",
            ])).firstMatch
        }

        static func isShown(_ app: XCUIApplication) -> Bool {
            app.navigationBars["Vorschlag"].exists || marker(app).exists
        }

        /// The page's bar (`proposal.bar`), gone while photos are picked.
        static func bar(_ app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)["proposal.bar"]
        }

        /// The "…" menu at the top right (`proposal.more`), by its name where the bar does not
        /// pass the identifier on.
        static func moreActions(_ app: XCUIApplication) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "proposal.more", "Weitere Aktionen")).firstMatch
        }

        /// "Auswählen" for the photos (`proposalPhotos.select`); by its name where the bar does
        /// not pass the identifier on.
        static func selectPhotos(_ app: XCUIApplication) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "proposalPhotos.select", "Auswählen")).firstMatch
        }

        /// "Fertig" while photos are picked (`proposalPhotos.selectDone`).
        static func endSelection(_ app: XCUIApplication) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "proposalPhotos.selectDone", "Fertig")).firstMatch
        }

        /// The first photo of the page clear of the bars at the top and at the bottom (the
        /// page's own bar, or the bottom bar while photos are picked). The photos come below
        /// the cover and the facts and are built once they come near: slow swipes, because a
        /// fast one can fling the first rows under the top bar. Nil when none is clear within
        /// four swipes.
        static func photoInReach(_ app: XCUIApplication) -> XCUIElement? {
            let photos = app.buttons.matching(identifier: "proposalPhotos.photo")
            let top = app.navigationBars.firstMatch
            let toolbar = app.toolbars.firstMatch
            let pageBar = bar(app)
            func clear(_ photo: XCUIElement) -> Bool {
                guard photo.isHittable else { return false }
                let frame = photo.frame
                if top.exists && frame.minY < top.frame.maxY { return false }
                if toolbar.exists && toolbar.frame.minY > app.frame.midY && frame.maxY > toolbar.frame.minY { return false }
                return !(pageBar.exists && frame.maxY > pageBar.frame.minY)
            }
            for swipe in 0...4 {
                if swipe > 0 { app.swipeUp(velocity: .slow) }
                guard photos.firstMatch.waitUntilExists(timeout: swipe == 0 ? 3 : 1) else { continue }
                if let photo = photos.allElementsBoundByIndex.prefix(12).first(where: clear) { return photo }
            }
            return nil
        }

        /// The number of photos in the facts line under the name: "16 Fotos · 12. bis 16.
        /// Oktober", "1 Foto · 12. Oktober", "1.354 Fotos · …"; a bare "16 Fotos" only where no
        /// line with days shows (the album card's "Vielleicht passend" is a bare count too); on a
        /// trip's page the end of its one line, "Oktober 2024 · 5 Tage · 3 Orte · 16 Fotos"
        /// (`proposal.tripLine`, its numbers kept to their words with a no-break space).
        /// Nil while it does not show.
        static func photoCount(_ app: XCUIApplication) -> Int? {
            let line = factsLine(app)
            let facts = line.exists ? line : app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9.]+ Fotos?")).firstMatch
            guard facts.exists else { return nil }
            // The last count of the line: a trip's stands at its end, any other's is its only one.
            return facts.label.matches(of: #/([0-9.]+).Fotos?/#).last.flatMap { Int($0.1.filter(\.isNumber)) }
        }

        /// The facts line under the name, on the page's own ground: a trip's one line, or the photos with their days.
        static func factsLine(_ app: XCUIApplication) -> XCUIElement {
            let trip = app.staticTexts["proposal.tripLine"]
            return trip.exists ? trip : app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9.]+ Fotos? · .*")).firstMatch
        }
    }

    // MARK: After "Anlegen"

    @MainActor
    enum QuickCreate {
        /// "„Name“ angelegt" with "Rückgängig" (`quickCreate.banner`), until the next tap elsewhere.
        static func banner(_ app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)["quickCreate.banner"]
        }

        /// "Rückgängig" in the banner.
        static func undo(_ app: XCUIApplication) -> XCUIElement {
            app.buttons["quickCreate.undo"]
        }

        /// iOS asks before Albumist deletes the album it made (P3-07): answered with "Löschen".
        /// True when it asked; stops waiting once `done` holds.
        @discardableResult
        static func answerDeleteQuestion(_ app: XCUIApplication, timeout: TimeInterval = 20, done: () -> Bool) -> Bool {
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            var answered = false
            _ = UITestWait.holds(timeout: timeout) {
                for alert in [springboard.alerts.firstMatch, app.alerts.firstMatch] where alert.exists {
                    let delete = alert.buttons.matching(NSPredicate(format: "label IN %@", ["Delete", "Löschen"])).firstMatch
                    guard delete.exists else { continue }
                    delete.tap()
                    answered = true
                    return true
                }
                return done()
            }
            print(answered ? "UI_STEP_OK delete question answered" : "UI_FACT no delete question")
            return answered
        }
    }

    // MARK: Purchase sheet

    @MainActor
    enum Purchase {
        /// "Albumist freischalten" as a sheet (`unlock.sheet`).
        static func sheet(_ app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)["unlock.sheet"]
        }

        /// A text with a price, its spaces as one kind: what is checked is the price, not which
        /// space StoreKit's format or the launch argument kept before the euro sign. The sheet
        /// and the unlock card both compare with it (U-06, A56).
        static func spaced(_ text: String) -> String {
            text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
        }

        /// The sheet offers what draft E6 shows: one button with the App Store's price
        /// (`unlock.buy`: "Preis wird geladen …" until StoreKit answers; no purchase in UI runs,
        /// the CI simulator has no App Store account), "Kauf wiederherstellen", "Code einlösen",
        /// and "Schließen", which closes it. True once it is closed again. `price`: the price the
        /// run gave the app (`-AlbumistUITestPrice`, U-06); then the button says it and can be
        /// tapped (it is not tapped: no purchase in UI runs).
        @discardableResult
        static func expectOffersAndClose(_ app: XCUIApplication, _ what: String, price: String? = nil,
                                         file: StaticString = #filePath, line: UInt = #line) -> Bool {
            guard UITestWait.appears(sheet(app), "\(what): purchase sheet", timeout: 10, file: file, line: line) else { return false }
            for (identifier, name) in [("unlock.buy", "price button"), ("unlock.restore", "Kauf wiederherstellen"),
                                       ("unlock.redeem", "Code einlösen")] {
                let shown = app.buttons[identifier].waitUntilExists(timeout: 3)
                print(shown ? "UI_STEP_OK \(what): \(name)" : "UI_STEP_MISSING \(what): \(name)")
                XCTAssertTrue(shown, "\(what): the purchase sheet has no \(name) (\(identifier))", file: file, line: line)
            }
            if let price {
                let buy = app.buttons["unlock.buy"]
                let says = "Für \(price) freischalten"
                let priced = UITestWait.holds(timeout: 5) { buy.exists && spaced(buy.label) == spaced(says) && buy.isEnabled } // text: U-06
                let shown = buy.exists ? "'\(buy.label)' enabled \(buy.isEnabled)" : "no button"
                print(priced ? "UI_STEP_OK \(what): \(says)" : "UI_STEP_MISSING \(what): \(says), shown \(shown)")
                XCTAssertTrue(priced, "\(what): the price button does not say \"\(says)\" or cannot be tapped: \(shown)",
                              file: file, line: line)
            }
            let close = app.buttons["unlock.close"]
            guard close.waitUntilExists(timeout: 3) else {
                print("UI_STEP_MISSING \(what): Schließen")
                XCTFail("\(what): the purchase sheet has no \"Schließen\" (unlock.close)", file: file, line: line)
                return false
            }
            close.tap()
            return UITestWait.disappears(sheet(app), "\(what): purchase sheet closed", timeout: 10, file: file, line: line)
        }
    }
}
