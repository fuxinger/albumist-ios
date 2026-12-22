import Foundation
import Testing
import AlbumistTestSupport

/// AlbumistLockedUITests.test7_LockedPlanOffersTheFreeAlbumsLeft here instead of on the
/// simulator (rebuild stage S6, plan of 26.11.2026 section 4): how the plan's screen
/// (`PlanReviewView`) wires the free albums, read from its code (`AppSource`). The numbers are
/// AlbumistTests `AppModelPurchaseTests` (`Purchases`, `AppModel.keepFirst`) and on Linux
/// `PurchaseRulesTests` (`FreeAlbumLedger`, `ChangePlan.freeAlbumUse`). That the unlock card is
/// in reach without scrolling, and that "Freischalten …" opens the purchase sheet from the plan,
/// fails AlbumistLockedUITests.test8 when not so (`expectInReach`, through `UITestWait.until`).
/// AccessibilityUITests `expectApplyInReach` only logs where "Jetzt anlegen" stands and fails
/// nothing.
@Suite("A locked plan: the unlock card and the free albums as the plan's screen wires them")
struct LockedPlanSourceTests {
    static let file = "App/Albumist/Views/PlanReviewView.swift"

    static func source() throws -> String { try AppSource.read(file) }

    /// "A plan with N albums and M free albums left shows no unlock card" (either way): the card
    /// stands exactly when the plan needs more albums than are free, counted per album (KAUF-03:
    /// an album already counted costs nothing), and never while the purchase is not read (KAUF-02).
    @Test func theUnlockCardStandsExactlyWhenThePlanNeedsMoreAlbumsThanAreFree() throws {
        let obstacle = AppSource.code(try #require(AppSource.body(of: "private func obstacle(for plan:", in: try Self.source())))
        #expect(obstacle.contains("if purchases.decide(facts.freeAlbums) == .unlock { return .unlock }"))
        #expect(!obstacle.contains("freeAlbumUse"), "the count per plan no longer decides")
        let card = AppSource.code(try #require(AppSource.body(of: "private func obstacleCard(", in: try Self.source())))
        #expect(card.contains("UnlockCard(albumsInPlan: purchases.cost(of: facts.freeAlbums), onLimit: limitToFreeAlbums)"))
    }

    /// "A plan over the free albums offered \"Jetzt anlegen\"", and the card at the top of the plan
    /// (review P3-05): the bar with the button only while nothing stops the plan, and what stops
    /// it first.
    @Test func aLockedPlanHasNoApplyButtonAndTheCardOnTop() throws {
        let code = AppSource.code(try Self.source(), keepStrings: true)
        #expect(code.contains("if let previewed, previewed.obstacle == nil {\n                    applyBar(previewed.plan, previewed.facts)"))
        let content = try #require(AppSource.body(of: "private func planContent(", in: try Self.source()))
        let plain = AppSource.code(content, keepStrings: true)
        let card = try #require(plain.range(of: "if let obstacle { obstacleCard(obstacle, facts) }"))
        let heading = try #require(plain.range(of: "Text(\"Das ändert sich in Fotos\")"))
        #expect(card.lowerBound < heading.lowerBound, "The unlock card is not the first thing of the plan")
    }

    /// "Freischalten …" opens the purchase sheet; "Die ersten N jetzt kostenlos anlegen" shrinks
    /// the plan to the free albums left (`AppModel.keepFirst`, tested in AppModelPurchaseTests).
    @Test func theCardOpensThePurchaseSheetOrKeepsTheFreeAlbums() throws {
        let source = try Self.source()
        let unlock = AppSource.code(try #require(AppSource.body(of: ["struct UnlockCard", "var body: some View"], in: source)), keepStrings: true)
        // With the App Store's price once loaded (A56), "Freischalten …" until then.
        #expect(unlock.contains("buying = true"))
        #expect(unlock.contains("if let price = purchases.displayPrice {"))
        #expect(unlock.contains("Text(\"Freischalten · \\(price)\")"))
        #expect(unlock.contains("Text(\"Freischalten …\")"))
        #expect(unlock.contains(".accessibilityIdentifier(\"unlock.open\")"))
        #expect(unlock.contains("Button(\"Die ersten \\(purchases.remainingFreeAlbums) jetzt kostenlos anlegen\", action: onLimit)"))
        let limit = AppSource.code(try #require(AppSource.body(of: "private var limitToFreeAlbums", in: source)))
        #expect(limit.contains("let free = purchases.remainingFreeAlbums"))
        #expect(limit.contains("plan = await model.keepFirst(free, in: selection)"))
    }

    /// "The plan does not say \"noch N von 10 kostenlosen Alben\"": the free albums the plan leaves, once the purchase
    /// is read as not bought (KAUF-02, Fable 9.12.2026 F3).
    @Test func thePlanSaysTheFreeAlbumsItLeaves() throws {
        let note = AppSource.code(try #require(AppSource.body(of: "private func freeAlbumNote(", in: try Self.source())), keepStrings: true)
        #expect(note.contains("let albums = purchases.cost(of: facts.freeAlbums)"))
        #expect(note.contains("if purchases.purchaseState == .locked && albums > 0 && purchases.allows(facts.freeAlbums)"))
        #expect(note.contains("Danach hast du noch \\(purchases.remainingFreeAlbums - albums) von \\(Purchases.freeAlbumLimit) kostenlosen Alben."))
    }

    /// While the purchase is not read (KAUF-02) nothing says what is left or free, so a buyer never reads "noch 0 von 3"
    /// (Fable 9.12.2026 F3): Settings › Vollversion says it asks the App Store, "Deine ersten Alben" is not cut to the free
    /// albums and its button never says "kostenlos": it opens the preview ("Alben ansehen", A159 point 20), whose button
    /// says what is free. The gates themselves wait (`FilmGateSourceTests`).
    @Test func whileThePurchaseIsNotReadNothingSaysFreeOrUsedUp() throws {
        let settings = AppSource.code(try AppSource.read("App/Albumist/Views/SettingsView.swift"), keepStrings: true)
        let unread = try #require(settings.components(separatedBy: "} else if !purchases.hasReadEntitlements {").dropFirst().first)
        let branch = try #require(unread.components(separatedBy: "} else {").first)
        #expect(branch.contains("Text(\"Albumist fragt den App Store noch, ob du die Vollversion hast.\")"))
        #expect(!branch.contains("remainingFree") && !branch.contains("UnlockButton("), "\(branch)")

        let sections = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartSections.swift"))
        #expect(sections.contains("StartPage.starterSetLimit(unlocked: purchases.purchaseState != .locked,"))
        let cards = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartPageCards.swift"), keepStrings: true)
        let starter = try #require(AppSource.body(of: "struct StarterSetCard", in: cards))
        #expect(starter.contains("Alben ansehen") && !starter.contains("kostenlos") && !starter.contains("purchases."), "\(starter)")
        for file in ["SettingsView.swift", "PlanReviewView.swift", "Start/StartSections.swift", "Start/StartPageCards.swift"] {
            let code = AppSource.code(try AppSource.read("App/Albumist/Views/\(file)"))
            #expect(!code.contains("Purchases.unlockedForUITests"), "\(file): the purchase state says it (`purchaseState`)")
        }
    }
}
