import Foundation
import Testing
import AlbumistTestSupport

/// U-06: no UI run had ever shown the purchase sheet with a price; every one showed "Preis wird
/// geladen …". StoreKit's test session does not reach an app that UI tests start from the command
/// line on the iOS 26.5 and later simulators, so the locked UI runs hand the app a price
/// (`-AlbumistUITestPrice`) and check the sheet's button with it. The App does not build on
/// Linux, so this reads its code (`AppSource`).
@Suite("Purchase sheet with a price in UI runs (U-06)")
struct PurchasePriceSourceTests {
    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    /// The button reads the one price (`Purchases.displayPrice`): StoreKit's, or the UI run's.
    @Test func theButtonShowsTheOnePrice() throws {
        let button = try Self.code("App/Albumist/Views/UnlockButton.swift")
        #expect(!button.contains("purchases.product"), "the button reads StoreKit's product past the price")
        #expect(button.contains("hasPrice: purchases.displayPrice != nil"))
        #expect(button.contains("if let price = purchases.displayPrice"))
        let purchases = try Self.code("App/Albumist/Platform/Purchases.swift")
        #expect(purchases.contains("var displayPrice: String? { UITestSupport.price ?? product?.displayPrice }"))
    }

    /// A101 I-13: with no price after `PurchaseRules.priceWaitLimit` seconds the button says the purchase is not available
    /// right now, and a tap loads the price again instead of buying (the rule: `FreeAlbumPerAlbumTests`).
    @Test func theButtonSaysWhenNoPriceCame() throws {
        let button = try Self.code("App/Albumist/Views/UnlockButton.swift")
        #expect(button.contains("waitedForPrice: waitedForPrice ? Double(PurchaseRules.priceWaitLimit) : 0)"))
        #expect(button.contains(".task(id: waitedForPrice) {"))
        #expect(button.contains("try? await Task.sleep(for: .seconds(PurchaseRules.priceWaitLimit))"))
        #expect(button.contains("if !Task.isCancelled { waitedForPrice = true }"))
        let tap = try #require(button.components(separatedBy: "if state.tapLoadsPrice {").dropFirst().first)
        #expect(tap.components(separatedBy: "} else {").first?.contains("waitedForPrice = false") == true, "\(tap.prefix(200))")
        #expect(button.contains("Text(\"Gerade nicht verfügbar – nochmal versuchen\")"))
        #expect(!button.contains("case .loadingPrice, .unavailable:"), "the two say different things")
    }

