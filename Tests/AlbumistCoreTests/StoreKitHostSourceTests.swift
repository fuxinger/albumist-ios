import Foundation
import Testing
import AlbumistTestSupport

/// The unit tests' host never asks StoreKit with the app's own purchases, read in the app's source (the app is not built on Linux). A test
/// process whose first question went to the App Store gets no answer from the test session any more: in the Mac proof 52301634833
/// (28.12.2026) a test opened the settings, they asked for the price, and all 15 purchase tests after it found no product.
@Suite("StoreKit: the unit tests' host never asks it")
struct StoreKitHostSourceTests {
    private static let guarded = "guard!staysAwayFromStoreKitelse{return}"

    /// Whatever a page or a start asks by itself; buying and restoring ask only after a tap.
    @Test(arguments: ["func start()", "func becameActive() async", "func loadProduct() async", "func refreshEntitlements(mayLock: Bool = true) async"])
    func whatAsksByItselfStaysAway(_ function: String) throws {
        let purchases = try TestUnlockSourceTests.code("App/Albumist/Platform/Purchases.swift")
        let body = TestUnlockSourceTests.squeezed(try #require(AppSource.body(of: function, in: purchases)))
        let start = function == "func start()" ? "{guardupdates==nil,!staysAwayFromStoreKitelse{return}" : "{" + Self.guarded
        #expect(body.hasPrefix(start), "\(body.prefix(120))")
        #expect(TestUnlockSourceTests.squeezed(purchases)
            .contains("varstaysAwayFromStoreKit:Bool{Self.hostsUnitTests&&self===Purchases.shared}"))
    }

    /// Nothing else in the app asks for a product or a purchase, so no page can go around `Purchases`.
    @Test func onlyPurchasesAsks() throws {
        let asks = ["Product.products(", "Transaction.currentEntitlement", "Transaction.latest(", "Transaction.updates", "Transaction.unfinished",
                    "Transaction.all", "AppTransaction.", "AppStore.sync(", "SKProductsRequest", "SKPaymentQueue",
                    "ProductView(", "StoreView(", ".storeProductTask(", ".storeProductsTask(", ".currentEntitlementTask(", "Storefront.current"]
        var others: [String] = []
        for file in AppSource.swiftFiles(under: "App/Albumist") where !file.hasSuffix("/Purchases.swift") {
            let source = try TestUnlockSourceTests.code(file)
            others += asks.filter(source.contains).map { "\(file): \($0)" }
        }
        #expect(others.isEmpty, "\(others)")
    }
}