    /// The unlock card's button says the price once it is loaded (A56, decision Fuchs
    /// 29.11.2026: "Freischalten · 6,99 €"), "Freischalten …" until then; the same one price.
    @Test func theUnlockCardSaysThePrice() throws {
        let source = try AppSource.read("App/Albumist/Views/PlanReviewView.swift")
        let card = AppSource.code(try #require(AppSource.body(of: ["struct UnlockCard", "var body"], in: source)), keepStrings: true)
        #expect(card.contains("if let price = purchases.displayPrice"), "\(card)")
        #expect(card.contains("Text(\"Freischalten · \\(price)\")"), "\(card)")
        #expect(card.contains("Text(\"Freischalten …\")"), "\(card)")
        #expect(!card.contains("purchases.product"), "\(card)")
        // Offline when it appears, it tries again like the purchase button (review Fable 29.11., K4).
        let cardCode = AppSource.code(try #require(AppSource.body(of: "struct UnlockCard", in: source)))
        #expect(cardCode.contains(".task { await purchases.loadPriceUntilShown() }"), "\(cardCode)")
        #expect(try Self.code("App/Albumist/Views/UnlockButton.swift").contains(".task { await purchases.loadPriceUntilShown() }"))
        let purchases = AppSource.code(try AppSource.read("App/Albumist/Platform/Purchases.swift"))
        let loop = try #require(AppSource.body(of: "func loadPriceUntilShown() async", in: purchases))
        #expect(loop.contains("PurchaseRules.priceRetryDelay(attempt: attempt)"), "\(loop)")
        let tests = try Self.code("App/AlbumistUITests/AlbumistLockedUITests.swift")
        #expect(tests.contains("let says = \"Freischalten · \\(Self.price)\""))
        // Compared as the sheet compares it: both sides with the same spaces, while it loads.
        #expect(tests.contains("UITestWait.holds(timeout: 5) { open.exists && spaced(open.label) == spaced(says) }"))
        #expect(tests.contains("spaced = UITestScreens.Purchase.spaced"))
    }

    /// The UI run's price is only shown: nothing but `displayPrice` reads it, `Purchases` reads
    /// `displayPrice` nowhere else (the button does), and buying still needs StoreKit's product.
    @Test func theUIRunsPriceIsOnlyShown() throws {
        var readers: [String] = []
        for path in AppSource.swiftFiles(under: "App/Albumist") where !path.hasSuffix("UITestSupport.swift") {
            let uses = AppSource.code(try AppSource.read(path)).components(separatedBy: "UITestSupport.price").count - 1
            if uses > 0 { readers.append("\(URL(fileURLWithPath: path).lastPathComponent) \(uses)") }
        }
        #expect(readers == ["Purchases.swift 1"], "\(readers)")
        let source = try AppSource.read("App/Albumist/Platform/Purchases.swift")
        // Its declaration and its comment; the loop that loads until there is a price reads it
        // only to know whether to try again (K4).
        let loop = try #require(AppSource.body(of: "func loadPriceUntilShown() async", in: source))
        let outside = AppSource.code(source).replacingOccurrences(of: AppSource.code(loop), with: "")
        #expect(outside.components(separatedBy: "displayPrice").count - 1 == 2, "displayPrice is read inside Purchases")
        #expect(loop.components(separatedBy: "displayPrice").count - 1 == 2, "\(loop)")
        let purchase = AppSource.code(try #require(AppSource.body(of: "func purchase()", in: source)))
        #expect(purchase.contains("guard let product else"), "\(purchase)")
        #expect(!purchase.contains("UITestSupport"), "\(purchase)")
    }

    /// Only in a locked UI run of a debug build (`isRunning` is false in release builds).
    @Test func thePriceOfAUIRunNeedsTheLockedUIRun() throws {
        let support = try Self.code("App/Albumist/Platform/UITestSupport.swift")
        let price = try #require(support.range(of: "static let price: String? = {"))
        let rest = support[price.upperBound...]
        let guardLine = try #require(rest.range(of: "guard locksPurchase else { return nil }"))
        let next = try #require(rest.range(of: "static let"))
        #expect(guardLine.lowerBound < next.lowerBound, "the UI run's price is read outside a locked UI run")
        #expect(support.contains("static let locksPurchase: Bool = isRunning &&"))
        let source = try AppSource.read("App/Albumist/Platform/UITestSupport.swift")
        let running = try #require(AppSource.body(of: "static let isRunning: Bool =", in: source))
        let compact = running.filter { !$0.isWhitespace }
        #expect(compact.contains("#ifDEBUG") && compact.contains("#elsefalse#endif"), "\(running)")
        let handed = try #require(AppSource.body(of: "static let price: String? =", in: source))
        #expect(handed.contains("price.isEmpty || price.hasPrefix(\"-\") ? nil : price"), "\(handed)")
    }

    /// The locked UI tests start with the price, and each of their purchase sheets (the plan's, after "Anlegen", a film's)
    /// checks the sheet's button with it. The film's (test9) has a file of its own since 9.12.2026.
    @Test func theLockedUITestsCheckThePrice() throws {
        let tests = try Self.code("App/AlbumistUITests/AlbumistLockedUITests.swift")
        let films = try Self.code("App/AlbumistUITests/AlbumistLockedUITests+Films.swift")
        #expect(tests.contains("\"-AlbumistUITestPrice\", Self.price"))
        #expect(tests.components(separatedBy: "expectOffersAndClose(").count - 1 == 2)
        #expect(tests.components(separatedBy: ", price: Self.price)").count - 1 == 2)
        #expect(films.components(separatedBy: "expectOffersAndClose(").count - 1 == 2)
        #expect(films.contains("expectOffersAndClose(app, \"purchase sheet of a film (locked)\", price: Self.price)"))
        #expect(films.contains("expectOffersAndClose(app, \"purchase sheet of the trip's page (locked)\", price: Self.price)"))
        let screens = try Self.code("App/AlbumistUITests/UITestScreens+StartPage.swift")
        #expect(screens.contains("spaced(buy.label) == spaced(says) && buy.isEnabled"))
    }
}
